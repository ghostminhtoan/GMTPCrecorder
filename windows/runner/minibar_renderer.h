#pragma once

#include <windows.h>
#include "minibar_state.h"

namespace gmtpc_minibar {

class MiniBarRenderer {
 public:
  MiniBarRenderer() = default;
  ~MiniBarRenderer();

  MiniBarRenderer(const MiniBarRenderer&) = delete;
  MiniBarRenderer& operator=(const MiniBarRenderer&) = delete;

  void Render(HWND hwnd, const MiniBarState& state);
  void Release();

 private:
  void EnsureSurface(int w, int h);

  HDC memDc_ = nullptr;
  HBITMAP dib_ = nullptr;
  HBITMAP oldBmp_ = nullptr;
  void* bits_ = nullptr;
  int surfW_ = 0;
  int surfH_ = 0;
};

}  // namespace gmtpc_minibar
