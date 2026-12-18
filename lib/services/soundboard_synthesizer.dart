import 'dart:math' as math;
import 'dart:typed_data';

import '../models/enums.dart';

/// Pure-Dart 48kHz stereo mathematical DSP synthesizer for the 6 Soundboard FX.
class SoundboardSynthesizer {
  static const int sampleRate = 48000;

  static Float32List generateStereoFloat(SoundFxType type) {
    switch (type) {
      case SoundFxType.applause:
        return _genApplause();
      case SoundFxType.victoryHorn:
        return _genVictoryHorn();
      case SoundFxType.score100:
        return _genScore100();
      case SoundFxType.laughMeme:
        return _genLaughMeme();
      case SoundFxType.airhorn:
        return _genAirhorn();
      case SoundFxType.walkieBeep:
        return _genWalkieBeep();
    }
  }

  /// Wraps stereo 32-bit float PCM into a standard 16-bit PCM WAV byte buffer.
  static Uint8List generateWavBytes(SoundFxType type) {
    return _encodeStereoWav(generateStereoFloat(type));
  }

  static Uint8List beepStartRecord() =>
      _generateToneSequenceWav([(880.0, 0.08), (1320.0, 0.11)]);

  static Uint8List beepStopRecord() =>
      _generateToneSequenceWav([(1046.50, 0.08), (523.25, 0.14)]);

  static Uint8List beepPause() =>
      _generateToneSequenceWav([(660.0, 0.07), (550.0, 0.08)]);

  static Uint8List beepResume() =>
      _generateToneSequenceWav([(784.0, 0.07), (1174.66, 0.10)]);

  static Uint8List _generateToneSequenceWav(
      List<(double freq, double durSec)> tones) {
    final totalFrames =
        tones.fold<int>(0, (sum, t) => sum + (t.$2 * sampleRate).round());
    final out = Float32List(totalFrames * 2);
    var cursor = 0;
    for (final (freq, dur) in tones) {
      final nFrames = (dur * sampleRate).round();
      for (var i = 0; i < nFrames; i++) {
        final t = i / sampleRate;
        final env = math.sin(i / nFrames * math.pi);
        final s = math.sin(2 * math.pi * freq * t) * env * 0.35;
        out[(cursor + i) * 2] = s;
        out[(cursor + i) * 2 + 1] = s;
      }
      cursor += nFrames;
    }
    return _encodeStereoWav(out);
  }

  static Uint8List _encodeStereoWav(Float32List floats) {
    const channels = 2;
    const bitsPerSample = 16;
    final dataSize = floats.length * 2;
    final totalSize = 44 + dataSize;
    final bytes = ByteData(totalSize);

    // RIFF header
    bytes.setUint8(0, 0x52); // R
    bytes.setUint8(1, 0x49); // I
    bytes.setUint8(2, 0x46); // F
    bytes.setUint8(3, 0x46); // F
    bytes.setUint32(4, totalSize - 8, Endian.little);
    bytes.setUint8(8, 0x57); // W
    bytes.setUint8(9, 0x41); // A
    bytes.setUint8(10, 0x56); // V
    bytes.setUint8(11, 0x45); // E

    // fmt chunk
    bytes.setUint8(12, 0x66); // f
    bytes.setUint8(13, 0x6D); // m
    bytes.setUint8(14, 0x74); // t
    bytes.setUint8(15, 0x20); // space
    bytes.setUint32(16, 16, Endian.little);
    bytes.setUint16(20, 1, Endian.little); // PCM
    bytes.setUint16(22, channels, Endian.little);
    bytes.setUint32(24, sampleRate, Endian.little);
    bytes.setUint32(
        28, sampleRate * channels * (bitsPerSample ~/ 8), Endian.little);
    bytes.setUint16(32, channels * (bitsPerSample ~/ 8), Endian.little);
    bytes.setUint16(34, bitsPerSample, Endian.little);

    // data chunk
    bytes.setUint8(36, 0x64); // d
    bytes.setUint8(37, 0x61); // a
    bytes.setUint8(38, 0x74); // t
    bytes.setUint8(39, 0x61); // a
    bytes.setUint32(40, dataSize, Endian.little);

    for (var i = 0; i < floats.length; i++) {
      final s = floats[i].clamp(-1.0, 1.0);
      bytes.setInt16(44 + i * 2, (s * 32767.0).round(), Endian.little);
    }
    return bytes.buffer.asUint8List();
  }

  static Float32List _genApplause() {
    const durationSec = 2.6;
    const frames = 124800; // 2.6 * 48000
    final out = Float32List(frames * 2);
    final rng = math.Random(42);
    const clapperCount = 18;
    final clapLen = (0.035 * sampleRate).round();

    for (var c = 0; c < clapperCount; c++) {
      final speed = 3.5 + rng.nextDouble() * 3.5;
      var t = rng.nextDouble() * 0.4;
      final pan = rng.nextDouble();
      final gainL = 1.0 - pan * 0.5;
      final gainR = 0.5 + pan * 0.5;

      while (t < 2.2) {
        final startFrame = (t * sampleRate).round();
        for (var i = 0; i < clapLen && startFrame + i < frames; i++) {
          final env = math.exp(-i / (0.008 * sampleRate));
          final noise = (rng.nextDouble() * 2.0 - 1.0) * env;
          final masterEnv =
              math.sin((startFrame + i) / sampleRate / 2.5 * math.pi);
          final sample = noise * 0.28 * masterEnv;
          final idx = (startFrame + i) * 2;
          out[idx] += sample * gainL;
          out[idx + 1] += sample * gainR;
        }
        t += (1.0 / speed) * (0.85 + rng.nextDouble() * 0.3);
      }
    }

    var lpL = 0.0;
    var lpR = 0.0;
    for (var f = 0; f < frames; f++) {
      final t = f / sampleRate;
      final env = math.sin((t / durationSec).clamp(0.0, 1.0) * math.pi);
      final nL = (rng.nextDouble() * 2.0 - 1.0) * env * 0.08;
      final nR = (rng.nextDouble() * 2.0 - 1.0) * env * 0.08;
      lpL = lpL * 0.92 + nL * 0.08;
      lpR = lpR * 0.92 + nR * 0.08;
      out[f * 2] = (out[f * 2] + lpL).clamp(-0.95, 0.95);
      out[f * 2 + 1] = (out[f * 2 + 1] + lpR).clamp(-0.95, 0.95);
    }
    return out;
  }

