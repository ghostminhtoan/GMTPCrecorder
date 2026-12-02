import 'package:material_ui/material_ui.dart';

import '../core/theme/gmtpc_theme.dart';

class RegionSelectorDialog extends StatefulWidget {
  final Rect initialRect;
  const RegionSelectorDialog({super.key, required this.initialRect});

  @override
  State<RegionSelectorDialog> createState() => _RegionSelectorDialogState();
}

class _RegionSelectorDialogState extends State<RegionSelectorDialog> {
  Offset? _start;
  Offset? _current;

  Rect get _selection {
    if (_start == null || _current == null) return Rect.zero;
    return Rect.fromPoints(_start!, _current!);
  }

  @override
  Widget build(BuildContext context) {
    final rect = _selection;
    final w = rect.width.round().clamp(100, 7680);
    final h = rect.height.round().clamp(100, 4320);

    return Scaffold(
      backgroundColor: const Color(0x99000000),
      body: GestureDetector(
        onPanStart: (d) => setState(() {
          _start = d.localPosition;
          _current = d.localPosition;
        }),
        onPanUpdate: (d) => setState(() => _current = d.localPosition),
        child: Stack(
          children: [
            if (rect != Rect.zero)
              Positioned.fromRect(
                rect: rect,
                child: Container(
                  decoration: BoxDecoration(
                    color: GmtpcTheme.cyanNeon.withValues(alpha: 0.15),
                    border: Border.all(color: GmtpcTheme.cyanNeon, width: 2),
                  ),
                ),
              ),
            Positioned(
              top: 20,
              left: 0,
              right: 0,
              child: Center(
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: GmtpcTheme.cardBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: GmtpcTheme.emeraldGreen),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Kéo chuột để chọn vùng quay • ',
                        style: TextStyle(color: GmtpcTheme.textPrimary),
                      ),
                      Text(
                        '${rect.left.round()}, ${rect.top.round()}  |  $w × $h',
                        style: const TextStyle(
                          fontFamily: GmtpcTheme.monoFont,
                          color: GmtpcTheme.emeraldGreen,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 14),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: GmtpcTheme.cyanNeon,
                          foregroundColor: GmtpcTheme.viewportBg,
                        ),
                        onPressed: rect.width > 10 && rect.height > 10
                            ? () => Navigator.of(context).pop(rect)
                            : null,
                        child: const Text('Xác nhận'),
                      ),
                      const SizedBox(width: 8),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Hủy',
                            style: TextStyle(color: GmtpcTheme.softRed)),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
