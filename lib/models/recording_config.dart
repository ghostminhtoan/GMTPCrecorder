import '../core/localization/localization_service.dart';
import 'enums.dart';

class AudioDeviceInfo {
  final String id;
  final String name;
  final bool isDefault;
  final AudioDeviceFlow flow;

  const AudioDeviceInfo({
    required this.id,
    required this.name,
    this.isDefault = false,
    required this.flow,
  });

  @override
  String toString() => name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioDeviceInfo &&
          id.toLowerCase() == other.id.toLowerCase() &&
          flow == other.flow;

  @override
  int get hashCode => Object.hash(id.toLowerCase(), flow);
}

class RecordingConfig {
  ContainerFormat format;
  VideoCodecType videoCodec;
  AudioCodecType audioCodec;
  RateControlMode rateControl;

  String outputDirectory;

  int crfValue;
  int cqpValue;
  int bitrateKbps;
  int maxBitrateKbps;

  int fps;
  PresetSpeed preset;
  HwAccelType hwAcceleration;

  BaseResolutionPreset baseResolutionPreset;
  int baseWidth;
  int baseHeight;
  bool useOutputScaling;
  OutputResolutionPreset outputResolutionPreset;
  int outputWidth;
  int outputHeight;
  int customScaleMode; // 0=Theo Width, 1=Theo Height, 2=Cả Width & Height
  DownscaleFilter scaleFilter;
  ScreenCaptureMethod captureMethod;

  CaptureSourceType captureSource;
  int areaX;
  int areaY;
  int areaWidth;
  int areaHeight;
  String selectedWindowTitle;
  String webcamDeviceName;
  PipPosition cameraPipPosition;
  PipSize cameraPipSize;
  bool drawMouse;
  bool excludeMiniBarFromCapture;
  int autoStopMinutes;

  bool recordSystemAudio;
  int systemAudioVolume;
  String selectedSpeakerDeviceId;
  bool recordMicrophone;
  int microphoneVolume;
  String selectedMicrophoneDeviceId;
  AudioTrackMode audioTrackMode;

  int speakerSyncOffsetMs;
  double speakerGainDb;
  bool speakerAutoDucking;
  int micSyncOffsetMs;
  double micGainDb;

  bool micNoiseSuppression;
  NoiseSuppressionEngine micNoiseEngine;
  bool micNoiseGate;
  double micNoiseGateThresholdDb;
  bool micHighPassFilter;
  bool micNoiseReduction;
  bool micAiVocalIsolation;
  bool autoOpenFolder;
  bool autoPlayVideo;

  bool micCompressor;
  double micCompressorThresholdDb;
  double micCompressorRatio;
  VocalProfile micVocalProfile;
  bool micDeEsser;

  bool micAutoTune;
  MusicalKey micAutoTuneKey;
  AutoTuneScale micAutoTuneScale;
  int micAutoTuneSpeed;
  int micPitchShiftSemitones;
  int micPitchFineCents;
  bool micPitchPreserveFormant;

  bool micEcho;
  int micEchoDelayMs;
  double micEchoFeedback;
  double micEchoWetMix;

  bool micReverb;
  double micReverbRoomSize;
  double micReverbDamping;
  double micReverbWetMix;

  bool micAntiFeedback;

  // 15-Band Studio Equalizer
  double eqGain25Hz;
  double eqGain40Hz;
  double eqGain63Hz;
  double eqGain100Hz;
  double eqGain160Hz;
  double eqGain250Hz;
  double eqGain400Hz;
  double eqGain630Hz;
  double eqGain1kHz;
  double eqGain1k6Hz;
  double eqGain2k5Hz;
  double eqGain4kHz;
  double eqGain6k3Hz;
  double eqGain10kHz;
  double eqGain16kHz;

