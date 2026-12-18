#include <windows.h>
#include <commctrl.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <mferror.h>

#include <atomic>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace {

// ============================================================================
// 1. Desktop Region Selector (Full Virtual Screen)
// ============================================================================
struct RegionState {
  bool dragging = false;
  bool confirmed = false;
  bool cancelled = false;
  POINT start{};
  POINT current{};
  int vx = 0;
  int vy = 0;
};

static RegionState* g_region = nullptr;

static RECT NormalizeRect(POINT a, POINT b) {
  RECT r{};
  r.left = (a.x < b.x) ? a.x : b.x;
  r.right = (a.x > b.x) ? a.x : b.x;
  r.top = (a.y < b.y) ? a.y : b.y;
  r.bottom = (a.y > b.y) ? a.y : b.y;
  return r;
}

static LRESULT CALLBACK RegionWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_LBUTTONDOWN:
      if (g_region) {
        g_region->dragging = true;
        g_region->start.x = static_cast<short>(LOWORD(lp));
        g_region->start.y = static_cast<short>(HIWORD(lp));
        g_region->current = g_region->start;
        SetCapture(hwnd);
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_MOUSEMOVE:
      if (g_region && g_region->dragging) {
        g_region->current.x = static_cast<short>(LOWORD(lp));
        g_region->current.y = static_cast<short>(HIWORD(lp));
        InvalidateRect(hwnd, nullptr, FALSE);
      }
      return 0;
    case WM_LBUTTONUP:
      if (g_region && g_region->dragging) {
        g_region->dragging = false;
        ReleaseCapture();
        g_region->current.x = static_cast<short>(LOWORD(lp));
        g_region->current.y = static_cast<short>(HIWORD(lp));
        RECT r = NormalizeRect(g_region->start, g_region->current);
        if ((r.right - r.left) >= 16 && (r.bottom - r.top) >= 16) {
          g_region->confirmed = true;
          DestroyWindow(hwnd);
        } else {
          InvalidateRect(hwnd, nullptr, FALSE);
        }
      }
      return 0;
    case WM_RBUTTONDOWN:
      if (g_region) {
        g_region->cancelled = true;
        DestroyWindow(hwnd);
      }
      return 0;
    case WM_KEYDOWN:
      if (wp == VK_ESCAPE && g_region) {
        g_region->cancelled = true;
        DestroyWindow(hwnd);
      }
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT client{};
      GetClientRect(hwnd, &client);

      HDC memDc = CreateCompatibleDC(hdc);
      HBITMAP memBmp = CreateCompatibleBitmap(hdc, client.right, client.bottom);
      HGDIOBJ oldBmp = SelectObject(memDc, memBmp);

      HBRUSH bgBrush = CreateSolidBrush(RGB(10, 14, 24));
      FillRect(memDc, &client, bgBrush);
      DeleteObject(bgBrush);

      if (g_region && (g_region->dragging || g_region->confirmed)) {
        RECT r = NormalizeRect(g_region->start, g_region->current);
        HBRUSH selBrush = CreateSolidBrush(RGB(0, 60, 80));
        FillRect(memDc, &r, selBrush);
        DeleteObject(selBrush);

        HPEN pen = CreatePen(PS_SOLID, 2, RGB(0, 240, 255));
        HGDIOBJ oldPen = SelectObject(memDc, pen);
        HGDIOBJ oldBr = SelectObject(memDc, GetStockObject(NULL_BRUSH));
        Rectangle(memDc, r.left, r.top, r.right, r.bottom);
        SelectObject(memDc, oldBr);
        SelectObject(memDc, oldPen);
        DeleteObject(pen);
      }

      BitBlt(hdc, 0, 0, client.right, client.bottom, memDc, 0, 0, SRCCOPY);
      SelectObject(memDc, oldBmp);
      DeleteObject(memBmp);
      DeleteDC(memDc);
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_DESTROY:
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

// ============================================================================
// 2. Desktop Webcam Live Overlay (Media Foundation + SetWindowRgn)
// ============================================================================
static std::atomic<bool> g_camRunning{false};
static std::atomic<int> g_camShape{0};   // 0=Rounded, 1=Circle, 2=Rect
static std::atomic<int> g_camMirror{1};  // 1=Mirror, 0=Normal
static std::atomic<int> g_camSize{240};
static HWND g_camHwnd = nullptr;
static std::thread g_camThread;

static std::mutex g_frameMutex;
static std::vector<uint8_t> g_frameBuf;
static int g_frameW = 0;
static int g_frameH = 0;

static void ApplyWebcamRegion(HWND hwnd, int size, int shape) {
  if (!hwnd) return;
  HRGN rgn = nullptr;
  if (shape == 0) {
    rgn = CreateRoundRectRgn(0, 0, size + 1, size + 1, 28, 28);
  } else if (shape == 1) {
    rgn = CreateEllipticRgn(0, 0, size + 1, size + 1);
  } else {
    rgn = CreateRectRgn(0, 0, size + 1, size + 1);
  }
  SetWindowRgn(hwnd, rgn, TRUE);
}

extern "C" {
__declspec(dllexport) void __stdcall gmtpc_webcam_set_shape(int shape, int mirror);
__declspec(dllexport) void __stdcall gmtpc_webcam_hide();
}

static LRESULT CALLBACK WebcamWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_NCRBUTTONUP:
    case WM_RBUTTONUP: {
      POINT pt{};
      GetCursorPos(&pt);
      SetForegroundWindow(hwnd);
      HMENU menu = CreatePopupMenu();
      AppendMenuW(menu, MF_STRING | (g_camShape == 0 ? MF_CHECKED : 0), 1,
                  L"Rounded");
      AppendMenuW(menu, MF_STRING | (g_camShape == 1 ? MF_CHECKED : 0), 2,
                  L"Circle");
      AppendMenuW(menu, MF_STRING | (g_camShape == 2 ? MF_CHECKED : 0), 3,
                  L"Rect");
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
      AppendMenuW(menu, MF_STRING | (g_camMirror ? MF_CHECKED : 0), 4,
                  L"Mirror Horizontal");
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
      AppendMenuW(menu, MF_STRING, 5, L"Hide Webcam");
      int cmd = TrackPopupMenu(
          menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY, pt.x, pt.y, 0,
          hwnd, nullptr);
      PostMessageW(hwnd, WM_NULL, 0, 0);
      DestroyMenu(menu);
      if (cmd == 1) gmtpc_webcam_set_shape(0, g_camMirror ? 1 : 0);
      else if (cmd == 2) gmtpc_webcam_set_shape(1, g_camMirror ? 1 : 0);
      else if (cmd == 3) gmtpc_webcam_set_shape(2, g_camMirror ? 1 : 0);
      else if (cmd == 4) gmtpc_webcam_set_shape(g_camShape, g_camMirror ? 0 : 1);
      else if (cmd == 5) {
        g_camRunning = false;
        PostMessageW(hwnd, WM_CLOSE, 0, 0);
      }
      return 0;
    }
    case WM_NCHITTEST:
      return HTCAPTION;
    case WM_APP + 1:
      ApplyWebcamRegion(hwnd, g_camSize.load(), g_camShape.load());
      InvalidateRect(hwnd, nullptr, FALSE);
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT rc{};
      GetClientRect(hwnd, &rc);
      int winW = rc.right - rc.left;
      int winH = rc.bottom - rc.top;

      std::lock_guard<std::mutex> lock(g_frameMutex);
      if (!g_frameBuf.empty() && g_frameW > 0 && g_frameH > 0) {
        BITMAPINFO bmi{};
        bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bmi.bmiHeader.biWidth = g_frameW;
        bmi.bmiHeader.biHeight = -g_frameH;  // top-down
        bmi.bmiHeader.biPlanes = 1;
        bmi.bmiHeader.biBitCount = 32;
        bmi.bmiHeader.biCompression = BI_RGB;

        SetStretchBltMode(hdc, HALFTONE);
        if (g_camMirror.load() != 0) {
          StretchDIBits(hdc, winW - 1, 0, -winW, winH, 0, 0, g_frameW, g_frameH,
                        g_frameBuf.data(), &bmi, DIB_RGB_COLORS, SRCCOPY);
        } else {
          StretchDIBits(hdc, 0, 0, winW, winH, 0, 0, g_frameW, g_frameH,
                        g_frameBuf.data(), &bmi, DIB_RGB_COLORS, SRCCOPY);
        }
      } else {
        HBRUSH br = CreateSolidBrush(RGB(13, 19, 34));
        FillRect(hdc, &rc, br);
        DeleteObject(br);
      }
      EndPaint(hwnd, &ps);
      return 0;
    }
    case WM_DESTROY:
      g_camRunning = false;
      PostQuitMessage(0);
      return 0;
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

