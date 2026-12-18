import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'core/theme/gmtpc_theme.dart';
import 'services/windows_native_bridge.dart';
import 'viewmodels/main_view_model.dart';
import 'views/floating_minibar_overlay.dart';
import 'views/main_screen.dart';

void _writeDartCrashLog(String source, Object error, StackTrace? stack) {
  try {
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final logFile = File('$exeDir${Platform.pathSeparator}gmtpc_crash.log');
    final ts = DateTime.now().toIso8601String();
    logFile.writeAsStringSync(
      '[$ts] DART $source: $error\n${stack ?? ''}\n---\n',
      mode: FileMode.append,
    );
  } catch (_) {}
}

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    _writeDartCrashLog('FlutterError', details.exception, details.stack);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _writeDartCrashLog('PlatformDispatcher', error, stack);
    return false;
  };

  if (Platform.isWindows && args.contains('--minibar')) {
    int port = 0;
    for (final a in args) {
      if (a.startsWith('--minibar-port=')) {
        port = int.tryParse(a.substring('--minibar-port='.length)) ?? 0;
      }
    }
    runApp(MiniBarWindowApp(ipcPort: port));
    return;
  }

  runApp(
    ChangeNotifierProvider(
      create: (_) => MainViewModel(),
      child: const GmtpcRecorderApp(),
    ),
  );
}

class MiniBarWindowApp extends StatefulWidget {
  final int ipcPort;
  const MiniBarWindowApp({super.key, this.ipcPort = 0});

  @override
  State<MiniBarWindowApp> createState() => _MiniBarWindowAppState();
}

class _MiniBarWindowAppState extends State<MiniBarWindowApp> {
  Socket? _ipcSocket;
  String _ipcBuffer = '';

  String _time = '00:00:00';
  double _fps = 0;
  String _size = '0.00 MB';
  bool _isIdle = true;
  bool _isPaused = false;
  bool _stealth = true;
  int _speakerVol = 100;
  int _micVol = 90;
  bool _duckingOn = false;
  bool _autoConvertOn = false;
  int _targetMb = 25;
  bool _isVi = true;
  bool _webcamOn = false;
  int _webcamShape = 0;
  bool _webcamMirror = true;