  // OBS-Style Multi-Track Matrix (3 tracks)
  bool enableTrack1;
  bool enableTrack2;
  bool enableTrack3;
  bool speakerTrack1;
  bool speakerTrack2;
  bool speakerTrack3;
  bool micTrack1;
  bool micTrack2;
  bool micTrack3;

  // Hotkeys (Windows)
  bool recordCtrl;
  bool recordAlt;
  bool recordShift;
  bool recordWin;
  int recordVkCode;
  String recordKeyName;

  bool pauseCtrl;
  bool pauseAlt;
  bool pauseShift;
  bool pauseWin;
  int pauseVkCode;
  String pauseKeyName;

  bool miniBarCtrl;
  bool miniBarAlt;
  bool miniBarShift;
  bool miniBarWin;
  int miniBarVkCode;
  String miniBarKeyName;

  String customFileName;

  // Auto-compress / convert after recording (Messenger 25MB / Discord 8MB / Custom)
  bool autoCompressAfterRecord;
  double targetFileSizeMb;
  ContainerFormat convertFormat;
  VideoCodecType convertVideoCodec;
  AudioCodecType convertAudioCodec;
  int convertAudioBitrateKbps;
  int convertAudioSampleRate;
  HwAccelType convertHwAccel;
  OutputResolutionPreset convertResolutionPreset;