  static Float32List _genVictoryHorn() {
    const notes = [
      (523.25, 0.16), // C5
      (659.25, 0.16), // E5
      (783.99, 0.16), // G5
      (1046.50, 0.85), // C6
    ];
    final totalFrames =
        notes.fold<int>(0, (sum, n) => sum + (n.$2 * sampleRate).round());
    final out = Float32List(totalFrames * 2);
    var cursor = 0;

    for (final (freq, dur) in notes) {
      final nFrames = (dur * sampleRate).round();
      for (var i = 0; i < nFrames; i++) {
        final t = i / sampleRate;
        final attack = math.min(1.0, t * 80.0);
        final decay = math.exp(-t * (dur > 0.3 ? 1.5 : 0.8));
        final w = 2 * math.pi * freq * t;
        final wave = math.sin(w) * 0.50 +
            math.sin(2 * w) * 0.25 +
            math.sin(3 * w) * 0.15 +
            math.sin(4 * w) * 0.08;
        final sample = wave * attack * decay * 0.40;
        final idx = (cursor + i) * 2;
        out[idx] = sample;
        out[idx + 1] = sample;
      }
      cursor += nFrames;
    }
    return out;
  }

  static Float32List _genScore100() {
    const freqs = [1046.50, 1318.51, 1567.98, 1975.53, 2093.00];
    const frames = 86400; // 1.8s
    final out = Float32List(frames * 2);

    for (var n = 0; n < freqs.length; n++) {
      final start = (n * 0.07 * sampleRate).round();
      final f = freqs[n];
      for (var i = start; i < frames; i++) {
        final t = (i - start) / sampleRate;
        final env = math.exp(-t * 3.2);
        final w = 2 * math.pi * f * t;
        final bell = math.sin(w) * 0.5 +
            math.sin(2.76 * w) * 0.2 +
            math.sin(5.40 * w) * 0.1;
        final s = bell * env * 0.18;
        out[i * 2] += s * 0.9;
        out[i * 2 + 1] += s * 1.1;
      }
    }
    return out;
  }

  static Float32List _genLaughMeme() {
    const frames = 67200; // 1.4s
    final out = Float32List(frames * 2);
    const chuckles = 5;
    final len = (0.18 * sampleRate).round();

    for (var c = 0; c < chuckles; c++) {
      final start = (c * 0.24 * sampleRate).round();
      final baseFreq = 480.0 - c * 25.0;
      for (var i = 0; i < len && start + i < frames; i++) {
        final t = i / sampleRate;
        final freq = baseFreq * (1.0 - t * 1.2);
        final env = math.sin(i / len * math.pi);
        final w = 2 * math.pi * freq * t;
        final wave = math.sin(w) * 0.4 +
            math.sin(2 * w) * 0.3 +
            math.sin(2 * math.pi * 1800.0 * t) * 0.15;
        final s = wave * env * 0.35;
        final idx = (start + i) * 2;
        out[idx] += s;
        out[idx + 1] += s;
      }
    }
    return out;
  }

  static Float32List _genAirhorn() {
    const frames = 43200; // 0.9s
    final out = Float32List(frames * 2);
    const freqs = [466.16, 622.25, 932.33];

    for (var i = 0; i < frames; i++) {
      final t = i / sampleRate;
      final env = t < 0.03
          ? t / 0.03
          : (t > 0.7 ? math.exp(-(t - 0.7) * 12.0) : 1.0);
      final vibrato = 1.0 + 0.015 * math.sin(2 * math.pi * 18.0 * t);
      var wave = 0.0;
      for (final f in freqs) {
        final phase = (f * vibrato * t) % 1.0;
        wave += (2.0 * phase - 1.0) * 0.25;
      }
      final clipped = _tanh(wave * 2.2) * env * 0.40;
      out[i * 2] = clipped;
      out[i * 2 + 1] = clipped;
    }
    return out;
  }

  static Float32List _genWalkieBeep() {
    const tones = [(1750.0, 0.09), (1200.0, 0.14)];
    final totalFrames =
        tones.fold<int>(0, (sum, t) => sum + (t.$2 * sampleRate).round());
    final out = Float32List(totalFrames * 2);
    var cursor = 0;

    for (final (freq, dur) in tones) {
      final nFrames = (dur * sampleRate).round();
      for (var i = 0; i < nFrames; i++) {
        final t = i / sampleRate;
        final env = math.sin(i / nFrames * math.pi);
        final s = math.sin(2 * math.pi * freq * t) * env * 0.35;
        final idx = (cursor + i) * 2;
        out[idx] = s;
        out[idx + 1] = s;
      }
      cursor += nFrames;
    }
    return out;
  }

  static double _tanh(double x) {
    final e2x = math.exp(2.0 * x.clamp(-10.0, 10.0));
    return (e2x - 1.0) / (e2x + 1.0);
  }
}
