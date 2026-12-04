import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _EnumWindowsProcNative = Int32 Function(IntPtr hWnd, IntPtr lParam);
typedef _EnumWindowsNative = Int32 Function(
    Pointer<NativeFunction<_EnumWindowsProcNative>> lpEnumFunc, IntPtr lParam);
typedef _EnumWindowsDart = int Function(
    Pointer<NativeFunction<_EnumWindowsProcNative>> lpEnumFunc, int lParam);

typedef _IsWindowVisibleNative = Int32 Function(IntPtr hWnd);
typedef _IsWindowVisibleDart = int Function(int hWnd);

typedef _GetWindowTextLengthWNative = Int32 Function(IntPtr hWnd);
typedef _GetWindowTextLengthWDart = int Function(int hWnd);

typedef _GetWindowTextWNative = Int32 Function(
    IntPtr hWnd, Pointer<Utf16> lpString, Int32 nMaxCount);
typedef _GetWindowTextWDart = int Function(
    int hWnd, Pointer<Utf16> lpString, int nMaxCount);

typedef _GetForegroundWindowNative = IntPtr Function();
typedef _GetForegroundWindowDart = int Function();

typedef _FindWindowWNative = IntPtr Function(
    Pointer<Utf16> lpClassName, Pointer<Utf16> lpWindowName);
typedef _FindWindowWDart = int Function(
    Pointer<Utf16> lpClassName, Pointer<Utf16> lpWindowName);

typedef _SetWindowDisplayAffinityNative = Int32 Function(
    IntPtr hWnd, Uint32 dwAffinity);
typedef _SetWindowDisplayAffinityDart = int Function(
    int hWnd, int dwAffinity);

typedef _GetAsyncKeyStateNative = Int16 Function(Int32 vKey);
typedef _GetAsyncKeyStateDart = int Function(int vKey);

typedef _BeepNative = Int32 Function(Uint32 dwFreq, Uint32 dwDuration);
typedef _BeepDart = int Function(int dwFreq, int dwDuration);

typedef _PlaySoundWNative = Int32 Function(
    Pointer<Uint8> pszSound, IntPtr hmod, Uint32 fdwSound);
typedef _PlaySoundWDart = int Function(
    Pointer<Uint8> pszSound, int hmod, int fdwSound);

typedef _WaveOutGetNumDevsNative = Uint32 Function();
typedef _WaveOutGetNumDevsDart = int Function();

typedef _WaveOutGetDevCapsWNative = Uint32 Function(
    IntPtr uDeviceID, Pointer<Uint8> pwoc, Uint32 cbwoc);
typedef _WaveOutGetDevCapsWDart = int Function(
    int uDeviceID, Pointer<Uint8> pwoc, int cbwoc);

typedef _GmtpcStartLoopbackNative = Int32 Function(
    Pointer<Utf16> deviceName, Pointer<Utf16> wavPath, Float volume);
typedef _GmtpcStartLoopbackDart = int Function(
    Pointer<Utf16> deviceName, Pointer<Utf16> wavPath, double volume);

typedef _GmtpcStopLoopbackNative = Void Function();
typedef _GmtpcStopLoopbackDart = void Function();

typedef _GmtpcGetPeakNative = Float Function();
typedef _GmtpcGetPeakDart = double Function();

class WindowsNativeBridge {
  WindowsNativeBridge._();
  static final WindowsNativeBridge instance = WindowsNativeBridge._();

  DynamicLibrary? _user32;
  DynamicLibrary? _kernel32;
  DynamicLibrary? _winmm;
  DynamicLibrary? _selfExe;

  static final List<String> _collectedWindows = [];

  void _ensureLoaded() {
    if (!Platform.isWindows) return;
    _user32 ??= DynamicLibrary.open('user32.dll');
    _kernel32 ??= DynamicLibrary.open('kernel32.dll');
    _winmm ??= DynamicLibrary.open('winmm.dll');
    _selfExe ??= DynamicLibrary.executable();
  }