  RecordingConfig({
    this.format = ContainerFormat.mp4,
    this.videoCodec = VideoCodecType.h264,
    this.audioCodec = AudioCodecType.aac,
    this.rateControl = RateControlMode.crf,
    this.outputDirectory = '',
    this.crfValue = 23,
    this.cqpValue = 20,
    this.bitrateKbps = 6000,
    this.maxBitrateKbps = 9000,
    this.fps = 60,
    this.preset = PresetSpeed.veryfast,
    this.hwAcceleration = HwAccelType.auto,
    this.baseResolutionPreset = BaseResolutionPreset.nativeDisplay,
    this.baseWidth = 1920,
    this.baseHeight = 1080,
    this.useOutputScaling = false,
    this.outputResolutionPreset = OutputResolutionPreset.sameAsBase,
    this.outputWidth = 1920,
    this.outputHeight = 1080,
    this.customScaleMode = 2,
    this.scaleFilter = DownscaleFilter.bicubic,
    this.captureMethod = ScreenCaptureMethod.dxgiDesktopDuplication,
    this.captureSource = CaptureSourceType.fullScreen,
    this.areaX = 0,
    this.areaY = 0,
    this.areaWidth = 1920,
    this.areaHeight = 1080,
    this.selectedWindowTitle = '',
    this.webcamDeviceName = '',
    this.cameraPipPosition = PipPosition.bottomRight,
    this.cameraPipSize = PipSize.small,
    this.drawMouse = true,
    this.excludeMiniBarFromCapture = true,
    this.autoStopMinutes = 0,
    this.recordSystemAudio = true,
    this.systemAudioVolume = 100,
    this.selectedSpeakerDeviceId = '',
    this.recordMicrophone = true,
    this.microphoneVolume = 90,
    this.selectedMicrophoneDeviceId = '',
    this.audioTrackMode = AudioTrackMode.mixToSingleTrack,
    this.speakerSyncOffsetMs = 0,
    this.speakerGainDb = 0.0,
    this.speakerAutoDucking = false,
    this.micSyncOffsetMs = 0,
    this.micGainDb = 5.0,
    this.micNoiseSuppression = true,
    this.micNoiseEngine = NoiseSuppressionEngine.rnNoise,
    this.micNoiseGate = false,
    this.micNoiseGateThresholdDb = -36.0,
    this.micHighPassFilter = true,
    this.micNoiseReduction = false,
    this.micAiVocalIsolation = false,
    this.autoOpenFolder = false,
    this.autoPlayVideo = false,
    this.micCompressor = true,
    this.micCompressorThresholdDb = -18.0,
    this.micCompressorRatio = 4.0,
    this.micVocalProfile = VocalProfile.broadcastWarmth,
    this.micDeEsser = true,
    this.micAutoTune = false,
    this.micAutoTuneKey = MusicalKey.c,
    this.micAutoTuneScale = AutoTuneScale.chromatic,
    this.micAutoTuneSpeed = 20,
    this.micPitchShiftSemitones = 0,
    this.micPitchFineCents = 0,
    this.micPitchPreserveFormant = true,
    this.micEcho = false,
    this.micEchoDelayMs = 220,
    this.micEchoFeedback = 35.0,
    this.micEchoWetMix = 30.0,
    this.micReverb = false,
    this.micReverbRoomSize = 50.0,
    this.micReverbDamping = 40.0,
    this.micReverbWetMix = 25.0,
    this.micAntiFeedback = false,
    this.eqGain25Hz = 0.0,
    this.eqGain40Hz = 0.0,
    this.eqGain63Hz = 0.0,
    this.eqGain100Hz = 0.0,
    this.eqGain160Hz = 0.0,
    this.eqGain250Hz = 0.0,
    this.eqGain400Hz = 0.0,
    this.eqGain630Hz = 0.0,
    this.eqGain1kHz = 0.0,
    this.eqGain1k6Hz = 0.0,
    this.eqGain2k5Hz = 0.0,
    this.eqGain4kHz = 0.0,
    this.eqGain6k3Hz = 0.0,
    this.eqGain10kHz = 0.0,
    this.eqGain16kHz = 0.0,
    this.enableTrack1 = true,
    this.enableTrack2 = false,
    this.enableTrack3 = false,
    this.speakerTrack1 = true,
    this.speakerTrack2 = false,
    this.speakerTrack3 = true,
    this.micTrack1 = true,
    this.micTrack2 = true,
    this.micTrack3 = false,
    this.recordCtrl = true,
    this.recordAlt = true,
    this.recordShift = true,
    this.recordWin = false,
    this.recordVkCode = 0x35,
    this.recordKeyName = 'D5',
    this.pauseCtrl = true,
    this.pauseAlt = true,
    this.pauseShift = true,
    this.pauseWin = false,
    this.pauseVkCode = 0x38,
    this.pauseKeyName = 'D8',
    this.miniBarCtrl = true,
    this.miniBarAlt = true,
    this.miniBarShift = false,
    this.miniBarWin = false,
    this.miniBarVkCode = 0x37,
    this.miniBarKeyName = 'D7',
    this.customFileName = '',
    this.autoCompressAfterRecord = false,
    this.targetFileSizeMb = 25.0,
    this.convertFormat = ContainerFormat.mp4,
    this.convertVideoCodec = VideoCodecType.h264,
    this.convertAudioCodec = AudioCodecType.aac,
    this.convertAudioBitrateKbps = 128,
    this.convertAudioSampleRate = 48000,
    this.convertHwAccel = HwAccelType.auto,
    this.convertResolutionPreset = OutputResolutionPreset.sameAsBase,
  });
}

class RecordingStats {
  Duration elapsedTime;
  int recordedFrames;
  int droppedFrames;
  double currentFps;
  double currentBitrateKbps;
  int estimatedSizeBytes;
  String outputFilePath;

  RecordingStats({
    this.elapsedTime = Duration.zero,
    this.recordedFrames = 0,
    this.droppedFrames = 0,
    this.currentFps = 0,
    this.currentBitrateKbps = 0,
    this.estimatedSizeBytes = 0,
    this.outputFilePath = '',
  });

