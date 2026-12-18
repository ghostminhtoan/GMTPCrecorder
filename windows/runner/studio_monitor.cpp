#include <windows.h>
#include <mmsystem.h>
#include <atomic>
#include <cmath>
#include <cstring>
#include <mutex>
#include <thread>
#include <vector>

#pragma comment(lib, "winmm.lib")

namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr int kSampleRate = 48000;
constexpr int kBufFrames = 512;
constexpr int kNumBufs = 4;

struct Biquad {
  double b0 = 1, b1 = 0, b2 = 0, a1 = 0, a2 = 0;
  double z1 = 0, z2 = 0;

  void reset() { z1 = z2 = 0; }

  void setHighPass(double freq, double q, double sr) {
    double w0 = 2.0 * kPi * freq / sr;
    double alpha = std::sin(w0) / (2.0 * q);
    double cosw = std::cos(w0);
    double a0 = 1.0 + alpha;
    b0 = ((1.0 + cosw) / 2.0) / a0;
    b1 = (-(1.0 + cosw)) / a0;
    b2 = ((1.0 + cosw) / 2.0) / a0;
    a1 = (-2.0 * cosw) / a0;
    a2 = (1.0 - alpha) / a0;
  }

  void setNotch(double freq, double q, double sr) {
    double w0 = 2.0 * kPi * freq / sr;
    double alpha = std::sin(w0) / (2.0 * q);
    double cosw = std::cos(w0);
    double a0 = 1.0 + alpha;
    b0 = 1.0 / a0;
    b1 = (-2.0 * cosw) / a0;
    b2 = 1.0 / a0;
    a1 = (-2.0 * cosw) / a0;
    a2 = (1.0 - alpha) / a0;
  }

  void setPeakingEq(double freq, double q, double gainDb, double sr) {
    if (std::abs(gainDb) < 0.05) {
      b0 = 1; b1 = 0; b2 = 0; a1 = 0; a2 = 0;
      return;
    }
    double A = std::pow(10.0, gainDb / 40.0);
    double w0 = 2.0 * kPi * freq / sr;
    double alpha = std::sin(w0) / (2.0 * q);
    double cosw = std::cos(w0);
    double a0 = 1.0 + alpha / A;
    b0 = (1.0 + alpha * A) / a0;
    b1 = (-2.0 * cosw) / a0;
    b2 = (1.0 - alpha * A) / a0;
    a1 = (-2.0 * cosw) / a0;
    a2 = (1.0 - alpha / A) / a0;
  }

  double process(double x) {
    double y = b0 * x + z1;
    z1 = b1 * x - a1 * y + z2;
    z2 = b2 * x - a2 * y;
    return y;
  }
};

struct MonitorFxParams {
  double micGainDb = 5.0;
  double micVol01 = 1.0;
  double monitorVol01 = 1.0;
  bool highPass = true;
  bool noiseSuppression = true;
  bool antiFeedback = false;
  bool noiseGate = false;
  double gateThreshDb = -36.0;
  bool deEsser = true;
  bool compressor = true;
  double compThreshDb = -18.0;
  double compRatio = 4.0;
  bool autoTune = false;
  int autoTuneKey = 0;
  int autoTuneScale = 0;
  int autoTuneSpeed = 20;
  int pitchSemitones = 0;
  int pitchCents = 0;
  bool echo = false;
  int echoDelayMs = 220;
  double echoFeedbackPct = 35.0;
  double echoWetPct = 30.0;
  bool reverb = false;
  double reverbRoomPct = 50.0;
  double reverbDampPct = 40.0;
  double reverbWetPct = 25.0;
  double eq15[15]{};
};

constexpr double kEqFreqs[15] = {
    25, 40, 63, 100, 160, 250, 400, 630, 1000, 1600, 2500, 4000, 6300, 10000, 16000};
constexpr int kCombLens[4] = {1557, 1617, 1491, 1422};

class StudioDspEngine {
 public:
  StudioDspEngine() {
    hp_.setHighPass(80.0, 0.707, kSampleRate);
    voiceHp_.setHighPass(260.0, 0.707, kSampleRate);
    voiceLp_.setPeakingEq(3600.0, 0.707, -6.0, kSampleRate);
    notch_[0].setNotch(2200.0, 12.0, kSampleRate);
    notch_[1].setNotch(4100.0, 12.0, kSampleRate);
    notch_[2].setNotch(6800.0, 12.0, kSampleRate);
    deEssHp_.setHighPass(5500.0, 0.707, kSampleRate);
    echoL_.assign(kSampleRate, 0.0);
    echoR_.assign(kSampleRate, 0.0);
    pitchBuf_.assign(4096, 0.0);
    for (int i = 0; i < 4; ++i) {
      comb_[i].assign(kCombLens[i], 0.0);
    }
  }

