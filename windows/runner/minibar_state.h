#pragma once

#include <windows.h>
#include <cstdint>
#include <string>
#include <vector>

namespace gmtpc_minibar {

enum class DockState : int {
  Floating = 0,
  DockedExpanded = 1,
  DockedCollapsed = 2,
};

enum class RecState : int {
  Idle = 0,
  Recording = 1,
  Paused = 2,
};

enum class CaptureMode : int {
  Full = 0,
  Region = 1,
  Window = 2,
};

enum class MiniBarAction : int32_t {
  ToggleRecord = 0,
  TogglePause = 1,
  StopRecord = 2,
  Screenshot = 3,
  ToggleMic = 4,
  ToggleSysAudio = 5,
  ToggleWebcam = 6,
  CycleCaptureMode = 7,
  RestoreMainWindow = 8,
  HideMiniBar = 9,
  MinimizeMiniBar = 10,
  OpenMicOptions = 11,
  OpenSysAudioOptions = 12,
  OpenWebcamOptions = 13,
};

struct MiniBarButton {
  int id = -1;
  MiniBarAction action = MiniBarAction::ToggleRecord;
  RECT rect{};
  std::wstring tooltip;
  bool enabled = true;
};

struct MiniBarSnapshot {
  std::wstring timeText = L"00:00:00";
  double fps = 0.0;
  std::wstring sizeText = L"0 MB";
  RecState recState = RecState::Idle;
  CaptureMode captureMode = CaptureMode::Full;
  bool micMuted = false;
  bool sysMuted = false;
  bool camOn = false;
  bool stealthOn = false;
};

struct MiniBarState {
  DockState dockState = DockState::Floating;
  MiniBarSnapshot data;

  float dpiScale = 1.0f;
  int width = 540;
  int height = 44;
  int collapsedHeight = 6;

  int hoverButtonIndex = -1;
  int pressedButtonIndex = -1;
  bool flashActive = false;
  bool blinkOn = true;
  bool dirty = true;

  std::vector<MiniBarButton> buttons;
  RECT dragRect{};
  RECT statusRect{};

  void RebuildLayout(float scale);
  int HitTest(POINT pt) const;
  int Scaled(int px) const;
};

}  // namespace gmtpc_minibar
