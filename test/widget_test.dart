import 'package:flutter_test/flutter_test.dart';
import 'package:gmtpc_recorder/services/soundboard_synthesizer.dart';
import 'package:gmtpc_recorder/models/enums.dart';

void main() {
  test('SoundboardSynthesizer generates valid WAV bytes for all 6 FX', () {
    for (final fx in SoundFxType.values) {
      final wav = SoundboardSynthesizer.generateWavBytes(fx);
      expect(wav.length, greaterThan(44));
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
    }
  });
}
