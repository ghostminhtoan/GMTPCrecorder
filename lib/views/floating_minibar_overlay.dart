import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme/gmtpc_theme.dart';
import '../models/enums.dart';
import '../viewmodels/main_view_model.dart';

class FloatingMiniBarOverlay extends StatefulWidget {
  const FloatingMiniBarOverlay({super.key});

  @override
  State<FloatingMiniBarOverlay> createState() => _FloatingMiniBarOverlayState();
}

class _FloatingMiniBarOverlayState extends State<FloatingMiniBarOverlay> {
  Offset _offset = const Offset(20, 76);

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MainViewModel>();
    if (!vm.isMiniBarVisible) return const SizedBox.shrink();

    final isPaused = vm.currentState == RecordingState.paused;

    return Positioned(
      left: _offset.dx,
      top: _offset.dy,
      child: GestureDetector(
        onPanUpdate: (details) {
          setState(() {
            _offset += details.delta;
          });
        },
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 395,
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
                    builder: (_, st, _) => Row(
                      children: [
                        Text(
                          st.formattedTime,
                          style: const TextStyle(
                            fontFamily: GmtpcTheme.monoFont,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: GmtpcTheme.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${st.currentFps.toStringAsFixed(1)} FPS • ${st.formattedSize}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: GmtpcTheme.monoFont,
                              fontSize: 11,
                              color: GmtpcTheme.cyanBright,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Stealth Mode',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  onPressed: () =>
                      vm.toggleStealthMode(!vm.config.excludeMiniBarFromCapture),
                  icon: Text(
                    '🛡️',
                    style: TextStyle(
                      fontSize: 14,
                      color: vm.config.excludeMiniBarFromCapture
                          ? GmtpcTheme.cyanNeon
                          : GmtpcTheme.textMuted,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: isPaused ? 'Resume' : 'Pause',
                  iconSize: 18,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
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
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: const Size(0, 30),
                  ),
                  onPressed: vm.toggleStartStop,
                  child: const Text(
                    '⏹ DỪNG',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
                IconButton(
                  tooltip: 'Hide MiniBar',
                  iconSize: 16,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  onPressed: vm.toggleMiniBarVisibility,
                  icon: const Icon(Icons.close, color: GmtpcTheme.textSecondary),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
