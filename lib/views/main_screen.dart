import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/localization/localization_service.dart';
import '../core/theme/gmtpc_theme.dart';
import '../models/enums.dart';
import '../models/recording_config.dart';
import '../viewmodels/main_view_model.dart';
import 'auto_convert_dialog.dart';
import 'auto_update_dialog.dart';
import 'floating_minibar_overlay.dart';
import 'region_selector_dialog.dart';
import 'vocal_studio_dialog.dart';

class MainScreen extends StatelessWidget {
  const MainScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MainViewModel>();
    final loc = LocalizationService.instance;
    final isWide = MediaQuery.of(context).size.width >= 900;

    return Scaffold(
      backgroundColor: GmtpcTheme.mainBg,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                _buildTopHeader(context, vm, loc),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(14),
                    child: isWide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: _buildLeftColumn(context, vm, loc)),
                              const SizedBox(width: 14),
                              Expanded(child: _buildRightColumn(context, vm, loc)),
                            ],
                          )
                        : Column(
                            children: [
                              _buildLeftColumn(context, vm, loc),
                              const SizedBox(height: 14),
                              _buildRightColumn(context, vm, loc),
                            ],
                          ),
                  ),
                ),
                _buildBottomTriggerBar(vm, loc),
              ],
            ),
            const FloatingMiniBarOverlay(),
            ValueListenableBuilder<double?>(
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
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: GmtpcTheme.amberGold, width: 1.5),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            width: 90,
                            height: 90,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                SizedBox(
                                  width: 90,
                                  height: 90,
                                  child: CircularProgressIndicator(
                                    value: progress > 0 ? progress : null,
                                    strokeWidth: 7,
                                    color: GmtpcTheme.amberGold,
                                    backgroundColor: GmtpcTheme.border,
                                  ),
                                ),
                                Text(
                                  '$pct%',
                                  style: const TextStyle(
                                    fontFamily: GmtpcTheme.monoFont,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: GmtpcTheme.cyanNeon,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            loc.tr(
                              'Đang convert video về ≤ ${vm.config.targetFileSizeMb.round()} MB... $pct%',
                              'Converting video to ≤ ${vm.config.targetFileSizeMb.round()} MB... $pct%',
                            ),
                            style: const TextStyle(
                              fontFamily: GmtpcTheme.monoFont,
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: GmtpcTheme.amberGold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader(
      BuildContext context, MainViewModel vm, LocalizationService loc) {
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: GmtpcTheme.barBg,
        border: Border(bottom: BorderSide(color: GmtpcTheme.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                    shape: BoxShape.circle, color: GmtpcTheme.crimsonRed),
              ),
              const SizedBox(width: 8),
              Text(
                loc.getText('AppTitle'),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: GmtpcTheme.cyanNeon,
                ),
              ),
              const SizedBox(width: 10),
              _badgeChip(vm.platformBadge, GmtpcTheme.infoBlue),
              const SizedBox(width: 8),
              _badgeChip(stateLabel, stateColor),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: GmtpcTheme.cardCyanBg,
                  foregroundColor: GmtpcTheme.cyanNeon,
                  side: const BorderSide(color: GmtpcTheme.cyanNeon),
                ),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => const VocalStudioDialog(),
                ),
                icon: const Text('🎙️'),
                label: const Text('STUDIO FX'),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: GmtpcTheme.emeraldGreen,
                  side: const BorderSide(color: GmtpcTheme.emeraldGreen),
                ),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => const AutoUpdateDialog(),
                ),
                icon: const Icon(Icons.system_update_alt, size: 16),
                label: Text(loc.tr('CẬP NHẬT', 'UPDATE')),
              ),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: GmtpcTheme.amberGold,
                  side: const BorderSide(color: GmtpcTheme.amberGold),
                ),
                onPressed: loc.toggleLanguage,
                child: Text(loc.isVi ? 'VI 🇻🇳' : 'EN 🇺🇸'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLeftColumn(
      BuildContext context, MainViewModel vm, LocalizationService loc) {
    final c = vm.config;
    return Column(
      children: [
        // 1. Capture Target Card
        _cockpitCard(
          title: '🎯 ${loc.getText('CaptureSource')}',
          accent: GmtpcTheme.cyanNeon,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<CaptureSourceType>(
                initialValue: c.captureSource,
                decoration: const InputDecoration(isDense: true),
                items: CaptureSourceType.values
                    .map((e) => DropdownMenuItem(value: e, child: Text(e.name)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) vm.updateConfig(() => c.captureSource = v);
                },
              ),
              if (c.captureSource == CaptureSourceType.customArea) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () async {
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
                      label: Text(loc.tr('Chọn vùng kéo chuột', 'Select Region')),
                    ),
                    ActionChip(
                        label: const Text('1080p'),
                        onPressed: () => vm.setAreaPreset(1920, 1080)),
                    ActionChip(
                        label: const Text('720p'),
                        onPressed: () => vm.setAreaPreset(1280, 720)),
                    ActionChip(
                        label: const Text('480p'),
                        onPressed: () => vm.setAreaPreset(854, 480)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Region: X=${c.areaX}, Y=${c.areaY}, ${c.areaWidth}×${c.areaHeight}',
                  style: const TextStyle(
                      fontFamily: GmtpcTheme.monoFont,
                      fontSize: 12,
                      color: GmtpcTheme.emeraldGreen),
                ),
              ],
              if (c.captureSource == CaptureSourceType.activeWindow) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: vm.openWindowsList
                                .contains(c.selectedWindowTitle)
                            ? c.selectedWindowTitle
                            : null,
                        hint: Text(loc.tr('Chọn cửa sổ...', 'Select window...')),
                        items: vm.openWindowsList
                            .map((w) => DropdownMenuItem(
                                value: w,
                                child: Text(w, overflow: TextOverflow.ellipsis)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            vm.updateConfig(() => c.selectedWindowTitle = v);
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
              if (c.captureSource == CaptureSourceType.cameraPiP) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            vm.webcamList.contains(c.webcamDeviceName)
                                ? c.webcamDeviceName
                                : null,
                        hint: const Text('Webcam'),
                        items: vm.webcamList
                            .map((w) =>
                                DropdownMenuItem(value: w, child: Text(w)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            vm.updateConfig(() => c.webcamDeviceName = v);
                          }
                        },
                      ),
                    ),
                    IconButton(
                      onPressed: vm.refreshWebcams,
                      icon: const Icon(Icons.refresh, color: GmtpcTheme.cyanNeon),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 2. Quick Profiles Deck
        _cockpitCard(
          title: '⚡ ${loc.tr('Hồ sơ cấu hình nhanh (Quick Profiles)', 'Quick Profiles')}',
          accent: GmtpcTheme.amberGold,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<QualityProfile>(
                initialValue: vm.selectedProfile,
                items: vm.profiles
                    .map((p) => DropdownMenuItem(
                        value: p, child: Text(p.displayName)))
                    .toList(),
                onChanged: (p) {
                  if (p != null) vm.selectProfile(p);
                },
              ),
              const SizedBox(height: 6),
              Text(vm.selectedProfile.description,
                  style: const TextStyle(
                      fontSize: 11, color: GmtpcTheme.textSecondary)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 3. Container & Codecs
        _cockpitCard(
          title: '🎞️ ${loc.getText('ContainerFormat')} & Codecs',
          accent: GmtpcTheme.cyanNeon,
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<ContainerFormat>(
                  initialValue: c.format,
                  decoration: const InputDecoration(labelText: 'Container'),
                  items: ContainerFormat.values
                      .map((e) => DropdownMenuItem(
                          value: e, child: Text(e.name.toUpperCase())))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) vm.updateConfig(() => c.format = v);
                  },
                ),
              ),
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<VideoCodecType>(
                  initialValue: c.videoCodec,
                  decoration: const InputDecoration(labelText: 'Video Codec'),
                  items: VideoCodecType.values
                      .map((e) => DropdownMenuItem(
                          value: e, child: Text(e.name.toUpperCase())))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) vm.updateConfig(() => c.videoCodec = v);
                  },
                ),
              ),
              SizedBox(
                width: 140,
                child: DropdownButtonFormField<AudioCodecType>(
                  initialValue: c.audioCodec,
                  decoration: const InputDecoration(labelText: 'Audio Codec'),
                  items: AudioCodecType.values
                      .map((e) => DropdownMenuItem(
                          value: e, child: Text(e.name.toUpperCase())))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) vm.updateConfig(() => c.audioCodec = v);
                  },
                ),
              ),
              SizedBox(
                width: 160,
                child: DropdownButtonFormField<HwAccelType>(
                  initialValue: c.hwAcceleration,
                  decoration: const InputDecoration(labelText: 'GPU Accel'),
                  items: HwAccelType.values
                      .map((e) => DropdownMenuItem(
                          value: e, child: Text(e.name.toUpperCase())))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) vm.updateConfig(() => c.hwAcceleration = v);
                  },
                ),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: c.autoCompressAfterRecord
                      ? GmtpcTheme.amberGold.withValues(alpha: 0.2)
                      : GmtpcTheme.subpanelBg,
                  foregroundColor: c.autoCompressAfterRecord
                      ? GmtpcTheme.amberGold
                      : GmtpcTheme.cyanNeon,
                  side: BorderSide(
                    color: c.autoCompressAfterRecord
                        ? GmtpcTheme.amberGold
                        : GmtpcTheme.border,
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                ),
                onPressed: () => showDialog(
                  context: context,
                  builder: (_) => const AutoConvertDialog(),
                ),
                icon: const Text('📦'),
                label: Text(
                  c.autoCompressAfterRecord
                      ? 'Convert ≤ ${c.targetFileSizeMb.round()} MB'
                      : loc.tr('Auto Convert (OFF)', 'Auto Convert (OFF)'),
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // 4. Rate Control & OBS Resolution
        _cockpitCard(
          title: '⚙️ ${loc.getText('RateControl')} & OBS Scale',
          accent: GmtpcTheme.emeraldGreen,
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<RateControlMode>(
                      initialValue: c.rateControl,
                      decoration:
                          const InputDecoration(labelText: 'Rate Control'),
                      items: RateControlMode.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name.toUpperCase())))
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
                      decoration: const InputDecoration(labelText: 'FPS'),
                      items: const [24, 30, 60, 120]
                          .map((f) =>
                              DropdownMenuItem(value: f, child: Text('$f FPS')))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.updateConfig(() => c.fps = v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (c.rateControl == RateControlMode.crf)
                _sliderLabel('CRF (0-51)', c.crfValue.toDouble(), 0, 51,
                    (v) => vm.updateConfig(() => c.crfValue = v.round())),
              if (c.rateControl == RateControlMode.cqp)
                _sliderLabel('CQP (0-51)', c.cqpValue.toDouble(), 0, 51,
                    (v) => vm.updateConfig(() => c.cqpValue = v.round())),
              if (c.rateControl == RateControlMode.cbr ||
                  c.rateControl == RateControlMode.vbr)
                _sliderLabel(
                    'Bitrate (kbps)',
                    c.bitrateKbps.toDouble(),
                    1000,
                    50000,
                    (v) => vm.updateConfig(() => c.bitrateKbps = v.round())),
              const Divider(),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<BaseResolutionPreset>(
                      initialValue: c.baseResolutionPreset,
                      decoration:
                          const InputDecoration(labelText: 'Base Canvas'),
                      items: BaseResolutionPreset.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.setBaseResolutionPreset(v);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<OutputResolutionPreset>(
                      initialValue: c.outputResolutionPreset,
                      decoration:
                          const InputDecoration(labelText: 'Output Scale'),
                      items: OutputResolutionPreset.values
                          .map((e) => DropdownMenuItem(
                              value: e, child: Text(e.name)))
                          .toList(),
                      onChanged: (v) {
                        if (v != null) vm.setOutputResolutionPreset(v);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<ScreenCaptureMethod>(
                initialValue: c.captureMethod,
                decoration: const InputDecoration(labelText: 'Capture Method'),
                items: ScreenCaptureMethod.values
                    .map((e) =>
                        DropdownMenuItem(value: e, child: Text(e.name)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) vm.setCaptureMethod(v);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRightColumn(
      BuildContext context, MainViewModel vm, LocalizationService loc) {
    final c = vm.config;
    return Column(
      children: [
        // 1. Audio Mixer & OBS Matrix
        _cockpitCard(
          title: '🎛️ ${loc.getText('AudioMixer')}',
          accent: GmtpcTheme.amberGold,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // System Audio
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(loc.getText('SystemAudio'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                value: c.recordSystemAudio,
                onChanged: (v) =>
                    vm.updateConfig(() => c.recordSystemAudio = v),
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<AudioDeviceInfo>(
                      initialValue: vm.availableSpeakerDevices
                              .contains(vm.selectedSpeakerDevice)
                          ? vm.selectedSpeakerDevice
                          : null,
                      isExpanded: true,
                      decoration: const InputDecoration(isDense: true),
                      items: vm.availableSpeakerDevices
                          .map((d) => DropdownMenuItem(
                              value: d,
                              child: Text(d.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12))))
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
                builder: (_, level, _) =>
                    _vuMeterBar(level, GmtpcTheme.cyanNeon),
              ),
              _sliderLabel(
                  'Vol (%)',
                  c.systemAudioVolume.toDouble(),
                  0,
                  100,
                  (v) =>
                      vm.updateConfig(() => c.systemAudioVolume = v.round())),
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
              const Divider(),
              // Microphone
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(loc.getText('Microphone'),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                value: c.recordMicrophone,
                onChanged: (v) =>
                    vm.updateConfig(() => c.recordMicrophone = v),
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
                                  style: const TextStyle(fontSize: 12))))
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
                  'Vol (%)',
                  c.microphoneVolume.toDouble(),
                  0,
                  100,
                  (v) =>
                      vm.updateConfig(() => c.microphoneVolume = v.round())),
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
        ),
        const SizedBox(height: 12),
        // 2. Shortcuts, Behavior & Terminal HUD
        _cockpitCard(
          title: '⌨️ ${loc.tr('Tùy chọn & Terminal HUD', 'Options & Terminal HUD')}',
          accent: GmtpcTheme.cyanNeon,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(loc.tr('Hiện thanh MiniBar khi quay', 'Show MiniBar')),
                value: vm.autoShowMiniBar,
                onChanged: (v) => vm.updateConfig(() => vm.autoShowMiniBar = v),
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
                title: Text(loc.tr('Chế độ tàng hình (Stealth Mode)',
                    'Exclude MiniBar From Capture')),
                value: c.excludeMiniBarFromCapture,
                onChanged: vm.toggleStealthMode,
              ),
              _sliderLabel(
                  loc.tr('Tự dừng (phút)', 'Auto-Stop (min)'),
                  c.autoStopMinutes.toDouble(),
                  0,
                  120,
                  (v) => vm.updateConfig(() => c.autoStopMinutes = v.round())),
              const Divider(),
              SwitchListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  loc.tr(
                    'Tự nén dung lượng sau khi quay (Messenger / Discord)',
                    'Auto-Compress After Record (Target MB)',
                  ),
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: GmtpcTheme.amberGold),
                ),
                value: c.autoCompressAfterRecord,
                onChanged: (v) =>
                    vm.updateConfig(() => c.autoCompressAfterRecord = v),
              ),
              if (c.autoCompressAfterRecord) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: const Text('Discord (8 MB)',
                          style: TextStyle(fontSize: 11)),
                      onPressed: () =>
                          vm.updateConfig(() => c.targetFileSizeMb = 8),
                    ),
                    ActionChip(
                      label: const Text('Messenger (25 MB)',
                          style: TextStyle(fontSize: 11)),
                      onPressed: () =>
                          vm.updateConfig(() => c.targetFileSizeMb = 25),
                    ),
                    ActionChip(
                      label: const Text('50 MB',
                          style: TextStyle(fontSize: 11)),
                      onPressed: () =>
                          vm.updateConfig(() => c.targetFileSizeMb = 50),
                    ),
                    ActionChip(
                      label: const Text('100 MB',
                          style: TextStyle(fontSize: 11)),
                      onPressed: () =>
                          vm.updateConfig(() => c.targetFileSizeMb = 100),
                    ),
                  ],
                ),
                _sliderLabel(
                  loc.tr('Mục tiêu (MB)', 'Target (MB)'),
                  c.targetFileSizeMb,
                  2,
                  200,
                  (v) => vm.updateConfig(
                      () => c.targetFileSizeMb = v.roundToDouble()),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(loc.getText('LiveCommandPreview'),
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: GmtpcTheme.cyanNeon)),
                  TextButton.icon(
                    onPressed: vm.copyCommandToClipboard,
                    icon: const Icon(Icons.copy, size: 14),
                    label: Text(loc.getText('BtnCopyCommand'),
                        style: const TextStyle(fontSize: 11)),
                  ),
                ],
              ),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: GmtpcTheme.viewportBg,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: GmtpcTheme.border),
                ),
                child: Text(
                  vm.commandLinePreview,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: GmtpcTheme.monoFont,
                    fontSize: 11,
                    color: GmtpcTheme.emeraldGreen,
                  ),
                ),
              ),
              if (vm.statusMessage.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  vm.statusMessage,
                  style: const TextStyle(
                      fontSize: 12, color: GmtpcTheme.amberGold),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBottomTriggerBar(MainViewModel vm, LocalizationService loc) {
    final isIdle = vm.currentState == RecordingState.idle;
    final isPaused = vm.currentState == RecordingState.paused;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: GmtpcTheme.barBg,
        border: Border(top: BorderSide(color: GmtpcTheme.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 10,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: isIdle
                      ? GmtpcTheme.crimsonRed
                      : GmtpcTheme.crimsonDark,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                ),
                onPressed: vm.toggleStartStop,
                icon: Icon(isIdle ? Icons.fiber_manual_record : Icons.stop),
                label: Text(
                  isIdle ? loc.getText('BtnStart') : loc.getText('BtnStop'),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              if (!isIdle)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: GmtpcTheme.amberGold,
                    foregroundColor: GmtpcTheme.viewportBg,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 14),
                  ),
                  onPressed: vm.togglePauseResume,
                  icon: Icon(isPaused ? Icons.play_arrow : Icons.pause),
                  label: Text(
                    isPaused
                        ? loc.getText('BtnResume')
                        : loc.getText('BtnPause'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
            ],
          ),
          ValueListenableBuilder<RecordingStats>(
            valueListenable: vm.statsNotifier,
            builder: (_, st, _) => Wrap(
              spacing: 16,
              children: [
                _hudStat('TIME', st.formattedTime, GmtpcTheme.cyanNeon),
                _hudStat('SIZE', st.formattedSize, GmtpcTheme.amberGold),
                _hudStat('FPS', '${st.currentFps.toStringAsFixed(1)} FPS',
                    GmtpcTheme.emeraldGreen),
                _hudStat(
                    'FRAMES', '${st.recordedFrames} frames', GmtpcTheme.infoBlue),
              ],
            ),
          ),
          OutlinedButton.icon(
            onPressed: vm.openOutputFolder,
            icon: const Icon(Icons.folder_open, size: 18),
            label: Text(loc.getText('BtnOpenFolder')),
          ),
        ],
      ),
    );
  }

  Widget _cockpitCard({
    required String title,
    required Color accent,
    required Widget child,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GmtpcTheme.cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: GmtpcTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.bold, color: accent)),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }

  Widget _badgeChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color),
      ),
      child: Text(
        text,
        style: TextStyle(
            fontFamily: GmtpcTheme.monoFont,
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: color),
      ),
    );
  }

  Widget _vuMeterBar(double level, Color color) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: level.clamp(0.0, 1.0),
        minHeight: 8,
        backgroundColor: GmtpcTheme.viewportBg,
        color: level > 0.85 ? GmtpcTheme.crimsonRed : color,
      ),
    );
  }

  Widget _trackCheck(String label, bool val, ValueChanged<bool> onChanged) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Checkbox(
          value: val,
          onChanged: (v) => onChanged(v ?? false),
        ),
        Text(label, style: const TextStyle(fontSize: 11)),
      ],
    );
  }

  Widget _sliderLabel(String label, double val, double min, double max,
      ValueChanged<double> onChanged) {
    return Row(
      children: [
        SizedBox(
            width: 110,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 11, color: GmtpcTheme.textSecondary))),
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
                color: GmtpcTheme.cyanNeon),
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
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }
}
