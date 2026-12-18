import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gmtpc_recorder/services/app_settings_service.dart';
import 'package:gmtpc_recorder/services/soundboard_synthesizer.dart';
import 'package:gmtpc_recorder/services/ffmpeg_pipeline_service.dart';
import 'package:gmtpc_recorder/models/enums.dart';
import 'package:gmtpc_recorder/models/recording_config.dart';
import 'package:gmtpc_recorder/viewmodels/main_view_model.dart';
import 'package:gmtpc_recorder/views/floating_minibar_overlay.dart';

void main() {
  test('SoundboardSynthesizer generates valid WAV bytes for all 6 FX and beeps',
      () {
    for (final fx in SoundFxType.values) {
      final wav = SoundboardSynthesizer.generateWavBytes(fx);
      expect(wav.length, greaterThan(44));
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    }
    for (final beep in [
      SoundboardSynthesizer.beepStartRecord(),
      SoundboardSynthesizer.beepStopRecord(),
      SoundboardSynthesizer.beepPause(),
      SoundboardSynthesizer.beepResume(),
    ]) {
      expect(beep.length, greaterThan(44));
      expect(String.fromCharCodes(beep.sublist(0, 4)), 'RIFF');
    }
  });

  test('FFmpegPipelineService computes target-size compression args', () {
    final svc = FFmpegPipelineService();
    final args = svc.buildCompressToTargetSizeArgs(
      inputPath: 'in.mp4',
      outputPath: 'out_8MB.mp4',
      durationSeconds: 30,
      targetSizeMb: 8,
    );
    expect(args, contains('-b:v'));
    expect(args, contains('out_8MB.mp4'));
  });

  test('FFmpegPipelineService falls back to MF encoders when libx264/lame absent',
      () {
    final svc = FFmpegPipelineService();
    final args = svc.buildCompressToTargetSizeArgs(
      inputPath: 'in.mkv',
      outputPath: 'out_25MB.mp4',
      durationSeconds: 40,
      targetSizeMb: 25,
      audioCodec: AudioCodecType.mp3,
      hwAccel: HwAccelType.auto,
      availableEncoders: const {'h264_mf', 'hevc_mf', 'mp3_mf', 'aac'},
    );
    expect(args, contains('h264_mf'));
    expect(args, contains('mp3_mf'));
    expect(args, isNot(contains('-preset')));
  });

  testWidgets('FloatingMiniBarOverlay displays Move handle button',
      (tester) async {
    late MainViewModel vm;
    await tester.runAsync(() async {
      vm = MainViewModel();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      vm.dispose();
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<MainViewModel>.value(
        value: vm,
        child: const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                FloatingMiniBarOverlay(standalone: true),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.open_with), findsOneWidget);
    expect(find.byIcon(Icons.more_vert), findsOneWidget);
  });

  test('RecordingConfig defaults micGainDb to +5 dB and Track 1 enabled', () {
    final cfg = RecordingConfig();
    expect(cfg.micGainDb, 5.0);
    expect(cfg.speakerGainDb, 0.0);
    expect(cfg.enableTrack1, isTrue);
    expect(cfg.enableTrack2, isFalse);
    expect(cfg.enableTrack3, isFalse);
    expect(cfg.speakerTrack1, isTrue);
    expect(cfg.micTrack1, isTrue);
    expect(cfg.micTrack2, isTrue);
    expect(cfg.speakerTrack3, isTrue);
  });

  test('FFmpegPipelineService builds multi-track mux args for Track 1/2/3', () {
    final tmpDir = Directory.systemTemp.createTempSync('gmtpc_mux_test_');
    try {
      final spk = File('${tmpDir.path}${Platform.pathSeparator}spk.wav')
        ..writeAsBytesSync(List<int>.filled(64, 0));
      final mic = File('${tmpDir.path}${Platform.pathSeparator}mic.wav')
        ..writeAsBytesSync(List<int>.filled(64, 0));
      final cfg = RecordingConfig()
        ..enableTrack1 = true
        ..enableTrack2 = true
        ..enableTrack3 = true
        ..speakerGainDb = 6.0;
      final args = FFmpegPipelineService().buildMuxArgs(
        cfg: cfg,
        tempVideoPath: 'video.mkv',
        speakerWavPath: spk.path,
        micWavPath: mic.path,
        finalOutputPath: 'out.mkv',
      );
      final fcIdx = args.indexOf('-filter_complex');
      expect(fcIdx, greaterThanOrEqualTo(0));
      final fc = args[fcIdx + 1];
      expect(fc, contains('volume=6.0dB'));
      expect(fc, contains('asplit=2'));
      expect(fc, contains('amix=inputs=2'));
      expect(args, contains('title=Track 1 (Speaker + Mic)'));
      expect(args, contains('title=Track 2 (Mic)'));
      expect(args, contains('title=Track 3 (Speaker)'));
    } finally {
      tmpDir.deleteSync(recursive: true);
    }
  });

  test('AppSettingsService uses .portable record GMTPC folder name', () {
    final dir = AppSettingsService.portableDirForRoot(r'C:\Apps\GMTPC');
    expect(dir.path, endsWith('.portable record GMTPC'));
  });
}