static void CaptureWebcamLoop() {
  CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
  MFStartup(MF_VERSION);

  IMFAttributes* pConfig = nullptr;
  IMFActivate** ppDevices = nullptr;
  UINT32 count = 0;
  IMFMediaSource* pSource = nullptr;
  IMFSourceReader* pReader = nullptr;
  IMFAttributes* pReaderAttr = nullptr;

  if (SUCCEEDED(MFCreateAttributes(&pConfig, 1))) {
    pConfig->SetGUID(MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE,
                     MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE_VIDCAP_GUID);
    if (SUCCEEDED(MFEnumDeviceSources(pConfig, &ppDevices, &count)) && count > 0) {
      ppDevices[0]->ActivateObject(IID_PPV_ARGS(&pSource));
    }
  }

  if (pSource && SUCCEEDED(MFCreateAttributes(&pReaderAttr, 1))) {
    pReaderAttr->SetUINT32(MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, TRUE);
    if (SUCCEEDED(MFCreateSourceReaderFromMediaSource(pSource, pReaderAttr, &pReader))) {
      IMFMediaType* pType = nullptr;
      if (SUCCEEDED(MFCreateMediaType(&pType))) {
        pType->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
        pType->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_RGB32);
        pReader->SetCurrentMediaType(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), nullptr, pType);
        pType->Release();
      }

      IMFMediaType* pActual = nullptr;
      UINT32 w = 640, h = 480;
      if (SUCCEEDED(pReader->GetCurrentMediaType(
              static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), &pActual))) {
        MFGetAttributeSize(pActual, MF_MT_FRAME_SIZE, &w, &h);
        pActual->Release();
      }

      while (g_camRunning.load()) {
        DWORD streamIndex = 0, flags = 0;
        LONGLONG ts = 0;
        IMFSample* pSample = nullptr;
        HRESULT hr = pReader->ReadSample(
            static_cast<DWORD>(MF_SOURCE_READER_FIRST_VIDEO_STREAM), 0,
            &streamIndex, &flags, &ts, &pSample);
        if (FAILED(hr)) break;
        if (pSample) {
          IMFMediaBuffer* pBuffer = nullptr;
          if (SUCCEEDED(pSample->ConvertToContiguousBuffer(&pBuffer))) {
            BYTE* pData = nullptr;
            DWORD maxLen = 0, curLen = 0;
            if (SUCCEEDED(pBuffer->Lock(&pData, &maxLen, &curLen)) && curLen > 0) {
              {
                std::lock_guard<std::mutex> lock(g_frameMutex);
                g_frameW = static_cast<int>(w);
                g_frameH = static_cast<int>(h);
                g_frameBuf.assign(pData, pData + curLen);
              }
              if (g_camHwnd) {
                InvalidateRect(g_camHwnd, nullptr, FALSE);
              }
              pBuffer->Unlock();
            }
            pBuffer->Release();
          }
          pSample->Release();
        }
        Sleep(16);
      }
    }
  }

  if (pReader) pReader->Release();
  if (pReaderAttr) pReaderAttr->Release();
  if (pSource) pSource->Release();
  if (ppDevices) {
    for (UINT32 i = 0; i < count; ++i) ppDevices[i]->Release();
    CoTaskMemFree(ppDevices);
  }
  if (pConfig) pConfig->Release();

  MFShutdown();
  CoUninitialize();
}

