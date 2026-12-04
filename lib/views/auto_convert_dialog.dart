import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/localization/localization_service.dart';
import '../core/theme/gmtpc_theme.dart';
import '../models/enums.dart';
import '../viewmodels/main_view_model.dart';

class AutoConvertDialog extends StatefulWidget {
  const AutoConvertDialog({super.key});

  @override
  State<AutoConvertDialog> createState() => _AutoConvertDialogState();
}

class _AutoConvertDialogState extends State<AutoConvertDialog> {
  late TextEditingController _mbController;

  @override
  void initState() {
    super.initState();
    final mb = context.read<MainViewModel>().config.targetFileSizeMb;
    _mbController = TextEditingController(text: mb.round().toString());
  }

  @override
  void dispose() {
    _mbController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MainViewModel>();
    final loc = LocalizationService.instance;
    final c = vm.config;

    return Dialog(
      backgroundColor: const Color(0xFF0C1424),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: GmtpcTheme.amberGold, width: 1.5),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Text('📦', style: TextStyle(fontSize: 20)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      loc.tr(
                        'TỰ ĐỘNG CONVERT VIDEO SAU KHI QUAY',
                        'AUTO-CONVERT AFTER RECORDING',
                      ),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: GmtpcTheme.amberGold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close,
                        color: GmtpcTheme.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  loc.tr(
                    'Bật tự động convert về dung lượng mục tiêu',
                    'Enable Auto-Convert to Target Size',
                  ),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: GmtpcTheme.cyanNeon,
                  ),
                ),
                value: c.autoCompressAfterRecord,
                onChanged: (v) =>
                    vm.updateConfig(() => c.autoCompressAfterRecord = v),
              ),
              const Divider(),
              // Target Size (MB)
              Text(
                loc.tr('1. DUNG LƯỢNG MỤC TIÊU (MB)', '1. TARGET FILE SIZE (MB)'),
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: GmtpcTheme.amberGold),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _presetChip(vm, 'Discord (8 MB)', 8),
                  _presetChip(vm, 'Messenger (25 MB)', 25),
                  _presetChip(vm, '50 MB', 50),
                  _presetChip(vm, '100 MB', 100),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Slider(
                      value: c.targetFileSizeMb.clamp(2.0, 500.0),
                      min: 2,
                      max: 500,
                      onChanged: (v) {
                        final rounded = v.roundToDouble();
                        _mbController.text = rounded.round().toString();
                        vm.updateConfig(() => c.targetFileSizeMb = rounded);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _mbController,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(
                        fontFamily: GmtpcTheme.monoFont,
                        color: GmtpcTheme.cyanNeon,
                        fontWeight: FontWeight.bold,
                      ),
                      decoration: const InputDecoration(
                        isDense: true,
                        suffixText: 'MB',
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (txt) {
                        final parsed = double.tryParse(txt);
                        if (parsed != null && parsed >= 1 && parsed <= 2000) {
                          vm.updateConfig(() => c.targetFileSizeMb = parsed);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              // Video & GPU Options
              Text(
                loc.tr('2. VIDEO & GPU ENCODER', '2. VIDEO & GPU ENCODER'),
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: GmtpcTheme.cyanNeon),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<ContainerFormat>(
                      initialValue: c.convertFormat,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'Container'),
                      items: ContainerFormat.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name.toUpperCase())))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          vm.updateConfig(() => c.convertFormat = v);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<VideoCodecType>(
                      initialValue: c.convertVideoCodec,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'Video Codec'),
                      items: VideoCodecType.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name.toUpperCase())))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          vm.updateConfig(() => c.convertVideoCodec = v);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<HwAccelType>(
                      initialValue: c.convertHwAccel,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'GPU Accel'),
                      items: HwAccelType.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name.toUpperCase())))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          vm.updateConfig(() => c.convertHwAccel = v);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<OutputResolutionPreset>(
                initialValue: c.convertResolutionPreset,
                decoration: InputDecoration(
                  isDense: true,
                  labelText: loc.tr('Độ phân giải (Resolution)', 'Resolution'),
                ),
                items: OutputResolutionPreset.values
                    .where((e) => e != OutputResolutionPreset.custom)
                    .map((e) => DropdownMenuItem(
                          value: e,
                          child: Text(
                            e == OutputResolutionPreset.sameAsBase
                                ? loc.tr('Mặc định (Giữ nguyên gốc)',
                                    'Default (Original)')
                                : e.name.replaceFirst('res', '').toUpperCase(),
                          ),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v != null) {
                    vm.updateConfig(() => c.convertResolutionPreset = v);
                  }
                },
              ),
              const Divider(height: 24),
              // Audio Options
              Text(
                loc.tr('3. ÂM THANH (AUDIO)', '3. AUDIO OPTIONS'),
                style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: GmtpcTheme.emeraldGreen),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<AudioCodecType>(
                      initialValue: c.convertAudioCodec,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'Audio Codec'),
                      items: AudioCodecType.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name.toUpperCase())))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          vm.updateConfig(() => c.convertAudioCodec = v);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: c.convertAudioBitrateKbps,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'Audio Bitrate'),
                      items: const [64, 96, 128, 192, 256, 320]
                          .map((b) => DropdownMenuItem(
                              value: b, child: Text('$b kbps')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          vm.updateConfig(() => c.convertAudioBitrateKbps = v);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: c.convertAudioSampleRate,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'Sample Rate'),
                      items: const [44100, 48000]
                          .map((s) =>
                              DropdownMenuItem(value: s, child: Text('$s Hz')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          vm.updateConfig(() => c.convertAudioSampleRate = v);
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: GmtpcTheme.cyanNeon,
                    foregroundColor: GmtpcTheme.viewportBg,
                  ),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(loc.tr('Xong', 'Done')),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _presetChip(MainViewModel vm, String label, double mb) {
    final selected = vm.config.targetFileSizeMb.round() == mb.round();
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      selected: selected,
      selectedColor: GmtpcTheme.amberGold.withValues(alpha: 0.25),
      side: BorderSide(
        color: selected ? GmtpcTheme.amberGold : GmtpcTheme.border,
      ),
      onSelected: (_) {
        _mbController.text = mb.round().toString();
        vm.updateConfig(() {
          vm.config.autoCompressAfterRecord = true;
          vm.config.targetFileSizeMb = mb;
        });
      },
    );
  }
}
