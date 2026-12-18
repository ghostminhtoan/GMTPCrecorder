#include <windows.h>
#include <commctrl.h>
#include <gdiplus.h>

#include <atomic>
#include <cmath>
#include <cstdint>
#include <mutex>
#include <string>
#include <thread>

#include "minibar_renderer.h"
#include "minibar_state.h"

namespace {

using gmtpc_minibar::CaptureMode;
using gmtpc_minibar::DockState;
using gmtpc_minibar::MiniBarAction;
using gmtpc_minibar::MiniBarRenderer;
using gmtpc_minibar::MiniBarSnapshot;
using gmtpc_minibar::MiniBarState;
using gmtpc_minibar::RecState;

constexpr UINT WM_GMTPC_MINIBAR_UPDATE = WM_APP + 0x71;
constexpr UINT_PTR TIMER_POLL_ID = 101;
constexpr UINT_PTR TIMER_BLINK_ID = 102;
constexpr UINT_PTR TIMER_FLASH_ID = 103;
constexpr UINT_PTR TIMER_AUTOHIDE_ID = 104;

using MiniBarActionCallback = void (*)(int32_t actionId);

std::mutex g_cbMutex;
MiniBarActionCallback g_actionCallback = nullptr;

std::mutex g_snapMutex;
MiniBarSnapshot g_pendingSnapshot;

std::atomic<bool> g_running{false};
std::thread g_thread;
HWND g_hwnd = nullptr;
HWND g_tooltipHwnd = nullptr;
HWND g_popupHwnd = nullptr;

enum class PopupKind : int { None = 0, Speaker = 1, Mic = 2, Webcam = 3 };
PopupKind g_popupKind = PopupKind::None;
int g_sysVol = 100;
int g_micVol = 100;
int g_micPreset = 1;  // 0=Near,1=Normal,2=Far,3=Room
bool g_farFieldBoost = false;
int g_camShape = 0;   // 0=Rounded,1=Circle,2=Rect
bool g_camMirror = true;
bool g_popupDraggingSlider = false;
std::wstring g_camDeviceName = L"Default / Auto Webcam";

using MiniBarOptionCallback = void (*)(int32_t optId, int32_t value);
std::mutex g_optCbMutex;
MiniBarOptionCallback g_optionCallback = nullptr;

void EmitOption(int32_t optId, int32_t value) {
  std::lock_guard<std::mutex> lock(g_optCbMutex);
  if (g_optionCallback) {
    g_optionCallback(optId, value);
  }
}

MiniBarState g_state;
MiniBarRenderer* g_renderer = nullptr;

bool g_isDragging = false;
bool g_dragMoved = false;
POINT g_dragStartScreen{};
POINT g_wndStartPos{};
int g_lastTooltipBtn = -1;
bool g_autoHideArmed = false;

std::wstring Utf8ToWide(const char* utf8) {
  if (!utf8 || !utf8[0]) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, nullptr, 0);
  if (len <= 1) return L"";
  std::wstring out(static_cast<size_t>(len - 1), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8, -1, &out[0], len);
  return out;
}

float GetWindowDpiScale(HWND hwnd) {
  HMODULE user32 = GetModuleHandleW(L"user32.dll");
  if (user32) {
    using GetDpiForWindowFn = UINT(WINAPI*)(HWND);
    auto fn = reinterpret_cast<GetDpiForWindowFn>(
        GetProcAddress(user32, "GetDpiForWindow"));
    if (fn) {
      UINT dpi = fn(hwnd);
      if (dpi >= 72) return static_cast<float>(dpi) / 96.0f;
    }
  }
  return 1.0f;
}

RECT GetCurrentMonitorWorkArea(HWND hwnd) {
  HMONITOR mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (GetMonitorInfoW(mon, &mi)) {
    return mi.rcWork;
  }
  RECT rc{0, 0, GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN)};
  return rc;
}

void ClosePopup() {
  g_popupKind = PopupKind::None;
  g_popupDraggingSlider = false;
  if (g_popupHwnd && IsWindow(g_popupHwnd)) {
    ShowWindow(g_popupHwnd, SW_HIDE);
  }
}