static void WebcamWindowThread() {
  HINSTANCE hInst = GetModuleHandleW(nullptr);
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = WebcamWndProc;
  wc.hInstance = hInst;
  wc.hCursor = LoadCursor(nullptr, IDC_SIZEALL);
  wc.lpszClassName = L"GMTPC_WebcamOverlayClass";
  RegisterClassExW(&wc);

  int size = g_camSize.load();
  int screenW = GetSystemMetrics(SM_CXSCREEN);
  int posX = screenW - size - 40;
  int posY = 80;

  g_camHwnd = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW,
      wc.lpszClassName, L"GMTPC Webcam",
      WS_POPUP | WS_VISIBLE,
      posX, posY, size, size,
      nullptr, nullptr, hInst, nullptr);

  if (g_camHwnd) {
    ApplyWebcamRegion(g_camHwnd, size, g_camShape.load());
    std::thread capThread(CaptureWebcamLoop);

    MSG msg{};
    while (g_camRunning.load() && GetMessageW(&msg, nullptr, 0, 0) > 0) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
    g_camRunning = false;
    if (capThread.joinable()) capThread.join();
    if (IsWindow(g_camHwnd)) DestroyWindow(g_camHwnd);
    g_camHwnd = nullptr;
  }
  UnregisterClassW(wc.lpszClassName, hInst);
}

}  // namespace

extern "C" {

__declspec(dllexport) int __stdcall gmtpc_select_region(
    int* out_x, int* out_y, int* out_w, int* out_h) {
  if (!out_x || !out_y || !out_w || !out_h) return 0;

  RegionState state{};
  state.vx = GetSystemMetrics(SM_XVIRTUALSCREEN);
  state.vy = GetSystemMetrics(SM_YVIRTUALSCREEN);
  int vw = GetSystemMetrics(SM_CXVIRTUALSCREEN);
  int vh = GetSystemMetrics(SM_CYVIRTUALSCREEN);
  g_region = &state;

  HINSTANCE hInst = GetModuleHandleW(nullptr);
  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = RegionWndProc;
  wc.hInstance = hInst;
  wc.hCursor = LoadCursor(nullptr, IDC_CROSS);
  wc.lpszClassName = L"GMTPC_RegionSelectorClass";
  RegisterClassExW(&wc);

  HWND hwnd = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_LAYERED | WS_EX_TOOLWINDOW,
      wc.lpszClassName, L"Select Region",
      WS_POPUP | WS_VISIBLE,
      state.vx, state.vy, vw, vh,
      nullptr, nullptr, hInst, nullptr);

  if (hwnd) {
    SetLayeredWindowAttributes(hwnd, 0, 150, LWA_ALPHA);
    SetForegroundWindow(hwnd);
    MSG msg{};
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
      TranslateMessage(&msg);
      DispatchMessageW(&msg);
    }
  }

  UnregisterClassW(wc.lpszClassName, hInst);
  g_region = nullptr;

  if (state.confirmed && !state.cancelled) {
    RECT r = NormalizeRect(state.start, state.current);
    *out_x = state.vx + r.left;
    *out_y = state.vy + r.top;
    *out_w = r.right - r.left;
    *out_h = r.bottom - r.top;
    return 1;
  }
  return 0;
}

__declspec(dllexport) void __stdcall gmtpc_webcam_hide() {
  g_camRunning = false;
  if (g_camHwnd) {
    PostMessageW(g_camHwnd, WM_CLOSE, 0, 0);
  }
  if (g_camThread.joinable()) {
    g_camThread.join();
  }
}

__declspec(dllexport) void __stdcall gmtpc_webcam_show(int shape, int mirror, int size) {
  g_camShape = shape;
  g_camMirror = mirror;
  g_camSize = (size >= 120 && size <= 640) ? size : 240;

  if (g_camRunning.load() && g_camHwnd) {
    PostMessageW(g_camHwnd, WM_APP + 1, 0, 0);
    return;
  }

  gmtpc_webcam_hide();
  g_camRunning = true;
  g_camThread = std::thread(WebcamWindowThread);
}

