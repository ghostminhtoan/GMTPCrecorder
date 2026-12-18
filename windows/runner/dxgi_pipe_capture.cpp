#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <atomic>
#include <chrono>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")

namespace {

std::atomic<bool> g_dxgiRunning{false};
std::thread g_dxgiThread;
std::mutex g_dxgiCtrlMu;
HANDLE g_hPipe = INVALID_HANDLE_VALUE;

struct DxgiDupState {
  ID3D11Device* dev = nullptr;
  ID3D11DeviceContext* ctx = nullptr;
  IDXGIOutputDuplication* dup = nullptr;
  ID3D11Texture2D* staging = nullptr;
  int capW = 0;
  int capH = 0;

  void releaseDup() {
    if (staging) { staging->Release(); staging = nullptr; }
    if (dup) { dup->Release(); dup = nullptr; }
    capW = capH = 0;
  }

  void releaseAll() {
    releaseDup();
    if (ctx) { ctx->Release(); ctx = nullptr; }
    if (dev) { dev->Release(); dev = nullptr; }
  }

  bool initDevice() {
    if (dev && ctx) return true;
    D3D_FEATURE_LEVEL fl{};
    UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    HRESULT hr = D3D11CreateDevice(
        nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, flags,
        nullptr, 0, D3D11_SDK_VERSION, &dev, &fl, &ctx);
    return SUCCEEDED(hr) && dev && ctx;
  }

