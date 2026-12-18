#include "minibar_renderer.h"

#include <gdiplus.h>
#include <cstdio>
#include <cstring>

namespace gmtpc_minibar {

namespace {

void AddRoundRectPath(Gdiplus::GraphicsPath& path,
                      Gdiplus::REAL x,
                      Gdiplus::REAL y,
                      Gdiplus::REAL w,
                      Gdiplus::REAL h,
                      Gdiplus::REAL r) {
  const Gdiplus::REAL d = r * 2.0f;
  path.Reset();
  if (r <= 0.5f) {
    path.AddRectangle(Gdiplus::RectF(x, y, w, h));
    return;
  }
  path.AddArc(x, y, d, d, 180.0f, 90.0f);
  path.AddArc(x + w - d, y, d, d, 270.0f, 90.0f);
  path.AddArc(x + w - d, y + h - d, d, d, 0.0f, 90.0f);
  path.AddArc(x, y + h - d, d, d, 90.0f, 90.0f);
  path.CloseFigure();
}

void DrawButtonIcon(Gdiplus::Graphics& g,
                    const MiniBarButton& btn,
                    const MiniBarState& state,
                    bool hovered,
                    bool pressed) {
  const Gdiplus::REAL cx =
      (btn.rect.left + btn.rect.right) * 0.5f;
  const Gdiplus::REAL cy =
      (btn.rect.top + btn.rect.bottom) * 0.5f;
  const Gdiplus::REAL s = state.dpiScale;

  if (hovered || pressed) {
    Gdiplus::GraphicsPath bgPath;
    AddRoundRectPath(bgPath, static_cast<Gdiplus::REAL>(btn.rect.left),
                     static_cast<Gdiplus::REAL>(btn.rect.top),
                     static_cast<Gdiplus::REAL>(btn.rect.right - btn.rect.left),
                     static_cast<Gdiplus::REAL>(btn.rect.bottom - btn.rect.top),
                     6.0f * s);
    Gdiplus::SolidBrush hoverBrush(
        pressed ? Gdiplus::Color(80, 0, 240, 255)
                : Gdiplus::Color(45, 0, 240, 255));
    g.FillPath(&hoverBrush, &bgPath);
  }

  switch (btn.action) {
    case MiniBarAction::CycleCaptureMode: {
      Gdiplus::Pen pen(Gdiplus::Color(255, 0, 240, 255), 1.6f * s);
      if (state.data.captureMode == CaptureMode::Full) {
        g.DrawRectangle(&pen, cx - 7 * s, cy - 5 * s, 14 * s, 10 * s);
      } else if (state.data.captureMode == CaptureMode::Region) {
        pen.SetDashStyle(Gdiplus::DashStyleDash);
        g.DrawRectangle(&pen, cx - 7 * s, cy - 5 * s, 14 * s, 10 * s);
      } else {
        g.DrawRectangle(&pen, cx - 7 * s, cy - 5 * s, 14 * s, 10 * s);
        g.DrawLine(&pen, cx - 7 * s, cy - 2 * s, cx + 7 * s, cy - 2 * s);
      }
      break;
    }
    case MiniBarAction::ToggleRecord: {
      if (state.data.recState == RecState::Idle) {
        Gdiplus::SolidBrush recBrush(Gdiplus::Color(255, 255, 45, 85));
        g.FillEllipse(&recBrush, cx - 6.5f * s, cy - 6.5f * s, 13 * s, 13 * s);
      } else {
        Gdiplus::SolidBrush stopBrush(Gdiplus::Color(255, 255, 60, 80));
        g.FillRectangle(&stopBrush, cx - 5.5f * s, cy - 5.5f * s, 11 * s,
                        11 * s);
      }
      break;
    }
    case MiniBarAction::TogglePause: {
      if (state.data.recState == RecState::Paused) {
        Gdiplus::PointF pts[3] = {
            {cx - 4 * s, cy - 6 * s},
            {cx + 6 * s, cy},
            {cx - 4 * s, cy + 6 * s},
        };
        Gdiplus::SolidBrush playBrush(Gdiplus::Color(255, 0, 230, 118));
        g.FillPolygon(&playBrush, pts, 3);
      } else {
        Gdiplus::SolidBrush pauseBrush(Gdiplus::Color(255, 255, 184, 0));
        g.FillRectangle(&pauseBrush, cx - 5 * s, cy - 5.5f * s, 3.5f * s,
                        11 * s);
        g.FillRectangle(&pauseBrush, cx + 1.5f * s, cy - 5.5f * s, 3.5f * s,
                        11 * s);
      }
      break;
    }
    case MiniBarAction::Screenshot: {
      Gdiplus::Pen pen(Gdiplus::Color(255, 220, 235, 250), 1.6f * s);
      g.DrawRectangle(&pen, cx - 7 * s, cy - 4.5f * s, 14 * s, 9.5f * s);
      g.DrawEllipse(&pen, cx - 2.8f * s, cy - 2.2f * s, 5.6f * s, 5.6f * s);
      break;
    }
    case MiniBarAction::ToggleMic: {
      const Gdiplus::Color col = state.data.micMuted
                                     ? Gdiplus::Color(255, 255, 70, 90)
                                     : Gdiplus::Color(255, 0, 230, 118);
      Gdiplus::Pen pen(col, 1.6f * s);
      g.DrawRectangle(&pen, cx - 2.5f * s, cy - 6 * s, 5 * s, 8 * s);
      g.DrawArc(&pen, cx - 5 * s, cy - 3 * s, 10 * s, 8 * s, 0.0f, 180.0f);
      g.DrawLine(&pen, cx, cy + 5 * s, cx, cy + 7.5f * s);
      if (state.data.micMuted) {
        g.DrawLine(&pen, cx - 6 * s, cy - 6 * s, cx + 6 * s, cy + 6 * s);
      }
      break;
    }
    case MiniBarAction::ToggleSysAudio: {
      const Gdiplus::Color col = state.data.sysMuted
                                     ? Gdiplus::Color(255, 255, 70, 90)
                                     : Gdiplus::Color(255, 0, 240, 255);
      Gdiplus::Pen pen(col, 1.6f * s);
      g.DrawRectangle(&pen, cx - 6 * s, cy - 3 * s, 3.5f * s, 6 * s);
      g.DrawLine(&pen, cx - 2.5f * s, cy - 3 * s, cx + 2 * s, cy - 6 * s);
      g.DrawLine(&pen, cx + 2 * s, cy - 6 * s, cx + 2 * s, cy + 6 * s);
      g.DrawLine(&pen, cx + 2 * s, cy + 6 * s, cx - 2.5f * s, cy + 3 * s);
      if (!state.data.sysMuted) {
        g.DrawArc(&pen, cx + 2 * s, cy - 4 * s, 5 * s, 8 * s, -60.0f, 120.0f);
      } else {
        g.DrawLine(&pen, cx - 6 * s, cy - 6 * s, cx + 6 * s, cy + 6 * s);
      }
      break;
    }
    case MiniBarAction::ToggleWebcam: {
      const Gdiplus::Color col = state.data.camOn
                                     ? Gdiplus::Color(255, 0, 240, 255)
                                     : Gdiplus::Color(255, 140, 155, 180);
      Gdiplus::Pen pen(col, 1.6f * s);
      g.DrawRectangle(&pen, cx - 7 * s, cy - 4.5f * s, 9.5f * s, 9 * s);
      g.DrawLine(&pen, cx + 2.5f * s, cy - 1.5f * s, cx + 7 * s, cy - 4 * s);
      g.DrawLine(&pen, cx + 7 * s, cy - 4 * s, cx + 7 * s, cy + 4 * s);
      g.DrawLine(&pen, cx + 7 * s, cy + 4 * s, cx + 2.5f * s, cy + 1.5f * s);
      break;
    }
    case MiniBarAction::RestoreMainWindow: {
      Gdiplus::Pen pen(Gdiplus::Color(255, 200, 215, 235), 1.6f * s);
      g.DrawRectangle(&pen, cx - 5.5f * s, cy - 5 * s, 11 * s, 10 * s);
      g.DrawLine(&pen, cx - 5.5f * s, cy - 2 * s, cx + 5.5f * s, cy - 2 * s);
      break;
    }
    case MiniBarAction::MinimizeMiniBar: {
      Gdiplus::Pen pen(Gdiplus::Color(255, 200, 215, 235), 1.8f * s);
      g.DrawLine(&pen, cx - 5 * s, cy + 3 * s, cx + 5 * s, cy + 3 * s);
      break;
    }
    case MiniBarAction::OpenMicOptions:
    case MiniBarAction::OpenSysAudioOptions:
    case MiniBarAction::OpenWebcamOptions: {
      Gdiplus::PointF pts[3] = {
          {cx - 3.2f * s, cy - 1.5f * s},
          {cx + 3.2f * s, cy - 1.5f * s},
          {cx, cy + 2.2f * s},
      };
      Gdiplus::SolidBrush arrowBrush(Gdiplus::Color(255, 180, 205, 230));
      g.FillPolygon(&arrowBrush, pts, 3);
      break;
    }
    case MiniBarAction::HideMiniBar: {
      Gdiplus::Pen pen(Gdiplus::Color(255, 200, 215, 235), 1.8f * s);
      g.DrawLine(&pen, cx - 4.5f * s, cy - 4.5f * s, cx + 4.5f * s,
                 cy + 4.5f * s);
      g.DrawLine(&pen, cx + 4.5f * s, cy - 4.5f * s, cx - 4.5f * s,
                 cy + 4.5f * s);
      break;
    }
  }
}

}  // namespace

MiniBarRenderer::~MiniBarRenderer() { Release(); }

void MiniBarRenderer::Release() {
  if (memDc_ && oldBmp_) {
    SelectObject(memDc_, oldBmp_);
    oldBmp_ = nullptr;
  }
  if (dib_) {
    DeleteObject(dib_);
    dib_ = nullptr;
    bits_ = nullptr;
  }
  if (memDc_) {
    DeleteDC(memDc_);
    memDc_ = nullptr;
  }
  surfW_ = 0;
  surfH_ = 0;
}

void MiniBarRenderer::EnsureSurface(int w, int h) {
  if (memDc_ && dib_ && surfW_ == w && surfH_ == h) {
    return;
  }
  Release();
  HDC screenDc = GetDC(nullptr);
  memDc_ = CreateCompatibleDC(screenDc);
  ReleaseDC(nullptr, screenDc);

  BITMAPINFO bmi{};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = w;
  bmi.bmiHeader.biHeight = -h;  // top-down
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;

  dib_ = CreateDIBSection(memDc_, &bmi, DIB_RGB_COLORS, &bits_, nullptr, 0);
  if (dib_) {
    oldBmp_ = static_cast<HBITMAP>(SelectObject(memDc_, dib_));
    surfW_ = w;
    surfH_ = h;
  }
}

void MiniBarRenderer::Render(HWND hwnd, const MiniBarState& state) {
  if (!hwnd || !IsWindow(hwnd)) return;

  const bool collapsed = (state.dockState == DockState::DockedCollapsed);
  const int w = state.width;
  const int h = collapsed ? state.collapsedHeight : state.height;
  if (w <= 0 || h <= 0) return;

  EnsureSurface(w, h);
  if (!memDc_ || !bits_) return;

  std::memset(bits_, 0, static_cast<size_t>(w) * static_cast<size_t>(h) * 4);

  {
    Gdiplus::Graphics g(memDc_);
    g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
    g.SetTextRenderingHint(Gdiplus::TextRenderingHintClearTypeGridFit);

    const Gdiplus::REAL s = state.dpiScale;

    if (collapsed) {
      Gdiplus::Color barColor(235, 30, 46, 74);
      if (state.data.recState == RecState::Recording) {
        barColor = state.blinkOn ? Gdiplus::Color(245, 255, 23, 68)
                                 : Gdiplus::Color(200, 180, 20, 50);
      } else if (state.data.recState == RecState::Paused) {
        barColor = Gdiplus::Color(245, 255, 184, 0);
      }
      Gdiplus::GraphicsPath tabPath;
      AddRoundRectPath(tabPath, 0.0f, 0.0f, static_cast<Gdiplus::REAL>(w),
                       static_cast<Gdiplus::REAL>(h), 3.0f * s);
      Gdiplus::SolidBrush tabBrush(barColor);
      g.FillPath(&tabBrush, &tabPath);
    } else {
      Gdiplus::GraphicsPath bgPath;
      AddRoundRectPath(bgPath, 0.5f, 0.5f, static_cast<Gdiplus::REAL>(w - 1),
                       static_cast<Gdiplus::REAL>(h - 1), 10.0f * s);
      Gdiplus::SolidBrush bgBrush(
          state.flashActive ? Gdiplus::Color(245, 28, 52, 84)
                            : Gdiplus::Color(238, 13, 19, 34));
      g.FillPath(&bgBrush, &bgPath);

      Gdiplus::Pen borderPen(
          state.flashActive ? Gdiplus::Color(255, 255, 255, 255)
                            : Gdiplus::Color(220, 0, 240, 255),
          1.4f * s);
      g.DrawPath(&borderPen, &bgPath);

      // Status dot
      Gdiplus::Color dotCol(255, 120, 135, 160);
      if (state.data.recState == RecState::Recording) {
        dotCol = state.blinkOn ? Gdiplus::Color(255, 255, 23, 68)
                               : Gdiplus::Color(110, 255, 23, 68);
      } else if (state.data.recState == RecState::Paused) {
        dotCol = Gdiplus::Color(255, 255, 184, 0);
      }
      Gdiplus::SolidBrush dotBrush(dotCol);
      const Gdiplus::REAL dotX =
          static_cast<Gdiplus::REAL>(state.statusRect.left);
      const Gdiplus::REAL dotY = (h - 9.0f * s) * 0.5f;
      g.FillEllipse(&dotBrush, dotX, dotY, 9.0f * s, 9.0f * s);

      // Timer + FPS/Size text
      Gdiplus::FontFamily fontFam(L"Consolas");
      Gdiplus::Font timeFont(&fontFam, 12.5f * s, Gdiplus::FontStyleBold,
                             Gdiplus::UnitPixel);
      Gdiplus::Font subFont(&fontFam, 10.5f * s, Gdiplus::FontStyleRegular,
                            Gdiplus::UnitPixel);
      Gdiplus::SolidBrush timeBrush(Gdiplus::Color(255, 240, 246, 255));
      Gdiplus::SolidBrush subBrush(Gdiplus::Color(255, 0, 240, 255));

      Gdiplus::RectF timeRect(dotX + 14.0f * s, 4.0f * s, 80.0f * s,
                              h - 8.0f * s);
      Gdiplus::StringFormat sf;
      sf.SetLineAlignment(Gdiplus::StringAlignmentCenter);
      g.DrawString(state.data.timeText.c_str(), -1, &timeFont, timeRect, &sf,
                   &timeBrush);

      wchar_t subBuf[64]{};
      std::swprintf(subBuf, 64, L"%.0f FPS | %ls", state.data.fps,
                    state.data.sizeText.c_str());
      Gdiplus::RectF subRect(dotX + 92.0f * s, 4.0f * s, 86.0f * s,
                             h - 8.0f * s);
      g.DrawString(subBuf, -1, &subFont, subRect, &sf, &subBrush);

      // Buttons
      for (size_t i = 0; i < state.buttons.size(); ++i) {
        const bool hovered = (static_cast<int>(i) == state.hoverButtonIndex);
        const bool pressed = (static_cast<int>(i) == state.pressedButtonIndex);
        DrawButtonIcon(g, state.buttons[i], state, hovered, pressed);
      }
    }
  }

  POINT ptSrc{0, 0};
  SIZE sizeWnd{w, h};
  BLENDFUNCTION bf{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  UpdateLayeredWindow(hwnd, nullptr, nullptr, &sizeWnd, memDc_, &ptSrc, 0, &bf,
                      ULW_ALPHA);
}

}  // namespace gmtpc_minibar