__declspec(dllexport) void __stdcall gmtpc_webcam_set_shape(int shape, int mirror) {
  g_camShape = shape;
  g_camMirror = mirror;
  if (g_camHwnd) {
    PostMessageW(g_camHwnd, WM_APP + 1, 0, 0);
  }
}

// 3. Native Desktop MiniBar đã được tách sang minibar_window.cpp / minibar_renderer.cpp / minibar_state.cpp

static constexpr UINT WM_GMTPC_APPLY_STEALTH = WM_APP + 0x55;
static constexpr UINT WM_GMTPC_SHOW_TIP = WM_APP + 0x56;
static constexpr UINT WM_GMTPC_HIDE_TIP = WM_APP + 0x57;
static constexpr UINT WM_GMTPC_STYLE_MINIBAR = WM_APP + 0x58;
static constexpr UINT WM_GMTPC_RESIZE_MINIBAR = WM_APP + 0x59;
static constexpr UINT WM_GMTPC_SET_VISIBLE = WM_APP + 0x5A;
static constexpr UINT WM_GMTPC_START_DRAG = WM_APP + 0x5B;

struct PendingTipReq {
  std::wstring text;
  int left = 0;
  int top = 0;
  int width = 0;
  int height = 0;
};

static HWND g_flutterMiniBarHwnd = nullptr;
static HWND g_tipHwnd = nullptr;
static std::wstring g_tipText;
static UINT g_tipDpi = 96;
static bool g_tipClassRegistered = false;
static bool g_trackingMouseLeave = false;
static bool g_draggingMiniBar = false;
static POINT g_dragStartCur{};
static int g_dragOrigX = 0;
static int g_dragOrigY = 0;
static std::atomic<bool> g_stealthEnabled{true};
static std::mutex g_tipReqMutex;
static PendingTipReq g_pendingTipReq;

static void ApplyStealthToHwnd(HWND hwnd, bool enabled) {
  if (!hwnd || !IsWindow(hwnd)) return;
  SetWindowDisplayAffinity(hwnd, enabled ? 0x11 : 0x00);
}

