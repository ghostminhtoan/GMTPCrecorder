#include <windows.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <endpointvolume.h>
#include <functiondiscoverykeys_devpkey.h>

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <string>
#include <thread>

#pragma comment(lib, "ole32.lib")

namespace {

std::atomic<bool> g_running{false};
std::thread g_thread;
std::wstring g_deviceFilter;
std::wstring g_wavPath;
float g_volume = 1.0f;

struct WavHeader {
  char riff[4] = {'R', 'I', 'F', 'F'};
  uint32_t fileSize = 0;
  char wave[4] = {'W', 'A', 'V', 'E'};
  char fmt[4] = {'f', 'm', 't', ' '};
  uint32_t fmtSize = 16;
  uint16_t audioFormat = 1;  // PCM
  uint16_t channels = 2;
  uint32_t sampleRate = 48000;
  uint32_t byteRate = 48000 * 2 * 2;
  uint16_t blockAlign = 4;
  uint16_t bitsPerSample = 16;
  char data[4] = {'d', 'a', 't', 'a'};
  uint32_t dataSize = 0;
};

IMMDevice* FindRenderDevice(IMMDeviceEnumerator* enumerator,
                            const std::wstring& filter) {
  IMMDevice* device = nullptr;
  if (!filter.empty() && filter != L"default") {
    IMMDeviceCollection* col = nullptr;
    if (SUCCEEDED(enumerator->EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE,
                                                 &col)) &&
        col) {
      UINT count = 0;
      col->GetCount(&count);
      for (UINT i = 0; i < count; ++i) {
        IMMDevice* cand = nullptr;
        if (SUCCEEDED(col->Item(i, &cand)) && cand) {
          IPropertyStore* props = nullptr;
          if (SUCCEEDED(cand->OpenPropertyStore(STGM_READ, &props)) && props) {
            PROPVARIANT varName;
            PropVariantInit(&varName);
            if (SUCCEEDED(props->GetValue(PKEY_Device_FriendlyName, &varName)) &&
                varName.vt == VT_LPWSTR && varName.pwszVal) {
              std::wstring friendly(varName.pwszVal);
              if (friendly.find(filter) != std::wstring::npos ||
                  filter.find(friendly) != std::wstring::npos) {
                device = cand;
                cand = nullptr;
              }
            }
            PropVariantClear(&varName);
            props->Release();
          }
          if (cand) cand->Release();
          if (device) break;
        }
      }
      col->Release();
    }
  }
  if (!device) {
    enumerator->GetDefaultAudioEndpoint(eRender, eConsole, &device);
  }
  return device;
}