  void updateParams(const MonitorFxParams& p) {
    std::lock_guard<std::mutex> lk(mu_);
    params_ = p;
    for (int i = 0; i < 15; ++i) {
      eq_[i].setPeakingEq(kEqFreqs[i], 1.41, p.eq15[i], kSampleRate);
    }
  }

  void processBlock(const int16_t* inMono, int16_t* outStereo, int frames) {
    std::lock_guard<std::mutex> lk(mu_);
    const auto& p = params_;

    double micLin = std::pow(10.0, p.micGainDb / 20.0) * p.micVol01;
    double gateThresh = std::pow(10.0, p.gateThreshDb / 20.0);
    double gateCloseThresh = gateThresh * 0.72;
    int holdSamples = static_cast<int>(0.08 * kSampleRate);
    int echoDelay = static_cast<int>((p.echoDelayMs / 1000.0) * kSampleRate);
    if (echoDelay < 1) echoDelay = 1;
    if (echoDelay >= static_cast<int>(echoL_.size())) {
      echoDelay = static_cast<int>(echoL_.size()) - 1;
    }
    double echoFb = (p.echoFeedbackPct / 100.0);
    if (echoFb > 0.85) echoFb = 0.85;
    if (echoFb < 0.0) echoFb = 0.0;
    double echoWet = (p.echoWetPct / 100.0);
    if (echoWet > 1.0) echoWet = 1.0;

    double revFb = 0.28 + (p.reverbRoomPct / 100.0) * 0.65;
    double revDamp = (p.reverbDampPct / 100.0) * 0.4;
    double revWet = (p.reverbWetPct / 100.0);
    if (revWet > 1.0) revWet = 1.0;

    double totalSemis = p.pitchSemitones + p.pitchCents / 100.0;
    if (p.autoTune) {
      double estRatio = estimateAutoTuneRatio(inMono, frames, p.autoTuneKey, p.autoTuneScale);
      double smooth = 1.0 - (p.autoTuneSpeed / 115.0);
      if (smooth < 0.08) smooth = 0.08;
      smoothAutoRatio_ = smoothAutoRatio_ * (1.0 - smooth) + estRatio * smooth;
    } else {
      smoothAutoRatio_ = 1.0;
    }
    double pitchRatio = std::pow(2.0, totalSemis / 12.0) * smoothAutoRatio_;
    bool doPitch = std::abs(pitchRatio - 1.0) > 0.005;

    for (int i = 0; i < frames; ++i) {
      double s = (inMono[i] / 32768.0) * micLin;

      if (p.highPass) s = hp_.process(s);
      if (p.noiseSuppression) {
        double vBand = std::abs(voiceLp_.process(voiceHp_.process(s)));
        voiceEnv_ = vBand > voiceEnv_ ? voiceEnv_ * 0.88 + vBand * 0.12
                                      : voiceEnv_ * 0.996 + vBand * 0.004;
        if (voiceEnv_ < noiseFloor_) {
          noiseFloor_ = noiseFloor_ * 0.995 + voiceEnv_ * 0.005;
        } else {
          double nf = noiseFloor_ * 0.99995 + voiceEnv_ * 0.00005;
          noiseFloor_ = nf > 0.03 ? 0.03 : nf;
        }
        double denom = noiseFloor_ > 1e-5 ? noiseFloor_ : 1e-5;
        double snr = voiceEnv_ / denom;
        double targetGain = snr > 2.6 ? 1.0
                           : (snr < 1.25 ? 0.08 : 0.08 + ((snr - 1.25) / 1.35) * 0.92);
        rnnGain_ = targetGain > rnnGain_ ? rnnGain_ * 0.85 + targetGain * 0.15
                                         : rnnGain_ * 0.992 + targetGain * 0.008;
        s *= rnnGain_;
      }
      if (p.antiFeedback) {
        for (int n = 0; n < 3; ++n) s = notch_[n].process(s);
      }

      if (p.noiseGate) {
        double absS = std::abs(s);
        gateRms_ = absS > gateRms_ ? gateRms_ * 0.75 + absS * 0.25
                                   : gateRms_ * 0.992 + absS * 0.008;
        if (gateRms_ >= gateThresh) {
          gateHold_ = holdSamples;
          gateEnv_ = gateEnv_ * 0.80 + 0.20;
        } else if (gateRms_ >= gateCloseThresh && gateHold_ > 0) {
          --gateHold_;
          gateEnv_ = gateEnv_ * 0.80 + 0.20;
        } else if (gateHold_ > 0) {
          --gateHold_;
        } else {
          gateEnv_ *= 0.985;
          if (gateEnv_ < 0.002) gateEnv_ = 0.0;
        }
        s *= gateEnv_;
      }

      for (int b = 0; b < 15; ++b) s = eq_[b].process(s);

      if (p.deEsser) {
        double sib = std::abs(deEssHp_.process(s));
        deEssEnv_ = sib > deEssEnv_ ? deEssEnv_ * 0.8 + sib * 0.2
                                    : deEssEnv_ * 0.995 + sib * 0.005;
        if (deEssEnv_ > 0.12) {
          double atten = 0.12 / deEssEnv_;
          if (atten < 0.35) atten = 0.35;
          s *= atten;
        }
      }

      if (p.compressor) {
        double thresh = std::pow(10.0, p.compThreshDb / 20.0);
        double absS = std::abs(s);
        compEnv_ = absS > compEnv_ ? compEnv_ * 0.9 + absS * 0.1
                                   : compEnv_ * 0.999 + absS * 0.001;
        if (compEnv_ > thresh && compEnv_ > 1e-6) {
          double overDb = 20.0 * std::log10(compEnv_ / thresh);
          double gainDb = -overDb * (1.0 - 1.0 / p.compRatio);
          s *= std::pow(10.0, gainDb / 20.0);
        }
      }

      if (doPitch) {
        s = processPitchSample(s, pitchRatio);
      }

      double left = s;
      double right = s;

      if (p.echo) {
        int rPos = (echoPos_ - echoDelay + static_cast<int>(echoL_.size())) %
                   static_cast<int>(echoL_.size());
        double dL = echoL_[rPos];
        double dR = echoR_[rPos];
        echoL_[echoPos_] = s + dR * echoFb;
        echoR_[echoPos_] = dL * echoFb;
        echoPos_ = (echoPos_ + 1) % static_cast<int>(echoL_.size());
        left = left * (1.0 - echoWet * 0.3) + dL * echoWet;
        right = right * (1.0 - echoWet * 0.3) + dR * echoWet;
      }

      if (p.reverb) {
        double verb = 0.0;
        for (int c = 0; c < 4; ++c) {
          auto& buf = comb_[c];
          int idx = combIdx_[c];
          double ov = buf[idx];
          combStore_[c] = ov * (1.0 - revDamp) + combStore_[c] * revDamp;
          buf[idx] = s + combStore_[c] * revFb;
          combIdx_[c] = (idx + 1) % static_cast<int>(buf.size());
          verb += ov;
        }
        verb *= 0.25;
        left = left * (1.0 - revWet * 0.3) + verb * revWet;
        right = right * (1.0 - revWet * 0.3) + verb * revWet;
      }

      left = std::tanh(left * p.monitorVol01);
      right = std::tanh(right * p.monitorVol01);

      int iL = static_cast<int>(left * 32767.0);
      int iR = static_cast<int>(right * 32767.0);
      if (iL > 32767) iL = 32767; else if (iL < -32768) iL = -32768;
      if (iR > 32767) iR = 32767; else if (iR < -32768) iR = -32768;
      outStereo[i * 2] = static_cast<int16_t>(iL);
      outStereo[i * 2 + 1] = static_cast<int16_t>(iR);
    }
  }