static UINT GetWindowDpiSafe(HWND hwnd) {
  using GetDpiForWindowFn = UINT(WINAPI*)(HWND);
  static auto fn = reinterpret_cast<GetDpiForWindowFn>(
      GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
  if (fn && hwnd) {
    UINT dpi = fn(hwnd);
    if (dpi >= 96) return dpi;
  }
  return 96;
}

static LRESULT CALLBACK TipWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_NCHITTEST:
      return HTTRANSPARENT;
    case WM_ERASEBKGND:
      return 1;
    case WM_TIMER:
      if (wp == 1) {
        HWND miniHwnd = g_flutterMiniBarHwnd;
        POINT pt{};
        RECT miniRc{};
        bool inside = miniHwnd && IsWindow(miniHwnd) && IsWindowVisible(miniHwnd) &&
                      GetCursorPos(&pt) && GetWindowRect(miniHwnd, &miniRc) &&
                      PtInRect(&miniRc, pt);
        if (!inside) {
          KillTimer(hwnd, 1);
          ShowWindow(hwnd, SW_HIDE);
        }
      }
      return 0;
    case WM_PAINT: {
      PAINTSTRUCT ps{};
      HDC hdc = BeginPaint(hwnd, &ps);
      RECT rc{};
      GetClientRect(hwnd, &rc);

      HBRUSH bgBr = CreateSolidBrush(RGB(13, 19, 34));
      FillRect(hdc, &rc, bgBr);
      DeleteObject(bgBr);

      HPEN borderPen = CreatePen(PS_SOLID, 1, RGB(0, 240, 255));
      HGDIOBJ oldPen = SelectObject(hdc, borderPen);
      HGDIOBJ oldBr = SelectObject(hdc, GetStockObject(NULL_BRUSH));
      Rectangle(hdc, rc.left, rc.top, rc.right, rc.bottom);
      SelectObject(hdc, oldBr);
      SelectObject(hdc, oldPen);
      DeleteObject(borderPen);

      int fontHeight = -MulDiv(9, static_cast<int>(g_tipDpi), 72);
      HFONT font = CreateFontW(
          fontHeight, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
          DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
          CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
      HGDIOBJ oldFont = SelectObject(hdc, font);
      SetBkMode(hdc, TRANSPARENT);
      SetTextColor(hdc, RGB(241, 245, 249));
      DrawTextW(hdc, g_tipText.c_str(), -1, &rc,
                DT_CENTER | DT_VCENTER | DT_SINGLELINE | DT_NOPREFIX);
      SelectObject(hdc, oldFont);
      DeleteObject(font);
      EndPaint(hwnd, &ps);
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

static void EnsureTipWindow() {
  if (g_tipHwnd && IsWindow(g_tipHwnd)) return;
  HINSTANCE hInst = GetModuleHandleW(nullptr);
  if (!g_tipClassRegistered) {
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = TipWndProc;
    wc.hInstance = hInst;
    wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
    wc.lpszClassName = L"GMTPC_MiniBarTooltipClass";
    RegisterClassExW(&wc);
    g_tipClassRegistered = true;
  }
  g_tipHwnd = CreateWindowExW(
      WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
      L"GMTPC_MiniBarTooltipClass", L"",
      WS_POPUP,
      0, 0, 10, 10,
      nullptr, nullptr, hInst, nullptr);
}

static void HideMiniBarTooltipInternal() {
  if (g_tipHwnd && IsWindow(g_tipHwnd)) {
    KillTimer(g_tipHwnd, 1);
    if (IsWindowVisible(g_tipHwnd)) {
      ShowWindow(g_tipHwnd, SW_HIDE);
    }
  }
}

static void ShowMiniBarTooltipOnUiThread(HWND miniHwnd, const PendingTipReq& req) {
  if (!miniHwnd || !IsWindow(miniHwnd) || !IsWindowVisible(miniHwnd) ||
      req.text.empty()) {
    HideMiniBarTooltipInternal();
    return;
  }

  g_tipText = req.text;
  EnsureTipWindow();
  if (!g_tipHwnd) return;

  g_tipDpi = GetWindowDpiSafe(miniHwnd);

  HDC hdc = GetDC(g_tipHwnd);
  int fontHeight = -MulDiv(9, static_cast<int>(g_tipDpi), 72);
  HFONT font = CreateFontW(
      fontHeight, 0, 0, 0, FW_SEMIBOLD, FALSE, FALSE, FALSE,
      DEFAULT_CHARSET, OUT_DEFAULT_PRECIS, CLIP_DEFAULT_PRECIS,
      CLEARTYPE_QUALITY, DEFAULT_PITCH | FF_SWISS, L"Segoe UI");
  HGDIOBJ oldFont = SelectObject(hdc, font);
  RECT calcRc{0, 0, 0, 0};
  DrawTextW(hdc, g_tipText.c_str(), -1, &calcRc,
            DT_CALCRECT | DT_SINGLELINE | DT_NOPREFIX);
  SelectObject(hdc, oldFont);
  DeleteObject(font);
  ReleaseDC(g_tipHwnd, hdc);

  int padX = MulDiv(10, static_cast<int>(g_tipDpi), 96);
  int padY = MulDiv(5, static_cast<int>(g_tipDpi), 96);
  int tipW = (calcRc.right - calcRc.left) + padX * 2;
  int tipH = (calcRc.bottom - calcRc.top) + padY * 2;

  POINT origin{0, 0};
  ClientToScreen(miniHwnd, &origin);
  int anchorLeft = origin.x + req.left;
  int anchorTop = origin.y + req.top;
  int anchorBottom = anchorTop + req.height;
  int gap = MulDiv(6, static_cast<int>(g_tipDpi), 96);

  int posX = anchorLeft + (req.width - tipW) / 2;
  int posY = anchorBottom + gap;

  POINT centerPt{anchorLeft + req.width / 2, anchorTop + req.height / 2};
  HMONITOR mon = MonitorFromPoint(centerPt, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfoW(mon, &mi)) {
    if (posY + tipH > mi.rcMonitor.bottom - 4) {
      posY = anchorTop - tipH - gap;
    }
    if (posX < mi.rcMonitor.left + 4) {
      posX = mi.rcMonitor.left + 4;
    } else if (posX + tipW > mi.rcMonitor.right - 4) {
      posX = mi.rcMonitor.right - tipW - 4;
    }
  }

  SetWindowPos(g_tipHwnd, HWND_TOPMOST, posX, posY, tipW, tipH,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  InvalidateRect(g_tipHwnd, nullptr, TRUE);
  UpdateWindow(g_tipHwnd);
  ApplyStealthToHwnd(g_tipHwnd, g_stealthEnabled.load());
  PostMessageW(miniHwnd, WM_GMTPC_APPLY_STEALTH,
               g_stealthEnabled.load() ? 1 : 0, 0);
  SetTimer(g_tipHwnd, 1, 180, nullptr);
}

static HWND ResolveMiniBarHwnd() {
  if (g_flutterMiniBarHwnd && IsWindow(g_flutterMiniBarHwnd)) {
    return g_flutterMiniBarHwnd;
  }
  HWND hwnd = FindWindowW(L"FLUTTER_MULTI_WINDOW_WIN32_WINDOW", L"GMTPC MiniBar");
  if (!hwnd) {
    hwnd = FindWindowW(L"FLUTTER_MULTI_WINDOW_WIN32_WINDOW", L"");
  }
  if (hwnd) g_flutterMiniBarHwnd = hwnd;
  return hwnd;
}

static LRESULT CALLBACK MiniBarSubclassProc(
    HWND hwnd, UINT msg, WPARAM wp, LPARAM lp, UINT_PTR, DWORD_PTR) {
  switch (msg) {
    case WM_GMTPC_APPLY_STEALTH: {
      bool on = wp != 0;
      ApplyStealthToHwnd(hwnd, on);
      if (g_tipHwnd && IsWindow(g_tipHwnd)) {
        ApplyStealthToHwnd(g_tipHwnd, on);
      }
      return 0;
    }
    case WM_GMTPC_SHOW_TIP: {
      PendingTipReq req;
      {
        std::lock_guard<std::mutex> lock(g_tipReqMutex);
        req = g_pendingTipReq;
      }
      ShowMiniBarTooltipOnUiThread(hwnd, req);
      return 0;
    }
    case WM_GMTPC_HIDE_TIP:
      HideMiniBarTooltipInternal();
      return 0;
    case WM_GMTPC_STYLE_MINIBAR: {
      SetWindowTextW(hwnd, L"GMTPC MiniBar");
      LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
      style &= ~(WS_CAPTION | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU);
      style |= WS_POPUP | WS_THICKFRAME;
      SetWindowLongPtrW(hwnd, GWL_STYLE, style);
      LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
      ex |= WS_EX_TOPMOST | WS_EX_TOOLWINDOW;
      SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex);
      int screenW = GetSystemMetrics(SM_CXSCREEN);
      int w = 525, h = 42;
      SetWindowPos(hwnd, HWND_TOPMOST, (screenW - w) / 2, 4, w, h,
                   SWP_FRAMECHANGED | SWP_SHOWWINDOW | SWP_NOACTIVATE);
      ApplyStealthToHwnd(hwnd, g_stealthEnabled.load());
      return 0;
    }
    case WM_GMTPC_RESIZE_MINIBAR: {
      int w = static_cast<int>(wp);
      int h = static_cast<int>(lp);
      HideMiniBarTooltipInternal();
      SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, w, h,
                   SWP_NOMOVE | SWP_NOZORDER | SWP_SHOWWINDOW | SWP_NOACTIVATE);
      ApplyStealthToHwnd(hwnd, g_stealthEnabled.load());
      return 0;
    }
    case WM_GMTPC_SET_VISIBLE: {
      bool visible = wp != 0;
      if (visible) {
        LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        ex |= WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE;
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, ex);
        ShowWindow(hwnd, SW_SHOWNOACTIVATE);
        SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED |
                         SWP_SHOWWINDOW | SWP_NOACTIVATE);
        ApplyStealthToHwnd(hwnd, g_stealthEnabled.load());
      } else {
        HideMiniBarTooltipInternal();
        ShowWindow(hwnd, SW_HIDE);
      }
      return 0;
    }
    case WM_GMTPC_START_DRAG: {
      HideMiniBarTooltipInternal();
      const int dragVKey =
          GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
      if ((GetAsyncKeyState(dragVKey) & 0x8000) == 0) {
        return 0;
      }
      RECT rc{};
      GetWindowRect(hwnd, &rc);
      g_dragStartCur.x = static_cast<int>(static_cast<intptr_t>(wp));
      g_dragStartCur.y = static_cast<int>(static_cast<intptr_t>(lp));
      g_dragOrigX = rc.left;
      g_dragOrigY = rc.top;
      g_draggingMiniBar = true;
      SetCapture(hwnd);
      SetTimer(hwnd, 2, 10, nullptr);
      return 0;
    }
    case WM_TIMER:
      if (wp == 2 && g_draggingMiniBar) {
        const int dragVKey =
            GetSystemMetrics(SM_SWAPBUTTON) ? VK_RBUTTON : VK_LBUTTON;
        if ((GetAsyncKeyState(dragVKey) & 0x8000) == 0) {
          KillTimer(hwnd, 2);
          g_draggingMiniBar = false;
          if (GetCapture() == hwnd) ReleaseCapture();
          HWND child = FindWindowExW(hwnd, nullptr, L"FLUTTERVIEW", nullptr);
          if (child) PostMessageW(child, WM_LBUTTONUP, 0, 0);
          return 0;
        }
        POINT cur{};
        if (GetCursorPos(&cur)) {
          int nx = g_dragOrigX + (cur.x - g_dragStartCur.x);
          int ny = g_dragOrigY + (cur.y - g_dragStartCur.y);
          SetWindowPos(hwnd, HWND_TOPMOST, nx, ny, 0, 0,
                       SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOZORDER);
        }
        return 0;
      }
      break;
    case WM_NCCALCSIZE:
      if (wp == TRUE) return 0;
      break;
    case WM_GETMINMAXINFO: {
      auto* mmi = reinterpret_cast<MINMAXINFO*>(lp);
      mmi->ptMinTrackSize.x = 460;
      mmi->ptMinTrackSize.y = 48;
      return 0;
    }
    case WM_ACTIVATE:
      if (LOWORD(wp) == WA_INACTIVE) {
        HideMiniBarTooltipInternal();
      }
      break;
    case WM_MOUSEMOVE:
      if (g_draggingMiniBar) {
        POINT cur{};
        if (GetCursorPos(&cur)) {
          int nx = g_dragOrigX + (cur.x - g_dragStartCur.x);
          int ny = g_dragOrigY + (cur.y - g_dragStartCur.y);
          SetWindowPos(hwnd, HWND_TOPMOST, nx, ny, 0, 0,
                       SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOZORDER);
        }
        return 0;
      }
      if (!g_trackingMouseLeave) {
        TRACKMOUSEEVENT tme{};
        tme.cbSize = sizeof(tme);
        tme.dwFlags = TME_LEAVE;
        tme.hwndTrack = hwnd;
        if (TrackMouseEvent(&tme)) {
          g_trackingMouseLeave = true;
        }
      }
      break;
    case WM_LBUTTONUP:
    case WM_RBUTTONUP:
    case WM_CAPTURECHANGED:
      if (g_draggingMiniBar) {
        KillTimer(hwnd, 2);
        g_draggingMiniBar = false;
        if (msg != WM_CAPTURECHANGED && GetCapture() == hwnd) {
          ReleaseCapture();
        }
        HWND child = FindWindowExW(hwnd, nullptr, L"FLUTTERVIEW", nullptr);
        if (child) {
          PostMessageW(child, WM_LBUTTONUP, 0, 0);
        }
        return 0;
      }
      break;
    case WM_MOUSELEAVE:
      g_trackingMouseLeave = false;
      HideMiniBarTooltipInternal();
      break;
    case WM_DESTROY:
      HideMiniBarTooltipInternal();
      break;
    case WM_NCHITTEST: {
      RECT rc{};
      GetWindowRect(hwnd, &rc);
      int x = static_cast<short>(LOWORD(lp));
      int y = static_cast<short>(HIWORD(lp));
      const int border = 6;
      bool left = x < rc.left + border;
      bool right = x >= rc.right - border;
      bool top = y < rc.top + border;
      bool bottom = y >= rc.bottom - border;
      if (top && left) return HTTOPLEFT;
      if (top && right) return HTTOPRIGHT;
      if (bottom && left) return HTBOTTOMLEFT;
      if (bottom && right) return HTBOTTOMRIGHT;
      if (left) return HTLEFT;
      if (right) return HTRIGHT;
      if (top) return HTTOP;
      if (bottom) return HTBOTTOM;
      break;
    }
  }
  return DefSubclassProc(hwnd, msg, wp, lp);
}