void LoopbackWorker() {
  CoInitializeEx(nullptr, COINIT_MULTITHREADED);

  IMMDeviceEnumerator* enumerator = nullptr;
  if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                              __uuidof(IMMDeviceEnumerator),
                              reinterpret_cast<void**>(&enumerator))) ||
      !enumerator) {
    CoUninitialize();
    return;
  }

  IMMDevice* device = FindRenderDevice(enumerator, g_deviceFilter);
  if (!device) {
    enumerator->Release();
    CoUninitialize();
    return;
  }

  IAudioClient* audioClient = nullptr;
  if (FAILED(device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr,
                              reinterpret_cast<void**>(&audioClient))) ||
      !audioClient) {
    device->Release();
    enumerator->Release();
    CoUninitialize();
    return;
  }

  WAVEFORMATEX* pwfx = nullptr;
  if (FAILED(audioClient->GetMixFormat(&pwfx)) || !pwfx) {
    audioClient->Release();
    device->Release();
    enumerator->Release();
    CoUninitialize();
    return;
  }

  const REFERENCE_TIME hnsRequestedDuration = 10000000;  // 1 sec
  if (FAILED(audioClient->Initialize(
          AUDCLNT_SHAREMODE_SHARED, AUDCLNT_STREAMFLAGS_LOOPBACK,
          hnsRequestedDuration, 0, pwfx, nullptr))) {
    CoTaskMemFree(pwfx);
    audioClient->Release();
    device->Release();
    enumerator->Release();
    CoUninitialize();
    return;
  }

  IAudioCaptureClient* captureClient = nullptr;
  if (FAILED(audioClient->GetService(__uuidof(IAudioCaptureClient),
                                     reinterpret_cast<void**>(&captureClient))) ||
      !captureClient) {
    CoTaskMemFree(pwfx);
    audioClient->Release();
    device->Release();
    enumerator->Release();
    CoUninitialize();
    return;
  }

  FILE* fp = nullptr;
  _wfopen_s(&fp, g_wavPath.c_str(), L"wb");
  if (!fp) {
    captureClient->Release();
    CoTaskMemFree(pwfx);
    audioClient->Release();
    device->Release();
    enumerator->Release();
    CoUninitialize();
    return;
  }

  WavHeader hdr;
  hdr.channels = pwfx->nChannels > 0 ? pwfx->nChannels : 2;
  hdr.sampleRate = pwfx->nSamplesPerSec > 0 ? pwfx->nSamplesPerSec : 48000;
  hdr.bitsPerSample = 16;
  hdr.blockAlign = hdr.channels * 2;
  hdr.byteRate = hdr.sampleRate * hdr.blockAlign;
  fwrite(&hdr, sizeof(hdr), 1, fp);

  const bool isFloat =
      (pwfx->wFormatTag == WAVE_FORMAT_IEEE_FLOAT) ||
      (pwfx->wFormatTag == WAVE_FORMAT_EXTENSIBLE &&
       reinterpret_cast<WAVEFORMATEXTENSIBLE*>(pwfx)->SubFormat ==
           KSDATAFORMAT_SUBTYPE_IEEE_FLOAT);

  uint32_t totalDataBytes = 0;
  audioClient->Start();

  while (g_running.load()) {
    Sleep(10);
    UINT32 packetLength = 0;
    while (SUCCEEDED(captureClient->GetNextPacketSize(&packetLength)) &&
           packetLength > 0) {
      BYTE* pData = nullptr;
      UINT32 numFrames = 0;
      DWORD flags = 0;
      if (FAILED(captureClient->GetBuffer(&pData, &numFrames, &flags, nullptr,
                                          nullptr))) {
        break;
      }

      const UINT32 totalSamples = numFrames * hdr.channels;
      if (flags & AUDCLNT_BUFFERFLAGS_SILENT) {
        for (UINT32 i = 0; i < totalSamples; ++i) {
          int16_t zero = 0;
          fwrite(&zero, sizeof(int16_t), 1, fp);
        }
      } else if (isFloat) {
        const float* fData = reinterpret_cast<const float*>(pData);
        for (UINT32 i = 0; i < totalSamples; ++i) {
          float s = fData[i] * g_volume;
          if (s > 1.0f) s = 1.0f;
          if (s < -1.0f) s = -1.0f;
          int16_t pcm = static_cast<int16_t>(s * 32767.0f);
          fwrite(&pcm, sizeof(int16_t), 1, fp);
        }
      } else {
        const int16_t* iData = reinterpret_cast<const int16_t*>(pData);
        for (UINT32 i = 0; i < totalSamples; ++i) {
          float s = (iData[i] / 32768.0f) * g_volume;
          if (s > 1.0f) s = 1.0f;
          if (s < -1.0f) s = -1.0f;
          int16_t pcm = static_cast<int16_t>(s * 32767.0f);
          fwrite(&pcm, sizeof(int16_t), 1, fp);
        }
      }

      totalDataBytes += totalSamples * sizeof(int16_t);
      captureClient->ReleaseBuffer(numFrames);
    }
  }

  audioClient->Stop();

  hdr.dataSize = totalDataBytes;
  hdr.fileSize = sizeof(WavHeader) - 8 + totalDataBytes;
  fseek(fp, 0, SEEK_SET);
  fwrite(&hdr, sizeof(hdr), 1, fp);
  fclose(fp);

  captureClient->Release();
  CoTaskMemFree(pwfx);
  audioClient->Release();
  device->Release();
  enumerator->Release();
  CoUninitialize();
}

float ReadEndpointPeak(EDataFlow flow) {
  HRESULT hr = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  const bool needUninit = (hr == S_OK || hr == S_FALSE);

  float peak = 0.0f;
  IMMDeviceEnumerator* enumerator = nullptr;
  if (SUCCEEDED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
                                 __uuidof(IMMDeviceEnumerator),
                                 reinterpret_cast<void**>(&enumerator))) &&
      enumerator) {
    IMMDevice* device = nullptr;
    if (SUCCEEDED(enumerator->GetDefaultAudioEndpoint(flow, eConsole, &device)) &&
        device) {
      IAudioMeterInformation* meter = nullptr;
      if (SUCCEEDED(device->Activate(__uuidof(IAudioMeterInformation),
                                     CLSCTX_ALL, nullptr,
                                     reinterpret_cast<void**>(&meter))) &&
          meter) {
        meter->GetPeakValue(&peak);
        meter->Release();
      }
      device->Release();
    }
    enumerator->Release();
  }

  if (needUninit) CoUninitialize();
  return peak;
}

}  // namespace

extern "C" {

__declspec(dllexport) int gmtpc_start_loopback(const wchar_t* deviceName,
                                               const wchar_t* wavPath,
                                               float volume) {
  if (g_running.load()) return 0;
  g_deviceFilter = deviceName ? deviceName : L"";
  g_wavPath = wavPath ? wavPath : L"";
  g_volume = volume;
  if (g_wavPath.empty()) return 0;

  g_running.store(true);
  g_thread = std::thread(LoopbackWorker);
  return 1;
}

__declspec(dllexport) void gmtpc_stop_loopback() {
  if (!g_running.load()) return;
  g_running.store(false);
  if (g_thread.joinable()) {
    g_thread.join();
  }
}

__declspec(dllexport) float gmtpc_get_speaker_peak() {
  return ReadEndpointPeak(eRender);
}

__declspec(dllexport) float gmtpc_get_mic_peak() {
  return ReadEndpointPeak(eCapture);
}

}  // extern "C"
