import 'dart:math' as math;
import 'dart:typed_data';

import '../models/enums.dart';
import '../models/recording_config.dart';

/// 15-Band ISO standard center frequencies (25Hz -> 16kHz).
const List<double> kIsoEqFrequencies = [
  25,
  40,
  63,
  100,
  160,
  250,
  400,
  630,
  1000,
  1600,
  2500,
  4000,
  6300,
  10000,
  16000,
];

class _BiquadState {
  double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  double x1 = 0, x2 = 0, y1 = 0, y2 = 0;

  double process(double x) {
    final y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
    x2 = x1;
    x1 = x;
    y2 = y1;
    y1 = y;
    return y;
  }

  void setHighPass(double sampleRate, double freq, double q) {
    final w0 = 2 * math.pi * freq / sampleRate;
    final alpha = math.sin(w0) / (2 * q);
    final cosW0 = math.cos(w0);
    final a0 = 1 + alpha;
    b0 = ((1 + cosW0) / 2) / a0;
    b1 = -(1 + cosW0) / a0;
    b2 = ((1 + cosW0) / 2) / a0;
    a1 = (-2 * cosW0) / a0;
    a2 = (1 - alpha) / a0;
  }

  void setPeakingEq(double sampleRate, double freq, double q, double gainDb) {
    if (gainDb.abs() < 0.05) {
      b0 = 1;
      b1 = 0;
      b2 = 0;
      a1 = 0;
      a2 = 0;
      return;
    }
    final a = math.pow(10.0, gainDb / 40.0).toDouble();
    final w0 = 2 * math.pi * freq / sampleRate;
    final alpha = math.sin(w0) / (2 * q);
    final cosW0 = math.cos(w0);
    final a0 = 1 + alpha / a;
    b0 = (1 + alpha * a) / a0;
    b1 = (-2 * cosW0) / a0;
    b2 = (1 - alpha * a) / a0;
    a1 = (-2 * cosW0) / a0;
    a2 = (1 - alpha / a) / a0;
  }

  void setNotch(double sampleRate, double freq, double q) {
    final w0 = 2 * math.pi * freq / sampleRate;
    final alpha = math.sin(w0) / (2 * q);
    final cosW0 = math.cos(w0);
    final a0 = 1 + alpha;
    b0 = 1 / a0;
    b1 = (-2 * cosW0) / a0;
    b2 = 1 / a0;
    a1 = (-2 * cosW0) / a0;
    a2 = (1 - alpha) / a0;
  }
}

/// Real-time Studio Vocal DSP chain matching the Avalonia WasapiAudioRecorder pipeline:
/// High-Pass 80Hz -> Anti-Feedback 3-band Notch -> Noise Gate -> 15-Band ISO EQ ->
/// Dynamic Compressor -> Stereo Ping-Pong Echo -> Schroeder Reverb -> Soft Limiter.
class VocalDspProcessor {
  final double sampleRate;
  final _hpFilter = _BiquadState();
  final List<_BiquadState> _notchFilters = List.generate(3, (_) => _BiquadState());
  final List<_BiquadState> _eqBands = List.generate(15, (_) => _BiquadState());

  // Stereo Echo circular buffer (up to 1s @ 48kHz)
  late final Float32List _echoBufL;
  late final Float32List _echoBufR;
  int _echoPos = 0;

  // Schroeder Reverb (4 comb + 2 allpass)
  late final List<Float32List> _combBufs;
  final List<int> _combIdx = [0, 0, 0, 0];
  final List<double> _combFilterStore = [0, 0, 0, 0];

  double _gateEnv = 0.0;
  double _gateRms = 0.0;
  int _gateHoldCounter = 0;
  double _compEnv = 0.0;
  final _deEssHp = _BiquadState();
  double _deEssEnv = 0.0;

  // RNNoise-style Adaptive Voice Activity & Sub-band Noise Suppressor
  final _voiceHp = _BiquadState();
  final _voiceLp = _BiquadState();
  double _noiseFloor = 0.0025;
  double _voiceEnv = 0.0;
  double _rnnGain = 1.0;