__declspec(dllexport) void __stdcall gmtpc_attach_minibar_subclass(HWND hwnd) {
  if (!hwnd || !IsWindow(hwnd)) return;
  g_flutterMiniBarHwnd = hwnd;
  SetWindowTextW(hwnd, L"GMTPC MiniBar");
  SetWindowSubclass(hwnd, MiniBarSubclassProc, 1, 0);
  ApplyStealthToHwnd(hwnd, g_stealthEnabled.load());
}

__declspec(dllexport) void __stdcall gmtpc_style_flutter_minibar() {
  HWND hwnd = ResolveMiniBarHwnd();
  if (!hwnd) return;
  g_flutterMiniBarHwnd = hwnd;
  PostMessageW(hwnd, WM_GMTPC_STYLE_MINIBAR, 0, 0);
}

__declspec(dllexport) void __stdcall gmtpc_resize_flutter_minibar(int w, int h) {
  HWND hwnd = ResolveMiniBarHwnd();
  if (!hwnd) return;
  PostMessageW(hwnd, WM_GMTPC_RESIZE_MINIBAR, static_cast<WPARAM>(w),
               static_cast<LPARAM>(h));
}

__declspec(dllexport) void __stdcall gmtpc_set_flutter_minibar_visible(int visible) {
  HWND hwnd = ResolveMiniBarHwnd();
  if (!hwnd) return;
  PostMessageW(hwnd, WM_GMTPC_SET_VISIBLE, visible ? 1 : 0, 0);
}

