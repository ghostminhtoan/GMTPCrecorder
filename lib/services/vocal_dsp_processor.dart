import 'dart:math' as math;
import 'dart:typed_data';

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
  int _gateHoldCounter = 0;
  double _compEnv = 0.0;

  VocalDspProcessor({this.sampleRate = 48000.0}) {
    _hpFilter.setHighPass(sampleRate, 80.0, 0.707);
    _notchFilters[0].setNotch(sampleRate, 2500.0, 12.0);
    _notchFilters[1].setNotch(sampleRate, 3800.0, 12.0);
    _notchFilters[2].setNotch(sampleRate, 5200.0, 12.0);

    final maxEcho = sampleRate.round();
    _echoBufL = Float32List(maxEcho);
    _echoBufR = Float32List(maxEcho);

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
    final holdSamples = (0.35 * sampleRate).round();

    final echoDelaySamples =
        ((cfg.micEchoDelayMs / 1000.0) * sampleRate).round().clamp(1, _echoBufL.length - 1);
    final echoFb = (cfg.micEchoFeedback / 100.0).clamp(0.0, 0.85);
    final echoWet = (cfg.micEchoWetMix / 100.0).clamp(0.0, 1.0);

    final reverbFb = 0.28 + (cfg.micReverbRoomSize / 100.0) * 0.65;
    final reverbDamp = (cfg.micReverbDamping / 100.0) * 0.4;
    final reverbWet = (cfg.micReverbWetMix / 100.0).clamp(0.0, 1.0);

    for (var i = 0; i < monoIn.length; i++) {
      var s = monoIn[i] * micLinearGain;

      if (cfg.micHighPassFilter) {
        s = _hpFilter.process(s);
      }
      if (cfg.micAntiFeedback) {
        for (final nf in _notchFilters) {
          s = nf.process(s);
        }
      }

      if (cfg.micNoiseGate) {
        final absS = s.abs();
        if (absS > gateThreshold) {
          _gateHoldCounter = holdSamples;
          _gateEnv = _gateEnv * 0.9 + 0.1;
        } else if (_gateHoldCounter > 0) {
          _gateHoldCounter--;
        } else {
          _gateEnv *= 0.995;
        }
        s *= _gateEnv;
      }

      for (final eq in _eqBands) {
        s = eq.process(s);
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