  late final Float32List _pitchBuf;
  int _pitchWrite = 0;
  double _pitchPhase = 0.0;
  double _smoothAutoRatio = 1.0;

  VocalDspProcessor({this.sampleRate = 48000.0}) {
    _hpFilter.setHighPass(sampleRate, 80.0, 0.707);
    _deEssHp.setHighPass(sampleRate, 5500.0, 0.707);
    _voiceHp.setHighPass(sampleRate, 260.0, 0.707);
    _voiceLp.setPeakingEq(sampleRate, 3600.0, 0.707, -6.0);
    _notchFilters[0].setNotch(sampleRate, 2500.0, 12.0);
    _notchFilters[1].setNotch(sampleRate, 3800.0, 12.0);
    _notchFilters[2].setNotch(sampleRate, 5200.0, 12.0);

    final maxEcho = sampleRate.round();
    _echoBufL = Float32List(maxEcho);
    _echoBufR = Float32List(maxEcho);
    _pitchBuf = Float32List(4096);

    const combLengths = [1557, 1617, 1491, 1422];
    _combBufs = combLengths
        .map((len) => Float32List((len * sampleRate / 44100.0).round()))
        .toList();
  }

  void updateEqFromConfig(RecordingConfig cfg) {
    final gains = [
      cfg.eqGain25Hz,
      cfg.eqGain40Hz,
      cfg.eqGain63Hz,
      cfg.eqGain100Hz,
      cfg.eqGain160Hz,
      cfg.eqGain250Hz,
      cfg.eqGain400Hz,
      cfg.eqGain630Hz,
      cfg.eqGain1kHz,
      cfg.eqGain1k6Hz,
      cfg.eqGain2k5Hz,
      cfg.eqGain4kHz,
      cfg.eqGain6k3Hz,
      cfg.eqGain10kHz,
      cfg.eqGain16kHz,
    ];
    for (var i = 0; i < 15; i++) {
      _eqBands[i].setPeakingEq(sampleRate, kIsoEqFrequencies[i], 1.41, gains[i]);
    }
  }

