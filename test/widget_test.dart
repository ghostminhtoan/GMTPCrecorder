import 'package:flutter_test/flutter_test.dart';
import 'package:gmtpc_recorder/services/soundboard_synthesizer.dart';
import 'package:gmtpc_recorder/services/ffmpeg_pipeline_service.dart';
import 'package:gmtpc_recorder/models/enums.dart';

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
}
