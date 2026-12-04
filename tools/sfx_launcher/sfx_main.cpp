#include <windows.h>
#include <shlobj.h>
#include <cstdint>
#include <cstdio>
#include <string>

#define IDR_PAYLOAD_ZIP 101

static std::wstring FormatHex64(uint64_t val) {
  wchar_t buf[32];
  swprintf_s(buf, L"%016llx", static_cast<unsigned long long>(val));
  return buf;
}

static uint64_t Fnv1a64(const uint8_t* data, size_t size) {
  uint64_t h = 14695981039346656037ULL;
  for (size_t i = 0; i < size; ++i) {
    h ^= data[i];
    h *= 1099511628211ULL;
  }
  return h;
}

static bool FileExistsW(const std::wstring& path) {
  DWORD attr = GetFileAttributesW(path.c_str());
  return attr != INVALID_FILE_ATTRIBUTES && !(attr & FILE_ATTRIBUTE_DIRECTORY);
}

int APIENTRY wWinMain(HINSTANCE hInst, HINSTANCE, LPWSTR lpCmdLine, int) {
  HRSRC hRes = FindResourceW(hInst, MAKEINTRESOURCEW(IDR_PAYLOAD_ZIP), MAKEINTRESOURCEW(10));
  if (!hRes) return 1;
  DWORD resSize = SizeofResource(hInst, hRes);
  HGLOBAL hMem = LoadResource(hInst, hRes);
  if (!hMem) return 1;
  const uint8_t* bytes = static_cast<const uint8_t*>(LockResource(hMem));
  if (!bytes || resSize == 0) return 1;

  wchar_t selfPath[MAX_PATH]{};
  GetModuleFileNameW(nullptr, selfPath, MAX_PATH);
  std::wstring launcherDir(selfPath);
  size_t slash = launcherDir.find_last_of(L"\\/");
  if (slash != std::wstring::npos) {
    launcherDir = launcherDir.substr(0, slash);
  }

  wchar_t localAppData[MAX_PATH]{};
  if (FAILED(SHGetFolderPathW(nullptr, CSIDL_LOCAL_APPDATA, nullptr, 0, localAppData))) {
    return 1;
  }

  std::wstring hashStr = FormatHex64(Fnv1a64(bytes, resSize)).substr(0, 12);
  std::wstring baseDir = std::wstring(localAppData) + L"\\GMTPC_recorder";
  CreateDirectoryW(baseDir.c_str(), nullptr);

  std::wstring extractDir = baseDir + L"\\app_" + hashStr;
  std::wstring exePath = extractDir + L"\\gmtpc_recorder.exe";

  if (!FileExistsW(exePath)) {
    std::wstring tmpDir = extractDir + L"_tmp";
    CreateDirectoryW(tmpDir.c_str(), nullptr);

    std::wstring zipPath = baseDir + L"\\payload_" + hashStr + L".zip";
    HANDLE hFile = CreateFileW(zipPath.c_str(), GENERIC_WRITE, 0, nullptr,
                               CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (hFile != INVALID_HANDLE_VALUE) {
      DWORD written = 0;
      WriteFile(hFile, bytes, resSize, &written, nullptr);
      CloseHandle(hFile);

      std::wstring cmd = L"tar.exe -xf \"" + zipPath + L"\" -C \"" + tmpDir + L"\"";
      STARTUPINFOW si{};
      si.cb = sizeof(si);
      si.dwFlags = STARTF_USESHOWWINDOW;
      si.wShowWindow = SW_HIDE;
      PROCESS_INFORMATION pi{};
      if (CreateProcessW(nullptr, cmd.data(), nullptr, nullptr, FALSE,
                         CREATE_NO_WINDOW, nullptr, nullptr, &si, &pi)) {
        WaitForSingleObject(pi.hProcess, 120000);
        CloseHandle(pi.hProcess);
        CloseHandle(pi.hThread);
      }
      DeleteFileW(zipPath.c_str());
    }
    MoveFileW(tmpDir.c_str(), extractDir.c_str());
  }

  SetEnvironmentVariableW(L"GMTPC_PORTABLE_ROOT", launcherDir.c_str());

  std::wstring cmdLine = L"\"" + exePath + L"\" --portable-root=\"" + launcherDir + L"\"";
  if (lpCmdLine && lpCmdLine[0] != L'\0') {
    cmdLine += L" ";
    cmdLine += lpCmdLine;
  }

  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  if (!CreateProcessW(exePath.c_str(), cmdLine.data(), nullptr, nullptr, FALSE,
                      0, nullptr, extractDir.c_str(), &si, &pi)) {
    return 1;
  }
  CloseHandle(pi.hProcess);
  CloseHandle(pi.hThread);
  return 0;
}