  /// Processes mono mic samples in-place into stereo interleaved output buffer.
  Float32List processMonoToStereo(Float32List monoIn, RecordingConfig cfg) {
    updateEqFromConfig(cfg);
    final out = Float32List(monoIn.length * 2);
    final micLinearGain = math.pow(10.0, cfg.micGainDb / 20.0).toDouble() *
        (cfg.microphoneVolume / 100.0);

    final gateThreshold =
        math.pow(10.0, cfg.micNoiseGateThresholdDb / 20.0).toDouble();
    final gateCloseThreshold = gateThreshold * 0.72;
    final holdSamples = (0.08 * sampleRate).round();

    final echoDelaySamples =
        ((cfg.micEchoDelayMs / 1000.0) * sampleRate).round().clamp(1, _echoBufL.length - 1);
    final echoFb = (cfg.micEchoFeedback / 100.0).clamp(0.0, 0.85);
    final echoWet = (cfg.micEchoWetMix / 100.0).clamp(0.0, 1.0);

    final reverbFb = 0.28 + (cfg.micReverbRoomSize / 100.0) * 0.65;
    final reverbDamp = (cfg.micReverbDamping / 100.0) * 0.4;
    final reverbWet = (cfg.micReverbWetMix / 100.0).clamp(0.0, 1.0);

    final totalSemis =
        cfg.micPitchShiftSemitones + (cfg.micPitchFineCents / 100.0);
    final basePitchRatio = math.pow(2.0, totalSemis / 12.0).toDouble();
    final blockSize = 512;

    for (var i = 0; i < monoIn.length; i++) {
      if (cfg.micAutoTune && i % blockSize == 0) {
        final end = math.min(i + blockSize, monoIn.length);
        final est = _estimateAutoTuneRatio(
          monoIn,
          i,
          end - i,
          cfg.micAutoTuneKey.index,
          cfg.micAutoTuneScale,
        );
        final smooth = (1.0 - (cfg.micAutoTuneSpeed / 115.0)).clamp(0.08, 1.0);
        _smoothAutoRatio = _smoothAutoRatio * (1.0 - smooth) + est * smooth;
      } else if (!cfg.micAutoTune) {
        _smoothAutoRatio = 1.0;
      }
      final pitchRatio = basePitchRatio * _smoothAutoRatio;

      var s = monoIn[i] * micLinearGain;

      if (cfg.micHighPassFilter) {
        s = _hpFilter.process(s);
      }
      if (cfg.micNoiseSuppression) {
        final vBand = _voiceLp.process(_voiceHp.process(s)).abs();
        _voiceEnv = vBand > _voiceEnv
            ? _voiceEnv * 0.88 + vBand * 0.12
            : _voiceEnv * 0.996 + vBand * 0.004;
        if (_voiceEnv < _noiseFloor) {
          _noiseFloor = _noiseFloor * 0.995 + _voiceEnv * 0.005;
        } else {
          _noiseFloor = math.min(0.03, _noiseFloor * 0.99995 + _voiceEnv * 0.00005);
        }
        final snr = _voiceEnv / math.max(_noiseFloor, 1e-5);
        final targetGain = snr > 2.6
            ? 1.0
            : (snr < 1.25
                ? 0.08
                : 0.08 + ((snr - 1.25) / 1.35) * 0.92);
        _rnnGain = targetGain > _rnnGain
            ? _rnnGain * 0.85 + targetGain * 0.15
            : _rnnGain * 0.992 + targetGain * 0.008;
        s *= _rnnGain;
      }
      if (cfg.micAntiFeedback) {
        for (final nf in _notchFilters) {
          s = nf.process(s);
        }
      }

      if (cfg.micNoiseGate) {
        final absS = s.abs();
        _gateRms = absS > _gateRms
            ? _gateRms * 0.75 + absS * 0.25
            : _gateRms * 0.992 + absS * 0.008;
        if (_gateRms >= gateThreshold) {
          _gateHoldCounter = holdSamples;
          _gateEnv = _gateEnv * 0.80 + 0.20;
        } else if (_gateRms >= gateCloseThreshold && _gateHoldCounter > 0) {
          _gateHoldCounter--;
          _gateEnv = _gateEnv * 0.80 + 0.20;
        } else if (_gateHoldCounter > 0) {
          _gateHoldCounter--;
        } else {
          _gateEnv *= 0.985;
          if (_gateEnv < 0.002) _gateEnv = 0.0;
        }
        s *= _gateEnv;
      }

      for (final eq in _eqBands) {
        s = eq.process(s);
      }

      if (cfg.micDeEsser) {
        final sib = _deEssHp.process(s).abs();
        _deEssEnv = sib > _deEssEnv
            ? _deEssEnv * 0.8 + sib * 0.2
            : _deEssEnv * 0.995 + sib * 0.005;
        if (_deEssEnv > 0.12) {
          s *= (0.12 / _deEssEnv).clamp(0.35, 1.0);
        }
      }

      if (cfg.micCompressor) {
        final thresh =
            math.pow(10.0, cfg.micCompressorThresholdDb / 20.0).toDouble();
        final absS = s.abs();
        _compEnv = absS > _compEnv
            ? _compEnv * 0.9 + absS * 0.1
            : _compEnv * 0.999 + absS * 0.001;
        if (_compEnv > thresh && _compEnv > 1e-6) {
          final overDb = 20.0 * math.log(_compEnv / thresh) / math.ln10;
          final gainDb = -overDb * (1.0 - 1.0 / cfg.micCompressorRatio);
          s *= math.pow(10.0, gainDb / 20.0).toDouble();
        }
      }

      if ((pitchRatio - 1.0).abs() > 0.005) {
        s = _processPitchSample(s, pitchRatio);
      }

      var left = s;
      var right = s;

      if (cfg.micEcho) {
        final readPos =
            (_echoPos - echoDelaySamples + _echoBufL.length) % _echoBufL.length;
        final delL = _echoBufL[readPos];
        final delR = _echoBufR[readPos];
        _echoBufL[_echoPos] = s + delR * echoFb;
        _echoBufR[_echoPos] = delL * echoFb;
        _echoPos = (_echoPos + 1) % _echoBufL.length;
        left = left * (1.0 - echoWet * 0.3) + delL * echoWet;
        right = right * (1.0 - echoWet * 0.3) + delR * echoWet;
      }

      if (cfg.micReverb) {
        var verb = 0.0;
        for (var c = 0; c < _combBufs.length; c++) {
          final buf = _combBufs[c];
          final idx = _combIdx[c];
          final outVal = buf[idx];
          _combFilterStore[c] =
              outVal * (1.0 - reverbDamp) + _combFilterStore[c] * reverbDamp;
          buf[idx] = s + _combFilterStore[c] * reverbFb;
          _combIdx[c] = (idx + 1) % buf.length;
          verb += outVal;
        }
        verb *= 0.25;
        left = left * (1.0 - reverbWet * 0.3) + verb * reverbWet;
        right = right * (1.0 - reverbWet * 0.3) + verb * reverbWet;
      }

      out[i * 2] = _tanhSoftClip(left);
      out[i * 2 + 1] = _tanhSoftClip(right);
    }
    return out;
  }