 private:
  double estimateAutoTuneRatio(const int16_t* inMono, int frames, int key, int scale) {
    int zc = 0;
    double energy = 0;
    for (int i = 1; i < frames; ++i) {
      double a = inMono[i - 1] / 32768.0;
      double b = inMono[i] / 32768.0;
      energy += b * b;
      if ((a < 0 && b >= 0)) ++zc;
    }
    if (energy / frames < 1e-4 || zc < 2) return 1.0;
    double freq = static_cast<double>(zc) * kSampleRate / frames;
    if (freq < 65.0 || freq > 900.0) return 1.0;
    double midi = 69.0 + 12.0 * std::log2(freq / 440.0);

    static constexpr int kMajor[7] = {0, 2, 4, 5, 7, 9, 11};
    static constexpr int kMinor[7] = {0, 2, 3, 5, 7, 8, 10};
    static constexpr int kPenta[5] = {0, 2, 4, 7, 9};

    double bestMidi = std::round(midi);
    if (scale != 0) {
      const int* tbl = (scale == 1) ? kMajor : (scale == 2 ? kMinor : kPenta);
      int cnt = (scale == 3) ? 5 : 7;
      double bestDiff = 100.0;
      int baseOct = static_cast<int>(std::floor(midi / 12.0)) * 12;
      for (int oct = -12; oct <= 12; oct += 12) {
        for (int j = 0; j < cnt; ++j) {
          double cand = baseOct + oct + ((key + tbl[j]) % 12);
          double d = std::abs(cand - midi);
          if (d < bestDiff) {
            bestDiff = d;
            bestMidi = cand;
          }
        }
      }
    }
    double diffSemi = bestMidi - midi;
    if (diffSemi > 4.0) diffSemi = 4.0;
    if (diffSemi < -4.0) diffSemi = -4.0;
    return std::pow(2.0, diffSemi / 12.0);
  }