  bool startSpeakerLoopback(
      String deviceName, String wavPath, double volume) {
    if (!Platform.isWindows) return false;
    _ensureLoaded();
    try {
      final fn = _selfExe!.lookupFunction<_GmtpcStartLoopbackNative,
          _GmtpcStartLoopbackDart>('gmtpc_start_loopback');
      final devPtr = deviceName.toNativeUtf16();
      final pathPtr = wavPath.toNativeUtf16();
      try {
        return fn(devPtr, pathPtr, volume) != 0;
      } finally {
        calloc.free(devPtr);
        calloc.free(pathPtr);
      }
    } catch (_) {
      return false;
    }
  }

  void stopSpeakerLoopback() {
    if (!Platform.isWindows) return;
    _ensureLoaded();
    try {
      final fn = _selfExe!.lookupFunction<_GmtpcStopLoopbackNative,
          _GmtpcStopLoopbackDart>('gmtpc_stop_loopback');
      fn();
    } catch (_) {}
  }

  double getSpeakerPeak() {
    if (!Platform.isWindows) return 0.0;
    _ensureLoaded();
    try {
      final fn = _selfExe!
          .lookupFunction<_GmtpcGetPeakNative, _GmtpcGetPeakDart>(
              'gmtpc_get_speaker_peak');
      return fn().clamp(0.0, 1.0);
    } catch (_) {
      return 0.0;
    }
  }

  double getMicPeak() {
    if (!Platform.isWindows) return 0.0;
    _ensureLoaded();
    try {
      final fn = _selfExe!
          .lookupFunction<_GmtpcGetPeakNative, _GmtpcGetPeakDart>(
              'gmtpc_get_mic_peak');
      return fn().clamp(0.0, 1.0);
    } catch (_) {
      return 0.0;
    }
  }

  static int _enumWindowsCallback(int hWnd, int lParam) {
    final user32 = instance._user32!;
    final isVisible = user32
        .lookupFunction<_IsWindowVisibleNative, _IsWindowVisibleDart>(
            'IsWindowVisible');
    if (isVisible(hWnd) == 0) return 1;

    final getLen = user32.lookupFunction<_GetWindowTextLengthWNative,
        _GetWindowTextLengthWDart>('GetWindowTextLengthW');
    final len = getLen(hWnd);
    if (len <= 0) return 1;

    final getText = user32
        .lookupFunction<_GetWindowTextWNative, _GetWindowTextWDart>(
            'GetWindowTextW');
    final buf = calloc<Uint16>(len + 1);
    try {
      getText(hWnd, buf.cast<Utf16>(), len + 1);
      final title = buf.cast<Utf16>().toDartString().trim();
      if (title.isNotEmpty && title != 'GMTPC recorder') {
        _collectedWindows.add(title);
      }
    } finally {
      calloc.free(buf);
    }
    return 1;
  }

  List<String> enumerateOpenWindows() {
    if (!Platform.isWindows) return const [];
    _ensureLoaded();
    _collectedWindows.clear();
    final enumWin = _user32!
        .lookupFunction<_EnumWindowsNative, _EnumWindowsDart>('EnumWindows');
    final cb = Pointer.fromFunction<_EnumWindowsProcNative>(
        _enumWindowsCallback, 1);
    enumWin(cb, 0);
    return _collectedWindows.toSet().toList()..sort();
  }

  void setStealthMode(bool excludeFromCapture) {
    if (!Platform.isWindows) return;
    _ensureLoaded();
    final findWin = _user32!
        .lookupFunction<_FindWindowWNative, _FindWindowWDart>('FindWindowW');
    final titlePtr = 'GMTPC recorder'.toNativeUtf16();
    try {
      var hWnd = findWin(nullptr, titlePtr);
      if (hWnd == 0) {
        final getFg = _user32!.lookupFunction<_GetForegroundWindowNative,
            _GetForegroundWindowDart>('GetForegroundWindow');
        hWnd = getFg();
      }
      if (hWnd != 0) {
        final setAffinity = _user32!.lookupFunction<
            _SetWindowDisplayAffinityNative,
            _SetWindowDisplayAffinityDart>('SetWindowDisplayAffinity');
        // 0x11 = WDA_EXCLUDEFROMCAPTURE, 0x00 = WDA_NONE
        setAffinity(hWnd, excludeFromCapture ? 0x11 : 0x00);
      }
    } finally {
      calloc.free(titlePtr);
    }
  }