  double _estimateAutoTuneRatio(
    Float32List buf,
    int start,
    int len,
    int keyIndex,
    AutoTuneScale scale,
  ) {
    if (len < 16) return 1.0;
    var zc = 0;
    var energy = 0.0;
    for (var i = 1; i < len; i++) {
      final a = buf[start + i - 1];
      final b = buf[start + i];
      energy += b * b;
      if (a < 0 && b >= 0) zc++;
    }
    if (energy / len < 1e-4 || zc < 2) return 1.0;
    final freq = zc * sampleRate / len;
    if (freq < 65.0 || freq > 900.0) return 1.0;
    final midi = 69.0 + 12.0 * (math.log(freq / 440.0) / math.ln2);
    var bestMidi = midi.roundToDouble();
    if (scale != AutoTuneScale.chromatic) {
      const major = [0, 2, 4, 5, 7, 9, 11];
      const minor = [0, 2, 3, 5, 7, 8, 10];
      final tbl = scale == AutoTuneScale.minor ? minor : major;
      var bestDiff = 100.0;
      final baseOct = (midi / 12.0).floor() * 12;
      for (var oct = -12; oct <= 12; oct += 12) {
        for (final step in tbl) {
          final cand = (baseOct + oct + ((keyIndex + step) % 12)).toDouble();
          final d = (cand - midi).abs();
          if (d < bestDiff) {
            bestDiff = d;
            bestMidi = cand;
          }
        }
      }
    }
    final diffSemi = (bestMidi - midi).clamp(-4.0, 4.0);
    return math.pow(2.0, diffSemi / 12.0).toDouble();
  }

  double _processPitchSample(double x, double ratio) {
    final n = _pitchBuf.length;
    _pitchBuf[_pitchWrite] = x;
    _pitchWrite = (_pitchWrite + 1) % n;

    const kWindow = 1024.0;
    _pitchPhase += (1.0 - ratio) / kWindow;
    if (_pitchPhase >= 1.0) _pitchPhase -= 1.0;
    if (_pitchPhase < 0.0) _pitchPhase += 1.0;

    final p1 = _pitchPhase;
    var p2 = p1 + 0.5;
    if (p2 >= 1.0) p2 -= 1.0;

    double readTap(double ph) {
      final delay = ph * kWindow;
      var idx = _pitchWrite - 1 - delay;
      while (idx < 0) {
        idx += n;
      }
      final i0 = idx.floor() % n;
      final i1 = (i0 + 1) % n;
      final frac = idx - idx.floor();
      return _pitchBuf[i0] * (1.0 - frac) + _pitchBuf[i1] * frac;
    }

    final w1 = 0.5 - 0.5 * math.cos(2.0 * math.pi * p1);
    final w2 = 0.5 - 0.5 * math.cos(2.0 * math.pi * p2);
    return readTap(p1) * w1 + readTap(p2) * w2;
  }

