import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/enums.dart';
import '../models/recording_config.dart';
import 'android_native_bridge.dart';
import 'ai_vocal_isolation_service.dart';
import 'ffmpeg_pipeline_service.dart';
import 'soundboard_synthesizer.dart';
import 'vocal_dsp_processor.dart';
import 'windows_native_bridge.dart';

class RecordingEngine {
  final FFmpegPipelineService pipelineService = FFmpegPipelineService();

  final StreamController<RecordingStats> _statsController =
      StreamController<RecordingStats>.broadcast();
  final StreamController<(double sysLevel, double micLevel)> _vuController =
      StreamController<(double, double)>.broadcast();
  final StreamController<RecordingState> _stateController =
      StreamController<RecordingState>.broadcast();
  final StreamController<double?> _convertProgressController =
      StreamController<double?>.broadcast();

  Stream<RecordingStats> get statsStream => _statsController.stream;
  Stream<(double sysLevel, double micLevel)> get vuStream => _vuController.stream;
  Stream<RecordingState> get stateStream => _stateController.stream;
  Stream<double?> get convertProgressStream => _convertProgressController.stream;

  RecordingState _state = RecordingState.idle;
  RecordingState get state => _state;

  Process? _ffmpegProcess;
  Process? _micProcess;
  Timer? _clockTimer;
  Timer? _vuTimer;
  Timer? _autoStopTimer;
  DateTime? _startTime;
  Duration _pausedAccumulated = Duration.zero;
  DateTime? _pauseStartedAt;

  String _currentTempVideo = '';
  final List<String> _videoSegments = [];
  bool _isStopping = false;
  int _restartAttempts = 0;
  String _currentTempSpeaker = '';
  String _currentTempMic = '';
  String _currentFinalOutput = '';
  RecordingConfig? _activeConfig;
  Future<bool> Function()? confirmAiVocalIsolation;
  final RecordingStats _stats = RecordingStats();
  final math.Random _rng = math.Random();
  DateTime _lastFrameProgressAt = DateTime.now();
  int _lastObservedFrames = -1;
  Timer? _watchdogTimer;

  void _writeDebugLog(String msg) {
    try {
      final baseDir = _currentFinalOutput.isNotEmpty
          ? File(_currentFinalOutput).parent.path
          : (_activeConfig?.outputDirectory ?? '');
      if (baseDir.isEmpty) return;
      final logFile = File('$baseDir${Platform.pathSeparator}recording_debug.log');
      final ts = DateTime.now().toIso8601String();
      logFile.writeAsStringSync('[$ts] $msg\n', mode: FileMode.append);
    } catch (_) {}
  }

  void startVuPreview(RecordingConfig Function() getConfig) {
    _vuTimer?.cancel();
    _vuTimer = Timer.periodic(const Duration(milliseconds: 90), (_) {
      final cfg = getConfig();
      if (Platform.isWindows) {
        final spkGain = math.pow(10.0, cfg.speakerGainDb / 20.0).toDouble();
        final micGain = math.pow(10.0, cfg.micGainDb / 20.0).toDouble();
        final sys = cfg.recordSystemAudio
            ? WindowsNativeBridge.instance.getSpeakerPeak() *
                (cfg.systemAudioVolume / 100.0) *
                spkGain
            : 0.0;
        final mic = cfg.recordMicrophone
            ? WindowsNativeBridge.instance.getMicPeak() *
                (cfg.microphoneVolume / 100.0) *
                micGain
            : 0.0;
        _vuController.add((sys.clamp(0.0, 1.0), mic.clamp(0.0, 1.0)));
      } else if (_state == RecordingState.recording) {
        final sys = cfg.recordSystemAudio
            ? (0.15 + _rng.nextDouble() * 0.45) * (cfg.systemAudioVolume / 100.0)
            : 0.0;
        final mic = cfg.recordMicrophone
            ? (0.18 + _rng.nextDouble() * 0.55) * (cfg.microphoneVolume / 100.0)
            : 0.0;
        _vuController.add((sys.clamp(0.0, 1.0), mic.clamp(0.0, 1.0)));
      }
    });
  }