  bool initDup() {
    releaseDup();
    if (!initDevice()) return false;
    IDXGIDevice* dxgiDev = nullptr;
    if (FAILED(dev->QueryInterface(__uuidof(IDXGIDevice), reinterpret_cast<void**>(&dxgiDev)))) {
      return false;
    }
    IDXGIAdapter* adapter = nullptr;
    HRESULT hr = dxgiDev->GetParent(__uuidof(IDXGIAdapter), reinterpret_cast<void**>(&adapter));
    dxgiDev->Release();
    if (FAILED(hr) || !adapter) return false;

    IDXGIOutput* out = nullptr;
    hr = adapter->EnumOutputs(0, &out);
    adapter->Release();
    if (FAILED(hr) || !out) return false;

    IDXGIOutput1* out1 = nullptr;
    hr = out->QueryInterface(__uuidof(IDXGIOutput1), reinterpret_cast<void**>(&out1));
    out->Release();
    if (FAILED(hr) || !out1) return false;

    hr = out1->DuplicateOutput(dev, &dup);
    out1->Release();
    if (FAILED(hr) || !dup) return false;

    DXGI_OUTDUPL_DESC ddesc{};
    dup->GetDesc(&ddesc);
    capW = static_cast<int>(ddesc.ModeDesc.Width);
    capH = static_cast<int>(ddesc.ModeDesc.Height);

    D3D11_TEXTURE2D_DESC tdesc{};
    tdesc.Width = static_cast<UINT>(capW);
    tdesc.Height = static_cast<UINT>(capH);
    tdesc.MipLevels = 1;
    tdesc.ArraySize = 1;
    tdesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    tdesc.SampleDesc.Count = 1;
    tdesc.Usage = D3D11_USAGE_STAGING;
    tdesc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    hr = dev->CreateTexture2D(&tdesc, nullptr, &staging);
    if (FAILED(hr) || !staging) {
      releaseDup();
      return false;
    }
    return true;
  }
};

void ScaleLetterboxBgra(const uint8_t* src, int srcW, int srcH, int srcPitch,
                        uint8_t* dst, int dstW, int dstH) {
  if (srcW == dstW && srcH == dstH) {
    const int rowBytes = dstW * 4;
    if (srcPitch == rowBytes) {
      std::memcpy(dst, src, static_cast<size_t>(rowBytes) * dstH);
    } else {
      for (int y = 0; y < dstH; ++y) {
        std::memcpy(dst + static_cast<size_t>(y) * rowBytes,
                    src + static_cast<size_t>(y) * srcPitch, rowBytes);
      }
    }
    return;
  }

  std::memset(dst, 0, static_cast<size_t>(dstW) * dstH * 4);
  double scaleX = static_cast<double>(dstW) / srcW;
  double scaleY = static_cast<double>(dstH) / srcH;
  double scale = scaleX < scaleY ? scaleX : scaleY;
  int scaledW = static_cast<int>(srcW * scale);
  int scaledH = static_cast<int>(srcH * scale);
  if (scaledW < 1) scaledW = 1;
  if (scaledH < 1) scaledH = 1;
  int offX = (dstW - scaledW) / 2;
  int offY = (dstH - scaledH) / 2;

  std::vector<int> xMap(scaledW);
  for (int x = 0; x < scaledW; ++x) {
    int sx = (x * srcW) / scaledW;
    if (sx >= srcW) sx = srcW - 1;
    xMap[x] = sx * 4;
  }

  for (int y = 0; y < scaledH; ++y) {
    int sy = (y * srcH) / scaledH;
    if (sy >= srcH) sy = srcH - 1;
    const uint8_t* sRow = src + static_cast<size_t>(sy) * srcPitch;
    uint8_t* dRow = dst + (static_cast<size_t>(y + offY) * dstW + offX) * 4;
    for (int x = 0; x < scaledW; ++x) {
      const uint32_t px = *reinterpret_cast<const uint32_t*>(sRow + xMap[x]);
      *reinterpret_cast<uint32_t*>(dRow + x * 4) = px;
    }
  }
}

void DrawSimpleCursorOnBgra(uint8_t* dst, int dstW, int dstH, int srcW, int srcH) {
  CURSORINFO ci{};
  ci.cbSize = sizeof(ci);
  if (!GetCursorInfo(&ci) || !(ci.flags & CURSOR_SHOWING)) return;

  int cx = ci.ptScreenPos.x;
  int cy = ci.ptScreenPos.y;
  if (srcW > 0 && srcH > 0 && (srcW != dstW || srcH != dstH)) {
    double scaleX = static_cast<double>(dstW) / srcW;
    double scaleY = static_cast<double>(dstH) / srcH;
    double scale = scaleX < scaleY ? scaleX : scaleY;
    int offX = (dstW - static_cast<int>(srcW * scale)) / 2;
    int offY = (dstH - static_cast<int>(srcH * scale)) / 2;
    cx = static_cast<int>(cx * scale) + offX;
    cy = static_cast<int>(cy * scale) + offY;
  }

  // Draw crisp 14px white-filled black-bordered arrow pointer
  for (int dy = 0; dy < 14; ++dy) {
    int py = cy + dy;
    if (py < 0 || py >= dstH) continue;
    int width = dy < 10 ? (dy + 1) : (14 - dy);
    for (int dx = 0; dx < width; ++dx) {
      int px = cx + dx;
      if (px < 0 || px >= dstW) continue;
      bool border = (dx == 0 || dx == width - 1 || dy == 0 || dy == 13);
      uint8_t* p = dst + (static_cast<size_t>(py) * dstW + px) * 4;
      if (border) {
        p[0] = 0; p[1] = 0; p[2] = 0; p[3] = 255;
      } else {
        p[0] = 255; p[1] = 255; p[2] = 255; p[3] = 255;
      }
    }
  }
}

void DxgiCaptureWorker(HANDLE hPipe, int targetW, int targetH, int fps, bool drawMouse) {
  BOOL connected = ConnectNamedPipe(hPipe, nullptr);
  if (!connected && GetLastError() != ERROR_PIPE_CONNECTED) {
    CloseHandle(hPipe);
    return;
  }

  DxgiDupState st;
  st.initDup();

  const size_t frameBytes = static_cast<size_t>(targetW) * targetH * 4;
  std::vector<uint8_t> outFrame(frameBytes, 0);
  // Black initial frame until first desktop frame arrives
  for (size_t i = 3; i < frameBytes; i += 4) outFrame[i] = 255;

  const auto frameDur = std::chrono::microseconds(1000000 / (fps > 0 ? fps : 60));
  auto nextTick = std::chrono::steady_clock::now();
  auto lastReinitTry = std::chrono::steady_clock::now() - std::chrono::seconds(1);

  while (g_dxgiRunning.load()) {
    if (!st.dup) {
      auto now = std::chrono::steady_clock::now();
      if (now - lastReinitTry >= std::chrono::milliseconds(150)) {
        lastReinitTry = now;
        st.initDup();
      }
    }

    if (st.dup && st.staging) {
      IDXGIResource* desktopRes = nullptr;
      DXGI_OUTDUPL_FRAME_INFO fi{};
      HRESULT hr = st.dup->AcquireNextFrame(4, &fi, &desktopRes);
      if (hr == S_OK && desktopRes) {
        ID3D11Texture2D* tex = nullptr;
        if (SUCCEEDED(desktopRes->QueryInterface(__uuidof(ID3D11Texture2D),
                                                 reinterpret_cast<void**>(&tex))) && tex) {
          st.ctx->CopyResource(st.staging, tex);
          D3D11_MAPPED_SUBRESOURCE mapped{};
          if (SUCCEEDED(st.ctx->Map(st.staging, 0, D3D11_MAP_READ, 0, &mapped))) {
            ScaleLetterboxBgra(static_cast<const uint8_t*>(mapped.pData),
                               st.capW, st.capH, static_cast<int>(mapped.RowPitch),
                               outFrame.data(), targetW, targetH);
            if (drawMouse) {
              DrawSimpleCursorOnBgra(outFrame.data(), targetW, targetH, st.capW, st.capH);
            }
            st.ctx->Unmap(st.staging, 0);
          }
          tex->Release();
        }
        desktopRes->Release();
        st.dup->ReleaseFrame();
      } else if (hr == DXGI_ERROR_ACCESS_LOST || hr == DXGI_ERROR_INVALID_CALL) {
        if (desktopRes) desktopRes->Release();
        st.releaseDup();
      } else if (desktopRes) {
        desktopRes->Release();
      }
    }

    DWORD written = 0;
    if (!WriteFile(hPipe, outFrame.data(), static_cast<DWORD>(outFrame.size()), &written, nullptr) ||
        written != outFrame.size()) {
      break;
    }

    nextTick += frameDur;
    auto now = std::chrono::steady_clock::now();
    if (nextTick > now) {
      std::this_thread::sleep_until(nextTick);
    } else if (now - nextTick > std::chrono::milliseconds(200)) {
      nextTick = now;
    }
  }

  st.releaseAll();
  FlushFileBuffers(hPipe);
  DisconnectNamedPipe(hPipe);
  CloseHandle(hPipe);
}

}  // namespace