__declspec(dllexport) void __stdcall gmtpc_drag_active_window() {
  HWND hwnd = ResolveMiniBarHwnd();
  if (!hwnd) return;
  POINT pt{};
  GetCursorPos(&pt);
  PostMessageW(hwnd, WM_GMTPC_START_DRAG, static_cast<WPARAM>(pt.x),
               static_cast<LPARAM>(pt.y));
}

__declspec(dllexport) void __stdcall gmtpc_set_stealth_mode(int enabled) {
  g_stealthEnabled.store(enabled != 0);
  const WPARAM wp = enabled ? 1 : 0;
  HWND mainHwnd = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GMTPC recorder");
  if (mainHwnd) {
    PostMessageW(mainHwnd, WM_GMTPC_APPLY_STEALTH, wp, 0);
  }
  HWND miniHwnd = ResolveMiniBarHwnd();
  if (miniHwnd) {
    PostMessageW(miniHwnd, WM_GMTPC_APPLY_STEALTH, wp, 0);
  }
}

__declspec(dllexport) void __stdcall gmtpc_focus_main_window() {
  HWND mainHwnd = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GMTPC recorder");
  if (!mainHwnd) {
    mainHwnd = FindWindowW(nullptr, L"GMTPC recorder");
  }
  if (!mainHwnd) return;
  if (IsIconic(mainHwnd)) {
    ShowWindow(mainHwnd, SW_RESTORE);
  } else {
    ShowWindow(mainHwnd, SW_SHOW);
  }
  SetForegroundWindow(mainHwnd);
}

__declspec(dllexport) void __stdcall gmtpc_minimize_main_window() {
  HWND mainHwnd = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GMTPC recorder");
  if (!mainHwnd) {
    mainHwnd = FindWindowW(nullptr, L"GMTPC recorder");
  }
  if (!mainHwnd) return;
  if (!IsIconic(mainHwnd)) {
    ShowWindow(mainHwnd, SW_MINIMIZE);
  }
}

