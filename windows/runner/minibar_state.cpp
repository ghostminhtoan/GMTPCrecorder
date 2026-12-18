#include "minibar_state.h"

#include <algorithm>
#include <cmath>

namespace gmtpc_minibar {

int MiniBarState::Scaled(int px) const {
  return static_cast<int>(std::lround(px * dpiScale));
}

void MiniBarState::RebuildLayout(float scale) {
  dpiScale = (scale < 0.75f) ? 1.0f : scale;
  collapsedHeight = std::max(5, Scaled(6));
  height = Scaled(44);

  buttons.clear();

  const int padX = Scaled(8);
  const int btnSize = Scaled(28);
  const int btnGap = Scaled(4);
  const int y = (height - btnSize) / 2;
  int x = padX;

  // 0: Drag Handle / Capture Mode
  const int modeW = Scaled(34);
  dragRect = RECT{x, Scaled(4), x + modeW, height - Scaled(4)};
  std::wstring modeTip = L"Mode: Fullscreen (Drag to move)";
  if (data.captureMode == CaptureMode::Region) {
    modeTip = L"Mode: Region (Drag to move)";
  } else if (data.captureMode == CaptureMode::Window) {
    modeTip = L"Mode: Window (Drag to move)";
  }
  buttons.push_back(MiniBarButton{0, MiniBarAction::CycleCaptureMode,
                                  RECT{x, y, x + modeW, y + btnSize}, modeTip,
                                  true});
  x += modeW + Scaled(8);

  // Status + Timer + FPS/Size
  const int statusW = Scaled(170);
  statusRect = RECT{x, Scaled(4), x + statusW, height - Scaled(4)};
  x += statusW + Scaled(8);

  // 1: REC / Stop
  buttons.push_back(MiniBarButton{
      1, MiniBarAction::ToggleRecord, RECT{x, y, x + btnSize, y + btnSize},
      data.recState == RecState::Idle ? L"Record (Start)" : L"Stop Recording",
      true});
  x += btnSize + btnGap;

  // 2: Pause / Resume (chỉ hiện rõ khi đang quay/tạm dừng)
  if (data.recState != RecState::Idle) {
    buttons.push_back(MiniBarButton{
        2, MiniBarAction::TogglePause, RECT{x, y, x + btnSize, y + btnSize},
        data.recState == RecState::Paused ? L"Resume Recording"
                                          : L"Pause Recording",
        true});
    x += btnSize + btnGap;
  }

  // 3: Screenshot
  buttons.push_back(MiniBarButton{3, MiniBarAction::Screenshot,
                                  RECT{x, y, x + btnSize, y + btnSize},
                                  L"Screenshot", true});
  x += btnSize + Scaled(8);

  const int arrowW = Scaled(12);

  // 4: Mic + Arrow
  buttons.push_back(MiniBarButton{
      4, MiniBarAction::ToggleMic, RECT{x, y, x + btnSize, y + btnSize},
      data.micMuted ? L"Mic: Muted (Click to Unmute)" : L"Mic: On (Click to Mute)",
      true});
  x += btnSize;
  buttons.push_back(MiniBarButton{
      11, MiniBarAction::OpenMicOptions, RECT{x, y, x + arrowW, y + btnSize},
      L"Microphone Options", true});
  x += arrowW + btnGap;

  // 5: System Audio + Arrow
  buttons.push_back(MiniBarButton{
      5, MiniBarAction::ToggleSysAudio, RECT{x, y, x + btnSize, y + btnSize},
      data.sysMuted ? L"Speaker: Muted (Click to Unmute)"
                    : L"Speaker: On (Click to Mute)",
      true});
  x += btnSize;
  buttons.push_back(MiniBarButton{
      12, MiniBarAction::OpenSysAudioOptions,
      RECT{x, y, x + arrowW, y + btnSize}, L"Speaker Options", true});
  x += arrowW + btnGap;

  // 6: Webcam + Arrow
  buttons.push_back(MiniBarButton{
      6, MiniBarAction::ToggleWebcam, RECT{x, y, x + btnSize, y + btnSize},
      data.camOn ? L"Webcam: On (Click to Off)" : L"Webcam: Off (Click to On)",
      true});
  x += btnSize;
  buttons.push_back(MiniBarButton{
      13, MiniBarAction::OpenWebcamOptions, RECT{x, y, x + arrowW, y + btnSize},
      L"Webcam Options", true});
  x += arrowW + Scaled(8);

  // 7: Restore Main Window
  buttons.push_back(MiniBarButton{7, MiniBarAction::RestoreMainWindow,
                                  RECT{x, y, x + btnSize, y + btnSize},
                                  L"Show GMTPC Window", true});
  x += btnSize + btnGap;

  // 8: Minimize MiniBar (thu gọn thành tab mỏng)
  buttons.push_back(MiniBarButton{8, MiniBarAction::MinimizeMiniBar,
                                  RECT{x, y, x + btnSize, y + btnSize},
                                  L"Minimize MiniBar", true});
  x += btnSize + btnGap;

  // 9: Hide MiniBar
  buttons.push_back(MiniBarButton{9, MiniBarAction::HideMiniBar,
                                  RECT{x, y, x + btnSize, y + btnSize},
                                  L"Hide MiniBar", true});
  x += btnSize + padX;

  width = x;
  dirty = true;
}

int MiniBarState::HitTest(POINT pt) const {
  if (dockState == DockState::DockedCollapsed) {
    return -1;
  }
  for (size_t i = 0; i < buttons.size(); ++i) {
    if (buttons[i].enabled && PtInRect(&buttons[i].rect, pt)) {
      return static_cast<int>(i);
    }
  }
  return -1;
}

}  // namespace gmtpc_minibar