  String get formattedTime {
    final h = elapsedTime.inHours.toString().padLeft(2, '0');
    final m = (elapsedTime.inMinutes % 60).toString().padLeft(2, '0');
    final s = (elapsedTime.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String get formattedSize =>
      '${(estimatedSizeBytes / (1024.0 * 1024.0)).toStringAsFixed(2)} MB';
}

class QualityProfile {
  final String id;
  final String nameEn;
  final String nameVi;
  final String descriptionEn;
  final String descriptionVi;
  final RecordingConfig config;

  const QualityProfile({
    required this.id,
    required this.nameEn,
    required this.nameVi,
    required this.descriptionEn,
    required this.descriptionVi,
    required this.config,
  });

  String get displayName =>
      LocalizationService.instance.currentLanguage == LanguageMode.vietnamese
          ? nameVi
          : nameEn;

  String get description =>
      LocalizationService.instance.currentLanguage == LanguageMode.vietnamese
          ? descriptionVi
          : descriptionEn;

  static List<QualityProfile> getBuiltInProfiles() => [
        QualityProfile(
          id: 'gaming_high',
          nameEn: '🎮 High-FPS Gaming',
          nameVi: '🎮 Game Hiệu Năng Cao',
          descriptionEn: '60 FPS, CQP 18 (GPU), MKV Crash-Proof, Dual Audio Tracks',
          descriptionVi:
              '60 FPS, CQP 18 (Card rời), MKV chống hỏng file, 2 Track âm thanh',
          config: RecordingConfig(
            format: ContainerFormat.mkv,
            videoCodec: VideoCodecType.h264,
            audioCodec: AudioCodecType.aac,
            rateControl: RateControlMode.cqp,
            cqpValue: 18,
            fps: 60,
            preset: PresetSpeed.fast,
            recordSystemAudio: true,
            recordMicrophone: true,
          ),
        ),
        QualityProfile(
          id: 'lecture_meeting',
          nameEn: '📚 Lecture & Meeting',
          nameVi: '📚 Bài Giảng & Họp Online',
          descriptionEn: '30 FPS, CRF 26, MP4 Web-Ready, Compact File Size',
          descriptionVi: '30 FPS, CRF 26, MP4 xem ngay, Dung lượng siêu nhẹ',
          config: RecordingConfig(
            format: ContainerFormat.mp4,
            videoCodec: VideoCodecType.h264,
            audioCodec: AudioCodecType.aac,
            rateControl: RateControlMode.crf,
            crfValue: 26,
            fps: 30,
            preset: PresetSpeed.veryfast,
            recordSystemAudio: true,
            recordMicrophone: true,
          ),
        ),
        QualityProfile(
          id: 'hevc_ultra_quality',
          nameEn: '💎 HEVC 4K Ultra',
          nameVi: '💎 HEVC 4K Siêu Nét',
          descriptionEn:
              'HEVC (H.265) 60 FPS, CRF 20, MP4 FastStart, Maximum Efficiency',
          descriptionVi:
              'HEVC (H.265) 60 FPS, CRF 20, MP4 FastStart, Nén tối đa chất lượng',
          config: RecordingConfig(
            format: ContainerFormat.mp4,
            videoCodec: VideoCodecType.hevc,
            audioCodec: AudioCodecType.aac,
            rateControl: RateControlMode.crf,
            crfValue: 20,
            fps: 60,
            preset: PresetSpeed.medium,
            recordSystemAudio: true,
            recordMicrophone: false,
          ),
        ),
        QualityProfile(
          id: 'streaming_cbr',
          nameEn: '📡 Streaming Broadcast',
          nameVi: '📡 Phát Trực Tuyến CBR',
          descriptionEn: '60 FPS, CBR 6000 kbps, Constant Bandwidth Limit',
          descriptionVi: '60 FPS, CBR 6000 kbps, Giữ chặt trần băng thông cố định',
          config: RecordingConfig(
            format: ContainerFormat.mp4,
            videoCodec: VideoCodecType.h264,
            audioCodec: AudioCodecType.aac,
            rateControl: RateControlMode.cbr,
            bitrateKbps: 6000,
            fps: 60,
            preset: PresetSpeed.veryfast,
            recordSystemAudio: true,
            recordMicrophone: true,
          ),
        ),
      ];
}