  Future<bool> startRecording(RecordingConfig cfg) async {
    if (_state != RecordingState.idle) return false;
    _isStopping = false;
    _restartAttempts = 0;
    _lastObservedFrames = -1;
    _lastFrameProgressAt = DateTime.now();
    _activeConfig = cfg;

    final outDir = Directory(cfg.outputDirectory);
    if (!outDir.existsSync()) {
      outDir.createSync(recursive: true);
    }

    final now = DateTime.now();
    final stamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    final baseName = cfg.customFileName.trim().isNotEmpty
        ? cfg.customFileName.trim()
        : 'GMTPC_Rec_$stamp';
    final ext = Platform.isAndroid ? 'mp4' : cfg.format.name;
    final sep = Platform.pathSeparator;

    final sessionDir = Directory('${outDir.path}$sep$baseName');
    if (!sessionDir.existsSync()) {
      sessionDir.createSync(recursive: true);
    }

    _currentFinalOutput = '${sessionDir.path}$sep$baseName.$ext';
    _currentTempVideo = '${sessionDir.path}${sep}temp_video_$stamp.mkv';
    _videoSegments
      ..clear()
      ..add(_currentTempVideo);
    _writeDebugLog('=== START RECORDING: $_currentFinalOutput ===');
    _currentTempSpeaker =
        '${sessionDir.path}$sep${baseName}_Track_SystemAudio.wav';
    _currentTempMic = '${sessionDir.path}$sep${baseName}_Track_Microphone.wav';

    _stats
      ..elapsedTime = Duration.zero
      ..recordedFrames = 0
      ..droppedFrames = 0
      ..currentFps = 0
      ..currentBitrateKbps = 0
      ..estimatedSizeBytes = 0
      ..outputFilePath = _currentFinalOutput;

    if (Platform.isAndroid) {
      final started = await AndroidNativeBridge.instance.startScreenRecording(
        outputPath: _currentFinalOutput,
        width: cfg.useOutputScaling ? cfg.outputWidth : cfg.baseWidth,
        height: cfg.useOutputScaling ? cfg.outputHeight : cfg.baseHeight,
        fps: cfg.fps,
        bitrateBps: cfg.bitrateKbps * 1000,
        recordMic: cfg.recordMicrophone,
        useHevc: cfg.videoCodec == VideoCodecType.hevc,
      );
      if (!started) return false;
    } else {
      final ffmpeg = pipelineService.resolveFFmpegPath();
      String? pipePath;
      if (cfg.captureMethod == ScreenCaptureMethod.dxgiDesktopDuplication &&
          (cfg.captureSource == CaptureSourceType.fullScreen ||
              (cfg.captureSource == CaptureSourceType.activeWindow &&
                  cfg.selectedWindowTitle.isEmpty))) {
        final w = cfg.outputWidth > 0 ? cfg.outputWidth : 1920;
        final h = cfg.outputHeight > 0 ? cfg.outputHeight : 1080;
        final candidatePipe =
            r'\\.\pipe\gmtpc_video_' + DateTime.now().millisecondsSinceEpoch.toString();
        if (WindowsNativeBridge.instance.startDxgiPipe(
          pipePath: candidatePipe,
          width: w,
          height: h,
          fps: cfg.fps,
          drawMouse: cfg.drawMouse,
        )) {
          pipePath = candidatePipe;
          _writeDebugLog('DXGI PIPE STARTED: $pipePath (${w}x$h@${cfg.fps})');
        }
      }
      var args = pipelineService.buildVideoCaptureArgs(
        cfg,
        _currentTempVideo,
        dxgiPipePath: pipePath,
      );
      try {
        _ffmpegProcess = await Process.start(ffmpeg, args);
      } catch (_) {
        if (pipePath != null) WindowsNativeBridge.instance.stopDxgiPipe();
        return false;
      }

      // Check immediate DXGI / encoder failure (<550ms) -> GDI / MF fallback
      var exitedEarly = false;
      unawaited(_ffmpegProcess!.exitCode.then((code) {
        if (code != 0) {
          exitedEarly = true;
        }
      }));

      await Future.delayed(const Duration(milliseconds: 550));
      if (exitedEarly) {
        if (pipePath != null) WindowsNativeBridge.instance.stopDxgiPipe();
        unawaited(_ffmpegProcess!.stdout.drain<void>());
        unawaited(_ffmpegProcess!.stderr.drain<void>());
        final canGdi =
            cfg.captureMethod == ScreenCaptureMethod.dxgiDesktopDuplication;
        args = pipelineService.buildVideoCaptureArgs(
          cfg,
          _currentTempVideo,
          forceGdiFallback: canGdi,
          forceMfFallback: !canGdi,
        );
        exitedEarly = false;
        try {
          _ffmpegProcess = await Process.start(ffmpeg, args);
          unawaited(_ffmpegProcess!.exitCode.then((code) {
            if (code != 0) exitedEarly = true;
          }));
          await Future.delayed(const Duration(milliseconds: 450));
          if (exitedEarly) {
            unawaited(_ffmpegProcess!.stdout.drain<void>());
            unawaited(_ffmpegProcess!.stderr.drain<void>());
            args = pipelineService.buildVideoCaptureArgs(
              cfg,
              _currentTempVideo,
              forceGdiFallback: true,
              forceMfFallback: true,
            );
            exitedEarly = false;
            _ffmpegProcess = await Process.start(ffmpeg, args);
            unawaited(_ffmpegProcess!.exitCode.then((code) {
              if (code != 0) exitedEarly = true;
            }));
            await Future.delayed(const Duration(milliseconds: 350));
            if (exitedEarly) return false;
          }
        } catch (_) {
          return false;
        }
      }

      _attachFFmpegStatsListener(_ffmpegProcess!);
      _startVideoWatchdog();

      // Start Windows System Audio (Speaker Loopback) via native WASAPI
      if (cfg.recordSystemAudio) {
        WindowsNativeBridge.instance.startSpeakerLoopback(
          cfg.selectedSpeakerDeviceId,
          _currentTempSpeaker,
          cfg.systemAudioVolume / 100.0,
        );
      }

      // Start Windows Microphone capture via FFmpeg DirectShow
      if (cfg.recordMicrophone) {
        var micName = cfg.selectedMicrophoneDeviceId;
        if (micName.isEmpty || micName == 'default') {
          final mics = await WindowsNativeBridge.instance
              .enumerateMicrophones(ffmpeg);
          if (mics.isNotEmpty) {
            micName = mics.first;
          }
        }
        if (micName.isNotEmpty && micName != 'default') {
          try {
            final micArgs = pipelineService.buildMicCaptureArgs(
              cfg,
              micName,
              _currentTempMic,
            );
            _micProcess = await Process.start(ffmpeg, micArgs);
            unawaited(_micProcess!.stdout.drain<void>());
            unawaited(_micProcess!.stderr.drain<void>());
          } catch (_) {
            _micProcess = null;
          }
        }
      }
    }

    _setState(RecordingState.recording);
    _startTime = DateTime.now();
    _pausedAccumulated = Duration.zero;
    _pauseStartedAt = null;

    _playFeedbackTone(SoundboardSynthesizer.beepStartRecord());

    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (_state == RecordingState.recording && _startTime != null) {
        _stats.elapsedTime =
            DateTime.now().difference(_startTime!) - _pausedAccumulated;
        if (Platform.isAndroid && File(_currentFinalOutput).existsSync()) {
          _stats.estimatedSizeBytes = File(_currentFinalOutput).lengthSync();
        } else if (File(_currentTempVideo).existsSync()) {
          _stats.estimatedSizeBytes = File(_currentTempVideo).lengthSync();
        }
        _statsController.add(_stats);
      }
    });

    if (cfg.autoStopMinutes > 0) {
      _autoStopTimer?.cancel();
      _autoStopTimer = Timer(Duration(minutes: cfg.autoStopMinutes), () {
        if (_state == RecordingState.recording || _state == RecordingState.paused) {
          unawaited(stopRecording());
        }
      });
    }

    return true;
  }

  void _startVideoWatchdog() {
    _watchdogTimer?.cancel();
    if (!Platform.isWindows) return;
    _lastFrameProgressAt = DateTime.now();
    _lastObservedFrames = _stats.recordedFrames;
    _watchdogTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_isStopping ||
          _state != RecordingState.recording ||
          _ffmpegProcess == null) {
        return;
      }
      if (_stats.recordedFrames > _lastObservedFrames) {
        _lastObservedFrames = _stats.recordedFrames;
        _lastFrameProgressAt = DateTime.now();
        return;
      }
      final stalledFor = DateTime.now().difference(_lastFrameProgressAt);
      if (stalledFor.inMilliseconds >= 3200 && _restartAttempts < 20) {
        _writeDebugLog('WATCHDOG: stalled ${stalledFor.inMilliseconds}ms at frame=$_lastObservedFrames -> killing FFmpeg to reconnect');
        _lastFrameProgressAt = DateTime.now();
        try {
          _ffmpegProcess?.stdin.writeln('q');
          _ffmpegProcess?.stdin.flush();
        } catch (_) {
          try {
            _ffmpegProcess?.kill(ProcessSignal.sigkill);
          } catch (_) {}
        }
      }
    });
  }

  void _attachFFmpegStatsListener(Process proc) {
    _lastObservedFrames = 0;
    _lastFrameProgressAt = DateTime.now();
    unawaited(proc.stdout.drain<void>());
    final recentErr = <String>[];
    proc.stderr.transform(utf8.decoder).listen((chunk) {
      for (final line in chunk.split(RegExp(r'[\r\n]+'))) {
        final t = line.trim();
        if (t.isNotEmpty) {
          recentErr.add(t);
          if (recentErr.length > 6) recentErr.removeAt(0);
        }
      }
      final frameMatch = RegExp(r'frame=\s*(\d+)').firstMatch(chunk);
      if (frameMatch != null) {
        final f = int.tryParse(frameMatch.group(1) ?? '') ?? _stats.recordedFrames;
        if (f > _stats.recordedFrames) {
          _lastObservedFrames = f;
          _lastFrameProgressAt = DateTime.now();
        }
        _stats.recordedFrames = f;
      }
      final fpsMatch = RegExp(r'fps=\s*([\d.]+)').firstMatch(chunk);
      if (fpsMatch != null) {
        _stats.currentFps = double.tryParse(fpsMatch.group(1) ?? '') ?? _stats.currentFps;
      }
      final brMatch = RegExp(r'bitrate=\s*([\d.]+)kbits/s').firstMatch(chunk);
      if (brMatch != null) {
        _stats.currentBitrateKbps =
            double.tryParse(brMatch.group(1) ?? '') ?? _stats.currentBitrateKbps;
      }
    });

    unawaited(proc.exitCode.then((code) async {
      _writeDebugLog('FFMPEG EXIT code=$code stopping=$_isStopping state=$_state segCount=${_videoSegments.length} err=${recentErr.join(" | ")}');
      if (_isStopping ||
          _ffmpegProcess != proc ||
          _state != RecordingState.recording ||
          _activeConfig == null ||
          _restartAttempts >= 20) {
        return;
      }
      _restartAttempts++;
      await Future.delayed(const Duration(milliseconds: 350));
      if (_isStopping || _state != RecordingState.recording || _activeConfig == null) {
        return;
      }
      final cfg = _activeConfig!;
      final ffmpeg = pipelineService.resolveFFmpegPath();
      final base = _videoSegments.first;
      final dotIdx = base.lastIndexOf('.');
      final nextSeg = dotIdx > 0
          ? '${base.substring(0, dotIdx)}_seg${_videoSegments.length}${base.substring(dotIdx)}'
          : '${base}_seg${_videoSegments.length}';
      _currentTempVideo = nextSeg;
      _videoSegments.add(nextSeg);
      try {
        Process? nextProc;
        for (int attempt = 0; attempt < 6; attempt++) {
          if (_isStopping || _state != RecordingState.recording) break;
          final args = pipelineService.buildVideoCaptureArgs(cfg, nextSeg);
          final candidate = await Process.start(ffmpeg, args);
          bool earlyFail = false;
          unawaited(candidate.exitCode.then((_) {
            earlyFail = true;
          }));
          await Future.delayed(const Duration(milliseconds: 550));
          if (!earlyFail) {
            nextProc = candidate;
            break;
          }
          unawaited(candidate.stdout.drain<void>());
          unawaited(candidate.stderr.drain<void>());
          await Future.delayed(const Duration(milliseconds: 500));
        }
        if (nextProc == null && !_isStopping && _state == RecordingState.recording) {
          final gdiArgs = pipelineService.buildVideoCaptureArgs(
            cfg,
            nextSeg,
            forceGdiFallback: true,
          );
          nextProc = await Process.start(ffmpeg, gdiArgs);
        }
        if (nextProc != null && !_isStopping && _state == RecordingState.recording) {
          _ffmpegProcess = nextProc;
          _attachFFmpegStatsListener(nextProc);
        } else {
          nextProc?.kill(ProcessSignal.sigkill);
        }
      } catch (_) {}
    }));
  }

  Future<void> pauseRecording() async {
    if (_state != RecordingState.recording) return;
    _pauseStartedAt = DateTime.now();
    if (Platform.isAndroid) {
      await AndroidNativeBridge.instance.pauseRecording();
    }
    _playFeedbackTone(SoundboardSynthesizer.beepPause());
    _setState(RecordingState.paused);
  }

  Future<void> resumeRecording() async {
    if (_state != RecordingState.paused) return;
    if (_pauseStartedAt != null) {
      _pausedAccumulated += DateTime.now().difference(_pauseStartedAt!);
      _pauseStartedAt = null;
    }
    if (Platform.isAndroid) {
      await AndroidNativeBridge.instance.resumeRecording();
    }
    _playFeedbackTone(SoundboardSynthesizer.beepResume());
    _setState(RecordingState.recording);
  }

  Future<String> stopRecording() async {
    if (_state == RecordingState.idle || _state == RecordingState.finalizing) {
      return _currentFinalOutput;
    }
    _isStopping = true;
    _watchdogTimer?.cancel();
    _playFeedbackTone(SoundboardSynthesizer.beepStopRecord());
    _setState(RecordingState.finalizing);
    _clockTimer?.cancel();
    _autoStopTimer?.cancel();

    if (Platform.isAndroid) {
      await AndroidNativeBridge.instance.stopRecording();
    } else {
      _convertProgressController.add(0.02);
      final totalElapsedUs =
          (_stats.elapsedTime.inMilliseconds > 500
              ? _stats.elapsedTime.inMilliseconds * 1000.0
              : 0.0);
      try {
      Future<void> stopProc(Process? proc) async {
        if (proc == null) return;
        try {
          proc.stdin.writeln('q');
          await proc.stdin.flush();
          await proc.exitCode.timeout(const Duration(seconds: 4));
        } catch (_) {
          proc.kill(ProcessSignal.sigkill);
        }
      }

      await Future.wait([
        stopProc(_ffmpegProcess),
        stopProc(_micProcess),
      ]);
      WindowsNativeBridge.instance.stopDxgiPipe();
      WindowsNativeBridge.instance.stopSpeakerLoopback();
      _ffmpegProcess = null;
      _micProcess = null;

      final validSegments = _videoSegments
          .where((s) => File(s).existsSync() && File(s).lengthSync() > 1024)
          .toList();
      _writeDebugLog('STOP: validSegments=${validSegments.map((s) => "$s(${File(s).lengthSync()}B)").join(", ")}');
      if (validSegments.length > 1) {
        final ffmpeg = pipelineService.resolveFFmpegPath();
        final first = validSegments.first;
        final mergedPath = '$first.merged.mkv';
        try {
          if (_activeConfig != null) {
            final cfg = _activeConfig!;
            var concatOk = false;
            final sameRes = await _allSegmentsSameResolution(ffmpeg, validSegments);
            if (sameRes) {
              final listFile = File('$first.concat.txt');
              try {
                final lines = validSegments
                    .map((s) =>
                        "file '${s.replaceAll('\\', '/').replaceAll("'", "'\\''")}'")
                    .join('\n');
                listFile.writeAsStringSync(lines);
                concatOk = await _runConvertProcess(
                  ffmpeg: ffmpeg,
                  compArgs: [
                    '-y',
                    '-f',
                    'concat',
                    '-safe',
                    '0',
                    '-i',
                    listFile.path,
                    '-c',
                    'copy',
                    mergedPath,
                  ],
                  outputPath: mergedPath,
                  initialTotalUs: totalElapsedUs,
                  minProgress: 0.08,
                  maxProgress: 0.65,
                );
              } finally {
                try {
                  if (listFile.existsSync()) listFile.deleteSync();
                } catch (_) {}
              }
            }

            if (!concatOk) {
              // Different resolutions (e.g. Desktop 1080p -> Game 720p): scale + filter_complex concat with fast NVENC p1
              final targetW = cfg.outputWidth > 0 ? cfg.outputWidth : 1920;
              final targetH = cfg.outputHeight > 0 ? cfg.outputHeight : 1080;
              final fcArgs = <String>['-y'];
              final filterParts = <String>[];
              final concatInputs = StringBuffer();
              for (int i = 0; i < validSegments.length; i++) {
                fcArgs.addAll(['-i', validSegments[i]]);
                filterParts.add(
                  '[$i:v]scale=$targetW:$targetH:force_original_aspect_ratio=decrease,'
                  'pad=$targetW:$targetH:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=${cfg.fps}[v$i]',
                );
                concatInputs.write('[v$i]');
              }
              filterParts.add(
                '${concatInputs.toString()}concat=n=${validSegments.length}:v=1:a=0,format=yuv420p[vout]',
              );
              final encoderTrials = <List<String>>[
                if (cfg.hwAcceleration == HwAccelType.nvenc ||
                    cfg.hwAcceleration == HwAccelType.auto)
                  ['-c:v', 'h264_nvenc', '-preset', 'p1', '-rc', 'constqp', '-qp', '18'],
                ['-c:v', 'libx264', '-preset', 'ultrafast', '-crf', '20'],
                ['-c:v', 'h264_mf'],
              ];
              for (final encArgs in encoderTrials) {
                final trialArgs = [
                  ...fcArgs,
                  '-filter_complex',
                  filterParts.join(';'),
                  '-map',
                  '[vout]',
                  ...encArgs,
                  mergedPath,
                ];
                concatOk = await _runConvertProcess(
                  ffmpeg: ffmpeg,
                  compArgs: trialArgs,
                  outputPath: mergedPath,
                  initialTotalUs: totalElapsedUs,
                  minProgress: 0.08,
                  maxProgress: 0.65,
                );
                if (concatOk) break;
              }
            }

            if (concatOk) {
              _writeDebugLog('CONCAT OK (sameRes=$sameRes): $mergedPath (${File(mergedPath).lengthSync()}B)');
              _currentTempVideo = mergedPath;
              for (final s in validSegments) {
                try {
                  File(s).deleteSync();
                } catch (_) {}
              }
            } else {
              _writeDebugLog('CONCAT FAIL');
              _currentTempVideo = validSegments.last;
            }
          }
        } catch (_) {}
      } else if (validSegments.length == 1) {
        _currentTempVideo = validSegments.first;
      }

      if (_activeConfig != null && File(_currentTempVideo).existsSync()) {
        final cfg = _activeConfig!;
        final ffmpeg = pipelineService.resolveFFmpegPath();
        final hasSpkFile = File(_currentTempSpeaker).existsSync() &&
            File(_currentTempSpeaker).lengthSync() > 44;
        final hasMicFile = File(_currentTempMic).existsSync() &&
            File(_currentTempMic).lengthSync() > 44;

        if (hasMicFile) {
          if (cfg.micAiVocalIsolation && confirmAiVocalIsolation != null) {
            final confirmed = await confirmAiVocalIsolation!();
            if (confirmed) {
              _convertProgressController.add(0.60);
              await AiVocalIsolationService.isolateVocalsInPlace(
                _currentTempMic,
              );
            }
          }
          _convertProgressController.add(0.68);
          try {
            final rawBytes = File(_currentTempMic).readAsBytesSync();
            final fxBytes = await Isolate.run(
              () => VocalDspProcessor.processWavBytes(rawBytes, cfg),
            );
            File(_currentTempMic).writeAsBytesSync(fxBytes, flush: true);
          } catch (_) {}
        }

        if (cfg.format == ContainerFormat.mkv && !hasSpkFile && !hasMicFile) {
          // Instant rename for MKV without separate audio track
          try {
            if (File(_currentFinalOutput).existsSync()) {
              File(_currentFinalOutput).deleteSync();
            }
            File(_currentTempVideo).renameSync(_currentFinalOutput);
          } catch (_) {
            _currentFinalOutput = _currentTempVideo;
          }
        } else {
          _convertProgressController.add(0.72);
          final elapsedSecs = _stats.elapsedTime.inMilliseconds / 1000.0;
          final targetDur = elapsedSecs > 0.2 ? elapsedSecs + 0.2 : 0.0;
          final muxArgs = pipelineService.buildMuxArgs(
            cfg: cfg,
            tempVideoPath: _currentTempVideo,
            speakerWavPath: hasSpkFile ? _currentTempSpeaker : null,
            micWavPath: hasMicFile ? _currentTempMic : null,
            finalOutputPath: _currentFinalOutput,
            targetDurationSeconds: targetDur,
          );
          final muxOk = await _runConvertProcess(
            ffmpeg: ffmpeg,
            compArgs: muxArgs,
            outputPath: _currentFinalOutput,
            initialTotalUs: totalElapsedUs,
            minProgress: 0.72,
            maxProgress: 0.99,
          );
          _writeDebugLog('MUX ok=$muxOk out=${File(_currentFinalOutput).existsSync() ? File(_currentFinalOutput).lengthSync() : 0}B');
          if (muxOk) {
            try {
              File(_currentTempVideo).deleteSync();
            } catch (_) {}
          } else {
            _currentFinalOutput = _currentTempVideo;
          }
        }
      }
      } finally {
        _convertProgressController.add(null);
      }
    }

    _stats.outputFilePath = _currentFinalOutput;
    if (File(_currentFinalOutput).existsSync()) {
      _stats.estimatedSizeBytes = File(_currentFinalOutput).lengthSync();
    }
    _statsController.add(_stats);
    _setState(RecordingState.idle);
    return _currentFinalOutput;
  }

  void _playFeedbackTone(Uint8List wavBytes) {
    if (Platform.isWindows) {
      WindowsNativeBridge.instance.playWavBytes(wavBytes);
    } else if (Platform.isAndroid) {
      unawaited(AndroidNativeBridge.instance.playWavBytes(wavBytes));
    }
  }

  void _setState(RecordingState next) {
    _state = next;
    if (next != RecordingState.recording) {
      _vuController.add((0.0, 0.0));
    }
    _stateController.add(next);
  }

  void dispose() {
    _clockTimer?.cancel();
    _vuTimer?.cancel();
    _autoStopTimer?.cancel();
    try {
      _ffmpegProcess?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    try {
      _micProcess?.kill(ProcessSignal.sigkill);
    } catch (_) {}
    _ffmpegProcess = null;
    _micProcess = null;
    _statsController.close();
    _vuController.close();
    _stateController.close();
    _convertProgressController.close();
  }

  Future<String> convertAfterRecord() async {
    if (_state == RecordingState.recording || _state == RecordingState.paused) {
      return 'Recording still in progress';
    }
    if (_currentFinalOutput.isEmpty || !File(_currentFinalOutput).existsSync()) {
      return 'No recording file available for conversion';
    }
    final cfg = _activeConfig;
    if (cfg == null) {
      return 'No active recording config';
    }

    final sep = Platform.pathSeparator;
    final dir = File(_currentFinalOutput).parent.path;
    final ffmpeg = pipelineService.resolveFFmpegPath();

    final targetBytes = (cfg.targetFileSizeMb * 1024 * 1024).round();
    final currentBytes = File(_currentFinalOutput).lengthSync();
    if (currentBytes <= targetBytes) {
      return _currentFinalOutput;
    }

    final nameNoExt = File(_currentFinalOutput)
        .uri
        .pathSegments
        .last
        .replaceAll(RegExp(r'\.[^.]+$'), '');
    final compressedOut =
        '$dir$sep${nameNoExt}_${cfg.targetFileSizeMb.round()}MB.${cfg.convertFormat.name}';

    final rawDurationSecs = _stats.elapsedTime.inMilliseconds / 1000.0;
    final durationSecs = rawDurationSecs > 0.5 ? rawDurationSecs : 5.0;
    final availableEncoders = pipelineService.detectAvailableEncoders(ffmpeg);

    _convertProgressController.add(0.01);
    try {
      final firstArgs = pipelineService.buildCompressToTargetSizeArgs(
        inputPath: _currentFinalOutput,
        outputPath: compressedOut,
        durationSeconds: durationSecs,
        targetSizeMb: cfg.targetFileSizeMb,
        format: cfg.convertFormat,
        videoCodec: cfg.convertVideoCodec,
        audioCodec: cfg.convertAudioCodec,
        audioBitrateKbps: cfg.convertAudioBitrateKbps,
        audioSampleRate: cfg.convertAudioSampleRate,
        hwAccel: cfg.convertHwAccel,
        resolutionPreset: cfg.convertResolutionPreset,
        availableEncoders: availableEncoders,
      );

      var ok = await _runConvertProcess(
        ffmpeg: ffmpeg,
        compArgs: firstArgs,
        outputPath: compressedOut,
        initialTotalUs: rawDurationSecs > 0.5 ? rawDurationSecs * 1000000.0 : 0.0,
      );

      if (!ok) {
        final fallbackEnc = _pickFallbackConvertEncoder(
          cfg.convertVideoCodec,
          firstArgs,
          availableEncoders,
        );
        if (fallbackEnc != null) {
          _convertProgressController.add(0.01);
          final fallbackArgs = pipelineService.buildCompressToTargetSizeArgs(
            inputPath: _currentFinalOutput,
            outputPath: compressedOut,
            durationSeconds: durationSecs,
            targetSizeMb: cfg.targetFileSizeMb,
            format: cfg.convertFormat,
            videoCodec: cfg.convertVideoCodec,
            audioCodec: cfg.convertAudioCodec,
            audioBitrateKbps: cfg.convertAudioBitrateKbps,
            audioSampleRate: cfg.convertAudioSampleRate,
            hwAccel: cfg.convertHwAccel,
            resolutionPreset: cfg.convertResolutionPreset,
            videoEncoderOverride: fallbackEnc,
            availableEncoders: availableEncoders,
          );
          ok = await _runConvertProcess(
            ffmpeg: ffmpeg,
            compArgs: fallbackArgs,
            outputPath: compressedOut,
            initialTotalUs:
                rawDurationSecs > 0.5 ? rawDurationSecs * 1000000.0 : 0.0,
          );
        }
      }

      if (ok) {
        _currentFinalOutput = compressedOut;
        _stats.outputFilePath = compressedOut;
        _stats.estimatedSizeBytes = File(compressedOut).lengthSync();
        _statsController.add(_stats);
      }
      return _currentFinalOutput;
    } finally {
      _convertProgressController.add(null);
    }
  }

  String? _pickFallbackConvertEncoder(
    VideoCodecType codec,
    List<String> usedArgs,
    Set<String> available,
  ) {
    final isHevc = codec == VideoCodecType.hevc;
    final mf = isHevc ? 'hevc_mf' : 'h264_mf';
    final sw = isHevc ? 'libx265' : 'libx264';
    final idx = usedArgs.indexOf('-c:v');
    final used = (idx >= 0 && idx + 1 < usedArgs.length) ? usedArgs[idx + 1] : '';
    if (used != mf && (available.isEmpty || available.contains(mf))) {
      return mf;
    }
    if (used != sw && available.contains(sw)) {
      return sw;
    }
    return null;
  }

  Future<bool> _allSegmentsSameResolution(
    String ffmpegPath,
    List<String> segments,
  ) async {
    final ffprobe = ffmpegPath.replaceAll(
        RegExp(r'ffmpeg\.exe$', caseSensitive: false), 'ffprobe.exe');
    if (ffprobe == ffmpegPath || !File(ffprobe).existsSync()) return false;
    String? baseSize;
    for (final s in segments) {
      try {
        final r = await Process.run(ffprobe, [
          '-v',
          'error',
          '-select_streams',
          'v:0',
          '-show_entries',
          'stream=width,height',
          '-of',
          'csv=p=0:s=x',
          s,
        ]);
        if (r.exitCode != 0) return false;
        final sz = (r.stdout as String).trim();
        if (sz.isEmpty) return false;
        baseSize ??= sz;
        if (sz != baseSize) return false;
      } catch (_) {
        return false;
      }
    }
    return baseSize != null;
  }

  Future<bool> _runConvertProcess({
    required String ffmpeg,
    required List<String> compArgs,
    required String outputPath,
    required double initialTotalUs,
    double minProgress = 0.0,
    double maxProgress = 1.0,
  }) async {
    final progArgs = <String>[
      '-progress',
      'pipe:1',
      '-nostats',
      ...compArgs,
    ];
    final compProc = await Process.start(ffmpeg, progArgs);
    var totalUs = initialTotalUs;
    final outTimeRx = RegExp(r'out_time_(?:us|ms)=(\d+)');
    final durationRx = RegExp(r'Duration:\s*(\d+):(\d+):(\d+(?:\.\d+)?)');

    final stdoutDone = compProc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      final m = outTimeRx.firstMatch(line);
      if (m != null && totalUs > 0) {
        final us = double.tryParse(m.group(1) ?? '0') ?? 0.0;
        final rawPct = (us / totalUs).clamp(0.01, 0.99);
        final mapped = minProgress + rawPct * (maxProgress - minProgress);
        _convertProgressController.add(mapped.clamp(0.01, 0.99));
      } else if (line == 'progress=end') {
        _convertProgressController.add(maxProgress.clamp(0.01, 0.99));
      }
    }).asFuture<void>();

    // Always drain stderr so FFmpeg never deadlocks on the 4KB Windows pipe buffer.
    final stderrDone = compProc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (totalUs <= 0) {
        final dm = durationRx.firstMatch(line);
        if (dm != null) {
          final h = int.tryParse(dm.group(1) ?? '0') ?? 0;
          final m = int.tryParse(dm.group(2) ?? '0') ?? 0;
          final s = double.tryParse(dm.group(3) ?? '0') ?? 0.0;
          final parsedUs = ((h * 3600) + (m * 60) + s) * 1000000.0;
          if (parsedUs > 0) totalUs = parsedUs;
        }
      }
    }).asFuture<void>();

    final exitCode = await compProc.exitCode;
    await Future.wait([stdoutDone, stderrDone]);

    final outFile = File(outputPath);
    if (exitCode == 0 && outFile.existsSync() && outFile.lengthSync() > 0) {
      return true;
    }
    if (outFile.existsSync()) {
      try {
        outFile.deleteSync();
      } catch (_) {}
    }
    return false;
  }
}
