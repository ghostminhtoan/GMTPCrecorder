import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/localization/localization_service.dart';
import '../core/theme/gmtpc_theme.dart';
import '../models/enums.dart';
import '../viewmodels/main_view_model.dart';

class VocalStudioDialog extends StatelessWidget {
  const VocalStudioDialog({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;

    return Dialog(
      backgroundColor: GmtpcTheme.studioBg,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: GmtpcTheme.border, width: 1.5),
      ),
      child: SizedBox(
        width: (size.width * 0.92).clamp(320.0, 960.0),
        height: (size.height * 0.88).clamp(480.0, 740.0),
        child: const VocalStudioBody(embedded: false),
      ),
    );
  }
}

class VocalStudioBody extends StatelessWidget {
  final bool embedded;

  const VocalStudioBody({super.key, this.embedded = true});

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<MainViewModel>();
    final loc = LocalizationService.instance;

    return DefaultTabController(
      length: 5,
      child: Column(
        children: [
          if (!embedded)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                color: GmtpcTheme.barBg,
                borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
                border: Border(bottom: BorderSide(color: GmtpcTheme.border)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.mic, size: 18, color: GmtpcTheme.cyanNeon),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      loc.tr('VOCAL STUDIO & KARAOKE FX (DSP)',
                          'VOCAL STUDIO & KARAOKE FX (DSP)'),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: GmtpcTheme.cyanNeon,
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
            ),
          // Live Earback Monitor Bar
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: GmtpcTheme.studioCardBg,
              borderRadius: embedded ? BorderRadius.circular(8) : null,
              border: embedded ? Border.all(color: GmtpcTheme.border) : null,
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: vm.isAudioMonitoringEnabled
                        ? GmtpcTheme.emeraldGreen
                        : GmtpcTheme.cardBg,
                    foregroundColor: vm.isAudioMonitoringEnabled
                        ? GmtpcTheme.viewportBg
                        : GmtpcTheme.cyanNeon,
                  ),
                  onPressed: vm.toggleAudioMonitoring,
                  icon: const Icon(Icons.headphones, size: 18),
                  label: Text(vm.isAudioMonitoringEnabled
                      ? loc.tr('ĐANG KIỂM ÂM LIVE', 'LIVE MONITOR ON')
                      : loc.tr('BẬT KIỂM ÂM TAI NGHE', 'EARBACK MONITOR')),
                ),
                SizedBox(
                  width: 180,
                  child: Row(
                    children: [
                      const Icon(Icons.volume_up,
                          size: 16, color: GmtpcTheme.amberGold),
                      Expanded(
                            child: Slider(
                              value: vm.audioMonitoringVolume,
                              min: 0,
                              max: 100,
                              onChanged: (v) => vm.updateConfig(
                                  () => vm.audioMonitoringVolume = v),
                            ),
                          ),
                          Text('${vm.audioMonitoringVolume.round()}%',
                              style: const TextStyle(
                                  fontFamily: GmtpcTheme.monoFont,
                                  fontSize: 11)),
                        ],
                      ),
                    ),
                    Text(
                      loc.tr('Dùng tai nghe để tránh hú mic!',
                          'Use headphones to avoid feedback!'),
                      style: const TextStyle(
                          fontSize: 11, color: GmtpcTheme.amberGold),
                    ),
                  ],
                ),
              ),
              const TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: 'KARAOKE & PRESETS'),
                  Tab(text: 'EQUALIZER 15 BAND'),
                  Tab(text: 'NẮN GIỌNG & CAO ĐỘ'),
                  Tab(text: 'SOUNDBOARD & BỘ LỌC'),
                  Tab(text: 'ĐO ĐỘ TRỄ TỰ ĐỘNG'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _buildKaraokeTab(vm, loc),
                    _buildEqTab(vm),
                    _buildAutoTuneTab(vm),
                    _buildSoundboardTab(vm),
                    _buildLatencyTab(vm),
                  ],
                ),
              ),
              // Footer
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: GmtpcTheme.barBg,
                  borderRadius: embedded
                      ? BorderRadius.circular(8)
                      : const BorderRadius.vertical(bottom: Radius.circular(12)),
                  border: Border.all(color: GmtpcTheme.border),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: vm.resetAllVocalFx,
                      icon: const Icon(Icons.restart_alt,
                          color: GmtpcTheme.softRed),
                      label: Text(
                        loc.tr('Tắt toàn bộ FX', 'Reset All FX'),
                        style: const TextStyle(color: GmtpcTheme.softRed),
                      ),
                    ),
                    if (!embedded)
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: GmtpcTheme.cyanNeon,
                          foregroundColor: GmtpcTheme.viewportBg,
                        ),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Text(loc.tr('Đóng Studio', 'Close Studio')),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
  }

  Widget _buildKaraokeTab(MainViewModel vm, LocalizationService loc) {
    final presets = [
      ('ktv_vip', '🎤 Phòng Hát VIP'),
      ('concert', '🏟️ Sân Khấu Lớn'),
      ('trap_autotune', '🤖 Trap AutoTune'),
      ('gaming_radio', '📻 Gaming Radio'),
      ('grand_hall', '🏛️ Hùng Biện Hội Trường'),
      ('historic_pa', '📢 Quảng Trường Lịch Sử'),
      ('keynote_leader', '🎙️ Diễn Giả Truyền Cảm'),
      ('podcast_studio', '🎧 Podcast Studio Clean'),
      ('monster', '👹 Quỷ Vương (-7st)'),
      ('anime', '🌸 Anime Waifu (+6st)'),
      ('pitch_zero', '🎵 Cao độ gốc (0st)'),
      ('dry_raw', '🔇 Mộc - Tắt toàn bộ FX'),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('12 PRESET NHANH',
              style: TextStyle(
                  color: GmtpcTheme.cyanNeon, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: presets.map((p) {
              final active = vm.activeVocalPresetId == p.$1;
              return ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: active
                      ? GmtpcTheme.cyanNeon.withValues(alpha: 0.18)
                      : GmtpcTheme.studioCardBg,
                  foregroundColor:
                      active ? GmtpcTheme.cyanNeon : GmtpcTheme.textPrimary,
                  side: BorderSide(
                    color: active ? GmtpcTheme.cyanNeon : GmtpcTheme.border,
                    width: active ? 1.4 : 1.0,
                  ),
                ),
                onPressed: () => vm.applyVocalPreset(p.$1),
                child: Text(p.$2, style: const TextStyle(fontSize: 12)),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('Stereo Ping-Pong Echo'),
            value: vm.config.micEcho,
            onChanged: (v) => vm.updateConfig(() => vm.config.micEcho = v),
          ),
          _sliderRow('Delay (ms)', vm.config.micEchoDelayMs.toDouble(), 50, 500,
              (v) => vm.updateConfig(() => vm.config.micEchoDelayMs = v.round())),
          _sliderRow('Feedback (%)', vm.config.micEchoFeedback, 0, 90,
              (v) => vm.updateConfig(() => vm.config.micEchoFeedback = v)),
          _sliderRow('Wet Mix (%)', vm.config.micEchoWetMix, 0, 100,
              (v) => vm.updateConfig(() => vm.config.micEchoWetMix = v)),
          const Divider(),
          SwitchListTile(
            title: const Text('Schroeder-Moorer Reverb'),
            value: vm.config.micReverb,
            onChanged: (v) => vm.updateConfig(() => vm.config.micReverb = v),
          ),
          _sliderRow('Room Size (%)', vm.config.micReverbRoomSize, 10, 95,
              (v) => vm.updateConfig(() => vm.config.micReverbRoomSize = v)),
          _sliderRow('Damping (%)', vm.config.micReverbDamping, 0, 100,
              (v) => vm.updateConfig(() => vm.config.micReverbDamping = v)),
          _sliderRow('Wet Mix (%)', vm.config.micReverbWetMix, 0, 100,
              (v) => vm.updateConfig(() => vm.config.micReverbWetMix = v)),
          SwitchListTile(
            title: const Text('Anti-Feedback Notch Killer (Chống hú 3 dải)'),
            value: vm.config.micAntiFeedback,
            onChanged: (v) =>
                vm.updateConfig(() => vm.config.micAntiFeedback = v),
          ),
        ],
      ),
    );
  }

  Widget _buildEqTab(MainViewModel vm) {
    final c = vm.config;
    final bands = [
      ('25Hz', c.eqGain25Hz, (double v) => c.eqGain25Hz = v),
      ('40Hz', c.eqGain40Hz, (double v) => c.eqGain40Hz = v),
      ('63Hz', c.eqGain63Hz, (double v) => c.eqGain63Hz = v),
      ('100Hz', c.eqGain100Hz, (double v) => c.eqGain100Hz = v),
      ('160Hz', c.eqGain160Hz, (double v) => c.eqGain160Hz = v),
      ('250Hz', c.eqGain250Hz, (double v) => c.eqGain250Hz = v),
      ('400Hz', c.eqGain400Hz, (double v) => c.eqGain400Hz = v),
      ('630Hz', c.eqGain630Hz, (double v) => c.eqGain630Hz = v),
      ('1kHz', c.eqGain1kHz, (double v) => c.eqGain1kHz = v),
      ('1.6k', c.eqGain1k6Hz, (double v) => c.eqGain1k6Hz = v),
      ('2.5k', c.eqGain2k5Hz, (double v) => c.eqGain2k5Hz = v),
      ('4kHz', c.eqGain4kHz, (double v) => c.eqGain4kHz = v),
      ('6.3k', c.eqGain6k3Hz, (double v) => c.eqGain6k3Hz = v),
      ('10k', c.eqGain10kHz, (double v) => c.eqGain10kHz = v),
      ('16k', c.eqGain16kHz, (double v) => c.eqGain16kHz = v),
    ];

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(onPressed: vm.resetEq, child: const Text('Reset EQ')),
              ElevatedButton(
                  onPressed: () => vm.applyEqPreset('orator'),
                  child: const Text('Hùng Biện Hội Trường')),
              ElevatedButton(
                  onPressed: () => vm.applyEqPreset('bright'),
                  child: const Text('Giọng Sáng Bay Bổng')),
              ElevatedButton(
                  onPressed: () => vm.applyEqPreset('vintage_pa'),
                  child: const Text('Loa Phóng Thanh Vintage')),
              ElevatedButton(
                  onPressed: () => vm.applyEqPreset('warmth'),
                  child: const Text('Ấm Áp Phát Thanh')),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: bands
                    .map((b) => SizedBox(
                          width: 56,
                          child: Column(
                            children: [
                              Text('${b.$2.toStringAsFixed(0)}dB',
                                  style: const TextStyle(
                                      fontFamily: GmtpcTheme.monoFont,
                                      fontSize: 10,
                                      color: GmtpcTheme.cyanNeon)),
                              Expanded(
                                child: RotatedBox(
                                  quarterTurns: 3,
                                  child: Slider(
                                    value: b.$2,
                                    min: -12,
                                    max: 12,
                                    onChanged: (v) =>
                                        vm.updateConfig(() => b.$3(v)),
                                  ),
                                ),
                              ),
                              Text(b.$1,
                                  style: const TextStyle(
                                      fontSize: 10,
                                      color: GmtpcTheme.textSecondary)),
                            ],
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAutoTuneTab(MainViewModel vm) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            title: const Text('Auto-Tune (Chỉnh cao độ theo Tone nhạc)'),
            value: vm.config.micAutoTune,
            onChanged: (v) => vm.updateConfig(() => vm.config.micAutoTune = v),
          ),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<MusicalKey>(
                  initialValue: vm.config.micAutoTuneKey,
                  decoration: const InputDecoration(labelText: 'Key (Tone)'),
                  items: MusicalKey.values
                      .map((k) => DropdownMenuItem(
                          value: k, child: Text(k.name.toUpperCase())))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      vm.updateConfig(() => vm.config.micAutoTuneKey = v);
                    }
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<AutoTuneScale>(
                  initialValue: vm.config.micAutoTuneScale,
                  decoration: const InputDecoration(labelText: 'Scale'),
                  items: AutoTuneScale.values
                      .map((s) =>
                          DropdownMenuItem(value: s, child: Text(s.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      vm.updateConfig(() => vm.config.micAutoTuneScale = v);
                    }
                  },
                ),
              ),
            ],
          ),
          _sliderRow('Retune Speed (ms)', vm.config.micAutoTuneSpeed.toDouble(),
              0, 100, (v) => vm.updateConfig(() => vm.config.micAutoTuneSpeed = v.round())),
          const Divider(),
          SwitchListTile(
            title: const Text('Formant Preservation (Giữ âm sắc tự nhiên)'),
            value: vm.config.micPitchPreserveFormant,
            onChanged: (v) =>
                vm.updateConfig(() => vm.config.micPitchPreserveFormant = v),
          ),
          _sliderRow(
              'Tinh chỉnh cao độ (Cents)',
              vm.config.micPitchFineCents.toDouble(),
              -50,
              50,
              (v) => vm.updateConfig(
                  () => vm.config.micPitchFineCents = v.round())),
          _sliderRow(
              'Biến đổi giọng cực đoan (Semitones)',
              vm.config.micPitchShiftSemitones.toDouble(),
              -12,
              12,
              (v) => vm.updateConfig(
                  () => vm.config.micPitchShiftSemitones = v.round())),
        ],
      ),
    );
  }

  Widget _buildSoundboardTab(MainViewModel vm) {
    final fxList = [
      (SoundFxType.applause, '👏 Vỗ tay (Applause)'),
      (SoundFxType.victoryHorn, '🎺 Kèn chiến thắng'),
      (SoundFxType.score100, '💯 Điểm 100'),
      (SoundFxType.laughMeme, '😂 Cười Meme'),
      (SoundFxType.airhorn, '📢 Còi hơi Airhorn'),
      (SoundFxType.walkieBeep, '📻 Bộ đàm Beep'),
    ];

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('SOUNDBOARD HIỆU ỨNG DSP (ZERO-ASSET)',
              style: TextStyle(
                  color: GmtpcTheme.neonPink, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: fxList
                .map((fx) => ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: GmtpcTheme.studioCardBg,
                        foregroundColor: GmtpcTheme.cyanNeon,
                        side: const BorderSide(color: GmtpcTheme.cyanNeon),
                      ),
                      onPressed: () => vm.playSoundFx(fx.$1),
                      child: Text(fx.$2),
                    ))
                .toList(),
          ),
          const Divider(height: 28),
          SwitchListTile(
            title: const Text('AI Noise Suppression (RNNoise)'),
            value: vm.config.micNoiseSuppression,
            onChanged: (v) =>
                vm.updateConfig(() => vm.config.micNoiseSuppression = v),
          ),
          SwitchListTile(
            title: const Text('High-Pass Filter (80Hz)'),
            value: vm.config.micHighPassFilter,
            onChanged: (v) =>
                vm.updateConfig(() => vm.config.micHighPassFilter = v),
          ),
          SwitchListTile(
            title: const Text('Noise Gate'),
            value: vm.config.micNoiseGate,
            onChanged: (v) =>
                vm.updateConfig(() => vm.config.micNoiseGate = v),
          ),
          _sliderRow(
              'Gate Threshold (dB)',
              vm.config.micNoiseGateThresholdDb,
              -60,
              -5,
              (v) => vm.updateConfig(
                  () => vm.config.micNoiseGateThresholdDb = v)),
          SwitchListTile(
            title: const Text('De-Esser (Giảm âm S/X chói)'),
            value: vm.config.micDeEsser,
            onChanged: (v) => vm.updateConfig(() => vm.config.micDeEsser = v),
          ),
          SwitchListTile(
            title: const Text('Dynamic Compressor'),
            value: vm.config.micCompressor,
            onChanged: (v) =>
                vm.updateConfig(() => vm.config.micCompressor = v),
          ),
          _sliderRow(
              'Compressor Threshold (dB)',
              vm.config.micCompressorThresholdDb,
              -36,
              -6,
              (v) => vm.updateConfig(
                  () => vm.config.micCompressorThresholdDb = v)),
        ],
      ),
    );
  }

  Widget _buildLatencyTab(MainViewModel vm) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: GmtpcTheme.neonPink,
              foregroundColor: Colors.white,
            ),
            onPressed:
                vm.isDetectingLatency ? null : vm.calibrateLatencyWithPulse,
            icon: const Icon(Icons.graphic_eq),
            label: const Text('Đo độ trễ bằng xung âm 1kHz (Auto Pulse)'),
          ),
          const SizedBox(height: 12),
          if (vm.latencyStatusMessage.isNotEmpty)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: GmtpcTheme.studioCardBg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: GmtpcTheme.emeraldGreen),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(vm.latencyStatusMessage,
                        style: const TextStyle(color: GmtpcTheme.emeraldGreen)),
                  ),
                  if (vm.hasDetectedLatency)
                    ElevatedButton(
                      onPressed: vm.applyDetectedLatencyToSyncOffset,
                      child: const Text('Áp dụng Sync Offset'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          _sliderRow(
              'Mic Sync Offset (ms)',
              vm.config.micSyncOffsetMs.toDouble(),
              -500,
              1000,
              (v) => vm.updateConfig(
                  () => vm.config.micSyncOffsetMs = v.round())),
          _sliderRow(
              'Speaker Sync Offset (ms)',
              vm.config.speakerSyncOffsetMs.toDouble(),
              -500,
              1000,
              (v) => vm.updateConfig(
                  () => vm.config.speakerSyncOffsetMs = v.round())),
        ],
      ),
    );
  }

  Widget _sliderRow(
    String label,
    double val,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) {
    return Row(
      children: [
        SizedBox(
            width: 170,
            child: Text(label,
                style: const TextStyle(
                    fontSize: 12, color: GmtpcTheme.textSecondary))),
        Expanded(
          child: Slider(
            value: val.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 55,
          child: Text(
            val.toStringAsFixed(0),
            textAlign: TextAlign.right,
            style: const TextStyle(
                fontFamily: GmtpcTheme.monoFont,
                fontSize: 12,
                color: GmtpcTheme.cyanNeon),
          ),
        ),
      ],
    );
  }
}