  /// Processes a 16-bit PCM WAV file bytes in-place with all Studio FX
  /// and outputs a stereo 16-bit PCM WAV buffer at the same sample rate.
  static Uint8List processWavBytes(Uint8List wavBytes, RecordingConfig cfg) {
    if (wavBytes.length < 44) return wavBytes;
    final bd = ByteData.sublistView(wavBytes);
    final channels = bd.getUint16(22, Endian.little).clamp(1, 2);
    final sr = bd.getUint32(24, Endian.little);
    final bits = bd.getUint16(34, Endian.little);
    if (bits != 16 || sr <= 0) return wavBytes;

    // Locate 'data' chunk
    var pos = 12;
    var dataOffset = 44;
    var dataSize = wavBytes.length - 44;
    while (pos + 8 <= wavBytes.length) {
      final id = String.fromCharCodes(wavBytes.sublist(pos, pos + 4));
      final chunkLen = bd.getUint32(pos + 4, Endian.little);
      if (id == 'data') {
        dataOffset = pos + 8;
        dataSize = math.min(chunkLen, wavBytes.length - dataOffset);
        break;
      }
      pos += 8 + chunkLen + (chunkLen.isOdd ? 1 : 0);
    }

    final bytesPerFrame = channels * 2;
    final frameCount = dataSize ~/ bytesPerFrame;
    if (frameCount <= 0) return wavBytes;

    final mono = Float32List(frameCount);
    for (var i = 0; i < frameCount; i++) {
      final off = dataOffset + i * bytesPerFrame;
      if (channels == 1) {
        mono[i] = bd.getInt16(off, Endian.little) / 32768.0;
      } else {
        final l = bd.getInt16(off, Endian.little);
        final r = bd.getInt16(off + 2, Endian.little);
        mono[i] = ((l + r) * 0.5) / 32768.0;
      }
    }

    final proc = VocalDspProcessor(sampleRate: sr.toDouble());
    final stereoOut = proc.processMonoToStereo(mono, cfg);

    final outDataSize = frameCount * 4;
    final out = Uint8List(44 + outDataSize);
    final obd = ByteData.sublistView(out);
    out.setRange(0, 4, 'RIFF'.codeUnits);
    obd.setUint32(4, 36 + outDataSize, Endian.little);
    out.setRange(8, 16, 'WAVEfmt '.codeUnits);
    obd.setUint32(16, 16, Endian.little);
    obd.setUint16(20, 1, Endian.little);
    obd.setUint16(22, 2, Endian.little);
    obd.setUint32(24, sr, Endian.little);
    obd.setUint32(28, sr * 4, Endian.little);
    obd.setUint16(32, 4, Endian.little);
    obd.setUint16(34, 16, Endian.little);
    out.setRange(36, 40, 'data'.codeUnits);
    obd.setUint32(40, outDataSize, Endian.little);

    for (var i = 0; i < stereoOut.length; i++) {
      final v = (stereoOut[i] * 32767.0).round().clamp(-32768, 32767);
      obd.setInt16(44 + i * 2, v, Endian.little);
    }
    return out;
  }

  static double _tanhSoftClip(double x) {
    final e2x = math.exp(2.0 * x.clamp(-10.0, 10.0));
    return (e2x - 1.0) / (e2x + 1.0);
  }
}

/// Generates 1kHz 25ms calibration pulse for AudioLatencyDetectorService.
Float32List generateLatencyPulse({int sampleRate = 48000}) {
  final frames = (0.025 * sampleRate).round();
  final out = Float32List(frames);
  for (var i = 0; i < frames; i++) {
    final env = math.sin(i / frames * math.pi);
    out[i] = (math.sin(2 * math.pi * 1000.0 * (i / sampleRate)) * env * 0.7)
        .toDouble();
  }
  return out;
}
