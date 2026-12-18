import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/gmtpc_theme.dart';
import '../models/enums.dart';
import '../services/windows_native_bridge.dart';
import '../viewmodels/main_view_model.dart';
import 'vocal_studio_dialog.dart';

class FloatingMiniBarOverlay extends StatefulWidget {
  final bool standalone;
  const FloatingMiniBarOverlay({super.key, this.standalone = false});

  @override
  State<FloatingMiniBarOverlay> createState() => _FloatingMiniBarOverlayState();
}

class _FloatingMiniBarOverlayState extends State<FloatingMiniBarOverlay> {
  Offset _offset = const Offset(20, 76);
  bool _webcamOverlayOn = false;
  int _webcamShape = 0; // 0=Rounded, 1=Circle, 2=Rect
  bool _webcamMirror = true;

  @override
  Widget build(BuildContext context) {
    if (Platform.isWindows && !widget.standalone) {
      return const SizedBox.shrink();
    }
    final vm = context.watch<MainViewModel>();
    if (!widget.standalone && !vm.isMiniBarVisible) {
      return const SizedBox.shrink();
    }

    final isPaused = vm.currentState == RecordingState.paused;
    final barContent = Material(
          color: Colors.transparent,
          child: Container(
            width: 606,
            height: 52,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: GmtpcTheme.miniBarBg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: GmtpcTheme.cyanNeon, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: GmtpcTheme.cyanNeon.withValues(alpha: 0.25),
                  blurRadius: 12,
                ),
              ],
            ),
            child: Row(
              children: [
                Tooltip(
                  message: 'Move MiniBar',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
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
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isPaused
                        ? GmtpcTheme.amberGold
                        : GmtpcTheme.crimsonRed,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: ValueListenableBuilder(
                    valueListenable: vm.statsNotifier,
                    builder: (_, st, _) => Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              st.formattedTime,
                              style: const TextStyle(
                                fontFamily: GmtpcTheme.monoFont,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: GmtpcTheme.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${st.currentFps.toStringAsFixed(1)} FPS | ${st.formattedSize}',
                              style: const TextStyle(
                                fontFamily: GmtpcTheme.monoFont,
                                fontSize: 11,
                                color: GmtpcTheme.cyanBright,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Speaker (${vm.config.systemAudioVolume}%)',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () => _showVolumePopup(
                    context,
                    title: 'Speaker (%)',
                    value: vm.config.systemAudioVolume.toDouble(),
                    max: 300,
                    onChanged: (v) => vm.updateConfig(
                      () => vm.config.systemAudioVolume = v.round(),
                    ),
                  ),
                  icon: Icon(
                    vm.config.systemAudioVolume == 0
                        ? Icons.volume_off
                        : Icons.volume_up,
                    color: vm.config.systemAudioVolume > 100
                        ? GmtpcTheme.amberGold
                        : GmtpcTheme.cyanNeon,
                    size: 18,
                  ),
                ),
                IconButton(
                  tooltip: 'Micro (${vm.config.microphoneVolume}%)',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () => _showVolumePopup(
                    context,
                    title: 'Micro (%)',
                    value: vm.config.microphoneVolume.toDouble(),
                    max: 100,
                    onChanged: (v) =>
                        vm.updateConfig(() => vm.config.microphoneVolume = v.round()),
                  ),
                  icon: Icon(
                    vm.config.microphoneVolume == 0 ? Icons.mic_off : Icons.mic,
                    color: vm.config.microphoneVolume == 0
                        ? GmtpcTheme.textMuted
                        : GmtpcTheme.emeraldGreen,
                    size: 18,
                  ),
                ),
                IconButton(
                  tooltip: 'Webcam Overlay',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: () => _showWebcamPopup(context, vm),
                  icon: Icon(
                    _webcamOverlayOn ? Icons.videocam : Icons.videocam_off,
                    color: _webcamOverlayOn
                        ? GmtpcTheme.cyanNeon
                        : GmtpcTheme.textMuted,
                    size: 18,
                  ),
                ),
                IconButton(
                  tooltip: 'Stealth Mode',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  onPressed: () => vm.toggleStealthMode(
                    !vm.config.excludeMiniBarFromCapture,
                  ),
                  icon: Icon(Icons.shield, size: 17, color: vm.config.excludeMiniBarFromCapture ? GmtpcTheme.cyanNeon : GmtpcTheme.textMuted),
                ),
                IconButton(
                  tooltip: isPaused ? 'Resume' : 'Pause',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 30,
                    minHeight: 30,
                  ),
                  onPressed: vm.togglePauseResume,
                  icon: Icon(
                    isPaused ? Icons.play_arrow : Icons.pause,
                    color: GmtpcTheme.amberGold,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 4),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: GmtpcTheme.crimsonRed,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 30),
                  ),
                  onPressed: vm.toggleStartStop,
                  child: Text(
                    vm.currentState == RecordingState.idle ? '\u25cf QUAY' : '\u23f9 D\u1eeaNG',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Context Menu',
                  iconSize: 17,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                  onPressed: () => _showInAppContextMenu(context, vm),
                  icon: const Icon(
                    Icons.more_vert,
                    color: GmtpcTheme.cyanNeon,
                  ),
                ),
                IconButton(
                  tooltip: 'Hide MiniBar',
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 28,
                    minHeight: 28,
                  ),
                  onPressed: vm.toggleMiniBarVisibility,
                  icon: const Icon(
                    Icons.close,
                    color: GmtpcTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        );

    if (widget.standalone) return barContent;

    return Positioned(
      left: _offset.dx,
      top: _offset.dy,
      child: GestureDetector(
        onSecondaryTapUp: (d) =>
            _showInAppContextMenu(context, vm, globalPos: d.globalPosition),
        onPanUpdate: (details) {
          setState(() {
            _offset += details.delta;
          });
        },
        child: barContent,
      ),
    );
  }

  Future<void> _showInAppContextMenu(
    BuildContext context,
    MainViewModel vm, {
    Offset? globalPos,
  }) async {
    final box = context.findRenderObject() as RenderBox?;
    final origin = globalPos ??
        (box != null ? box.localToGlobal(Offset.zero) : const Offset(100, 100));
    final selected = await showMenu<int>(
      context: context,
      position: RelativeRect.fromLTRB(
        origin.dx,
        origin.dy,
        origin.dx + 1,
        origin.dy + 1,
      ),
      color: GmtpcTheme.cardBg,
      items: [
        const PopupMenuItem(value: 1, child: Text('📂 Open Folder')),
        const PopupMenuItem(value: 2, child: Text('🎙️ Studio FX')),
        PopupMenuItem(
          value: 3,
          child: Text(
            '${vm.config.speakerAutoDucking ? "✓ " : ""}Auto Ducking (-14dB)',
          ),
        ),
        PopupMenuItem(
          value: 4,
          child: Text(
            '${vm.config.autoCompressAfterRecord ? "✓ " : ""}Auto-Convert (≤ ${vm.config.targetFileSizeMb.round()} MB)',
          ),
        ),
      ],
    );
    if (!context.mounted) return;
    switch (selected) {
      case 1:
        await vm.openOutputFolder();
      case 2:
        await showDialog<void>(
          context: context,
          builder: (_) => const VocalStudioDialog(),
        );
      case 3:
        vm.updateConfig(
          () => vm.config.speakerAutoDucking = !vm.config.speakerAutoDucking,
        );
      case 4:
        vm.updateConfig(
          () => vm.config.autoCompressAfterRecord =
              !vm.config.autoCompressAfterRecord,
        );
    }
  }

  void _showVolumePopup(
    BuildContext context, {
    required String title,
    required double value,
    required double max,
    required ValueChanged<double> onChanged,
  }) =>
      showMiniBarVolumeDialog(
        context,
        title: title,
        value: value,
        max: max,
        onChanged: onChanged,
      );

  void _showWebcamPopup(BuildContext context, MainViewModel vm) =>
      showMiniBarWebcamDialog(
        context,
        isOn: _webcamOverlayOn,
        shape: _webcamShape,
        mirror: _webcamMirror,
        onChanged: (on, shape, mirror) {
          setState(() {
            _webcamOverlayOn = on;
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
}

Future<void> showMiniBarVolumeDialog(
  BuildContext context, {
  required String title,
  required double value,
  required double max,
  required ValueChanged<double> onChanged,
}) {
  double current = value.clamp(0, max);
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => Dialog(
        backgroundColor: GmtpcTheme.cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: GmtpcTheme.cyanNeon),
        ),
        child: SizedBox(
          width: 250,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '$title: ${current.round()}%',
                      style: const TextStyle(
                        color: GmtpcTheme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    InkWell(
                      onTap: () => Navigator.of(ctx).pop(),
                      child: const Icon(
                        Icons.close,
                        size: 16,
                        color: GmtpcTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
                Slider(
                  value: current,
                  min: 0,
                  max: max,
                  divisions: max.round(),
                  activeColor: current > 100
                      ? GmtpcTheme.amberGold
                      : GmtpcTheme.cyanNeon,
                  onChanged: (v) {
                    setDlgState(() => current = v);
                    onChanged(v);
                  },
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final p in max > 100
                        ? [0, 50, 100, 200, 300]
                        : [0, 50, 100])
                      ActionChip(
                        label: Text(
                          p == 0 ? 'Mute' : '$p%',
                          style: const TextStyle(fontSize: 11),
                        ),
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          setDlgState(() => current = p.toDouble());
                          onChanged(p.toDouble());
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> showMiniBarWebcamDialog(
  BuildContext context, {
  required bool isOn,
  required int shape,
  required bool mirror,
  required void Function(bool on, int shape, bool mirror) onChanged,
}) {
  bool curOn = isOn;
  int curShape = shape;
  bool curMirror = mirror;
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlgState) => Dialog(
        backgroundColor: GmtpcTheme.cardBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: GmtpcTheme.cyanNeon),
        ),
        child: SizedBox(
          width: 260,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Webcam Overlay',
                      style: TextStyle(
                        color: GmtpcTheme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Switch(
                      value: curOn,
                      activeThumbColor: GmtpcTheme.cyanNeon,
                      onChanged: (v) {
                        setDlgState(() => curOn = v);
                        onChanged(curOn, curShape, curMirror);
                      },
                    ),
                  ],
                ),
                Row(
                  children: [
                    for (final entry in [
                      (0, 'Rounded'),
                      (1, 'Circle'),
                      (2, 'Rect'),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: ChoiceChip(
                            label: Text(
                              entry.$2,
                              style: const TextStyle(fontSize: 11),
                            ),
                            selected: curShape == entry.$1,
                            onSelected: (_) {
                              setDlgState(() => curShape = entry.$1);
                              onChanged(curOn, curShape, curMirror);
                            },
                          ),
                        ),
                      ),
                  ],
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Mirror camera',
                    style: TextStyle(
                      color: GmtpcTheme.textPrimary,
                      fontSize: 12,
                    ),
                  ),
                  value: curMirror,
                  onChanged: (v) {
                    setDlgState(() => curMirror = v);
                    onChanged(curOn, curShape, curMirror);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