void RenderPopup() {
  if (!g_popupHwnd || !IsWindow(g_popupHwnd) ||
      g_popupKind == PopupKind::None) {
    return;
  }
  const float s = g_state.dpiScale;
  const int w = static_cast<int>(280 * s);
  const int h = static_cast<int>(
      (g_popupKind == PopupKind::Speaker ? 140 : 195) * s);

  HDC screenDc = GetDC(nullptr);
  HDC memDc = CreateCompatibleDC(screenDc);
  ReleaseDC(nullptr, screenDc);

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = w;
  bmi.bmiHeader.biHeight = -h;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  HBITMAP dib =
      CreateDIBSection(memDc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (dib && bits) {
    HBITMAP oldBmp = static_cast<HBITMAP>(SelectObject(memDc, dib));
    std::memset(bits, 0, static_cast<size_t>(w) * static_cast<size_t>(h) * 4);
    {
      Gdiplus::Graphics g(memDc);
      g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
      g.SetTextRenderingHint(Gdiplus::TextRenderingHintClearTypeGridFit);

      Gdiplus::SolidBrush bg(Gdiplus::Color(245, 13, 19, 34));
      Gdiplus::Pen border(Gdiplus::Color(220, 0, 240, 255), 1.2f * s);
      g.FillRectangle(&bg, 0, 0, w - 1, h - 1);
      g.DrawRectangle(&border, 0, 0, w - 1, h - 1);

      Gdiplus::FontFamily ff(L"Segoe UI");
      Gdiplus::Font titleFont(&ff, 13.0f * s, Gdiplus::FontStyleBold,
                              Gdiplus::UnitPixel);
      Gdiplus::Font subFont(&ff, 11.5f * s, Gdiplus::FontStyleRegular,
                            Gdiplus::UnitPixel);
      Gdiplus::SolidBrush whiteBr(Gdiplus::Color(255, 240, 246, 255));
      Gdiplus::SolidBrush cyanBr(Gdiplus::Color(255, 0, 240, 255));
      Gdiplus::SolidBrush mutedBr(Gdiplus::Color(255, 140, 155, 180));
      Gdiplus::SolidBrush activePill(Gdiplus::Color(60, 0, 240, 255));
      Gdiplus::SolidBrush idlePill(Gdiplus::Color(255, 22, 32, 52));
      Gdiplus::Pen activePen(Gdiplus::Color(255, 0, 240, 255), 1.0f * s);

      const wchar_t* title = L"Screen Audio";
      bool isOn = !g_state.data.sysMuted;
      if (g_popupKind == PopupKind::Mic) {
        title = L"Microphone";
        isOn = !g_state.data.micMuted;
      } else if (g_popupKind == PopupKind::Webcam) {
        title = L"Webcam";
        isOn = g_state.data.camOn;
      }
      g.DrawString(title, -1, &titleFont,
                   Gdiplus::PointF(14.0f * s, 12.0f * s), &whiteBr);

      // Toggle switch top-right
      Gdiplus::SolidBrush swBr(isOn ? Gdiplus::Color(255, 0, 230, 118)
                                    : Gdiplus::Color(255, 60, 75, 100));
      g.FillRectangle(&swBr, w - 52.0f * s, 12.0f * s, 38.0f * s, 20.0f * s);
      Gdiplus::SolidBrush knobBr(Gdiplus::Color(255, 255, 255, 255));
      g.FillEllipse(&knobBr, isOn ? (w - 32.0f * s) : (w - 50.0f * s),
                    14.0f * s, 16.0f * s, 16.0f * s);

      if (g_popupKind == PopupKind::Speaker || g_popupKind == PopupKind::Mic) {
        const int vol = (g_popupKind == PopupKind::Speaker) ? g_sysVol : g_micVol;
        const float trackX = 14.0f * s;
        const float trackW = w - 72.0f * s;
        const float trackY = 52.0f * s;
        g.FillRectangle(&idlePill, trackX, trackY, trackW, 6.0f * s);
        const float fillW = trackW * (vol / 150.0f);
        g.FillRectangle(&cyanBr, trackX, trackY, fillW, 6.0f * s);
        g.FillEllipse(&whiteBr, trackX + fillW - 6.0f * s, trackY - 4.0f * s,
                      14.0f * s, 14.0f * s);

        wchar_t vbuf[16]{};
        std::swprintf(vbuf, 16, L"%d%%", vol);
        g.DrawString(vbuf, -1, &subFont,
                     Gdiplus::PointF(trackX + trackW + 10.0f * s, 46.0f * s),
                     &whiteBr);

        const wchar_t* labels[4] = {
            g_popupKind == PopupKind::Speaker ? L"Mute" : L"Near",
            g_popupKind == PopupKind::Speaker ? L"50%" : L"Normal",
            g_popupKind == PopupKind::Speaker ? L"100%" : L"Far",
            g_popupKind == PopupKind::Speaker ? L"150%" : L"Room"};
        const int vals[4] = {0, 50, 100, 150};
        const float bw = (w - 28.0f * s - 18.0f * s) / 4.0f;
        for (int i = 0; i < 4; ++i) {
          const float bx = 14.0f * s + i * (bw + 6.0f * s);
          const float by = 82.0f * s;
          const bool sel = (g_popupKind == PopupKind::Speaker)
                               ? (vol == vals[i])
                               : (g_micPreset == i);
          g.FillRectangle(sel ? &activePill : &idlePill, bx, by, bw,
                          28.0f * s);
          if (sel) g.DrawRectangle(&activePen, bx, by, bw, 28.0f * s);
          Gdiplus::RectF r(bx, by, bw, 28.0f * s);
          Gdiplus::StringFormat sf;
          sf.SetAlignment(Gdiplus::StringAlignmentCenter);
          sf.SetLineAlignment(Gdiplus::StringAlignmentCenter);
          g.DrawString(labels[i], -1, &subFont, r, &sf,
                       sel ? &cyanBr : &whiteBr);
        }

        if (g_popupKind == PopupKind::Mic) {
          g.DrawString(L"Far-Field Voice Boost", -1, &subFont,
                       Gdiplus::PointF(14.0f * s, 134.0f * s), &whiteBr);
          Gdiplus::SolidBrush bSw(g_farFieldBoost
                                      ? Gdiplus::Color(255, 0, 230, 118)
                                      : Gdiplus::Color(255, 60, 75, 100));
          g.FillRectangle(&bSw, w - 52.0f * s, 132.0f * s, 38.0f * s,
                          20.0f * s);
          g.FillEllipse(&knobBr,
                        g_farFieldBoost ? (w - 32.0f * s) : (w - 50.0f * s),
                        134.0f * s, 16.0f * s, 16.0f * s);
        }
      } else {
        const wchar_t* shapes[3] = {L"Rounded", L"Circle", L"Rect"};
        const float bw = (w - 28.0f * s - 12.0f * s) / 3.0f;
        for (int i = 0; i < 3; ++i) {
          const float bx = 14.0f * s + i * (bw + 6.0f * s);
          const float by = 52.0f * s;
          const bool sel = (g_camShape == i);
          g.FillRectangle(sel ? &activePill : &idlePill, bx, by, bw,
                          28.0f * s);
          if (sel) g.DrawRectangle(&activePen, bx, by, bw, 28.0f * s);
          Gdiplus::RectF r(bx, by, bw, 28.0f * s);
          Gdiplus::StringFormat sf;
          sf.SetAlignment(Gdiplus::StringAlignmentCenter);
          sf.SetLineAlignment(Gdiplus::StringAlignmentCenter);
          g.DrawString(shapes[i], -1, &subFont, r, &sf,
                       sel ? &cyanBr : &whiteBr);
        }
        g.DrawString(L"Mirror camera (Horizontal)", -1, &subFont,
                     Gdiplus::PointF(14.0f * s, 100.0f * s), &whiteBr);
        Gdiplus::SolidBrush mSw(g_camMirror
                                    ? Gdiplus::Color(255, 0, 230, 118)
                                    : Gdiplus::Color(255, 60, 75, 100));
        g.FillRectangle(&mSw, w - 52.0f * s, 98.0f * s, 38.0f * s, 20.0f * s);
        g.FillEllipse(&knobBr,
                      g_camMirror ? (w - 32.0f * s) : (w - 50.0f * s),
                      100.0f * s, 16.0f * s, 16.0f * s);

        g.FillRectangle(&idlePill, 14.0f * s, 138.0f * s, w - 28.0f * s,
                        32.0f * s);
        g.DrawRectangle(&activePen, 14.0f * s, 138.0f * s, w - 28.0f * s,
                        32.0f * s);
        g.DrawString(g_camDeviceName.c_str(), -1, &subFont,
                     Gdiplus::PointF(24.0f * s, 145.0f * s), &cyanBr);
      }
    }

    RECT wr{};
    GetWindowRect(g_hwnd, &wr);
    const int px = wr.left + (wr.right - wr.left - w) / 2;
    const int py = wr.bottom + static_cast<int>(6 * s);
    POINT ptDst{px, py};
    POINT ptSrc{0, 0};
    SIZE sz{w, h};
    BLENDFUNCTION bf{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    SetWindowPos(g_popupHwnd, HWND_TOPMOST, px, py, w, h,
                 SWP_NOACTIVATE | SWP_SHOWWINDOW);
    UpdateLayeredWindow(g_popupHwnd, nullptr, &ptDst, &sz, memDc, &ptSrc, 0,
                        &bf, ULW_ALPHA);
    SelectObject(memDc, oldBmp);
    DeleteObject(dib);
  }
  DeleteDC(memDc);
}

void EmitAction(MiniBarAction action);

LRESULT CALLBACK PopupWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  const float s = g_state.dpiScale;
  switch (msg) {
    case WM_LBUTTONDOWN: {
      const int x = static_cast<short>(LOWORD(lp));
      const int y = static_cast<short>(HIWORD(lp));
      const int w = static_cast<int>(280 * s);
      if (x >= w - 55 * s && y >= 8 * s && y <= 36 * s) {
        if (g_popupKind == PopupKind::Speaker) {
          g_state.data.sysMuted = !g_state.data.sysMuted;
          EmitAction(MiniBarAction::ToggleSysAudio);
        } else if (g_popupKind == PopupKind::Mic) {
          g_state.data.micMuted = !g_state.data.micMuted;
          EmitAction(MiniBarAction::ToggleMic);
        } else if (g_popupKind == PopupKind::Webcam) {
          g_state.data.camOn = !g_state.data.camOn;
          EmitAction(MiniBarAction::ToggleWebcam);
        }
        g_state.dirty = true;
        if (g_renderer && g_hwnd) g_renderer->Render(g_hwnd, g_state);
        RenderPopup();
        return 0;
      }
      if (g_popupKind == PopupKind::Speaker || g_popupKind == PopupKind::Mic) {
        if (y >= 42 * s && y <= 66 * s && x >= 14 * s && x <= w - 58 * s) {
          g_popupDraggingSlider = true;
          SetCapture(hwnd);
          const float trackW = w - 72.0f * s;
          int v = static_cast<int>(std::lround(((x - 14.0f * s) / trackW) * 150.0f));
          v = std::max(0, std::min(150, v));
          if (g_popupKind == PopupKind::Speaker) {
            g_sysVol = v;
            EmitOption(1, v);
          } else {
            g_micVol = v;
            EmitOption(2, v);
          }
          RenderPopup();
          return 0;
        }
        if (y >= 80 * s && y <= 112 * s) {
          const float bw = (w - 28.0f * s - 18.0f * s) / 4.0f;
          for (int i = 0; i < 4; ++i) {
            const float bx = 14.0f * s + i * (bw + 6.0f * s);
            if (x >= bx && x <= bx + bw) {
              if (g_popupKind == PopupKind::Speaker) {
                const int vals[4] = {0, 50, 100, 150};
                g_sysVol = vals[i];
                EmitOption(1, g_sysVol);
              } else {
                g_micPreset = i;
                EmitOption(3, i);
              }
              RenderPopup();
              return 0;
            }
          }
        }
        if (g_popupKind == PopupKind::Mic && y >= 128 * s && y <= 156 * s) {
          g_farFieldBoost = !g_farFieldBoost;
          EmitOption(4, g_farFieldBoost ? 1 : 0);
          RenderPopup();
          return 0;
        }
      } else if (g_popupKind == PopupKind::Webcam) {
        if (y >= 50 * s && y <= 82 * s) {
          const float bw = (w - 28.0f * s - 12.0f * s) / 3.0f;
          for (int i = 0; i < 3; ++i) {
            const float bx = 14.0f * s + i * (bw + 6.0f * s);
            if (x >= bx && x <= bx + bw) {
              g_camShape = i;
              EmitOption(5, i);
              RenderPopup();
              return 0;
            }
          }
        }
        if (y >= 94 * s && y <= 122 * s) {
          g_camMirror = !g_camMirror;
          EmitOption(6, g_camMirror ? 1 : 0);
          RenderPopup();
          return 0;
        }
        if (y >= 136 * s && y <= 174 * s) {
          EmitOption(7, 0);
          RenderPopup();
          return 0;
        }
      }
      return 0;
    }
    case WM_MOUSEMOVE: {
      if (g_popupDraggingSlider) {
        const int x = static_cast<short>(LOWORD(lp));
        const int w = static_cast<int>(280 * s);
        const float trackW = w - 72.0f * s;
        int v = static_cast<int>(std::lround(((x - 14.0f * s) / trackW) * 150.0f));
        v = std::max(0, std::min(150, v));
        if (g_popupKind == PopupKind::Speaker) {
          g_sysVol = v;
          EmitOption(1, v);
        } else if (g_popupKind == PopupKind::Mic) {
          g_micVol = v;
          EmitOption(2, v);
        }
        RenderPopup();
      }
      return 0;
    }
    case WM_LBUTTONUP: {
      if (g_popupDraggingSlider) {
        g_popupDraggingSlider = false;
        ReleaseCapture();
      }
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

LRESULT CALLBACK TipWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  return DefWindowProcW(hwnd, msg, wp, lp);
}

void PopTooltip() {
  if (g_tooltipHwnd && IsWindow(g_tooltipHwnd)) {
    ShowWindow(g_tooltipHwnd, SW_HIDE);
  }
  g_lastTooltipBtn = -1;
}

void UpdateTooltipForButton(HWND hwnd, int btnIndex) {
  if (!g_tooltipHwnd || !IsWindow(g_tooltipHwnd)) return;
  if (btnIndex < 0 ||
      btnIndex >= static_cast<int>(g_state.buttons.size()) ||
      g_state.dockState == DockState::DockedCollapsed) {
    PopTooltip();
    return;
  }
  if (g_lastTooltipBtn == btnIndex) return;
  g_lastTooltipBtn = btnIndex;

  const std::wstring& text = g_state.buttons[btnIndex].tooltip;
  if (text.empty()) {
    PopTooltip();
    return;
  }

  const float s = g_state.dpiScale;
  HDC screenDc = GetDC(nullptr);
  HDC memDc = CreateCompatibleDC(screenDc);
  ReleaseDC(nullptr, screenDc);

  Gdiplus::FontFamily fontFam(L"Segoe UI");
  Gdiplus::Font font(&fontFam, 11.5f * s, Gdiplus::FontStyleRegular,
                     Gdiplus::UnitPixel);
  Gdiplus::Graphics measureG(memDc);
  Gdiplus::RectF bound;
  measureG.MeasureString(text.c_str(), -1, &font, Gdiplus::PointF(0, 0),
                         &bound);

  const int w = static_cast<int>(std::ceil(bound.Width + 16.0f * s));
  const int h = static_cast<int>(std::ceil(bound.Height + 10.0f * s));

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = w;
  bmi.bmiHeader.biHeight = -h;
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  void* bits = nullptr;
  HBITMAP dib =
      CreateDIBSection(memDc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (dib && bits) {
    HBITMAP oldBmp = static_cast<HBITMAP>(SelectObject(memDc, dib));
    std::memset(bits, 0, static_cast<size_t>(w) * static_cast<size_t>(h) * 4);
    {
      Gdiplus::Graphics g(memDc);
      g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
      g.SetTextRenderingHint(Gdiplus::TextRenderingHintClearTypeGridFit);
      Gdiplus::SolidBrush bg(Gdiplus::Color(242, 13, 19, 34));
      Gdiplus::Pen border(Gdiplus::Color(220, 0, 240, 255), 1.0f * s);
      g.FillRectangle(&bg, 0, 0, w - 1, h - 1);
      g.DrawRectangle(&border, 0, 0, w - 1, h - 1);
      Gdiplus::SolidBrush txtBrush(Gdiplus::Color(255, 240, 246, 255));
      Gdiplus::RectF tr(8.0f * s, 4.0f * s, w - 16.0f * s, h - 8.0f * s);
      g.DrawString(text.c_str(), -1, &font, tr, nullptr, &txtBrush);
    }

    RECT wr{};
    GetWindowRect(hwnd, &wr);
    const RECT& br = g_state.buttons[btnIndex].rect;
    const int tipX = wr.left + (br.left + br.right) / 2 - w / 2;
    const int tipY = wr.bottom + g_state.Scaled(6);

    POINT ptDst{tipX, tipY};
    POINT ptSrc{0, 0};
    SIZE sz{w, h};
    BLENDFUNCTION bf{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    SetWindowPos(g_tooltipHwnd, HWND_TOPMOST, tipX, tipY, w, h,
                 SWP_NOACTIVATE | SWP_SHOWWINDOW);
    UpdateLayeredWindow(g_tooltipHwnd, nullptr, &ptDst, &sz, memDc, &ptSrc, 0,
                        &bf, ULW_ALPHA);
    SelectObject(memDc, oldBmp);
    DeleteObject(dib);
  }
  DeleteDC(memDc);
}

void ApplyStealth(HWND hwnd, bool stealthOn) {
  HMODULE user32 = GetModuleHandleW(L"user32.dll");
  if (!user32) return;
  using SetDisplayAffinityFn = BOOL(WINAPI*)(HWND, DWORD);
  auto fn = reinterpret_cast<SetDisplayAffinityFn>(
      GetProcAddress(user32, "SetWindowDisplayAffinity"));
  if (fn) {
    // WDA_EXCLUDEFROMCAPTURE = 0x11, WDA_NONE = 0x00
    fn(hwnd, stealthOn ? 0x00000011 : 0x00000000);
  }
}

void EmitAction(MiniBarAction action) {
  std::lock_guard<std::mutex> lock(g_cbMutex);
  if (g_actionCallback) {
    g_actionCallback(static_cast<int32_t>(action));
  }
}

void RedrawIfNeeded(HWND hwnd) {
  if (g_renderer && g_state.dirty) {
    g_renderer->Render(hwnd, g_state);
    g_state.dirty = false;
  }
}

void SetDockCollapsed(HWND hwnd, bool collapsed) {
  if (collapsed && g_state.dockState == DockState::DockedExpanded) {
    g_state.dockState = DockState::DockedCollapsed;
    g_state.hoverButtonIndex = -1;
    g_state.pressedButtonIndex = -1;
    PopTooltip();
    g_state.dirty = true;
    RedrawIfNeeded(hwnd);
  } else if (!collapsed && g_state.dockState == DockState::DockedCollapsed) {
    g_state.dockState = DockState::DockedExpanded;
    g_state.dirty = true;
    RedrawIfNeeded(hwnd);
  }
}

LRESULT CALLBACK MiniBarWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
  switch (msg) {
    case WM_CREATE: {
      g_state.RebuildLayout(GetWindowDpiScale(hwnd));
      RECT work = GetCurrentMonitorWorkArea(hwnd);
      const int startX = work.left + (work.right - work.left - g_state.width) / 2;
      const int startY = work.top + g_state.Scaled(12);
      SetWindowPos(hwnd, HWND_TOPMOST, startX, startY, g_state.width,
                   g_state.height, SWP_NOACTIVATE | SWP_SHOWWINDOW);

      WNDCLASSEXW twc{};
      twc.cbSize = sizeof(twc);
      twc.lpfnWndProc = TipWndProc;
      twc.hInstance = GetModuleHandleW(nullptr);
      twc.lpszClassName = L"GMTPC_MiniBarTip";
      RegisterClassExW(&twc);
      g_tooltipHwnd = CreateWindowExW(
          WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
          twc.lpszClassName, L"", WS_POPUP, 0, 0, 10, 10, nullptr, nullptr,
          twc.hInstance, nullptr);

      WNDCLASSEXW pwc{};
      pwc.cbSize = sizeof(pwc);
      pwc.lpfnWndProc = PopupWndProc;
      pwc.hInstance = GetModuleHandleW(nullptr);
      pwc.lpszClassName = L"GMTPC_MiniBarPopup";
      RegisterClassExW(&pwc);
      g_popupHwnd = CreateWindowExW(
          WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
          pwc.lpszClassName, L"", WS_POPUP, 0, 0, 10, 10, nullptr, nullptr,
          pwc.hInstance, nullptr);

      SetTimer(hwnd, TIMER_POLL_ID, 80, nullptr);
      SetTimer(hwnd, TIMER_BLINK_ID, 550, nullptr);
      g_state.dirty = true;
      RedrawIfNeeded(hwnd);
      if (g_popupKind != PopupKind::None) {
        RenderPopup();
      }
      return 0;
    }

    case WM_GMTPC_MINIBAR_UPDATE: {
      MiniBarSnapshot snap;
      {
        std::lock_guard<std::mutex> lock(g_snapMutex);
        snap = g_pendingSnapshot;
      }
      const bool layoutChanged =
          (g_state.data.recState != snap.recState) ||
          (g_state.data.captureMode != snap.captureMode);
      const bool stealthChanged = (g_state.data.stealthOn != snap.stealthOn);
      g_state.data = snap;
      if (layoutChanged) {
        g_state.RebuildLayout(GetWindowDpiScale(hwnd));
      }
      if (stealthChanged) {
        ApplyStealth(hwnd, g_state.data.stealthOn);
      }
      g_state.dirty = true;
      RedrawIfNeeded(hwnd);
      if (g_popupKind != PopupKind::None) {
        RenderPopup();
      }
      return 0;
    }

    case WM_MOUSEMOVE: {
      POINT pt{static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp))};
      if (g_isDragging) {
        POINT cur{};
        GetCursorPos(&cur);
        const int dx = cur.x - g_dragStartScreen.x;
        const int dy = cur.y - g_dragStartScreen.y;
        const int threshold = g_state.Scaled(5);
        if (!g_dragMoved &&
            (std::abs(dx) >= threshold || std::abs(dy) >= threshold)) {
          g_dragMoved = true;
          PopTooltip();
        }
        if (g_dragMoved) {
          SetWindowPos(hwnd, HWND_TOPMOST, g_wndStartPos.x + dx,
                       g_wndStartPos.y + dy, 0, 0,
                       SWP_NOSIZE | SWP_NOACTIVATE);
        }
        return 0;
      }

      if (g_state.dockState == DockState::DockedCollapsed) {
        SetDockCollapsed(hwnd, false);
        return 0;
      }

      const int hit = g_state.HitTest(pt);
      if (hit != g_state.hoverButtonIndex) {
        g_state.hoverButtonIndex = hit;
        g_state.dirty = true;
        RedrawIfNeeded(hwnd);
        UpdateTooltipForButton(hwnd, hit);
      }
      return 0;
    }

    case WM_LBUTTONDOWN: {
      POINT pt{static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp))};
      if (g_state.dockState == DockState::DockedCollapsed) {
        SetDockCollapsed(hwnd, false);
        return 0;
      }

      const int hit = g_state.HitTest(pt);
      if (hit == 0 || hit < 0) {
        // Drag handle / Mode button or empty area -> start potential drag
        g_isDragging = true;
        g_dragMoved = false;
        GetCursorPos(&g_dragStartScreen);
        RECT wr{};
        GetWindowRect(hwnd, &wr);
        g_wndStartPos = POINT{wr.left, wr.top};
        SetCapture(hwnd);
      }
      if (hit >= 0) {
        g_state.pressedButtonIndex = hit;
        g_state.dirty = true;
        RedrawIfNeeded(hwnd);
      }
      return 0;
    }

    case WM_LBUTTONUP: {
      POINT pt{static_cast<short>(LOWORD(lp)), static_cast<short>(HIWORD(lp))};
      const bool wasDragging = g_isDragging;
      const bool wasMoved = g_dragMoved;
      if (g_isDragging) {
        g_isDragging = false;
        g_dragMoved = false;
        ReleaseCapture();

        if (wasMoved) {
          RECT wr{};
          GetWindowRect(hwnd, &wr);
          RECT work = GetCurrentMonitorWorkArea(hwnd);
          const int snapIn = work.top + g_state.Scaled(12);
          const int snapOut = work.top + g_state.Scaled(24);
          if (wr.top <= snapIn) {
            g_state.dockState = DockState::DockedExpanded;
            SetWindowPos(hwnd, HWND_TOPMOST, wr.left, work.top, 0, 0,
                         SWP_NOSIZE | SWP_NOACTIVATE);
          } else if (wr.top > snapOut) {
            g_state.dockState = DockState::Floating;
          }
          g_state.pressedButtonIndex = -1;
          g_state.dirty = true;
          RedrawIfNeeded(hwnd);
          return 0;
        }
      }

      const int pressed = g_state.pressedButtonIndex;
      g_state.pressedButtonIndex = -1;
      const int hit = g_state.HitTest(pt);
      if (hit >= 0 && (hit == pressed || (!wasMoved && wasDragging && hit == 0))) {
        const MiniBarAction act = g_state.buttons[hit].action;
        if (act == MiniBarAction::Screenshot) {
          g_state.flashActive = true;
          SetTimer(hwnd, TIMER_FLASH_ID, 150, nullptr);
        } else if (act == MiniBarAction::MinimizeMiniBar) {
          RECT wr{};
          GetWindowRect(hwnd, &wr);
          RECT work = GetCurrentMonitorWorkArea(hwnd);
          SetWindowPos(hwnd, HWND_TOPMOST, wr.left, work.top, 0, 0,
                       SWP_NOSIZE | SWP_NOACTIVATE);
          g_state.dockState = DockState::DockedExpanded;
          SetDockCollapsed(hwnd, true);
          EmitAction(act);
          return 0;
        } else if (act == MiniBarAction::HideMiniBar) {
          ClosePopup();
          EmitAction(act);
          g_running.store(false);
          PostMessageW(hwnd, WM_CLOSE, 0, 0);
          return 0;
        } else if (act == MiniBarAction::OpenSysAudioOptions ||
                   act == MiniBarAction::OpenMicOptions ||
                   act == MiniBarAction::OpenWebcamOptions) {
          PopupKind nextKind = PopupKind::Speaker;
          if (act == MiniBarAction::OpenMicOptions) nextKind = PopupKind::Mic;
          else if (act == MiniBarAction::OpenWebcamOptions) nextKind = PopupKind::Webcam;
          if (g_popupKind == nextKind) {
            ClosePopup();
          } else {
            g_popupKind = nextKind;
            PopTooltip();
            RenderPopup();
          }
          return 0;
        }
        EmitAction(act);
      }
      g_state.dirty = true;
      RedrawIfNeeded(hwnd);
      if (g_popupKind != PopupKind::None) {
        RenderPopup();
      }
      return 0;
    }

    case WM_TIMER: {
      if (wp == TIMER_BLINK_ID) {
        if (g_state.data.recState == RecState::Recording) {
          g_state.blinkOn = !g_state.blinkOn;
          g_state.dirty = true;
          RedrawIfNeeded(hwnd);
        }
        return 0;
      }
      if (wp == TIMER_FLASH_ID) {
        KillTimer(hwnd, TIMER_FLASH_ID);
        g_state.flashActive = false;
        g_state.dirty = true;
        RedrawIfNeeded(hwnd);
        return 0;
      }
      if (wp == TIMER_AUTOHIDE_ID) {
        KillTimer(hwnd, TIMER_AUTOHIDE_ID);
        g_autoHideArmed = false;
        if (!g_isDragging && g_state.dockState == DockState::DockedExpanded) {
          POINT cur{};
          GetCursorPos(&cur);
          RECT wr{};
          GetWindowRect(hwnd, &wr);
          InflateRect(&wr, g_state.Scaled(10), g_state.Scaled(10));
          if (!PtInRect(&wr, cur)) {
            SetDockCollapsed(hwnd, true);
          }
        }
        return 0;
      }
      if (wp == TIMER_POLL_ID) {
        POINT cur{};
        GetCursorPos(&cur);
        RECT wr{};
        GetWindowRect(hwnd, &wr);
        RECT padded = wr;
        InflateRect(&padded, g_state.Scaled(8), g_state.Scaled(8));
        const bool inside = PtInRect(&padded, cur) != FALSE;

        if (!inside && g_state.hoverButtonIndex != -1 && !g_isDragging) {
          g_state.hoverButtonIndex = -1;
          PopTooltip();
          g_state.dirty = true;
          RedrawIfNeeded(hwnd);
        }
        if (g_state.dockState == DockState::DockedExpanded && !inside &&
            !g_isDragging) {
          if (!g_autoHideArmed) {
            g_autoHideArmed = true;
            SetTimer(hwnd, TIMER_AUTOHIDE_ID, 1500, nullptr);
          }
        } else if (inside && g_autoHideArmed) {
          KillTimer(hwnd, TIMER_AUTOHIDE_ID);
          g_autoHideArmed = false;
        }
        return 0;
      }
      return 0;
    }

    case WM_CLOSE: {
      KillTimer(hwnd, TIMER_POLL_ID);
      KillTimer(hwnd, TIMER_BLINK_ID);
      KillTimer(hwnd, TIMER_FLASH_ID);
      KillTimer(hwnd, TIMER_AUTOHIDE_ID);
      PopTooltip();
      DestroyWindow(hwnd);
      return 0;
    }

    case WM_DESTROY: {
      KillTimer(hwnd, TIMER_POLL_ID);
      KillTimer(hwnd, TIMER_BLINK_ID);
      KillTimer(hwnd, TIMER_FLASH_ID);
      KillTimer(hwnd, TIMER_AUTOHIDE_ID);
      ClosePopup();
      PopTooltip();
      if (g_popupHwnd && IsWindow(g_popupHwnd)) {
        DestroyWindow(g_popupHwnd);
        g_popupHwnd = nullptr;
      }
      if (g_tooltipHwnd && IsWindow(g_tooltipHwnd)) {
        DestroyWindow(g_tooltipHwnd);
        g_tooltipHwnd = nullptr;
      }
      PostQuitMessage(0);
      return 0;
    }
  }
  return DefWindowProcW(hwnd, msg, wp, lp);
}