  double processPitchSample(double x, double ratio) {
    const int N = static_cast<int>(pitchBuf_.size());
    pitchBuf_[pitchWrite_] = x;
    pitchWrite_ = (pitchWrite_ + 1) % N;

    constexpr double kWindow = 1024.0;
    pitchPhase_ += (1.0 - ratio) / kWindow;
    if (pitchPhase_ >= 1.0) pitchPhase_ -= 1.0;
    if (pitchPhase_ < 0.0) pitchPhase_ += 1.0;

    double p1 = pitchPhase_;
    double p2 = p1 + 0.5;
    if (p2 >= 1.0) p2 -= 1.0;

    auto readTap = [&](double ph) {
      double delay = ph * kWindow;
      double idx = pitchWrite_ - 1 - delay;
      while (idx < 0) idx += N;
      int i0 = static_cast<int>(idx) % N;
      int i1 = (i0 + 1) % N;
      double frac = idx - std::floor(idx);
      return pitchBuf_[i0] * (1.0 - frac) + pitchBuf_[i1] * frac;
    };

    double w1 = 0.5 - 0.5 * std::cos(2.0 * kPi * p1);
    double w2 = 0.5 - 0.5 * std::cos(2.0 * kPi * p2);
    return readTap(p1) * w1 + readTap(p2) * w2;
  }

  std::mutex mu_;
  MonitorFxParams params_;
  Biquad hp_, voiceHp_, voiceLp_, notch_[3], deEssHp_, eq_[15];
  double gateEnv_ = 0.0;
  double gateRms_ = 0.0;
  int gateHold_ = 0;
  double noiseFloor_ = 0.0025;
  double voiceEnv_ = 0.0;
  double rnnGain_ = 1.0;
  double deEssEnv_ = 0.0;
  double compEnv_ = 0.0;
  double smoothAutoRatio_ = 1.0;

  std::vector<double> echoL_, echoR_;
  int echoPos_ = 0;
  std::vector<double> comb_[4];
  int combIdx_[4]{};
  double combStore_[4]{};
  std::vector<double> pitchBuf_;
  int pitchWrite_ = 0;
  double pitchPhase_ = 0.0;
};

StudioDspEngine g_dsp;
std::atomic<bool> g_monitorRunning{false};
std::thread g_monitorThread;
std::mutex g_monitorCtrlMu;

