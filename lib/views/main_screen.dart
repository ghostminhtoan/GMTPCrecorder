import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/localization/localization_service.dart';
import '../core/theme/gmtpc_theme.dart';
import '../models/enums.dart';
import '../models/recording_config.dart';
import '../services/windows_native_bridge.dart';
import '../viewmodels/main_view_model.dart';
import 'auto_convert_dialog.dart';
import 'auto_update_dialog.dart';
import 'floating_minibar_overlay.dart';
import 'region_selector_dialog.dart';
import 'vocal_studio_dialog.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _selectedTab = 0;
  String? _capturingHotkeyId;
  final FocusNode _hotkeyFocusNode = FocusNode();

  @override
  void dispose() {
    _hotkeyFocusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MainViewModel>();
    final loc = LocalizationService.instance;
    vm.confirmAiVocalIsolation = () async {
      if (!context.mounted) return false;
      final res = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: GmtpcTheme.cardBg,
          title: Text(loc.tr(
            'Xác nhận tách giọng nói AI',
            'Confirm AI Vocal Isolation',
          )),
          content: Text(loc.tr(
            'Bạn có muốn chạy AI tách giọng nói sạch (loại bỏ nhạc nền & tạp âm) cho micro trước khi xuất video không?',
            'Do you want to run AI vocal isolation (remove background music & noise) on the microphone audio before exporting?',
          )),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(loc.tr('Bỏ qua', 'Skip')),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(loc.tr('Tách giọng AI', 'Run AI Isolation')),
            ),
          ],
        ),
      );
      return res ?? false;
    };
    final isWide = MediaQuery.of(context).size.width >= 780;

    return Scaffold(
      backgroundColor: GmtpcTheme.mainBg,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _buildTopBar(context, vm, loc),
                if (!isWide) _buildCompactTabs(loc),
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isWide) _buildSidebar(loc),
                      Expanded(
                        child: _selectedTab == 2
                            ? Padding(
                                padding: const EdgeInsets.all(18),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 940),
                                    child: const VocalStudioBody(embedded: true),
                                  ),
                                ),
                              )
                            : SingleChildScrollView(
                                padding: const EdgeInsets.all(18),
                                child: Center(
                                  child: ConstrainedBox(
                                    constraints:
                                        const BoxConstraints(maxWidth: 880),
                                    child: _buildTabContent(context, vm, loc),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
                _buildTransportBar(vm, loc),
              ],
            ),
            const FloatingMiniBarOverlay(),
            _buildConvertProgressOverlay(vm, loc),
            _buildDialogListeners(context, vm, loc),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(
    BuildContext context,
    MainViewModel vm,
    LocalizationService loc,
  ) {
    final stateColor = switch (vm.currentState) {
      RecordingState.idle => GmtpcTheme.emeraldGreen,
      RecordingState.recording => GmtpcTheme.crimsonRed,
      RecordingState.paused => GmtpcTheme.amberGold,
      RecordingState.finalizing => GmtpcTheme.cyanNeon,
    };
    final stateLabel = switch (vm.currentState) {
      RecordingState.idle => loc.getText('StateIdle'),
      RecordingState.recording => loc.getText('StateRecording'),
      RecordingState.paused => loc.getText('StatePaused'),
      RecordingState.finalizing => loc.getText('StateFinalizing'),
    };

    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: const BoxDecoration(
        color: GmtpcTheme.barBg,
        border: Border(bottom: BorderSide(color: GmtpcTheme.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(shape: BoxShape.circle, color: stateColor),
          ),
          const SizedBox(width: 10),
          const Text(
            'GMTPC Recorder',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: GmtpcTheme.textPrimary,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: stateColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: stateColor.withValues(alpha: 0.4)),
            ),
            child: Text(
              stateLabel,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: stateColor,
              ),
            ),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: () => setState(() => _selectedTab = 2),
            icon: const Icon(Icons.tune, size: 16, color: GmtpcTheme.cyanNeon),
            label: Text(
              loc.tr('Studio FX', 'Studio FX'),
              style: const TextStyle(fontSize: 12, color: GmtpcTheme.textPrimary),
            ),
          ),
          const SizedBox(width: 4),
          TextButton.icon(
            onPressed: () => showDialog(
              context: context,
              builder: (_) => const AutoUpdateDialog(),
            ),
            icon: const Icon(Icons.system_update_alt,
                size: 16, color: GmtpcTheme.textSecondary),
            label: Text(
              loc.tr('Cập nhật', 'Updates'),
              style: const TextStyle(fontSize: 12, color: GmtpcTheme.textPrimary),
            ),
          ),
          const SizedBox(width: 6),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              minimumSize: const Size(0, 30),
              side: const BorderSide(color: GmtpcTheme.border),
              foregroundColor: GmtpcTheme.textSecondary,
            ),
            onPressed: loc.toggleLanguage,
            child: Text(
              loc.isVi ? 'VI' : 'EN',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar(LocalizationService loc) {
    final items = [
      (Icons.videocam_outlined, loc.tr('Ghi hình', 'Capture')),
      (Icons.graphic_eq, loc.tr('Âm thanh & Track', 'Audio & Tracks')),
      (Icons.tune, loc.tr('Studio FX', 'Studio FX')),
      (Icons.keyboard_outlined, loc.tr('Phím tắt', 'Shortcuts')),
      (Icons.compress, loc.tr('Nén & Xuất file', 'Export & Compress')),
      (Icons.settings_outlined, loc.tr('Cài đặt', 'Settings')),
    ];

    return Container(
      width: 192,
      decoration: const BoxDecoration(
        color: GmtpcTheme.barBg,
        border: Border(right: BorderSide(color: GmtpcTheme.border)),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _selectedTab = i),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: _selectedTab == i
                        ? GmtpcTheme.cyanNeon.withValues(alpha: 0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: _selectedTab == i
                          ? GmtpcTheme.cyanNeon.withValues(alpha: 0.35)
                          : Colors.transparent,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        items[i].$1,
                        size: 18,
                        color: _selectedTab == i
                            ? GmtpcTheme.cyanNeon
                            : GmtpcTheme.textSecondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _selectedTab == i
                                ? FontWeight.w600
                                : FontWeight.normal,
                            color: _selectedTab == i
                                ? GmtpcTheme.textPrimary
                                : GmtpcTheme.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompactTabs(LocalizationService loc) {
    final labels = [
      loc.tr('Ghi hình', 'Capture'),
      loc.tr('Âm thanh', 'Audio'),
      loc.tr('Studio FX', 'FX'),
      loc.tr('Phím tắt', 'Keys'),
      loc.tr('Nén file', 'Export'),
      loc.tr('Cài đặt', 'Settings'),
    ];
    return Container(
      color: GmtpcTheme.barBg,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _selectedTab = i),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: _selectedTab == i
                            ? GmtpcTheme.cyanNeon
                            : Colors.transparent,
                        width: 2,
                      ),
                    ),
                  ),
                  child: Text(
                    labels[i],
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: _selectedTab == i
                          ? FontWeight.w600
                          : FontWeight.normal,
                      color: _selectedTab == i
                          ? GmtpcTheme.cyanNeon
                          : GmtpcTheme.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildTabContent(
    BuildContext context,
    MainViewModel vm,
    LocalizationService loc,
  ) {
    return switch (_selectedTab) {
      0 => _buildCaptureTab(context, vm, loc),
      1 => _buildAudioTab(vm, loc),
      3 => _buildShortcutTab(vm, loc),
      4 => _buildExportTab(context, vm, loc),
      _ => _buildSettingsTab(vm, loc),
    };
  }

  Widget _buildCaptureTab(
    BuildContext context,
    MainViewModel vm,
    LocalizationService loc,
  ) {
    final c = vm.config;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _studioCard(
          title: loc.tr('Nguồn quay & Hồ sơ nhanh', 'Capture Source & Profile'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<CaptureSourceType>(
                      initialValue: c.captureSource,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Nguồn quay', 'Source'),
                      ),
                      items: CaptureSourceType.values
                          .where((s) => s != CaptureSourceType.cameraPiP)
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(_captureSourceLabel(e, loc)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.captureSource = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<QualityProfile>(
                      initialValue: vm.selectedProfile,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Hồ sơ cấu hình', 'Quality Profile'),
                      ),
                      items: vm.profiles
                          .map((p) => DropdownMenuItem(
                                value: p,
                                child: Text(p.displayName, overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (p) {
                        if (p != null) vm.selectProfile(p);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                vm.selectedProfile.description,
                style: const TextStyle(fontSize: 12, color: GmtpcTheme.textMuted),
              ),
              if (c.captureSource == CaptureSourceType.activeWindow &&
                  Platform.isWindows) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            vm.openWindowsList.contains(c.selectedWindowTitle)
                                ? c.selectedWindowTitle
                                : null,
                        isExpanded: true,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: loc.tr('Cửa sổ mục tiêu', 'Target Window'),
                        ),
                        items: vm.openWindowsList
                            .map((w) => DropdownMenuItem(
                                  value: w,
                                  child: Text(w, overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (w) {
                          if (w != null) {
                            vm.updateConfig(() => c.selectedWindowTitle = w);
                          }
                        },
                      ),
                    ),
                    IconButton(
                      onPressed: vm.refreshWindows,
                      icon: const Icon(Icons.refresh, color: GmtpcTheme.cyanNeon),
                    ),
                  ],
                ),
              ],
              if (c.captureSource == CaptureSourceType.customArea) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        if (Platform.isWindows) {
                          final region =
                              WindowsNativeBridge.instance.selectDesktopRegion();
                          if (region != null && region.length == 4) {
                            vm.updateConfig(() {
                              c.areaX = region[0];
                              c.areaY = region[1];
                              c.areaWidth = region[2];
                              c.areaHeight = region[3];
                            });
                          }
                          return;
                        }
                        final res = await showDialog<Rect>(
                          context: context,
                          builder: (_) => RegionSelectorDialog(
                            initialRect: Rect.fromLTWH(
                              c.areaX.toDouble(),
                              c.areaY.toDouble(),
                              c.areaWidth.toDouble(),
                              c.areaHeight.toDouble(),
                            ),
                          ),
                        );
                        if (res != null) {
                          vm.updateConfig(() {
                            c.areaX = res.left.round();
                            c.areaY = res.top.round();
                            c.areaWidth = res.width.round();
                            c.areaHeight = res.height.round();
                          });
                        }
                      },
                      icon: const Icon(Icons.crop_free, size: 16),
                      label: Text(loc.tr('Chọn vùng trên màn hình', 'Select Region')),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      '${c.areaWidth}×${c.areaHeight} (${c.areaX}, ${c.areaY})',
                      style: const TextStyle(
                        fontFamily: GmtpcTheme.monoFont,
                        fontSize: 12,
                        color: GmtpcTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _studioCard(
          title: loc.tr('Định dạng & Mã hóa Video', 'Format & Video Encoding'),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<ContainerFormat>(
                      initialValue: c.format,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Định dạng', 'Container'),
                      ),
                      items: ContainerFormat.values
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(e.name.toUpperCase()),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.format = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<VideoCodecType>(
                      initialValue: c.videoCodec,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Video Codec', 'Video Codec'),
                      ),
                      items: VideoCodecType.values
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(e.name.toUpperCase()),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.videoCodec = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<AudioCodecType>(
                      initialValue: c.audioCodec,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Audio Codec', 'Audio Codec'),
                      ),
                      items: AudioCodecType.values
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(e.name.toUpperCase()),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.audioCodec = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<HwAccelType>(
                      initialValue: c.hwAcceleration,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Tăng tốc GPU', 'GPU Accel'),
                      ),
                      items: HwAccelType.values
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(_hwAccelLabel(e, loc)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.hwAcceleration = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<RateControlMode>(
                      initialValue: c.rateControl,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Kiểm soát Bitrate', 'Rate Control'),
                      ),
                      items: RateControlMode.values
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(e.name.toUpperCase()),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.rateControl = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      initialValue: c.fps,
                      decoration: const InputDecoration(
                        isDense: true,
                        labelText: 'FPS',
                      ),
                      items: const [24, 30, 60, 120, 144]
                          .map((f) => DropdownMenuItem(
                                value: f,
                                child: Text('$f FPS'),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.fps = v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<OutputResolutionPreset>(
                      initialValue: c.outputResolutionPreset,
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: loc.tr('Độ phân giải xuất', 'Output Scale'),
                      ),
                      items: OutputResolutionPreset.values
                          .map((e) => DropdownMenuItem(
                                value: e,
                                child: Text(_outputResLabel(e, loc)),
                              ))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.setOutputResolutionPreset(v);
                      },
                    ),
                  ),
                ],
              ),
              if (c.rateControl == RateControlMode.crf)
                _sliderLabel('CRF (0-51)', c.crfValue.toDouble(), 0, 51,
                    (v) => vm.updateConfig(() => c.crfValue = v.round())),
              if (c.rateControl == RateControlMode.cqp)
                _sliderLabel('CQP (0-51)', c.cqpValue.toDouble(), 0, 51,
                    (v) => vm.updateConfig(() => c.cqpValue = v.round())),
              if (c.rateControl == RateControlMode.cbr ||
                  c.rateControl == RateControlMode.vbr)
                _sliderLabel('Bitrate (kbps)', c.bitrateKbps.toDouble(), 1000,
                    50000, (v) => vm.updateConfig(() => c.bitrateKbps = v.round())),
              if (Platform.isWindows) ...[
                const SizedBox(height: 10),
                DropdownButtonFormField<ScreenCaptureMethod>(
                  initialValue: c.captureMethod,
                  decoration: InputDecoration(
                    isDense: true,
                    labelText: loc.tr('Phương thức bắt hình', 'Capture Method'),
                  ),
                  items: ScreenCaptureMethod.values
                      .map((e) => DropdownMenuItem(
                            value: e,
                            child: Text(_captureMethodLabel(e, loc)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) vm.setCaptureMethod(v);
                  },
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAudioTab(MainViewModel vm, LocalizationService loc) {
    final c = vm.config;
    return _studioCard(
      title: loc.tr('Bàn trộn âm thanh & Multi-Track', 'Audio Mixer & Tracks'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            loc.tr(
              'Track Audio ghi vào Video (chọn 1 hoặc nhiều track):',
              'Output Audio Tracks (select 1 or more):',
            ),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: GmtpcTheme.textSecondary,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _audioTrackSelectChip(
                label: _trackSummaryLabel(1, c.speakerTrack1, c.micTrack1, loc),
                selected: c.enableTrack1,
                onSelected: (v) => vm.updateConfig(() => c.enableTrack1 = v),
              ),
              _audioTrackSelectChip(
                label: _trackSummaryLabel(2, c.speakerTrack2, c.micTrack2, loc),
                selected: c.enableTrack2,
                onSelected: (v) => vm.updateConfig(() => c.enableTrack2 = v),
              ),
              _audioTrackSelectChip(
                label: _trackSummaryLabel(3, c.speakerTrack3, c.micTrack3, loc),
                selected: c.enableTrack3,
                onSelected: (v) => vm.updateConfig(() => c.enableTrack3 = v),
              ),
            ],
          ),
          const Divider(height: 24),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.getText('SystemAudio'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            value: c.recordSystemAudio,
            onChanged: (v) => vm.updateConfig(() => c.recordSystemAudio = v),
          ),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<AudioDeviceInfo>(
                  initialValue:
                      vm.availableSpeakerDevices.contains(vm.selectedSpeakerDevice)
                          ? vm.selectedSpeakerDevice
                          : null,
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  items: vm.availableSpeakerDevices
                      .map((d) => DropdownMenuItem(
                            value: d,
                            child: Text(d.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12)),
                          ))
                      .toList(),
                  onChanged: (d) {
                    if (d != null) {
                      vm.updateConfig(() {
                        vm.selectedSpeakerDevice = d;
                        c.selectedSpeakerDeviceId = d.id;
                      });
                    }
                  },
                ),
              ),
              IconButton(
                onPressed: vm.refreshAudioDevices,
                icon: const Icon(Icons.refresh,
                    size: 18, color: GmtpcTheme.cyanNeon),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<double>(
            valueListenable: vm.sysVuNotifier,
            builder: (_, level, _) => _vuMeterBar(level, GmtpcTheme.cyanNeon),
          ),
          _sliderLabel(
            loc.tr('Âm lượng (%)', 'Volume (%)'),
            c.systemAudioVolume.toDouble().clamp(0, 300),
            0,
            300,
            (v) => vm.updateConfig(() => c.systemAudioVolume = v.round()),
          ),
          _gainSliderLabel(
            loc.tr('Gain Loa (dB)', 'Speaker Gain (dB)'),
            c.speakerGainDb.clamp(-30.0, 30.0),
            (v) => vm.updateConfig(() => c.speakerGainDb = v),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr('Auto Ducking (Hạ loa -14dB khi nói)',
                'Speaker Auto Ducking (-14dB)')),
            value: c.speakerAutoDucking,
            onChanged: (v) =>
                vm.updateConfig(() => c.speakerAutoDucking = v ?? false),
          ),
          Row(
            children: [
              const Text('Tracks: ',
                  style: TextStyle(fontSize: 12, color: GmtpcTheme.textMuted)),
              _trackCheck('T1', c.speakerTrack1,
                  (v) => vm.updateConfig(() => c.speakerTrack1 = v)),
              _trackCheck('T2', c.speakerTrack2,
                  (v) => vm.updateConfig(() => c.speakerTrack2 = v)),
              _trackCheck('T3', c.speakerTrack3,
                  (v) => vm.updateConfig(() => c.speakerTrack3 = v)),
            ],
          ),
          const Divider(height: 24),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.getText('Microphone'),
                style: const TextStyle(fontWeight: FontWeight.w600)),
            value: c.recordMicrophone,
            onChanged: (v) => vm.updateConfig(() => c.recordMicrophone = v),
          ),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<AudioDeviceInfo>(
                  initialValue: vm.availableMicrophoneDevices
                          .contains(vm.selectedMicrophoneDevice)
                      ? vm.selectedMicrophoneDevice
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(isDense: true),
                  items: vm.availableMicrophoneDevices
                      .map((d) => DropdownMenuItem(
                            value: d,
                            child: Text(d.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12)),
                          ))
                      .toList(),
                  onChanged: (d) {
                    if (d != null) {
                      vm.updateConfig(() {
                        vm.selectedMicrophoneDevice = d;
                        c.selectedMicrophoneDeviceId = d.id;
                      });
                    }
                  },
                ),
              ),
              IconButton(
                onPressed: vm.refreshAudioDevices,
                icon: const Icon(Icons.refresh,
                    size: 18, color: GmtpcTheme.cyanNeon),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ValueListenableBuilder<double>(
            valueListenable: vm.micVuNotifier,
            builder: (_, level, _) =>
                _vuMeterBar(level, GmtpcTheme.emeraldGreen),
          ),
          _sliderLabel(
            loc.tr('Âm lượng (%)', 'Volume (%)'),
            c.microphoneVolume.toDouble(),
            0,
            100,
            (v) => vm.updateConfig(() => c.microphoneVolume = v.round()),
          ),
          _gainSliderLabel(
            loc.tr('Gain Mic (dB)', 'Mic Gain (dB)'),
            c.micGainDb.clamp(-30.0, 30.0),
            (v) => vm.updateConfig(() => c.micGainDb = v),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr('Tự động loại bỏ tiếng ồn micro',
                'Auto Mic Noise Reduction')),
            value: c.micNoiseReduction,
            onChanged: (v) =>
                vm.updateConfig(() => c.micNoiseReduction = v ?? false),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr('Tách giọng nói AI (Loại bỏ nhạc nền & tạp âm)',
                'AI Vocal Isolation (Remove BGM & Noise)')),
            value: c.micAiVocalIsolation,
            onChanged: (v) =>
                vm.updateConfig(() => c.micAiVocalIsolation = v ?? false),
          ),
          Row(
            children: [
              const Text('Tracks: ',
                  style: TextStyle(fontSize: 12, color: GmtpcTheme.textMuted)),
              _trackCheck('T1', c.micTrack1,
                  (v) => vm.updateConfig(() => c.micTrack1 = v)),
              _trackCheck('T2', c.micTrack2,
                  (v) => vm.updateConfig(() => c.micTrack2 = v)),
              _trackCheck('T3', c.micTrack3,
                  (v) => vm.updateConfig(() => c.micTrack3 = v)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildExportTab(
    BuildContext context,
    MainViewModel vm,
    LocalizationService loc,
  ) {
    final c = vm.config;
    return _studioCard(
      title: loc.tr('Nén dung lượng & Tự động Convert', 'Auto-Compress & Export'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              loc.tr(
                'Tự nén dung lượng sau khi quay (Messenger / Discord)',
                'Auto-Compress After Record (Target MB)',
              ),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            value: c.autoCompressAfterRecord,
            onChanged: (v) =>
                vm.updateConfig(() => c.autoCompressAfterRecord = v),
          ),
          if (c.autoCompressAfterRecord) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                ActionChip(
                  label: const Text('Discord (8 MB)', style: TextStyle(fontSize: 12)),
                  onPressed: () => vm.updateConfig(() => c.targetFileSizeMb = 8),
                ),
                ActionChip(
                  label: const Text('Messenger (25 MB)', style: TextStyle(fontSize: 12)),
                  onPressed: () => vm.updateConfig(() => c.targetFileSizeMb = 25),
                ),
                ActionChip(
                  label: const Text('50 MB', style: TextStyle(fontSize: 12)),
                  onPressed: () => vm.updateConfig(() => c.targetFileSizeMb = 50),
                ),
                ActionChip(
                  label: const Text('100 MB', style: TextStyle(fontSize: 12)),
                  onPressed: () => vm.updateConfig(() => c.targetFileSizeMb = 100),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _sliderLabel(
              loc.tr('Mục tiêu (MB)', 'Target (MB)'),
              c.targetFileSizeMb,
              2,
              200,
              (v) => vm.updateConfig(() => c.targetFileSizeMb = v.roundToDouble()),
            ),
          ],
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: GmtpcTheme.cardCyanBg,
              foregroundColor: GmtpcTheme.cyanNeon,
              side: const BorderSide(color: GmtpcTheme.border),
            ),
            onPressed: () => showDialog(
              context: context,
              builder: (_) => const AutoConvertDialog(),
            ),
            icon: const Icon(Icons.tune, size: 16),
            label: Text(loc.tr(
              'Cấu hình Codec & Độ phân giải khi Convert',
              'Configure Convert Codec & Scale',
            )),
          ),
        ],
      ),
    );
  }

  static const List<(int vk, String label)> _shortcutKeyOptions = [
    (0x70, 'F1'), (0x71, 'F2'), (0x72, 'F3'), (0x73, 'F4'),
    (0x74, 'F5'), (0x75, 'F6'), (0x76, 'F7'), (0x77, 'F8'),
    (0x78, 'F9'), (0x79, 'F10'), (0x7A, 'F11'), (0x7B, 'F12'),
    (0x30, 'D0'), (0x31, 'D1'), (0x32, 'D2'), (0x33, 'D3'),
    (0x34, 'D4'), (0x35, 'D5'), (0x36, 'D6'), (0x37, 'D7'),
    (0x38, 'D8'), (0x39, 'D9'),
    (0x41, 'A'), (0x42, 'B'), (0x43, 'C'), (0x44, 'D'),
    (0x45, 'E'), (0x46, 'F'), (0x47, 'G'), (0x48, 'H'),
    (0x49, 'I'), (0x4A, 'J'), (0x4B, 'K'), (0x4C, 'L'),
    (0x4D, 'M'), (0x4E, 'N'), (0x4F, 'O'), (0x50, 'P'),
    (0x51, 'Q'), (0x52, 'R'), (0x53, 'S'), (0x54, 'T'),
    (0x55, 'U'), (0x56, 'V'), (0x57, 'W'), (0x58, 'X'),
    (0x59, 'Y'), (0x5A, 'Z'),
    (0x20, 'Space'), (0x2D, 'Insert'), (0x2E, 'Delete'),
    (0x24, 'Home'), (0x23, 'End'), (0x21, 'PageUp'), (0x22, 'PageDown'),
  ];

  (int vk, String name)? _mapLogicalKeyToWinVk(LogicalKeyboardKey key) {
    final id = key.keyId;
    if (key == LogicalKeyboardKey.space) return (0x20, 'Space');
    if (key == LogicalKeyboardKey.insert) return (0x2D, 'Insert');
    if (key == LogicalKeyboardKey.delete) return (0x2E, 'Delete');
    if (key == LogicalKeyboardKey.home) return (0x24, 'Home');
    if (key == LogicalKeyboardKey.end) return (0x23, 'End');
    if (key == LogicalKeyboardKey.pageUp) return (0x21, 'PageUp');
    if (key == LogicalKeyboardKey.pageDown) return (0x22, 'PageDown');
    final fKeys = <LogicalKeyboardKey, (int, String)>{
      LogicalKeyboardKey.f1: (0x70, 'F1'),
      LogicalKeyboardKey.f2: (0x71, 'F2'),
      LogicalKeyboardKey.f3: (0x72, 'F3'),
      LogicalKeyboardKey.f4: (0x73, 'F4'),
      LogicalKeyboardKey.f5: (0x74, 'F5'),
      LogicalKeyboardKey.f6: (0x75, 'F6'),
      LogicalKeyboardKey.f7: (0x76, 'F7'),
      LogicalKeyboardKey.f8: (0x77, 'F8'),
      LogicalKeyboardKey.f9: (0x78, 'F9'),
      LogicalKeyboardKey.f10: (0x79, 'F10'),
      LogicalKeyboardKey.f11: (0x7A, 'F11'),
      LogicalKeyboardKey.f12: (0x7B, 'F12'),
    };
    if (fKeys.containsKey(key)) return fKeys[key];
    if (id >= LogicalKeyboardKey.digit0.keyId &&
        id <= LogicalKeyboardKey.digit9.keyId) {
      final n = id - LogicalKeyboardKey.digit0.keyId;
      return (0x30 + n, 'D$n');
    }
    if (id >= LogicalKeyboardKey.keyA.keyId &&
        id <= LogicalKeyboardKey.keyZ.keyId) {
      final idx = id - LogicalKeyboardKey.keyA.keyId;
      final ch = String.fromCharCode(0x41 + idx);
      return (0x41 + idx, ch);
    }
    return null;
  }

  Widget _buildShortcutTab(MainViewModel vm, LocalizationService loc) {
    final c = vm.config;
    return KeyboardListener(
      focusNode: _hotkeyFocusNode,
      onKeyEvent: (event) {
        if (_capturingHotkeyId == null || event is! KeyDownEvent) return;
        final k = event.logicalKey;
        if (k == LogicalKeyboardKey.escape) {
          setState(() => _capturingHotkeyId = null);
          return;
        }
        if (k == LogicalKeyboardKey.controlLeft ||
            k == LogicalKeyboardKey.controlRight ||
            k == LogicalKeyboardKey.altLeft ||
            k == LogicalKeyboardKey.altRight ||
            k == LogicalKeyboardKey.shiftLeft ||
            k == LogicalKeyboardKey.shiftRight ||
            k == LogicalKeyboardKey.metaLeft ||
            k == LogicalKeyboardKey.metaRight) {
          return;
        }
        final mapped = _mapLogicalKeyToWinVk(k);
        if (mapped == null) return;
        final hw = HardwareKeyboard.instance;
        final ctrl = hw.isControlPressed;
        final alt = hw.isAltPressed;
        final shift = hw.isShiftPressed;
        final id = _capturingHotkeyId;
        vm.updateConfig(() {
          if (id == 'record') {
            c.recordCtrl = ctrl;
            c.recordAlt = alt;
            c.recordShift = shift;
            c.recordVkCode = mapped.$1;
            c.recordKeyName = mapped.$2;
          } else if (id == 'pause') {
            c.pauseCtrl = ctrl;
            c.pauseAlt = alt;
            c.pauseShift = shift;
            c.pauseVkCode = mapped.$1;
            c.pauseKeyName = mapped.$2;
          } else if (id == 'minibar') {
            c.miniBarCtrl = ctrl;
            c.miniBarAlt = alt;
            c.miniBarShift = shift;
            c.miniBarVkCode = mapped.$1;
            c.miniBarKeyName = mapped.$2;
          }
        });
        setState(() => _capturingHotkeyId = null);
      },
      child: _studioCard(
        title: loc.tr('Phím tắt điều khiển (Global Shortcuts)',
            'Global Keyboard Shortcuts'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              loc.tr(
                'Bấm "Nhấn phím..." rồi gõ tổ hợp phím bất kỳ trên bàn phím, hoặc chọn thủ công bên dưới (hỗ trợ trên Windows).',
                'Click "Record Key..." and press any key combination, or pick modifiers and key below (Windows).',
              ),
              style: const TextStyle(
                  fontSize: 12, color: GmtpcTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            _shortcutRow(
              id: 'record',
              title: loc.tr('Bắt đầu / Dừng quay', 'Start / Stop Recording'),
              ctrl: c.recordCtrl,
              alt: c.recordAlt,
              shift: c.recordShift,
              vk: c.recordVkCode,
              keyName: c.recordKeyName,
              onChanged: (ctrl, alt, shift, vk, name) => vm.updateConfig(() {
                c.recordCtrl = ctrl;
                c.recordAlt = alt;
                c.recordShift = shift;
                c.recordVkCode = vk;
                c.recordKeyName = name;
              }),
              loc: loc,
            ),
            const Divider(height: 22),
            _shortcutRow(
              id: 'pause',
              title: loc.tr('Tạm dừng / Tiếp tục quay', 'Pause / Resume'),
              ctrl: c.pauseCtrl,
              alt: c.pauseAlt,
              shift: c.pauseShift,
              vk: c.pauseVkCode,
              keyName: c.pauseKeyName,
              onChanged: (ctrl, alt, shift, vk, name) => vm.updateConfig(() {
                c.pauseCtrl = ctrl;
                c.pauseAlt = alt;
                c.pauseShift = shift;
                c.pauseVkCode = vk;
                c.pauseKeyName = name;
              }),
              loc: loc,
            ),
            const Divider(height: 22),
            _shortcutRow(
              id: 'minibar',
              title: loc.tr('Ẩn / Hiện thanh MiniBar', 'Toggle MiniBar'),
              ctrl: c.miniBarCtrl,
              alt: c.miniBarAlt,
              shift: c.miniBarShift,
              vk: c.miniBarVkCode,
              keyName: c.miniBarKeyName,
              onChanged: (ctrl, alt, shift, vk, name) => vm.updateConfig(() {
                c.miniBarCtrl = ctrl;
                c.miniBarAlt = alt;
                c.miniBarShift = shift;
                c.miniBarVkCode = vk;
                c.miniBarKeyName = name;
              }),
              loc: loc,
            ),
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: () {
                  setState(() => _capturingHotkeyId = null);
                  vm.updateConfig(() {
                    c.recordCtrl = true;
                    c.recordAlt = true;
                    c.recordShift = true;
                    c.recordVkCode = 0x35;
                    c.recordKeyName = 'D5';
                    c.pauseCtrl = true;
                    c.pauseAlt = true;
                    c.pauseShift = true;
                    c.pauseVkCode = 0x38;
                    c.pauseKeyName = 'D8';
                    c.miniBarCtrl = true;
                    c.miniBarAlt = true;
                    c.miniBarShift = false;
                    c.miniBarVkCode = 0x37;
                    c.miniBarKeyName = 'D7';
                  });
                },
                icon: const Icon(Icons.restart_alt, size: 16),
                label: Text(loc.tr('Khôi phục mặc định', 'Reset Defaults')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _shortcutRow({
    required String id,
    required String title,
    required bool ctrl,
    required bool alt,
    required bool shift,
    required int vk,
    required String keyName,
    required void Function(bool ctrl, bool alt, bool shift, int vk, String name)
        onChanged,
    required LocalizationService loc,
  }) {
    final capturing = _capturingHotkeyId == id;
    final parts = [
      if (ctrl) 'Ctrl',
      if (alt) 'Alt',
      if (shift) 'Shift',
      keyName,
    ];
    final hasInList = _shortcutKeyOptions.any((e) => e.$1 == vk);
    final dropdownValue = hasInList ? vk : _shortcutKeyOptions.first.$1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: GmtpcTheme.textPrimary,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: GmtpcTheme.viewportBg,
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: capturing ? GmtpcTheme.amberGold : GmtpcTheme.border,
                ),
              ),
              child: Text(
                capturing
                    ? loc.tr('Đang chờ phím... (Esc hủy)', 'Press keys... (Esc)')
                    : parts.join(' + '),
                style: TextStyle(
                  fontFamily: GmtpcTheme.monoFont,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: capturing ? GmtpcTheme.amberGold : GmtpcTheme.cyanNeon,
                ),
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor:
                    capturing ? GmtpcTheme.amberGold : GmtpcTheme.cardBg,
                foregroundColor:
                    capturing ? GmtpcTheme.viewportBg : GmtpcTheme.textPrimary,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
              onPressed: () {
                setState(() => _capturingHotkeyId = capturing ? null : id);
                if (!capturing) {
                  _hotkeyFocusNode.requestFocus();
                }
              },
              child: Text(
                capturing
                    ? loc.tr('Hủy', 'Cancel')
                    : loc.tr('Nhấn phím...', 'Record Key...'),
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: const Text('Ctrl', style: TextStyle(fontSize: 11)),
              selected: ctrl,
              onSelected: (v) => onChanged(v, alt, shift, vk, keyName),
            ),
            FilterChip(
              label: const Text('Alt', style: TextStyle(fontSize: 11)),
              selected: alt,
              onSelected: (v) => onChanged(ctrl, v, shift, vk, keyName),
            ),
            FilterChip(
              label: const Text('Shift', style: TextStyle(fontSize: 11)),
              selected: shift,
              onSelected: (v) => onChanged(ctrl, alt, v, vk, keyName),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 120,
              child: DropdownButtonFormField<int>(
                key: ValueKey('$id-$dropdownValue'),
                initialValue: dropdownValue,
                isDense: true,
                decoration: const InputDecoration(
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                ),
                items: _shortcutKeyOptions
                    .map((e) => DropdownMenuItem(
                          value: e.$1,
                          child: Text(e.$2, style: const TextStyle(fontSize: 12)),
                        ))
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  final found = _shortcutKeyOptions.firstWhere((e) => e.$1 == v);
                  onChanged(ctrl, alt, shift, found.$1, found.$2);
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSettingsTab(MainViewModel vm, LocalizationService loc) {
    final c = vm.config;
    return _studioCard(
      title: loc.tr('Tùy chọn ứng dụng', 'Application Settings'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr('Hiện thanh MiniBar khi quay', 'Show MiniBar')),
            value: vm.autoShowMiniBar,
            onChanged: (v) => vm.setMiniBarVisible(v),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr('Ghi con trỏ chuột', 'Draw Mouse Cursor')),
            value: c.drawMouse,
            onChanged: (v) => vm.updateConfig(() => c.drawMouse = v),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr(
              'Chế độ tàng hình (ẩn cửa sổ khi quay)',
              'Stealth Mode (Exclude from Capture)',
            )),
            value: c.excludeMiniBarFromCapture,
            onChanged: vm.toggleStealthMode,
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr(
              'Tự mở folder sau khi quay',
              'Auto Open Folder After Recording',
            )),
            value: c.autoOpenFolder,
            onChanged: (v) =>
                vm.updateConfig(() => c.autoOpenFolder = v ?? false),
          ),
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(loc.tr(
              'Tự play video sau khi quay',
              'Auto Play Video After Recording',
            )),
            value: c.autoPlayVideo,
            onChanged: (v) =>
                vm.updateConfig(() => c.autoPlayVideo = v ?? false),
          ),
          _sliderLabel(
            loc.tr('Tự dừng (phút)', 'Auto-Stop (min)'),
            c.autoStopMinutes.toDouble(),
            0,
            120,
            (v) => vm.updateConfig(() => c.autoStopMinutes = v.round()),
          ),
          const Divider(height: 20),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(
              loc.tr('Nâng cao (FFmpeg Pipeline)', 'Advanced (FFmpeg Pipeline)'),
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: GmtpcTheme.textSecondary,
              ),
            ),
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: vm.copyCommandToClipboard,
                  icon: const Icon(Icons.copy, size: 14),
                  label: Text(loc.getText('BtnCopyCommand'),
                      style: const TextStyle(fontSize: 11)),
                ),
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: GmtpcTheme.viewportBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: GmtpcTheme.border),
                ),
                child: SelectableText(
                  vm.commandLinePreview,
                  style: const TextStyle(
                    fontFamily: GmtpcTheme.monoFont,
                    fontSize: 11,
                    color: GmtpcTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTransportBar(MainViewModel vm, LocalizationService loc) {
    final isIdle = vm.currentState == RecordingState.idle;
    final isPaused = vm.currentState == RecordingState.paused;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: const BoxDecoration(
        color: GmtpcTheme.barBg,
        border: Border(top: BorderSide(color: GmtpcTheme.border)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor:
                      isIdle ? GmtpcTheme.crimsonRed : GmtpcTheme.crimsonDark,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                ),
                onPressed: vm.toggleStartStop,
                icon: Icon(
                  isIdle ? Icons.fiber_manual_record : Icons.stop,
                  size: 16,
                ),
                label: Text(
                  isIdle ? loc.getText('BtnStart') : loc.getText('BtnStop'),
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
              if (!isIdle)
                OutlinedButton.icon(
                  onPressed: vm.togglePauseResume,
                  icon: Icon(isPaused ? Icons.play_arrow : Icons.pause, size: 16),
                  label: Text(
                    isPaused
                        ? loc.getText('BtnResume')
                        : loc.getText('BtnPause'),
                  ),
                ),
            ],
          ),
          ValueListenableBuilder<RecordingStats>(
            valueListenable: vm.statsNotifier,
            builder: (_, st, _) => Wrap(
              spacing: 18,
              children: [
                _hudStat('TIME', st.formattedTime, GmtpcTheme.textPrimary),
                _hudStat('SIZE', st.formattedSize, GmtpcTheme.amberGold),
                _hudStat('FPS', '${st.currentFps.toStringAsFixed(1)} FPS',
                    GmtpcTheme.cyanNeon),
                _hudStat('FRAMES', '${st.recordedFrames}',
                    GmtpcTheme.textSecondary),
              ],
            ),
          ),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: GmtpcTheme.border),
              foregroundColor: GmtpcTheme.textPrimary,
            ),
            onPressed: vm.openOutputFolder,
            icon: const Icon(Icons.folder_open, size: 16),
            label: Text(loc.getText('BtnOpenFolder')),
          ),
        ],
      ),
    );
  }

  Widget _buildConvertProgressOverlay(
      MainViewModel vm, LocalizationService loc) {
    return ValueListenableBuilder<double?>(
      valueListenable: vm.convertProgressNotifier,
      builder: (_, progress, _) {
        if (progress == null) return const SizedBox.shrink();
        final pct = (progress * 100).round();
        return Container(
          color: const Color(0xAA050811),
          child: Center(
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: GmtpcTheme.cardBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: GmtpcTheme.amberGold, width: 1.5),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        SizedBox(
                          width: 84,
                          height: 84,
                          child: CircularProgressIndicator(
                            value: progress > 0 ? progress : null,
                            strokeWidth: 6,
                            color: GmtpcTheme.amberGold,
                            backgroundColor: GmtpcTheme.border,
                          ),
                        ),
                        Text(
                          '$pct%',
                          style: const TextStyle(
                            fontFamily: GmtpcTheme.monoFont,
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: GmtpcTheme.cyanNeon,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    vm.currentState == RecordingState.finalizing
                        ? loc.tr(
                            'Đang xử lý & Remux video... $pct%',
                            'Finalizing & Remuxing video... $pct%',
                          )
                        : loc.tr(
                            'Đang convert video về ≤ ${vm.config.targetFileSizeMb.round()} MB... $pct%',
                            'Converting video to ≤ ${vm.config.targetFileSizeMb.round()} MB... $pct%',
                          ),
                    style: const TextStyle(
                      fontFamily: GmtpcTheme.monoFont,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: GmtpcTheme.amberGold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildDialogListeners(
    BuildContext context,
    MainViewModel vm,
    LocalizationService loc,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: vm.pendingConvertDialog,
          builder: (context, pending, _) {
            if (pending) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!vm.pendingConvertDialog.value) return;
                vm.dismissConvertAfterRecord();
                showDialog(
                  context: context,
                  builder: (dlgCtx) => AlertDialog(
                    title: Text(loc.tr(
                      'Tự động convert sau khi quay?',
                      'Auto-convert after record?',
                    )),
                    content: Text(loc.tr(
                      'Convert video về ≤ ${vm.config.targetFileSizeMb.round()} MB ngay bây giờ?',
                      'Auto-convert to ≤ ${vm.config.targetFileSizeMb.round()} MB now?',
                    )),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dlgCtx).pop(),
                        child: Text(loc.tr('Bỏ qua', 'Skip')),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: GmtpcTheme.amberGold,
                          foregroundColor: Colors.black,
                        ),
                        onPressed: () {
                          Navigator.of(dlgCtx).pop();
                          vm.confirmConvertAfterRecord();
                        },
                        child: Text(loc.tr('Convert ngay', 'Convert')),
                      ),
                    ],
                  ),
                );
              });
            }
            return const SizedBox.shrink();
          },
        ),
        ValueListenableBuilder<bool>(
          valueListenable: vm.pendingStudioFxDialog,
          builder: (context, pending, _) {
            if (pending) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!vm.pendingStudioFxDialog.value) return;
                vm.dismissStudioFxDialog();
                showDialog(
                  context: context,
                  builder: (_) => const VocalStudioDialog(),
                );
              });
            }
            return const SizedBox.shrink();
          },
        ),
      ],
    );
  }

  Widget _studioCard({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: GmtpcTheme.cardBg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: GmtpcTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: GmtpcTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _vuMeterBar(double level, Color color) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: LinearProgressIndicator(
        value: level.clamp(0.0, 1.0),
        minHeight: 6,
        backgroundColor: GmtpcTheme.viewportBg,
        color: level > 0.85 ? GmtpcTheme.crimsonRed : color,
      ),
    );
  }

  Widget _trackCheck(String label, bool val, ValueChanged<bool> onChanged) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(value: val, onChanged: (v) => onChanged(v ?? false)),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  String _trackSummaryLabel(
    int num,
    bool hasSpk,
    bool hasMic,
    LocalizationService loc,
  ) {
    final spk = loc.tr('Loa', 'Spk');
    final detail = switch ((hasSpk, hasMic)) {
      (true, true) => '$spk + Mic',
      (true, false) => spk,
      (false, true) => 'Mic',
      (false, false) => loc.tr('Trống', 'Empty'),
    };
    return 'Track $num ($detail)';
  }

  Widget _audioTrackSelectChip({
    required String label,
    required bool selected,
    required ValueChanged<bool> onSelected,
  }) {
    return FilterChip(
      label: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          color: selected ? GmtpcTheme.cyanNeon : GmtpcTheme.textSecondary,
        ),
      ),
      selected: selected,
      checkmarkColor: GmtpcTheme.cyanNeon,
      selectedColor: GmtpcTheme.cyanNeon.withValues(alpha: 0.14),
      side: BorderSide(
        color: selected ? GmtpcTheme.cyanNeon : GmtpcTheme.border,
      ),
      onSelected: onSelected,
    );
  }

  Widget _gainSliderLabel(
    String label,
    double val,
    ValueChanged<double> onChanged,
  ) {
    final rounded = val.round();
    final formatted = rounded > 0 ? '+$rounded dB' : '$rounded dB';
    return Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style:
                const TextStyle(fontSize: 11, color: GmtpcTheme.textSecondary),
          ),
        ),
        Expanded(
          child: Slider(
            value: val.clamp(-30.0, 30.0),
            min: -30.0,
            max: 30.0,
            divisions: 60,
            activeColor:
                rounded >= 0 ? GmtpcTheme.amberGold : GmtpcTheme.cyanNeon,
            onChanged: (v) => onChanged(v.roundToDouble()),
          ),
        ),
        SizedBox(
          width: 54,
          child: Text(
            formatted,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: GmtpcTheme.monoFont,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: rounded > 0
                  ? GmtpcTheme.amberGold
                  : (rounded < 0
                      ? GmtpcTheme.cyanNeon
                      : GmtpcTheme.textSecondary),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sliderLabel(
    String label,
    double val,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 110,
          child: Text(
            label,
            style:
                const TextStyle(fontSize: 11, color: GmtpcTheme.textSecondary),
          ),
        ),
        Expanded(
          child: Slider(
            value: val.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 48,
          child: Text(
            val.toStringAsFixed(0),
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontFamily: GmtpcTheme.monoFont,
              fontSize: 11,
              color: GmtpcTheme.cyanNeon,
            ),
          ),
        ),
      ],
    );
  }

  Widget _hudStat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: const TextStyle(fontSize: 10, color: GmtpcTheme.textMuted)),
        Text(
          value,
          style: TextStyle(
            fontFamily: GmtpcTheme.monoFont,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: color,
          ),
        ),
      ],
    );
  }

  String _captureSourceLabel(CaptureSourceType s, LocalizationService loc) =>
      switch (s) {
        CaptureSourceType.fullScreen => loc.tr('Toàn màn hình', 'Full Screen'),
        CaptureSourceType.activeWindow =>
          loc.tr('Cửa sổ ứng dụng', 'Application Window'),
        CaptureSourceType.customArea => loc.tr('Vùng tùy chọn', 'Custom Region'),
        CaptureSourceType.cameraPiP => loc.tr('Màn hình + Webcam', 'Screen + PiP'),
      };

  String _hwAccelLabel(HwAccelType hw, LocalizationService loc) => switch (hw) {
        HwAccelType.auto => loc.tr('Tự động', 'Auto'),
        HwAccelType.nvenc => 'NVIDIA NVENC',
        HwAccelType.qsv => 'Intel QSV',
        HwAccelType.amf => 'AMD AMF',
        HwAccelType.vaapi => 'VAAPI',
        HwAccelType.mediaCodec => 'MediaFoundation',
        HwAccelType.softwareCpu => loc.tr('CPU (Phần mềm)', 'Software CPU'),
      };

  String _outputResLabel(OutputResolutionPreset r, LocalizationService loc) =>
      switch (r) {
        OutputResolutionPreset.sameAsBase =>
          loc.tr('Giữ nguyên gốc', 'Original'),
        OutputResolutionPreset.res4k => '4K (2160p)',
        OutputResolutionPreset.res1440p => '2K (1440p)',
        OutputResolutionPreset.res1080p => 'Full HD (1080p)',
        OutputResolutionPreset.res900p => '900p',
        OutputResolutionPreset.res720p => 'HD (720p)',
        OutputResolutionPreset.res540p => '540p',
        OutputResolutionPreset.res480p => '480p',
        OutputResolutionPreset.custom => loc.tr('Tùy chỉnh', 'Custom'),
      };

  String _captureMethodLabel(ScreenCaptureMethod m, LocalizationService loc) =>
      switch (m) {
        ScreenCaptureMethod.dxgiDesktopDuplication =>
          loc.tr('DXGI Desktop Duplication (Khuyên dùng)', 'DXGI Desktop Duplication'),
        ScreenCaptureMethod.gdiClassic => loc.tr('Windows GDI (Tương thích)', 'Windows GDI'),
      };
}
