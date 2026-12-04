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
  }) {
    final args = <String>['-y', '-hide_banner', '-stats'];
    final drawMouse = cfg.drawMouse ? '1' : '0';

    if (Platform.isWindows) {
      final useDxgi =
          !forceGdiFallback &&
          cfg.captureMethod == ScreenCaptureMethod.dxgiDesktopDuplication &&
          (cfg.captureSource == CaptureSourceType.fullScreen ||
              cfg.captureSource == CaptureSourceType.customArea);

      if (useDxgi) {
        final sizePart = cfg.captureSource == CaptureSourceType.customArea
            ? ':offset_x=${cfg.areaX}:offset_y=${cfg.areaY}:video_size=${cfg.areaWidth}x${cfg.areaHeight}'
            : '';
        args.addAll([
          '-f',
          'lavfi',
          '-i',
          'ddagrab=framerate=${cfg.fps}:draw_mouse=$drawMouse$sizePart,hwdownload,format=bgra',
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

      if (cfg.captureSource == CaptureSourceType.cameraPiP &&
          cfg.webcamDeviceName.isNotEmpty) {
        args.addAll([
          '-f',
          'dshow',
          '-framerate',
          '${cfg.fps}',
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
      final scaleExpr =
          'scale=${cfg.outputWidth}:${cfg.outputHeight}:flags=$flag';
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
    final encoder = _resolveEncoder(cfg.videoCodec, cfg.hwAcceleration);
    args.addAll(['-c:v', encoder, '-pix_fmt', 'yuv420p']);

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

    args.add(tempVideoOutput);
    return args;
  }

  List<String> buildMuxArgs({
    required RecordingConfig cfg,
    required String tempVideoPath,
    String? speakerWavPath,
    String? micWavPath,
    required String finalOutputPath,
  }) {
    final args = <String>[
      '-y',
      '-hide_banner',
      '-fflags',
      '+genpts',
      '-i',
      tempVideoPath,
    ];
    final hasSpk = speakerWavPath != null && File(speakerWavPath).existsSync();
    final hasMic = micWavPath != null && File(micWavPath).existsSync();

    if (hasSpk) args.addAll(['-i', speakerWavPath]);
    if (hasMic) args.addAll(['-i', micWavPath]);

    args.addAll(['-c:v', 'copy']);

    if (hasSpk || hasMic) {
      final audioCodec = cfg.audioCodec == AudioCodecType.aac
          ? 'aac'
          : 'libmp3lame';
      if (hasSpk &&
          hasMic &&
          cfg.audioTrackMode == AudioTrackMode.mixToSingleTrack) {
        args.addAll([
          '-filter_complex',
          '[1:a][2:a]amix=inputs=2:duration=longest:dropout_transition=0,alimiter=limit=0.98[aout]',
          '-map',
          '0:v:0',
          '-map',
          '[aout]',
        ]);
      } else {
        args.addAll(['-map', '0:v:0']);
        if (hasSpk) args.addAll(['-map', '1:a:0']);
        if (hasMic) args.addAll(['-map', hasSpk ? '2:a:0' : '1:a:0']);
      }
      args.addAll(['-c:a', audioCodec, '-b:a', '192k', '-shortest']);
    }

    if (cfg.format == ContainerFormat.mp4) {
      args.addAll(['-movflags', '+faststart']);
    }
    args.add(finalOutputPath);
    return args;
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
  }) {
    final safeSecs = durationSeconds < 1.0 ? 1.0 : durationSeconds;
    final targetBits = targetSizeMb * 1024.0 * 1024.0 * 8.0 * 0.92;
    final totalKbps = targetBits / (safeSecs * 1000.0);
    final safeAudioKbps = audioBitrateKbps.clamp(32, 320);
    final videoKbps = (totalKbps - safeAudioKbps).round().clamp(120, 25000);
    final vEnc = _resolveEncoder(videoCodec, hwAccel);
    final aEnc = audioCodec == AudioCodecType.aac ? 'aac' : 'libmp3lame';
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

  String? _resolveScaleExpr(OutputResolutionPreset preset) {
    return switch (preset) {
      OutputResolutionPreset.sameAsBase ||
      OutputResolutionPreset.custom =>
        null,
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