void MonitorWorker() {
  WAVEFORMATEX inFmt{};
  inFmt.wFormatTag = WAVE_FORMAT_PCM;
  inFmt.nChannels = 1;
  inFmt.nSamplesPerSec = kSampleRate;
  inFmt.wBitsPerSample = 16;
  inFmt.nBlockAlign = 2;
  inFmt.nAvgBytesPerSec = kSampleRate * 2;

  WAVEFORMATEX outFmt{};
  outFmt.wFormatTag = WAVE_FORMAT_PCM;
  outFmt.nChannels = 2;
  outFmt.nSamplesPerSec = kSampleRate;
  outFmt.wBitsPerSample = 16;
  outFmt.nBlockAlign = 4;
  outFmt.nAvgBytesPerSec = kSampleRate * 4;

  HANDLE hInEvent = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  HWAVEIN hIn = nullptr;
  HWAVEOUT hOut = nullptr;

  if (waveInOpen(&hIn, WAVE_MAPPER, &inFmt, reinterpret_cast<DWORD_PTR>(hInEvent), 0, CALLBACK_EVENT) != MMSYSERR_NOERROR) {
    if (hInEvent) CloseHandle(hInEvent);
    g_monitorRunning = false;
    return;
  }
  if (waveOutOpen(&hOut, WAVE_MAPPER, &outFmt, 0, 0, CALLBACK_NULL) != MMSYSERR_NOERROR) {
    waveInClose(hIn);
    if (hInEvent) CloseHandle(hInEvent);
    g_monitorRunning = false;
    return;
  }

  std::vector<std::vector<int16_t>> inBufs(kNumBufs, std::vector<int16_t>(kBufFrames));
  std::vector<std::vector<int16_t>> outBufs(kNumBufs, std::vector<int16_t>(kBufFrames * 2));
  WAVEHDR inHdrs[kNumBufs]{};
  WAVEHDR outHdrs[kNumBufs]{};

  for (int i = 0; i < kNumBufs; ++i) {
    inHdrs[i].lpData = reinterpret_cast<LPSTR>(inBufs[i].data());
    inHdrs[i].dwBufferLength = kBufFrames * 2;
    waveInPrepareHeader(hIn, &inHdrs[i], sizeof(WAVEHDR));
    waveInAddBuffer(hIn, &inHdrs[i], sizeof(WAVEHDR));

    outHdrs[i].lpData = reinterpret_cast<LPSTR>(outBufs[i].data());
    outHdrs[i].dwBufferLength = kBufFrames * 4;
    waveOutPrepareHeader(hOut, &outHdrs[i], sizeof(WAVEHDR));
  }

  waveInStart(hIn);
  int outIdx = 0;

  while (g_monitorRunning.load()) {
    WaitForSingleObject(hInEvent, 50);
    for (int i = 0; i < kNumBufs && g_monitorRunning.load(); ++i) {
      if (inHdrs[i].dwFlags & WHDR_DONE) {
        g_dsp.processBlock(inBufs[i].data(), outBufs[outIdx].data(), kBufFrames);
        waveOutWrite(hOut, &outHdrs[outIdx], sizeof(WAVEHDR));
        outIdx = (outIdx + 1) % kNumBufs;
        waveInAddBuffer(hIn, &inHdrs[i], sizeof(WAVEHDR));
      }
    }
  }

  waveInStop(hIn);
  waveInReset(hIn);
  waveOutReset(hOut);
  for (int i = 0; i < kNumBufs; ++i) {
    waveInUnprepareHeader(hIn, &inHdrs[i], sizeof(WAVEHDR));
    waveOutUnprepareHeader(hOut, &outHdrs[i], sizeof(WAVEHDR));
  }
  waveInClose(hIn);
  waveOutClose(hOut);
  if (hInEvent) CloseHandle(hInEvent);
}

}  // namespace