extern "C" {

__declspec(dllexport) int __stdcall gmtpc_start_dxgi_pipe(
    const char* pipeNameUtf8, int targetW, int targetH, int fps, int drawMouse) {
  if (!pipeNameUtf8 || targetW <= 0 || targetH <= 0) return 0;

  std::lock_guard<std::mutex> lk(g_dxgiCtrlMu);
  g_dxgiRunning = false;
  if (g_dxgiThread.joinable()) g_dxgiThread.join();

  int wlen = MultiByteToWideChar(CP_UTF8, 0, pipeNameUtf8, -1, nullptr, 0);
  if (wlen <= 1) return 0;
  std::wstring wideName(static_cast<size_t>(wlen - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, pipeNameUtf8, -1, &wideName[0], wlen);

  DWORD bufSz = static_cast<DWORD>(targetW) * targetH * 4 * 2;
  HANDLE hPipe = CreateNamedPipeW(
      wideName.c_str(),
      PIPE_ACCESS_OUTBOUND,
      PIPE_TYPE_BYTE | PIPE_WAIT,
      1,
      bufSz,
      bufSz,
      0,
      nullptr);
  if (hPipe == INVALID_HANDLE_VALUE) return 0;

  g_hPipe = hPipe;
  g_dxgiRunning = true;
  g_dxgiThread = std::thread(DxgiCaptureWorker, hPipe, targetW, targetH, fps, drawMouse != 0);
  return 1;
}

__declspec(dllexport) void __stdcall gmtpc_stop_dxgi_pipe() {
  std::lock_guard<std::mutex> lk(g_dxgiCtrlMu);
  g_dxgiRunning = false;
  if (g_dxgiThread.joinable()) {
    CancelSynchronousIo(g_dxgiThread.native_handle());
    g_dxgiThread.join();
  }
  g_hPipe = INVALID_HANDLE_VALUE;
}

}  // extern "C"
