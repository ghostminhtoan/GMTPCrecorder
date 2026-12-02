import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import '../models/enums.dart';
import '../models/recording_config.dart';
import 'android_native_bridge.dart';
import 'ffmpeg_pipeline_service.dart';
import 'windows_native_bridge.dart';

class RecordingEngine {
  final FFmpegPipelineService pipelineService = FFmpegPipelineService();

  final StreamController<RecordingStats> _statsController =
      StreamController<RecordingStats>.broadcast();
  final StreamController<(double sysLevel, double micLevel)> _vuController =
      StreamController<(double, double)>.broadcast();
  final StreamController<RecordingState> _stateController =
      StreamController<RecordingState>.broadcast();

  Stream<RecordingStats> get statsStream => _statsController.stream;
  Stream<(double sysLevel, double micLevel)> get vuStream => _vuController.stream;
  Stream<RecordingState> get stateStream => _stateController.stream;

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
  String _currentTempMic = '';
  String _currentFinalOutput = '';
  RecordingConfig? _activeConfig;
  final RecordingStats _stats = RecordingStats();
  final math.Random _rng = math.Random();

  void startVuPreview(RecordingConfig Function() getConfig) {
    _vuTimer?.cancel();
    _vuTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (_state != RecordingState.recording) {
        return;
      }
      final cfg = getConfig();
      final sys = cfg.recordSystemAudio
          ? (0.15 + _rng.nextDouble() * 0.45) * (cfg.systemAudioVolume / 100.0)
          : 0.0;
      final mic = cfg.recordMicrophone
          ? (0.18 + _rng.nextDouble() * 0.55) * (cfg.microphoneVolume / 100.0)
          : 0.0;
      _vuController.add((sys.clamp(0.0, 1.0), mic.clamp(0.0, 1.0)));
    });
  }

  Future<bool> startRecording(RecordingConfig cfg) async {
    if (_state != RecordingState.idle) return false;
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
      var args = pipelineService.buildVideoCaptureArgs(cfg, _currentTempVideo);
      try {
        _ffmpegProcess = await Process.start(ffmpeg, args);
      } catch (_) {
        return false;
      }

      // Check immediate DXGI failure (<500ms) -> GDI fallback
      var exitedEarly = false;
      unawaited(_ffmpegProcess!.exitCode.then((code) {
        if (_state == RecordingState.recording && code != 0) {
          exitedEarly = true;
        }
      }));

      await Future.delayed(const Duration(milliseconds: 550));
      if (exitedEarly &&
          cfg.captureMethod == ScreenCaptureMethod.dxgiDesktopDuplication) {
        args = pipelineService.buildVideoCaptureArgs(
          cfg,
          _currentTempVideo,
          forceGdiFallback: true,
        );
        try {
          _ffmpegProcess = await Process.start(ffmpeg, args);
        } catch (_) {
          return false;
        }
      }

      _attachFFmpegStatsListener(_ffmpegProcess!);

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

    if (Platform.isWindows) {
      WindowsNativeBridge.instance.playBeep(880, 90);
    }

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

  void _attachFFmpegStatsListener(Process proc) {
    proc.stderr.transform(utf8.decoder).listen((chunk) {
      final frameMatch = RegExp(r'frame=\s*(\d+)').firstMatch(chunk);
      if (frameMatch != null) {
        _stats.recordedFrames = int.tryParse(frameMatch.group(1) ?? '') ?? _stats.recordedFrames;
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
  }

  Future<void> pauseRecording() async {
    if (_state != RecordingState.recording) return;
    _pauseStartedAt = DateTime.now();
    if (Platform.isAndroid) {
      await AndroidNativeBridge.instance.pauseRecording();
    } else {
      WindowsNativeBridge.instance.playBeep(660, 70);
    }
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
    } else {
      WindowsNativeBridge.instance.playBeep(990, 70);
    }
    _setState(RecordingState.recording);
  }

  Future<String> stopRecording() async {
    if (_state == RecordingState.idle || _state == RecordingState.finalizing) {
      return _currentFinalOutput;
    }
    _setState(RecordingState.finalizing);
    _clockTimer?.cancel();
    _autoStopTimer?.cancel();

    if (Platform.isAndroid) {
      await AndroidNativeBridge.instance.stopRecording();
    } else {
      final proc = _ffmpegProcess;
      if (proc != null) {
        try {
          proc.stdin.writeln('q');
          await proc.stdin.flush();
          await proc.exitCode.timeout(const Duration(seconds: 15));
        } catch (_) {
          proc.kill(ProcessSignal.sigkill);
        }
        _ffmpegProcess = null;
      }

      final micProc = _micProcess;
      if (micProc != null) {
        try {
          micProc.stdin.writeln('q');
          await micProc.stdin.flush();
          await micProc.exitCode.timeout(const Duration(seconds: 6));
        } catch (_) {
          micProc.kill(ProcessSignal.sigkill);
        }
        _micProcess = null;
      }

      if (_activeConfig != null && File(_currentTempVideo).existsSync()) {
        final ffmpeg = pipelineService.resolveFFmpegPath();
        final hasMicFile = File(_currentTempMic).existsSync() &&
            File(_currentTempMic).lengthSync() > 44;
        final muxArgs = pipelineService.buildMuxArgs(
          cfg: _activeConfig!,
          tempVideoPath: _currentTempVideo,
          micWavPath: hasMicFile ? _currentTempMic : null,
          finalOutputPath: _currentFinalOutput,
        );
        final res = await Process.run(ffmpeg, muxArgs);
        if (res.exitCode == 0 && File(_currentFinalOutput).existsSync()) {
          try {
            File(_currentTempVideo).deleteSync();
          } catch (_) {}
        } else {
          // Rescue fallback: keep temp MKV as final
          _currentFinalOutput = _currentTempVideo;
        }
      }
      WindowsNativeBridge.instance.playBeep(520, 120);
    }

    _stats.outputFilePath = _currentFinalOutput;
    if (File(_currentFinalOutput).existsSync()) {
      _stats.estimatedSizeBytes = File(_currentFinalOutput).lengthSync();
    }
    _statsController.add(_stats);
    _setState(RecordingState.idle);
    return _currentFinalOutput;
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
  }
}
