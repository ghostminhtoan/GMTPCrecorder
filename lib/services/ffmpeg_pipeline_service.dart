import 'dart:io';

import '../models/enums.dart';
import '../models/recording_config.dart';

/// Builds FFmpeg CLI arguments for Windows/Desktop screen capture, webcam PiP,
/// hardware encoding, and 3-track OBS-style audio muxing.
class FFmpegPipelineService {
  String resolveFFmpegPath() {
    if (!Platform.isWindows) return 'ffmpeg';
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      '$exeDir\\ffmpeg.exe',
      '${Directory.current.path}\\ffmpeg.exe',
      '${Directory.current.path}\\dist\\windows\\ffmpeg.exe',
    ];

    var dir = Directory.current;
    for (var i = 0; i < 5; i++) {
      candidates.add('${dir.path}\\ffmpeg.exe');
      candidates.add(
        '${dir.path}\\record video NET AVALONIA\\dist\\windows\\ffmpeg.exe',
      );
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }

    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    final localAppData = Platform.environment['LOCALAPPDATA'];
    if (localAppData != null) {
      final vibePath = '$localAppData\\vibe\\ffmpeg.exe';
      if (File(vibePath).existsSync()) return vibePath;
    }
    return 'ffmpeg';
  }

  List<String> buildMicCaptureArgs(
    RecordingConfig cfg,
    String micDeviceName,
    String tempMicWavOutput,
  ) {
    final filters = <String>[];
    if (cfg.micHighPassFilter) {
      filters.add('highpass=f=80');
    }
    if (cfg.micNoiseReduction) {
      filters.add('afftdn=nf=-25');
    }
    final vol = (cfg.microphoneVolume / 100.0).clamp(0.0, 2.0);
    filters.add('volume=${vol.toStringAsFixed(2)}');
    if (cfg.micGainDb.abs() > 0.1) {
      filters.add('volume=${cfg.micGainDb.toStringAsFixed(1)}dB');
    }

    return <String>[
      '-y',
      '-hide_banner',
      '-f',
      'dshow',
      '-i',
      'audio=$micDeviceName',
      '-ac',
      '2',
      '-ar',
      '48000',
      if (filters.isNotEmpty) ...['-af', filters.join(',')],
      tempMicWavOutput,
    ];
  }

  List<String> buildVideoCaptureArgs(
    RecordingConfig cfg,
    String tempVideoOutput, {
    bool forceGdiFallback = false,
    bool forceMfFallback = false,
    String? dxgiPipePath,
  }) {
    final args = <String>['-y', '-hide_banner', '-stats'];
    final drawMouse = cfg.drawMouse ? '1' : '0';

    if (Platform.isWindows) {
      if (dxgiPipePath != null && dxgiPipePath.isNotEmpty) {
        final w = cfg.outputWidth > 0 ? cfg.outputWidth : 1920;
        final h = cfg.outputHeight > 0 ? cfg.outputHeight : 1080;
        args.addAll([
          '-thread_queue_size',
          '64',
          '-f',
          'rawvideo',
          '-pix_fmt',
          'bgra',
          '-video_size',
          '${w}x$h',
          '-framerate',
          '${cfg.fps}',
          '-i',
          dxgiPipePath,
        ]);
      } else {
        final useDxgi =
            !forceGdiFallback &&
            cfg.captureMethod == ScreenCaptureMethod.dxgiDesktopDuplication &&
            (cfg.captureSource == CaptureSourceType.fullScreen ||
                cfg.captureSource == CaptureSourceType.customArea ||
                (cfg.captureSource == CaptureSourceType.activeWindow &&
                    cfg.selectedWindowTitle.isEmpty));

        if (useDxgi) {
          final sizePart = cfg.captureSource == CaptureSourceType.customArea
              ? ':offset_x=${cfg.areaX}:offset_y=${cfg.areaY}:video_size=${cfg.areaWidth}x${cfg.areaHeight}'
              : '';
          args.addAll([
            '-f',
            'lavfi',
            '-i',
            'ddagrab=framerate=${cfg.fps}:draw_mouse=$drawMouse:allow_fallback=1:output_fmt=bgra$sizePart,hwdownload,format=bgra',
          ]);
        } else if (cfg.captureSource == CaptureSourceType.activeWindow &&
            cfg.selectedWindowTitle.isNotEmpty) {
          args.addAll([
            '-rtbufsize',
            '1024M',
            '-probesize',
            '32M',
            '-f',
            'gdigrab',
            '-framerate',
            '${cfg.fps}',
            '-draw_mouse',
            drawMouse,
            '-i',
            'title=${cfg.selectedWindowTitle}',
          ]);
        } else if (cfg.captureSource == CaptureSourceType.customArea) {
          args.addAll([
            '-rtbufsize',
            '1024M',
            '-probesize',
            '32M',
            '-f',
            'gdigrab',
            '-framerate',
            '${cfg.fps}',
            '-draw_mouse',
            drawMouse,
            '-offset_x',
            '${cfg.areaX}',
            '-offset_y',
            '${cfg.areaY}',
            '-video_size',
            '${cfg.areaWidth}x${cfg.areaHeight}',
            '-i',
            'desktop',
          ]);
        } else {
          args.addAll([
            '-rtbufsize',
            '1024M',
            '-probesize',
            '32M',
            '-f',
            'gdigrab',
            '-framerate',
            '${cfg.fps}',
            '-draw_mouse',
            drawMouse,
            '-i',
            'desktop',
          ]);
        }
      }

      if (cfg.captureSource == CaptureSourceType.cameraPiP &&
          cfg.webcamDeviceName.isNotEmpty) {
        args.addAll([
          '-thread_queue_size',
          '512',
          '-rtbufsize',
          '256M',
          '-fflags',
          'nobuffer',
          '-f',
          'dshow',
          '-i',
          'video=${cfg.webcamDeviceName}',
        ]);
      }
    }

    // Filters: Camera PiP + Output Scaling
    final filters = <String>[];
    if (cfg.captureSource == CaptureSourceType.cameraPiP &&
        cfg.webcamDeviceName.isNotEmpty) {
      final pipW = switch (cfg.cameraPipSize) {
        PipSize.small => 320,
        PipSize.medium => 480,
        PipSize.large => 640,
      };
      final pipH = switch (cfg.cameraPipSize) {
        PipSize.small => 240,
        PipSize.medium => 360,
        PipSize.large => 480,
      };
      final pos = switch (cfg.cameraPipPosition) {
        PipPosition.topLeft => '20:20',
        PipPosition.topRight => 'W-w-20:20',
        PipPosition.bottomLeft => '20:H-h-20',
        PipPosition.bottomRight => 'W-w-20:H-h-20',
      };
      filters.add('[1:v]scale=$pipW:$pipH[pip];[0:v][pip]overlay=$pos[vout]');
    }

    if (cfg.useOutputScaling &&
        cfg.outputResolutionPreset != OutputResolutionPreset.sameAsBase) {
      final flag = switch (cfg.scaleFilter) {
        DownscaleFilter.disable => 'neighbor',
        DownscaleFilter.bicubic => 'bicubic',
        DownscaleFilter.lanczos => 'lanczos',
        DownscaleFilter.bilinear => 'bilinear',
      };
      final isRegionOrWindow =
          cfg.captureSource == CaptureSourceType.customArea ||
          cfg.captureSource == CaptureSourceType.activeWindow;
      String scaleExpr;
      if (cfg.outputResolutionPreset == OutputResolutionPreset.custom) {
        scaleExpr = switch (cfg.customScaleMode) {
          0 => 'scale=${cfg.outputWidth}:-2:flags=$flag',
          1 => 'scale=-2:${cfg.outputHeight}:flags=$flag',
          _ => 'scale=${cfg.outputWidth}:${cfg.outputHeight}:flags=$flag',
        };
      } else if (isRegionOrWindow) {
        scaleExpr = 'scale=-2:${cfg.outputHeight}:flags=$flag';
      } else {
        scaleExpr = 'scale=${cfg.outputWidth}:${cfg.outputHeight}:flags=$flag';
      }
      if (filters.isNotEmpty) {
        filters[0] = '${filters[0]};[vout]$scaleExpr[vscaled]';
        args.addAll([
          '-filter_complex',
          filters.join(';'),
          '-map',
          '[vscaled]',
        ]);
      } else {
        args.addAll(['-vf', scaleExpr]);
      }
    } else if (filters.isNotEmpty) {
      args.addAll(['-filter_complex', filters.join(';'), '-map', '[vout]']);
    }

    // Video Encoder
    final encoder = forceMfFallback
        ? (cfg.videoCodec == VideoCodecType.hevc ? 'hevc_mf' : 'h264_mf')
        : (Platform.isWindows
              ? _resolveConvertVideoEncoder(
                  cfg.videoCodec,
                  cfg.hwAcceleration,
                  detectAvailableEncoders(),
                )
              : _resolveEncoder(cfg.videoCodec, cfg.hwAcceleration));
    args.addAll(['-c:v', encoder, '-pix_fmt', 'yuv420p', '-g', '${cfg.fps}']);
    if (encoder.contains('nvenc') ||
        encoder == 'libx264' ||
        encoder == 'libx265') {
      args.addAll(['-bf', '0']);
    }

    if (encoder.contains('nvenc')) {
      args.addAll(['-preset', 'p4']);
      switch (cfg.rateControl) {
        case RateControlMode.crf:
          args.addAll(['-rc', 'vbr', '-cq', '${cfg.crfValue}']);
        case RateControlMode.cqp:
          args.addAll(['-rc', 'constqp', '-qp', '${cfg.cqpValue}']);
        case RateControlMode.cbr:
          args.addAll(['-rc', 'cbr', '-b:v', '${cfg.bitrateKbps}k']);
        case RateControlMode.vbr:
          args.addAll([
            '-rc',
            'vbr',
            '-b:v',
            '${cfg.bitrateKbps}k',
            '-maxrate',
            '${cfg.maxBitrateKbps}k',
          ]);
      }
    } else if (encoder == 'libx264' || encoder == 'libx265') {
      args.addAll(['-preset', cfg.preset.name]);
      switch (cfg.rateControl) {
        case RateControlMode.crf:
          args.addAll(['-crf', '${cfg.crfValue}']);
        case RateControlMode.cqp:
          args.addAll(['-qp', '${cfg.cqpValue}']);
        case RateControlMode.cbr:
          args.addAll([
            '-b:v',
            '${cfg.bitrateKbps}k',
            '-minrate',
            '${cfg.bitrateKbps}k',
            '-maxrate',
            '${cfg.bitrateKbps}k',
            '-bufsize',
            '${cfg.bitrateKbps * 2}k',
          ]);
        case RateControlMode.vbr:
          args.addAll([
            '-b:v',
            '${cfg.bitrateKbps}k',
            '-maxrate',
            '${cfg.maxBitrateKbps}k',
          ]);
      }
    } else {
      args.addAll(['-b:v', '${cfg.bitrateKbps}k']);
    }

    if (tempVideoOutput.toLowerCase().endsWith('.mkv')) {
      args.addAll(['-cues_to_front', '1']);
    }
    args.add(tempVideoOutput);
    return args;
  }

  List<String> buildMuxArgs({
    required RecordingConfig cfg,
    required String tempVideoPath,
    String? speakerWavPath,
    String? micWavPath,
    required String finalOutputPath,
    double targetDurationSeconds = 0,
  }) {
    final trimLead = targetDurationSeconds > 1.0;
    final args = <String>[
      '-y',
      '-hide_banner',
      '-fflags',
      '+genpts',
      if (trimLead) ...['-ss', '0.25'],
      '-i',
      tempVideoPath,
    ];
    final hasSpk = speakerWavPath != null && File(speakerWavPath).existsSync();
    final hasMic = micWavPath != null && File(micWavPath).existsSync();

    if (hasSpk) {
      if (cfg.speakerSyncOffsetMs != 0) {
        args.addAll([
          '-itsoffset',
          (cfg.speakerSyncOffsetMs / 1000.0).toStringAsFixed(3),
        ]);
      }
      if (trimLead) args.addAll(['-ss', '0.25']);
      args.addAll(['-i', speakerWavPath]);
    }
    if (hasMic) {
      if (cfg.micSyncOffsetMs != 0) {
        args.addAll([
          '-itsoffset',
          (cfg.micSyncOffsetMs / 1000.0).toStringAsFixed(3),
        ]);
      }
      if (trimLead) args.addAll(['-ss', '0.25']);
      args.addAll(['-i', micWavPath]);
    }

    args.addAll(['-c:v', 'copy']);

    if (hasSpk || hasMic) {
      final spkIdx = 1;
      final micIdx = hasSpk ? 2 : 1;

      final tracks = <({int num, bool enabled, bool wantSpk, bool wantMic})>[
        (
          num: 1,
          enabled: cfg.enableTrack1,
          wantSpk: hasSpk && cfg.speakerTrack1,
          wantMic: hasMic && cfg.micTrack1,
        ),
        (
          num: 2,
          enabled: cfg.enableTrack2,
          wantSpk: hasSpk && cfg.speakerTrack2,
          wantMic: hasMic && cfg.micTrack2,
        ),
        (
          num: 3,
          enabled: cfg.enableTrack3,
          wantSpk: hasSpk && cfg.speakerTrack3,
          wantMic: hasMic && cfg.micTrack3,
        ),
      ];

      final active = tracks
          .where((t) => t.enabled && (t.wantSpk || t.wantMic))
          .toList();

      if (active.isEmpty) {
        args.addAll(['-map', '0:v:0', '-an']);
      } else {
        final filterParts = <String>[];
        final spkUses = active.where((t) => t.wantSpk).length;
        final micTrackUses = active.where((t) => t.wantMic).length;
        final useDucking = cfg.speakerAutoDucking && spkUses > 0 && hasMic;
        final micTotalUses = micTrackUses + (useDucking ? 1 : 0);

        final micPads = <String>[];
        if (micTotalUses == 1) {
          micPads.add('[$micIdx:a]');
        } else if (micTotalUses > 1) {
          final labels = List.generate(micTotalUses, (i) => '[mic_u$i]').join();
          filterParts.add('[$micIdx:a]asplit=$micTotalUses$labels');
          for (var i = 0; i < micTotalUses; i++) {
            micPads.add('[mic_u$i]');
          }
        }
        var micPadCursor = 0;
        String nextMicPad() => micPads[micPadCursor++];

        final spkPads = <String>[];
        if (spkUses > 0) {
          final hasSpkGain = cfg.speakerGainDb.abs() > 0.05;
          var curSpkPad = '[$spkIdx:a]';
          if (hasSpkGain) {
            filterParts.add(
              '$curSpkPad volume=${cfg.speakerGainDb.toStringAsFixed(1)}dB[spk_g]'
                  .replaceAll('] ', ']'),
            );
            curSpkPad = '[spk_g]';
          }
          if (useDucking) {
            final scPad = nextMicPad();
            filterParts.add(
              '$curSpkPad${scPad}sidechaincompress=threshold=0.02:ratio=6:attack=20:release=250:level_sc=1[spk_dk]',
            );
            curSpkPad = '[spk_dk]';
          }
          if (spkUses == 1) {
            spkPads.add(curSpkPad);
          } else {
            final labels = List.generate(spkUses, (i) => '[spk_u$i]').join();
            filterParts.add('${curSpkPad}asplit=$spkUses$labels');
            for (var i = 0; i < spkUses; i++) {
              spkPads.add('[spk_u$i]');
            }
          }
        }
        var spkPadCursor = 0;
        String nextSpkPad() => spkPads[spkPadCursor++];

        final mapArgs = <String>['-map', '0:v:0'];
        final metaArgs = <String>[];
        final apadSuffix = targetDurationSeconds > 0.2
            ? ',apad=whole_dur=${targetDurationSeconds.toStringAsFixed(2)}'
            : '';
        for (var i = 0; i < active.length; i++) {
          final t = active[i];
          final outLabel = '[trk${t.num}]';
          if (t.wantSpk && t.wantMic) {
            final sPad = nextSpkPad();
            final mPad = nextMicPad();
            filterParts.add(
              '$sPad${mPad}amix=inputs=2:duration=longest:dropout_transition=0,alimiter=limit=0.98$apadSuffix$outLabel',
            );
            mapArgs.addAll(['-map', outLabel]);
            metaArgs.addAll([
              '-metadata:s:a:$i',
              'title=Track ${t.num} (Speaker + Mic)',
            ]);
          } else if (t.wantSpk) {
            final sPad = nextSpkPad();
            if (apadSuffix.isNotEmpty) {
              filterParts.add('${sPad}apad=whole_dur=${targetDurationSeconds.toStringAsFixed(2)}$outLabel');
              mapArgs.addAll(['-map', outLabel]);
            } else if (sPad == '[$spkIdx:a]') {
              mapArgs.addAll(['-map', '$spkIdx:a:0']);
            } else {
              mapArgs.addAll(['-map', sPad]);
            }
            metaArgs.addAll([
              '-metadata:s:a:$i',
              'title=Track ${t.num} (Speaker)',
            ]);
          } else {
            final mPad = nextMicPad();
            if (apadSuffix.isNotEmpty) {
              filterParts.add('${mPad}apad=whole_dur=${targetDurationSeconds.toStringAsFixed(2)}$outLabel');
              mapArgs.addAll(['-map', outLabel]);
            } else if (mPad == '[$micIdx:a]') {
              mapArgs.addAll(['-map', '$micIdx:a:0']);
            } else {
              mapArgs.addAll(['-map', mPad]);
            }
            metaArgs.addAll(['-metadata:s:a:$i', 'title=Track ${t.num} (Mic)']);
          }
        }

        if (filterParts.isNotEmpty) {
          args.addAll(['-filter_complex', filterParts.join(';')]);
        }
        args.addAll(mapArgs);
        args.addAll(metaArgs);

        final audioCodec = _resolveConvertAudioEncoder(
          cfg.audioCodec,
          detectAvailableEncoders(),
        );
        args.addAll(['-c:a', audioCodec, '-b:a', '192k']);
      }
    }

    if (cfg.format == ContainerFormat.mkv) {
      args.addAll(['-cues_to_front', '1']);
    } else if (cfg.format == ContainerFormat.mp4) {
      args.addAll(['-movflags', '+faststart']);
    }
    args.add(finalOutputPath);
    return args;
  }

  Set<String>? _cachedEncoders;
  String? _cachedFfmpegForEncoders;

  Set<String> detectAvailableEncoders([String? ffmpegPath]) {
    final ff = ffmpegPath ?? resolveFFmpegPath();
    if (_cachedEncoders != null && _cachedFfmpegForEncoders == ff) {
      return _cachedEncoders!;
    }
    final result = <String>{};
    try {
      final res = Process.runSync(ff, ['-hide_banner', '-encoders']);
      if (res.exitCode == 0) {
        final lines = (res.stdout as String).split(RegExp(r'\r?\n'));
        final rx = RegExp(r'^\s*[VAS][.F][.S][.X][.B][.D]\s+(\S+)');
        for (final line in lines) {
          final m = rx.firstMatch(line);
          if (m != null) {
            result.add(m.group(1)!);
          }
        }
      }
    } catch (_) {}
    _cachedFfmpegForEncoders = ff;
    _cachedEncoders = result;
    return result;
  }

  List<String> buildCompressToTargetSizeArgs({
    required String inputPath,
    required String outputPath,
    required double durationSeconds,
    required double targetSizeMb,
    ContainerFormat format = ContainerFormat.mp4,
    VideoCodecType videoCodec = VideoCodecType.h264,
    AudioCodecType audioCodec = AudioCodecType.aac,
    int audioBitrateKbps = 128,
    int audioSampleRate = 48000,
    HwAccelType hwAccel = HwAccelType.auto,
    OutputResolutionPreset resolutionPreset = OutputResolutionPreset.sameAsBase,
    String? videoEncoderOverride,
    Set<String>? availableEncoders,
  }) {
    final safeSecs = durationSeconds < 1.0 ? 1.0 : durationSeconds;
    final targetBits = targetSizeMb * 1024.0 * 1024.0 * 8.0 * 0.92;
    final totalKbps = targetBits / (safeSecs * 1000.0);
    final safeAudioKbps = audioBitrateKbps.clamp(32, 320);
    final videoKbps = (totalKbps - safeAudioKbps).round().clamp(120, 25000);
    final vEnc =
        videoEncoderOverride ??
        _resolveConvertVideoEncoder(videoCodec, hwAccel, availableEncoders);
    final aEnc = _resolveConvertAudioEncoder(audioCodec, availableEncoders);
    final scaleExpr = _resolveScaleExpr(resolutionPreset);

    return <String>[
      '-y',
      '-hide_banner',
      '-i',
      inputPath,
      if (scaleExpr != null) ...['-vf', scaleExpr],
      '-c:v',
      vEnc,
      if (!vEnc.contains('mf')) ...[
        '-preset',
        vEnc.contains('nvenc') ? 'p4' : 'fast',
      ],
      '-b:v',
      '${videoKbps}k',
      '-maxrate',
      '${(videoKbps * 1.25).round()}k',
      '-bufsize',
      '${videoKbps * 2}k',
      '-pix_fmt',
      'yuv420p',
      '-c:a',
      aEnc,
      '-b:a',
      '${safeAudioKbps}k',
      '-ar',
      '$audioSampleRate',
      if (format == ContainerFormat.mp4) ...['-movflags', '+faststart'],
      outputPath,
    ];
  }

  String _resolveConvertVideoEncoder(
    VideoCodecType codec,
    HwAccelType hw,
    Set<String>? available,
  ) {
    final isHevc = codec == VideoCodecType.hevc;
    final preferred = _resolveEncoder(codec, hw);
    if (available == null || available.isEmpty) {
      return preferred;
    }
    if (hw != HwAccelType.auto &&
        hw != HwAccelType.softwareCpu &&
        available.contains(preferred)) {
      return preferred;
    }
    final sw = isHevc ? 'libx265' : 'libx264';
    if (available.contains(sw)) return sw;
    final mf = isHevc ? 'hevc_mf' : 'h264_mf';
    if (available.contains(mf)) return mf;
    return preferred;
  }

  String _resolveConvertAudioEncoder(
    AudioCodecType audioCodec,
    Set<String>? available,
  ) {
    if (audioCodec == AudioCodecType.aac) return 'aac';
    if (available == null || available.isEmpty) return 'libmp3lame';
    if (available.contains('libmp3lame')) return 'libmp3lame';
    if (available.contains('mp3_mf')) return 'mp3_mf';
    return 'aac';
  }

  String? _resolveScaleExpr(OutputResolutionPreset preset) {
    return switch (preset) {
      OutputResolutionPreset.sameAsBase ||
      OutputResolutionPreset.custom => null,
      OutputResolutionPreset.res4k => 'scale=3840:2160:flags=bicubic',
      OutputResolutionPreset.res1440p => 'scale=2560:1440:flags=bicubic',
      OutputResolutionPreset.res1080p => 'scale=1920:1080:flags=bicubic',
      OutputResolutionPreset.res900p => 'scale=1600:900:flags=bicubic',
      OutputResolutionPreset.res720p => 'scale=1280:720:flags=bicubic',
      OutputResolutionPreset.res540p => 'scale=960:540:flags=bicubic',
      OutputResolutionPreset.res480p => 'scale=854:480:flags=bicubic',
    };
  }

  String _resolveEncoder(VideoCodecType codec, HwAccelType hw) {
    final isHevc = codec == VideoCodecType.hevc;
    return switch (hw) {
      HwAccelType.nvenc => isHevc ? 'hevc_nvenc' : 'h264_nvenc',
      HwAccelType.qsv => isHevc ? 'hevc_qsv' : 'h264_qsv',
      HwAccelType.amf => isHevc ? 'hevc_amf' : 'h264_amf',
      HwAccelType.vaapi => isHevc ? 'hevc_vaapi' : 'h264_vaapi',
      HwAccelType.mediaCodec => isHevc ? 'hevc_mf' : 'h264_mf',
      HwAccelType.softwareCpu => isHevc ? 'libx265' : 'libx264',
      HwAccelType.auto => isHevc ? 'libx265' : 'libx264',
    };
  }

  String buildCommandPreview(RecordingConfig cfg) {
    final ff = Platform.isAndroid
        ? 'MediaProjection + MediaCodec'
        : resolveFFmpegPath();
    if (Platform.isAndroid) {
      return '$ff --format=${cfg.format.name.toUpperCase()} --vcodec=${cfg.videoCodec.name.toUpperCase()} --fps=${cfg.fps} --bitrate=${cfg.bitrateKbps}kbps --acodec=${cfg.audioCodec.name.toUpperCase()}';
    }
    final args = buildVideoCaptureArgs(cfg, 'output.${cfg.format.name}');
    return '"$ff" ${args.join(' ')}';
  }
}