  bool isKeyPressed(int vkCode) {
    if (!Platform.isWindows) return false;
    _ensureLoaded();
    final getKey = _user32!
        .lookupFunction<_GetAsyncKeyStateNative, _GetAsyncKeyStateDart>(
            'GetAsyncKeyState');
    return (getKey(vkCode) & 0x8000) != 0;
  }

  void playBeep(int freq, int durationMs) {
    if (!Platform.isWindows) return;
    _ensureLoaded();
    unawaited(Future(() {
      final beep =
          _kernel32!.lookupFunction<_BeepNative, _BeepDart>('Beep');
      beep(freq, durationMs);
    }));
  }

  Pointer<Uint8>? _activeWavPtr;

  void playWavBytes(Uint8List wavBytes) {
    if (!Platform.isWindows) return;
    _ensureLoaded();
    final playSound = _winmm!
        .lookupFunction<_PlaySoundWNative, _PlaySoundWDart>('PlaySoundW');
    // Stop any previous async memory sound before freeing its buffer
    playSound(nullptr, 0, 0);
    if (_activeWavPtr != null) {
      calloc.free(_activeWavPtr!);
      _activeWavPtr = null;
    }
    final ptr = calloc<Uint8>(wavBytes.length);
    ptr.asTypedList(wavBytes.length).setAll(0, wavBytes);
    _activeWavPtr = ptr;
    // SND_MEMORY (0x0004) | SND_ASYNC (0x0001) | SND_NODEFAULT (0x0002)
    playSound(ptr, 0, 0x0007);
  }

  List<String> enumerateSpeakers() {
    if (!Platform.isWindows) return const [];
    _ensureLoaded();
    final getNum = _winmm!.lookupFunction<_WaveOutGetNumDevsNative,
        _WaveOutGetNumDevsDart>('waveOutGetNumDevs');
    final getCaps = _winmm!.lookupFunction<_WaveOutGetDevCapsWNative,
        _WaveOutGetDevCapsWDart>('waveOutGetDevCapsW');
    final count = getNum();
    final devices = <String>[];
    // WAVEOUTCAPSW struct size = 84 bytes, szPname starts at byte offset 8 (32 wchar_t)
    const structSize = 84;
    final buf = calloc<Uint8>(structSize);
    try {
      for (var i = 0; i < count; i++) {
        if (getCaps(i, buf, structSize) == 0) {
          final name = (buf + 8).cast<Utf16>().toDartString().trim();
          if (name.isNotEmpty && !devices.contains(name)) {
            devices.add(name);
          }
        }
      }
    } finally {
      calloc.free(buf);
    }
    return devices;
  }

  Future<List<String>> enumerateWebcams(String ffmpegPath) async {
    return _enumerateDshowDevices(ffmpegPath, 'video');
  }

  Future<List<String>> enumerateMicrophones(String ffmpegPath) async {
    return _enumerateDshowDevices(ffmpegPath, 'audio');
  }

  Future<List<String>> _enumerateDshowDevices(
      String ffmpegPath, String mediaType) async {
    if (!Platform.isWindows) return const [];
    try {
      final res = await Process.run(
        ffmpegPath,
        ['-hide_banner', '-list_devices', 'true', '-f', 'dshow', '-i', 'dummy'],
      );
      final output = '${res.stdout}\n${res.stderr}';
      final devices = <String>[];
      final regex = RegExp('"([^"]+)"\\s+\\($mediaType\\)');
      for (final m in regex.allMatches(output)) {
        final name = m.group(1);
        if (name != null && name.isNotEmpty && !devices.contains(name)) {
          devices.add(name);
        }
      }
      return devices;
    } catch (_) {
      return const [];
    }
  }

  Future<bool> detectNvenc(String ffmpegPath) async {
    if (!Platform.isWindows) return false;
    try {
      final res = await Process.run(
        ffmpegPath,
        [
          '-f',
          'lavfi',
          '-i',
          'testsrc=duration=0.1:size=320x240:rate=30',
          '-c:v',
          'h264_nvenc',
          '-f',
          'null',
          '-',
        ],
      );
      return res.exitCode == 0;
    } catch (_) {
      return false;
    }
  }
}