void MiniBarThreadProc() {
  Gdiplus::GdiplusStartupInput gdiInput;
  ULONG_PTR gdiToken = 0;
  Gdiplus::GdiplusStartup(&gdiToken, &gdiInput, nullptr);

  INITCOMMONCONTROLSEX icc{sizeof(icc), ICC_WIN95_CLASSES};
  InitCommonControlsEx(&icc);

  WNDCLASSEXW wc{};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = MiniBarWndProc;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
  wc.lpszClassName = L"GMTPC_BandicamMiniBar";
  RegisterClassExW(&wc);

  g_renderer = new MiniBarRenderer();
  g_hwnd = CreateWindowExW(
      WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW,
      wc.lpszClassName, L"GMTPC MiniBar", WS_POPUP, 100, 20, 540, 44, nullptr,
      nullptr, wc.hInstance, nullptr);

  MSG msg{};
  while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
    TranslateMessage(&msg);
    DispatchMessageW(&msg);
  }

  delete g_renderer;
  g_renderer = nullptr;
  g_hwnd = nullptr;
  UnregisterClassW(wc.lpszClassName, wc.hInstance);
  Gdiplus::GdiplusShutdown(gdiToken);
}

}  // namespace

extern "C" {

__declspec(dllexport) void __stdcall gmtpc_minibar_set_callback(
    MiniBarActionCallback cb) {
  std::lock_guard<std::mutex> lock(g_cbMutex);
  g_actionCallback = cb;
}

__declspec(dllexport) void __stdcall gmtpc_minibar_set_option_callback(
    MiniBarOptionCallback cb) {
  std::lock_guard<std::mutex> lock(g_optCbMutex);
  g_optionCallback = cb;
}

__declspec(dllexport) void __stdcall gmtpc_minibar_set_webcam_name(
    const char* nameUtf8) {
  std::wstring w = Utf8ToWide(nameUtf8);
  g_camDeviceName = w.empty() ? L"Default / Auto Webcam" : w;
  if (g_popupKind == PopupKind::Webcam) {
    RenderPopup();
  }
}

__declspec(dllexport) void __stdcall gmtpc_minibar_show() {
  if (g_running.load()) return;
  if (g_thread.joinable()) {
    g_thread.join();
  }
  g_running.store(true);
  g_thread = std::thread(MiniBarThreadProc);
}

__declspec(dllexport) void __stdcall gmtpc_minibar_hide() {
  if (!g_running.exchange(false)) return;
  HWND hwnd = g_hwnd;
  if (hwnd && IsWindow(hwnd)) {
    PostMessageW(hwnd, WM_CLOSE, 0, 0);
  }
  if (g_thread.joinable()) {
    g_thread.detach();
  }
}

__declspec(dllexport) void __stdcall gmtpc_minibar_update_full(
    const char* timeUtf8,
    double fps,
    const char* sizeUtf8,
    int recState,
    int captureMode,
    int micMuted,
    int sysMuted,
    int camOn,
    int stealthOn) {
  {
    std::lock_guard<std::mutex> lock(g_snapMutex);
    g_pendingSnapshot.timeText = Utf8ToWide(timeUtf8);
    if (g_pendingSnapshot.timeText.empty()) {
      g_pendingSnapshot.timeText = L"00:00:00";
    }
    g_pendingSnapshot.fps = fps;
    g_pendingSnapshot.sizeText = Utf8ToWide(sizeUtf8);
    if (g_pendingSnapshot.sizeText.empty()) {
      g_pendingSnapshot.sizeText = L"0 MB";
    }
    g_pendingSnapshot.recState = static_cast<RecState>(recState);
    g_pendingSnapshot.captureMode = static_cast<CaptureMode>(captureMode);
    g_pendingSnapshot.micMuted = (micMuted != 0);
    g_pendingSnapshot.sysMuted = (sysMuted != 0);
    g_pendingSnapshot.camOn = (camOn != 0);
    g_pendingSnapshot.stealthOn = (stealthOn != 0);
  }
  if (g_hwnd && IsWindow(g_hwnd)) {
    PostMessageW(g_hwnd, WM_GMTPC_MINIBAR_UPDATE, 0, 0);
  }
}

__declspec(dllexport) void __stdcall gmtpc_minibar_update(const char* timeUtf8,
                                                          int isRec) {
  gmtpc_minibar_update_full(timeUtf8, 0.0, "0 MB", isRec ? 1 : 0, 0, 0, 0, 0,
                            0);
}

}  // extern "C"
