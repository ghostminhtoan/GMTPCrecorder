#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>
#include <dbghelp.h>
#include <cstdio>
#include <string>

#include "flutter_window.h"
#include "utils.h"

namespace {

std::wstring GetCrashOutputDir() {
  wchar_t exePath[MAX_PATH]{};
  GetModuleFileNameW(nullptr, exePath, MAX_PATH);
  std::wstring dir(exePath);
  size_t pos = dir.find_last_of(L"\\/");
  if (pos != std::wstring::npos) {
    dir = dir.substr(0, pos);
  }
  return dir;
}

LONG WINAPI GmtpcUnhandledExceptionFilter(EXCEPTION_POINTERS* pep) {
  SYSTEMTIME st{};
  GetLocalTime(&st);
  std::wstring dir = GetCrashOutputDir();

  wchar_t dmpPath[MAX_PATH]{};
  swprintf_s(dmpPath, L"%s\\gmtpc_crash_%04d%02d%02d_%02d%02d%02d.dmp",
             dir.c_str(), st.wYear, st.wMonth, st.wDay,
             st.wHour, st.wMinute, st.wSecond);

  HMODULE hDbg = LoadLibraryW(L"dbghelp.dll");
  if (hDbg) {
    using MiniDumpWriteDumpFn = BOOL(WINAPI*)(
        HANDLE, DWORD, HANDLE, MINIDUMP_TYPE,
        PMINIDUMP_EXCEPTION_INFORMATION,
        PMINIDUMP_USER_STREAM_INFORMATION,
        PMINIDUMP_CALLBACK_INFORMATION);
    auto fn = reinterpret_cast<MiniDumpWriteDumpFn>(
        GetProcAddress(hDbg, "MiniDumpWriteDump"));
    if (fn) {
      HANDLE hFile = CreateFileW(dmpPath, GENERIC_WRITE, 0, nullptr,
                                 CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
      if (hFile != INVALID_HANDLE_VALUE) {
        MINIDUMP_EXCEPTION_INFORMATION mei{};
        mei.ThreadId = GetCurrentThreadId();
        mei.ExceptionPointers = pep;
        mei.ClientPointers = FALSE;
        fn(GetCurrentProcess(), GetCurrentProcessId(), hFile,
           MiniDumpNormal, pep ? &mei : nullptr, nullptr, nullptr);
        CloseHandle(hFile);
      }
    }
    FreeLibrary(hDbg);
  }

  wchar_t logPath[MAX_PATH]{};
  swprintf_s(logPath, L"%s\\gmtpc_crash.log", dir.c_str());
  FILE* f = nullptr;
  if (_wfopen_s(&f, logPath, L"a, ccs=UTF-8") == 0 && f) {
    DWORD code = pep && pep->ExceptionRecord ? pep->ExceptionRecord->ExceptionCode : 0;
    void* addr = pep && pep->ExceptionRecord ? pep->ExceptionRecord->ExceptionAddress : nullptr;
    fwprintf(f, L"[%04d-%02d-%02d %02d:%02d:%02d] NATIVE CRASH code=0x%08lX addr=%p dump=%s\n",
             st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond,
             code, addr, dmpPath);
    fclose(f);
  }

  return EXCEPTION_CONTINUE_SEARCH;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  SetUnhandledExceptionFilter(GmtpcUnhandledExceptionFilter);
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // Ensure all child processes (e.g., ffmpeg.exe) are terminated automatically
  // by the Windows kernel when this process exits or during OS shutdown.
  HANDLE job = ::CreateJobObjectW(nullptr, nullptr);
  if (job != nullptr) {
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION jeli{};
    jeli.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    ::SetInformationJobObject(job, JobObjectExtendedLimitInformation, &jeli,
                              sizeof(jeli));
    ::AssignProcessToJobObject(job, ::GetCurrentProcess());
  }

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  bool isMiniBar = (command_line != nullptr &&
                    wcsstr(command_line, L"--minibar") != nullptr);

  FlutterWindow window(project);
  int screenW = ::GetSystemMetrics(SM_CXSCREEN);
  Win32Window::Point origin = isMiniBar
      ? Win32Window::Point((screenW - 525) / 2, 4)
      : Win32Window::Point(10, 10);
  Win32Window::Size size = isMiniBar
      ? Win32Window::Size(525, 42)
      : Win32Window::Size(1180, 820);
  const wchar_t* title = isMiniBar ? L"GMTPC MiniBar" : L"GMTPC recorder";
  if (!window.Create(title, origin, size)) {
    return EXIT_FAILURE;
  }
  if (isMiniBar) {
    HWND miniHwnd = window.GetHandle();
    if (miniHwnd) {
      LONG_PTR style = ::GetWindowLongPtrW(miniHwnd, GWL_STYLE);
      style &= ~(WS_CAPTION | WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU | WS_THICKFRAME);
      style |= WS_POPUP;
      ::SetWindowLongPtrW(miniHwnd, GWL_STYLE, style);
      LONG_PTR ex = ::GetWindowLongPtrW(miniHwnd, GWL_EXSTYLE);
      ex |= WS_EX_TOPMOST | WS_EX_TOOLWINDOW;
      ::SetWindowLongPtrW(miniHwnd, GWL_EXSTYLE, ex);
      ::SetWindowPos(miniHwnd, HWND_TOPMOST, (screenW - 525) / 2, 4, 525, 42,
                     SWP_FRAMECHANGED | SWP_SHOWWINDOW | SWP_NOACTIVATE);
    }
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