  @override
  void initState() {
    super.initState();
    _connectIpc();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WindowsNativeBridge.instance.styleFlutterMiniBarWindow();
      _send('requestState');
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        if (mounted) setState(() {});
      });
    });
  }

  Future<void> _connectIpc() async {
    if (widget.ipcPort <= 0) return;
    try {
      final sock = await Socket.connect(InternetAddress.loopbackIPv4, widget.ipcPort);
      _ipcSocket = sock;
      _send('requestState');
      utf8.decoder.bind(sock).listen((chunk) {
        _ipcBuffer += chunk;
        while (true) {
          final idx = _ipcBuffer.indexOf('\n');
          if (idx < 0) break;
          final line = _ipcBuffer.substring(0, idx).trim();
          _ipcBuffer = _ipcBuffer.substring(idx + 1);
          if (line.isEmpty) continue;
          try {
            final msg = jsonDecode(line) as Map<String, dynamic>;
            final method = msg['method'] as String?;
            final args = msg['args'];
            if (method == 'syncState' && args is Map) {
              final m = Map<String, dynamic>.from(args);
              if (!mounted) continue;
              setState(() {
                _time = (m['time'] as String?) ?? _time;
                _fps = (m['fps'] as num?)?.toDouble() ?? _fps;
                _size = (m['size'] as String?) ?? _size;
                _isIdle = (m['isIdle'] as bool?) ?? _isIdle;
                _isPaused = (m['isPaused'] as bool?) ?? _isPaused;
                _stealth = (m['stealth'] as bool?) ?? _stealth;
                _speakerVol = (m['speakerVol'] as num?)?.toInt() ?? _speakerVol;
                _micVol = (m['micVol'] as num?)?.toInt() ?? _micVol;
                _duckingOn = (m['ducking'] as bool?) ?? _duckingOn;
                _autoConvertOn = (m['autoConvert'] as bool?) ?? _autoConvertOn;
                _targetMb = (m['targetMb'] as num?)?.toInt() ?? _targetMb;
                _isVi = (m['isVi'] as bool?) ?? _isVi;
              });
            } else if (method == 'forceRedraw') {
              WindowsNativeBridge.instance.setFlutterMiniBarVisible(true);
              if (mounted) {
                setState(() {});
                WidgetsBinding.instance.scheduleFrame();
              }
            }
          } catch (_) {}
        }
      }, onError: (_) {}, onDone: () => _ipcSocket = null);
    } catch (_) {}
  }

  @override
  void dispose() {
    _ipcSocket?.destroy();
    super.dispose();
  }

  void _send(String method, [dynamic arg]) {
    final sock = _ipcSocket;
    if (sock == null) return;
    try {
      sock.writeln(jsonEncode({'method': method, 'args': arg}));
    } catch (_) {}
  }

  void _openContextMenu() {
    WindowsNativeBridge.instance.hideMiniBarTooltip();
    final cmd = WindowsNativeBridge.instance.showMiniBarContextMenu(
      duckingOn: _duckingOn,
      autoConvertOn: _autoConvertOn,
      targetMb: _targetMb,
      isVi: _isVi,
    );
    switch (cmd) {
      case 1:
        _send('openFolder');
      case 2:
        _send('openStudioFx');
      case 3:
        setState(() => _duckingOn = !_duckingOn);
        _send('toggleDucking');
      case 4:
        setState(() => _autoConvertOn = !_autoConvertOn);
        _send('toggleAutoConvert');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GMTPC MiniBar',
      debugShowCheckedModeBanner: false,
      theme: GmtpcTheme.buildTheme(),
      home: Scaffold(
        backgroundColor: GmtpcTheme.miniBarBg,
        body: Builder(
          builder: (ctx) => Listener(
            onPointerDown: (e) {
              if (e.buttons == 2) {
                _openContextMenu();
              }
            },
            child: Container(
            width: double.infinity,
            height: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: GmtpcTheme.miniBarBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: GmtpcTheme.cyanNeon, width: 1.5),
            ),
            child: Row(
              children: [
                _MiniBarHoverTip(
                  label: 'Move MiniBar',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: Listener(
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: (e) {
                        if (e.buttons == 1) {
                          WindowsNativeBridge.instance.hideMiniBarTooltip();
                          WindowsNativeBridge.instance
                              .dragFlutterMiniBarWindow();
                        }
                      },
                      child: Container(
                        width: 28,
                        height: 28,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(
                          color: GmtpcTheme.cyanNeon.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: GmtpcTheme.cyanNeon.withValues(alpha: 0.45),
                          ),
                        ),
                        child: const Icon(
                          Icons.open_with,
                          size: 16,
                          color: GmtpcTheme.cyanNeon,
                        ),
                      ),
                    ),
                  ),
                ),
                Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) {
                    if (e.buttons == 1) {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      WindowsNativeBridge.instance.dragFlutterMiniBarWindow();
                    }
                  },
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _isPaused
                              ? GmtpcTheme.amberGold
                              : GmtpcTheme.crimsonRed,
                        ),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
                Expanded(
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (e) {
                      if (e.buttons == 1) {
                        WindowsNativeBridge.instance.hideMiniBarTooltip();
                        WindowsNativeBridge.instance.dragFlutterMiniBarWindow();
                      }
                    },
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _time,
                              style: const TextStyle(
                                fontFamily: GmtpcTheme.monoFont,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: GmtpcTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              '${_fps.toStringAsFixed(1)} FPS | $_size',
                              style: const TextStyle(
                                fontFamily: GmtpcTheme.monoFont,
                                fontSize: 10,
                                color: GmtpcTheme.cyanBright,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: 'Speaker ($_speakerVol%)',
                  child: IconButton(
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () async {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      WindowsNativeBridge.instance.resizeFlutterMiniBarWindow(
                        525,
                        210,
                      );
                      await Future<void>.delayed(const Duration(milliseconds: 50));
                      if (!ctx.mounted) return;
                      await showMiniBarVolumeDialog(
                        ctx,
                        title: 'Speaker (%)',
                        value: _speakerVol.toDouble(),
                        max: 300,
                        onChanged: (v) {
                          setState(() => _speakerVol = v.round());
                          _send('setSpeakerVolume', _speakerVol);
                        },
                      );
                      WindowsNativeBridge.instance.resizeFlutterMiniBarWindow(
                        525,
                        42,
                      );
                    },
                    icon: Icon(
                      _speakerVol == 0 ? Icons.volume_off : Icons.volume_up,
                      color: _speakerVol > 100
                          ? GmtpcTheme.amberGold
                          : GmtpcTheme.cyanNeon,
                      size: 18,
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: 'Micro ($_micVol%)',
                  child: IconButton(
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () async {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      WindowsNativeBridge.instance.resizeFlutterMiniBarWindow(
                        525,
                        210,
                      );
                      await Future<void>.delayed(const Duration(milliseconds: 50));
                      if (!ctx.mounted) return;
                      await showMiniBarVolumeDialog(
                        ctx,
                        title: 'Micro (%)',
                        value: _micVol.toDouble(),
                        max: 100,
                        onChanged: (v) {
                          setState(() => _micVol = v.round());
                          _send('setMicVolume', _micVol);
                        },
                      );
                      WindowsNativeBridge.instance.resizeFlutterMiniBarWindow(
                        525,
                        42,
                      );
                    },
                    icon: Icon(
                      _micVol == 0 ? Icons.mic_off : Icons.mic,
                      color: _micVol == 0
                          ? GmtpcTheme.textMuted
                          : GmtpcTheme.emeraldGreen,
                      size: 18,
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: 'Webcam Overlay',
                  child: IconButton(
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () async {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      WindowsNativeBridge.instance.resizeFlutterMiniBarWindow(
                        610,
                        220,
                      );
                      await showMiniBarWebcamDialog(
                        ctx,
                        isOn: _webcamOn,
                        shape: _webcamShape,
                        mirror: _webcamMirror,
                        onChanged: (on, shape, mirror) {
                          setState(() {
                            _webcamOn = on;
                            _webcamShape = shape;
                            _webcamMirror = mirror;
                          });
                          if (on) {
                            WindowsNativeBridge.instance.showDesktopWebcam(
                              shape: shape,
                              mirror: mirror,
                              size: 240,
                            );
                          } else {
                            WindowsNativeBridge.instance.hideDesktopWebcam();
                          }
                        },
                      );
                      WindowsNativeBridge.instance.resizeFlutterMiniBarWindow(
                        610,
                        56,
                      );
                    },
                    icon: Icon(
                      _webcamOn ? Icons.videocam : Icons.videocam_off,
                      color: _webcamOn
                          ? GmtpcTheme.cyanNeon
                          : GmtpcTheme.textMuted,
                      size: 18,
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: 'Stealth Mode',
                  child: IconButton(
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      setState(() => _stealth = !_stealth);
                      _send('toggleStealth', _stealth);
                    },
                    icon: Icon(
                      Icons.shield,
                      size: 17,
                      color: _stealth
                          ? GmtpcTheme.cyanNeon
                          : GmtpcTheme.textMuted,
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: _isPaused ? 'Resume' : 'Pause',
                  child: IconButton(
                    iconSize: 18,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      _send('togglePauseResume');
                    },
                    icon: Icon(
                      _isPaused ? Icons.play_arrow : Icons.pause,
                      color: GmtpcTheme.amberGold,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                _MiniBarHoverTip(
                  label: _isIdle ? 'Start Record' : 'Stop Record',
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: GmtpcTheme.crimsonRed,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                    ),
                    onPressed: () {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      _send('toggleStartStop');
                    },
                    child: Text(
                      _isIdle ? '\u25cf QUAY' : '\u23f9 D\u1eeaNG',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: _isVi ? 'Menu tùy chọn' : 'Context Menu',
                  child: IconButton(
                    iconSize: 17,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    onPressed: _openContextMenu,
                    icon: const Icon(
                      Icons.more_vert,
                      color: GmtpcTheme.cyanNeon,
                    ),
                  ),
                ),
                _MiniBarHoverTip(
                  label: 'Hide MiniBar',
                  child: IconButton(
                    iconSize: 16,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    onPressed: () {
                      WindowsNativeBridge.instance.hideMiniBarTooltip();
                      _send('hideMiniBar');
                    },
                    icon: const Icon(
                      Icons.close,
                      color: GmtpcTheme.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}

class _MiniBarHoverTip extends StatefulWidget {
  final String label;
  final Widget child;
  const _MiniBarHoverTip({required this.label, required this.child});

  @override
  State<_MiniBarHoverTip> createState() => _MiniBarHoverTipState();
}

class _MiniBarHoverTipState extends State<_MiniBarHoverTip> {
  final GlobalKey _key = GlobalKey();

  void _show() {
    final ctx = _key.currentContext;
    if (ctx == null) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final dpr = MediaQuery.devicePixelRatioOf(ctx);
    final pos = box.localToGlobal(Offset.zero);
    WindowsNativeBridge.instance.showMiniBarTooltip(
      text: widget.label,
      anchorLeftPx: (pos.dx * dpr).round(),
      anchorTopPx: (pos.dy * dpr).round(),
      anchorWidthPx: (box.size.width * dpr).round(),
      anchorHeightPx: (box.size.height * dpr).round(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      key: _key,
      onEnter: (_) => _show(),
      onExit: (_) => WindowsNativeBridge.instance.hideMiniBarTooltip(),
      child: widget.child,
    );
  }
}

class GmtpcRecorderApp extends StatelessWidget {
  const GmtpcRecorderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'GMTPC recorder',
      debugShowCheckedModeBanner: false,
      theme: GmtpcTheme.buildTheme(),
      home: const MainScreen(),
    );
  }
}