__declspec(dllexport) int __stdcall gmtpc_show_minibar_context_menu(
    int duckingOn, int convertOn, int targetMb, int isVi) {
  HWND hwnd = ResolveMiniBarHwnd();
  if (!hwnd) return 0;
  HideMiniBarTooltipInternal();

  POINT pt{};
  GetCursorPos(&pt);

  HMENU menu = CreatePopupMenu();
  if (!menu) return 0;

  std::wstring openTxt = isVi ? L"\x4D\x1EDF th\x1B0 m\x1EE5" L"c l\x1B0u (Open Folder)"
                              : L"Open Output Folder";
  std::wstring fxTxt = isVi ? L"Studio FX (Vocal & Soundboard)"
                            : L"Studio FX (Vocal & Soundboard)";
  std::wstring duckTxt = isVi ? L"Auto Ducking (H\x1EA1 loa -14dB)"
                              : L"Speaker Auto Ducking (-14dB)";
  std::wstring convTxt =
      (isVi ? L"T\x1EF1 \x111\x1ED9ng Convert (\x2264 "
            : L"Auto-Convert (\x2264 ") +
      std::to_wstring(targetMb) + L" MB)";

  AppendMenuW(menu, MF_STRING, 1, openTxt.c_str());
  AppendMenuW(menu, MF_STRING, 2, fxTxt.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING | (duckingOn ? MF_CHECKED : MF_UNCHECKED), 3,
              duckTxt.c_str());
  AppendMenuW(menu, MF_STRING | (convertOn ? MF_CHECKED : MF_UNCHECKED), 4,
              convTxt.c_str());

  SetForegroundWindow(hwnd);
  int cmd = static_cast<int>(TrackPopupMenuEx(
      menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY,
      pt.x, pt.y, hwnd, nullptr));
  PostMessageW(hwnd, WM_NULL, 0, 0);
  DestroyMenu(menu);
  return cmd;
}

__declspec(dllexport) void __stdcall gmtpc_show_minibar_tooltip(
    const char* textUtf8, int anchorLeftPx, int anchorTopPx,
    int anchorWidthPx, int anchorHeightPx) {
  HWND miniHwnd = ResolveMiniBarHwnd();
  if (!miniHwnd) return;
  if (!textUtf8 || !*textUtf8) {
    PostMessageW(miniHwnd, WM_GMTPC_HIDE_TIP, 0, 0);
    return;
  }
  int wlen = MultiByteToWideChar(CP_UTF8, 0, textUtf8, -1, nullptr, 0);
  if (wlen <= 1) {
    PostMessageW(miniHwnd, WM_GMTPC_HIDE_TIP, 0, 0);
    return;
  }
  std::wstring wide(static_cast<size_t>(wlen - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, textUtf8, -1, &wide[0], wlen);
  {
    std::lock_guard<std::mutex> lock(g_tipReqMutex);
    g_pendingTipReq.text = std::move(wide);
    g_pendingTipReq.left = anchorLeftPx;
    g_pendingTipReq.top = anchorTopPx;
    g_pendingTipReq.width = anchorWidthPx;
    g_pendingTipReq.height = anchorHeightPx;
  }
  PostMessageW(miniHwnd, WM_GMTPC_SHOW_TIP, 0, 0);
}

__declspec(dllexport) void __stdcall gmtpc_hide_minibar_tooltip() {
  HWND miniHwnd = ResolveMiniBarHwnd();
  if (miniHwnd) {
    PostMessageW(miniHwnd, WM_GMTPC_HIDE_TIP, 0, 0);
  }
}

namespace {
struct HotkeyConfig {
  int recMod = 0;
  int recVk = 0;
  int pauseMod = 0;
  int pauseVk = 0;
  int miniMod = 0;
  int miniVk = 0;
};
std::mutex g_hkMutex;
HotkeyConfig g_hkCfg;
std::atomic<int> g_hkTrigger[4]{};
}  // namespace

void gmtpc_apply_hotkeys_on_ui_thread(HWND hwnd) {
  if (!hwnd) return;
  HotkeyConfig cfg;
  {
    std::lock_guard<std::mutex> lock(g_hkMutex);
    cfg = g_hkCfg;
  }
  UnregisterHotKey(hwnd, 1);
  UnregisterHotKey(hwnd, 2);
  UnregisterHotKey(hwnd, 3);
  if (cfg.recVk > 0) {
    RegisterHotKey(hwnd, 1, static_cast<UINT>(cfg.recMod) | MOD_NOREPEAT,
                   static_cast<UINT>(cfg.recVk));
  }
  if (cfg.pauseVk > 0) {
    RegisterHotKey(hwnd, 2, static_cast<UINT>(cfg.pauseMod) | MOD_NOREPEAT,
                   static_cast<UINT>(cfg.pauseVk));
  }
  if (cfg.miniVk > 0) {
    RegisterHotKey(hwnd, 3, static_cast<UINT>(cfg.miniMod) | MOD_NOREPEAT,
                   static_cast<UINT>(cfg.miniVk));
  }
}

void gmtpc_on_wm_hotkey(int id) {
  if (id >= 1 && id <= 3) {
    g_hkTrigger[id].fetch_add(1);
  }
}

__declspec(dllexport) void __stdcall gmtpc_register_hotkeys(
    int recMod, int recVk, int pauseMod, int pauseVk, int miniMod, int miniVk) {
  {
    std::lock_guard<std::mutex> lock(g_hkMutex);
    g_hkCfg = {recMod, recVk, pauseMod, pauseVk, miniMod, miniVk};
  }
  HWND mainHwnd = FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"GMTPC recorder");
  if (!mainHwnd) {
    mainHwnd = FindWindowW(nullptr, L"GMTPC recorder");
  }
  if (mainHwnd) {
    PostMessageW(mainHwnd, WM_APP + 0x56, 0, 0);
  }
}

__declspec(dllexport) int __stdcall gmtpc_consume_hotkey_trigger(int id) {
  if (id < 1 || id > 3) return 0;
  return g_hkTrigger[id].exchange(0);
}

}  // extern "C"