extern "C" {

__declspec(dllexport) void __stdcall gmtpc_set_audio_monitoring(
    int enabled, double volume01) {
  std::lock_guard<std::mutex> lk(g_monitorCtrlMu);
  if (enabled != 0) {
    if (!g_monitorRunning.load()) {
      if (g_monitorThread.joinable()) g_monitorThread.join();
      g_monitorRunning = true;
      g_monitorThread = std::thread(MonitorWorker);
    }
  } else {
    g_monitorRunning = false;
    if (g_monitorThread.joinable()) g_monitorThread.join();
  }
}

__declspec(dllexport) void __stdcall gmtpc_update_monitor_fx(
    double micGainDb,
    double micVol01,
    double monitorVol01,
    int highPass,
    int noiseSuppression,
    int antiFeedback,
    int noiseGate,
    double gateThreshDb,
    int deEsser,
    int compressor,
    double compThreshDb,
    double compRatio,
    int autoTune,
    int autoTuneKey,
    int autoTuneScale,
    int autoTuneSpeed,
    int pitchSemitones,
    int pitchCents,
    int echo,
    int echoDelayMs,
    double echoFeedbackPct,
    double echoWetPct,
    int reverb,
    double reverbRoomPct,
    double reverbDampPct,
    double reverbWetPct,
    const double* eq15) {
  MonitorFxParams p;
  p.micGainDb = micGainDb;
  p.micVol01 = micVol01;
  p.monitorVol01 = monitorVol01;
  p.highPass = highPass != 0;
  p.noiseSuppression = noiseSuppression != 0;
  p.antiFeedback = antiFeedback != 0;
  p.noiseGate = noiseGate != 0;
  p.gateThreshDb = gateThreshDb;
  p.deEsser = deEsser != 0;
  p.compressor = compressor != 0;
  p.compThreshDb = compThreshDb;
  p.compRatio = compRatio;
  p.autoTune = autoTune != 0;
  p.autoTuneKey = autoTuneKey;
  p.autoTuneScale = autoTuneScale;
  p.autoTuneSpeed = autoTuneSpeed;
  p.pitchSemitones = pitchSemitones;
  p.pitchCents = pitchCents;
  p.echo = echo != 0;
  p.echoDelayMs = echoDelayMs;
  p.echoFeedbackPct = echoFeedbackPct;
  p.echoWetPct = echoWetPct;
  p.reverb = reverb != 0;
  p.reverbRoomPct = reverbRoomPct;
  p.reverbDampPct = reverbDampPct;
  p.reverbWetPct = reverbWetPct;
  if (eq15) {
    for (int i = 0; i < 15; ++i) p.eq15[i] = eq15[i];
  }
  g_dsp.updateParams(p);
}

__declspec(dllexport) int __stdcall gmtpc_measure_audio_latency_ms() {
  WAVEFORMATEX fmt{};
  fmt.wFormatTag = WAVE_FORMAT_PCM;
  fmt.nChannels = 1;
  fmt.nSamplesPerSec = kSampleRate;
  fmt.wBitsPerSample = 16;
  fmt.nBlockAlign = 2;
  fmt.nAvgBytesPerSec = kSampleRate * 2;

  HWAVEIN hIn = nullptr;
  HWAVEOUT hOut = nullptr;
  if (waveInOpen(&hIn, WAVE_MAPPER, &fmt, 0, 0, CALLBACK_NULL) != MMSYSERR_NOERROR) {
    return -1;
  }
  if (waveOutOpen(&hOut, WAVE_MAPPER, &fmt, 0, 0, CALLBACK_NULL) != MMSYSERR_NOERROR) {
    waveInClose(hIn);
    return -1;
  }

  constexpr int kCapSamples = kSampleRate / 2;  // 500ms
  constexpr int kPulseSamples = (kSampleRate * 25) / 1000;  // 25ms
  std::vector<int16_t> capBuf(kCapSamples, 0);
  std::vector<int16_t> pulseBuf(kPulseSamples, 0);
  for (int i = 0; i < kPulseSamples; ++i) {
    double env = std::sin(kPi * i / kPulseSamples);
    pulseBuf[i] = static_cast<int16_t>(
        std::sin(2.0 * kPi * 1000.0 * i / kSampleRate) * env * 24000.0);
  }

  WAVEHDR inHdr{};
  inHdr.lpData = reinterpret_cast<LPSTR>(capBuf.data());
  inHdr.dwBufferLength = kCapSamples * 2;
  waveInPrepareHeader(hIn, &inHdr, sizeof(WAVEHDR));
  waveInAddBuffer(hIn, &inHdr, sizeof(WAVEHDR));

  WAVEHDR outHdr{};
  outHdr.lpData = reinterpret_cast<LPSTR>(pulseBuf.data());
  outHdr.dwBufferLength = kPulseSamples * 2;
  waveOutPrepareHeader(hOut, &outHdr, sizeof(WAVEHDR));

  waveInStart(hIn);
  waveOutWrite(hOut, &outHdr, sizeof(WAVEHDR));
  Sleep(450);
  waveInStop(hIn);
  waveInReset(hIn);
  waveOutReset(hOut);

  waveInUnprepareHeader(hIn, &inHdr, sizeof(WAVEHDR));
  waveOutUnprepareHeader(hOut, &outHdr, sizeof(WAVEHDR));
  waveInClose(hIn);
  waveOutClose(hOut);

  // Cross-correlate against 1kHz pulse envelope to find peak delay
  int bestIdx = -1;
  double bestScore = 0.0;
  for (int offset = 0; offset + kPulseSamples < kCapSamples; offset += 24) {
    double score = 0.0;
    for (int j = 0; j < kPulseSamples; j += 4) {
      score += (capBuf[offset + j] / 32768.0) * (pulseBuf[j] / 32768.0);
    }
    double absScore = std::abs(score);
    if (absScore > bestScore) {
      bestScore = absScore;
      bestIdx = offset;
    }
  }
  if (bestIdx < 0 || bestScore < 0.8) return -1;
  return (bestIdx * 1000) / kSampleRate;
}

}  // extern "C"
