import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../models/recording_config.dart';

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
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(Int32), void Function(int)>(
          'gmtpc_set_stealth_mode');
      fn(excludeFromCapture ? 1 : 0);
    } catch (_) {}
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

  /// Mở overlay toàn màn hình (Win32) để người dùng kéo chọn vùng bất kỳ.
  /// Trả về `[x, y, width, height]` hoặc `null` nếu hủy.
  List<int>? selectDesktopRegion() {
    if (!Platform.isWindows) return null;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Int32 Function(
              Pointer<Int32>, Pointer<Int32>, Pointer<Int32>, Pointer<Int32>),
          int Function(Pointer<Int32>, Pointer<Int32>, Pointer<Int32>,
              Pointer<Int32>)>('gmtpc_select_region');
      final px = calloc<Int32>();
      final py = calloc<Int32>();
      final pw = calloc<Int32>();
      final ph = calloc<Int32>();
      try {
        final ok = fn(px, py, pw, ph);
        if (ok == 1) {
          return [px.value, py.value, pw.value, ph.value];
        }
        return null;
      } finally {
        calloc.free(px);
        calloc.free(py);
        calloc.free(pw);
        calloc.free(ph);
      }
    } catch (_) {
      return null;
    }
  }

  /// Hiển thị Webcam Live Overlay nổi trên Desktop.
  /// [shape]: 0 = Rounded, 1 = Circle, 2 = Rect.
  void showDesktopWebcam({int shape = 0, bool mirror = true, int size = 240}) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(Int32, Int32, Int32),
          void Function(int, int, int)>('gmtpc_webcam_show');
      fn(shape, mirror ? 1 : 0, size);
    } catch (_) {}
  }

  void hideDesktopWebcam() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_webcam_hide');
      fn();
    } catch (_) {}
  }

  void setDesktopWebcamShape({required int shape, required bool mirror}) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(Int32, Int32),
          void Function(int, int)>('gmtpc_webcam_set_shape');
      fn(shape, mirror ? 1 : 0);
    } catch (_) {}
  }

  NativeCallable<Void Function(Int32)>? _miniBarCallable;
  NativeCallable<Void Function(Int32, Int32)>? _miniBarOptCallable;

  void setDesktopMiniBarWebcamName(String name) {
    if (!Platform.isWindows) return;
    Pointer<Utf8>? ptr;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(Pointer<Utf8>),
          void Function(Pointer<Utf8>)>('gmtpc_minibar_set_webcam_name');
      ptr = name.toNativeUtf8();
      fn(ptr);
    } catch (_) {
    } finally {
      if (ptr != null) calloc.free(ptr);
    }
  }

  void setDesktopMiniBarOptionCallback(
      void Function(int optId, int value)? onOption) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(Pointer<NativeFunction<Void Function(Int32, Int32)>>),
          void Function(
              Pointer<NativeFunction<Void Function(Int32, Int32)>>)>(
        'gmtpc_minibar_set_option_callback',
      );
      _miniBarOptCallable?.close();
      _miniBarOptCallable = null;
      if (onOption == null) {
        fn(nullptr);
        return;
      }
      _miniBarOptCallable =
          NativeCallable<Void Function(Int32, Int32)>.listener(
        (int optId, int value) => onOption(optId, value),
      );
      fn(_miniBarOptCallable!.nativeFunction);
    } catch (_) {}
  }

  void setDesktopMiniBarCallback(void Function(int actionId)? onAction) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(Pointer<NativeFunction<Void Function(Int32)>>),
          void Function(Pointer<NativeFunction<Void Function(Int32)>>)>(
        'gmtpc_minibar_set_callback',
      );
      _miniBarCallable?.close();
      _miniBarCallable = null;
      if (onAction == null) {
        fn(nullptr);
        return;
      }
      _miniBarCallable = NativeCallable<Void Function(Int32)>.listener(
        (int actionId) => onAction(actionId),
      );
      fn(_miniBarCallable!.nativeFunction);
    } catch (_) {}
  }

  void updateDesktopMiniBarFull({
    required String timeText,
    required double fps,
    required String sizeText,
    required int recState,
    required int captureMode,
    required bool micMuted,
    required bool sysMuted,
    required bool camOn,
    required bool stealthOn,
  }) {
    if (!Platform.isWindows) return;
    Pointer<Utf8>? timePtr;
    Pointer<Utf8>? sizePtr;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(
            Pointer<Utf8>,
            Double,
            Pointer<Utf8>,
            Int32,
            Int32,
            Int32,
            Int32,
            Int32,
            Int32,
          ),
          void Function(
            Pointer<Utf8>,
            double,
            Pointer<Utf8>,
            int,
            int,
            int,
            int,
            int,
            int,
          )>('gmtpc_minibar_update_full');
      timePtr = timeText.toNativeUtf8();
      sizePtr = sizeText.toNativeUtf8();
      fn(
        timePtr,
        fps,
        sizePtr,
        recState,
        captureMode,
        micMuted ? 1 : 0,
        sysMuted ? 1 : 0,
        camOn ? 1 : 0,
        stealthOn ? 1 : 0,
      );
    } catch (_) {
    } finally {
      if (timePtr != null) calloc.free(timePtr);
      if (sizePtr != null) calloc.free(sizePtr);
    }
  }

  void showDesktopMiniBar() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_minibar_show');
      fn();
    } catch (_) {}
  }

  void hideDesktopMiniBar() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_minibar_hide');
      fn();
    } catch (_) {}
  }

  void styleFlutterMiniBarWindow() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_style_flutter_minibar');
      fn();
    } catch (_) {}
  }

  void resizeFlutterMiniBarWindow(int w, int h) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(Int32, Int32),
          void Function(int, int)>('gmtpc_resize_flutter_minibar');
      fn(w, h);
    } catch (_) {}
  }

  void setFlutterMiniBarVisible(bool visible) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(Int32), void Function(int)>(
          'gmtpc_set_flutter_minibar_visible');
      fn(visible ? 1 : 0);
    } catch (_) {}
  }

  void dragFlutterMiniBarWindow() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_drag_active_window');
      fn();
    } catch (_) {}
  }

  void showMiniBarTooltip({
    required String text,
    required int anchorLeftPx,
    required int anchorTopPx,
    required int anchorWidthPx,
    required int anchorHeightPx,
  }) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(Pointer<Utf8>, Int32, Int32, Int32, Int32),
          void Function(Pointer<Utf8>, int, int, int, int)>(
          'gmtpc_show_minibar_tooltip');
      final ptr = text.toNativeUtf8();
      try {
        fn(ptr, anchorLeftPx, anchorTopPx, anchorWidthPx, anchorHeightPx);
      } finally {
        calloc.free(ptr);
      }
    } catch (_) {}
  }

  void hideMiniBarTooltip() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_hide_minibar_tooltip');
      fn();
    } catch (_) {}
  }

  void focusMainWindow() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_focus_main_window');
      fn();
    } catch (_) {}
  }

  void minimizeMainWindow() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_minimize_main_window');
      fn();
    } catch (_) {}
  }

  int showMiniBarContextMenu({
    required bool duckingOn,
    required bool autoConvertOn,
    required int targetMb,
    required bool isVi,
  }) {
    if (!Platform.isWindows) return 0;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Int32 Function(Int32, Int32, Int32, Int32),
          int Function(int, int, int, int)>(
          'gmtpc_show_minibar_context_menu');
      return fn(duckingOn ? 1 : 0, autoConvertOn ? 1 : 0, targetMb, isVi ? 1 : 0);
    } catch (_) {
      return 0;
    }
  }

  void setAudioMonitoring(bool enabled, double volume01) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(Int32, Double),
          void Function(int, double)>('gmtpc_set_audio_monitoring');
      fn(enabled ? 1 : 0, volume01.clamp(0.0, 2.0));
    } catch (_) {}
  }

  void updateMonitorFx(RecordingConfig cfg, double monitorVol01) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(
            Double, Double, Double,
            Int32, Int32, Int32, Int32, Double,
            Int32, Int32, Double, Double,
            Int32, Int32, Int32, Int32,
            Int32, Int32,
            Int32, Int32, Double, Double,
            Int32, Double, Double, Double,
            Pointer<Double>,
          ),
          void Function(
            double, double, double,
            int, int, int, int, double,
            int, int, double, double,
            int, int, int, int,
            int, int,
            int, int, double, double,
            int, double, double, double,
            Pointer<Double>,
          )>('gmtpc_update_monitor_fx');

      final eqPtr = calloc<Double>(15);
      try {
        final eqList = [
          cfg.eqGain25Hz, cfg.eqGain40Hz, cfg.eqGain63Hz, cfg.eqGain100Hz,
          cfg.eqGain160Hz, cfg.eqGain250Hz, cfg.eqGain400Hz, cfg.eqGain630Hz,
          cfg.eqGain1kHz, cfg.eqGain1k6Hz, cfg.eqGain2k5Hz, cfg.eqGain4kHz,
          cfg.eqGain6k3Hz, cfg.eqGain10kHz, cfg.eqGain16kHz,
        ];
        for (var i = 0; i < 15; i++) {
          eqPtr[i] = eqList[i];
        }
        fn(
          cfg.micGainDb,
          cfg.microphoneVolume / 100.0,
          monitorVol01.clamp(0.0, 2.0),
          cfg.micHighPassFilter ? 1 : 0,
          cfg.micNoiseSuppression ? 1 : 0,
          cfg.micAntiFeedback ? 1 : 0,
          cfg.micNoiseGate ? 1 : 0,
          cfg.micNoiseGateThresholdDb,
          cfg.micDeEsser ? 1 : 0,
          cfg.micCompressor ? 1 : 0,
          cfg.micCompressorThresholdDb,
          cfg.micCompressorRatio,
          cfg.micAutoTune ? 1 : 0,
          cfg.micAutoTuneKey.index,
          cfg.micAutoTuneScale.index,
          cfg.micAutoTuneSpeed,
          cfg.micPitchShiftSemitones,
          cfg.micPitchFineCents,
          cfg.micEcho ? 1 : 0,
          cfg.micEchoDelayMs,
          cfg.micEchoFeedback,
          cfg.micEchoWetMix,
          cfg.micReverb ? 1 : 0,
          cfg.micReverbRoomSize,
          cfg.micReverbDamping,
          cfg.micReverbWetMix,
          eqPtr,
        );
      } finally {
        calloc.free(eqPtr);
      }
    } catch (_) {}
  }

  int measureAudioLatencyMs() {
    if (!Platform.isWindows) return -1;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Int32 Function(), int Function()>(
          'gmtpc_measure_audio_latency_ms');
      return fn();
    } catch (_) {
      return -1;
    }
  }

  static int buildHotkeyModMask({
    required bool ctrl,
    required bool alt,
    required bool shift,
  }) {
    var mask = 0;
    if (alt) mask |= 0x0001; // MOD_ALT
    if (ctrl) mask |= 0x0002; // MOD_CONTROL
    if (shift) mask |= 0x0004; // MOD_SHIFT
    return mask;
  }

  void registerHotkeys(RecordingConfig cfg) {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Void Function(Int32, Int32, Int32, Int32, Int32, Int32),
          void Function(int, int, int, int, int, int)>('gmtpc_register_hotkeys');
      fn(
        buildHotkeyModMask(
            ctrl: cfg.recordCtrl, alt: cfg.recordAlt, shift: cfg.recordShift),
        cfg.recordVkCode,
        buildHotkeyModMask(
            ctrl: cfg.pauseCtrl, alt: cfg.pauseAlt, shift: cfg.pauseShift),
        cfg.pauseVkCode,
        buildHotkeyModMask(
            ctrl: cfg.miniBarCtrl, alt: cfg.miniBarAlt, shift: cfg.miniBarShift),
        cfg.miniBarVkCode,
      );
    } catch (_) {}
  }

  int consumeHotkeyTrigger(int id) {
    if (!Platform.isWindows) return 0;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Int32 Function(Int32), int Function(int)>(
          'gmtpc_consume_hotkey_trigger');
      return fn(id);
    } catch (_) {
      return 0;
    }
  }

  bool startDxgiPipe({
    required String pipePath,
    required int width,
    required int height,
    required int fps,
    required bool drawMouse,
  }) {
    if (!Platform.isWindows) return false;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<
          Int32 Function(Pointer<Utf8>, Int32, Int32, Int32, Int32),
          int Function(Pointer<Utf8>, int, int, int, int)>(
          'gmtpc_start_dxgi_pipe');
      final ptr = pipePath.toNativeUtf8();
      try {
        return fn(ptr, width, height, fps, drawMouse ? 1 : 0) != 0;
      } finally {
        calloc.free(ptr);
      }
    } catch (_) {
      return false;
    }
  }

  void stopDxgiPipe() {
    if (!Platform.isWindows) return;
    try {
      final self = DynamicLibrary.process();
      final fn = self.lookupFunction<Void Function(), void Function()>(
          'gmtpc_stop_dxgi_pipe');
      fn();
    } catch (_) {}
  }
}
