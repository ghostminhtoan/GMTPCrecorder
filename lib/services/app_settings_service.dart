import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/localization/localization_service.dart';
import '../models/enums.dart';
import '../models/recording_config.dart';

class AppSettingsService {
  static Future<String> resolvePortableRoot() async {
    if (Platform.isWindows) {
      for (final arg in Platform.executableArguments) {
        if (arg.startsWith('--portable-root=')) {
          final val = arg.substring('--portable-root='.length).replaceAll('"', '').trim();
          if (val.isNotEmpty) return val;
        }
      }
      final envRoot = Platform.environment['GMTPC_PORTABLE_ROOT'];
      if (envRoot != null && envRoot.trim().isNotEmpty) {
        return envRoot.trim();
      }
      final exeDir = File(Platform.resolvedExecutable).parent;
      final markerInParent = File('${exeDir.parent.path}${Platform.pathSeparator}portable_root.txt');
      final markerInExe = File('${exeDir.path}${Platform.pathSeparator}portable_root.txt');
      for (final marker in [markerInExe, markerInParent]) {
        if (marker.existsSync()) {
          final saved = marker.readAsStringSync().trim();
          if (saved.isNotEmpty && Directory(saved).existsSync()) {
            return saved;
          }
        }
      }
      return exeDir.path;
    }
    return (await getApplicationDocumentsDirectory()).path;
  }

  static const String portableDirName = '.portable record GMTPC';

  static Directory portableDirForRoot(String root) {
    final sep = Platform.pathSeparator;
    return Directory('$root$sep$portableDirName');
  }

  static Future<Directory> ensurePortableDir() async {
    final root = await resolvePortableRoot();
    final sep = Platform.pathSeparator;
    final dir = portableDirForRoot(root);
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    final newSettings = File('${dir.path}${sep}settings.json');
    if (!newSettings.existsSync()) {
      final legacySettings =
          File('$root$sep.portable${sep}Record GMTPC${sep}settings.json');
      if (legacySettings.existsSync()) {
        try {
          legacySettings.copySync(newSettings.path);
        } catch (_) {}
      }
    }
    return dir;
  }

  static Future<Directory> ensureRecordingsDir() async {
    final root = await resolvePortableRoot();
    final sep = Platform.pathSeparator;
    final dir = Directory('$root${sep}Recordings');
    if (!dir.existsSync()) {
      dir.createSync(recursive: true);
    }
    return dir;
  }

  static Future<void> loadInto(
    RecordingConfig cfg, {
    required void Function(bool autoShowMiniBar) onExtraLoaded,
  }) async {
    try {
      final pDir = await ensurePortableDir();
      final sep = Platform.pathSeparator;
      final file = File('${pDir.path}${sep}settings.json');
      if (!file.existsSync()) return;

      final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;

      cfg.format = _enumByName(ContainerFormat.values, map['format'], cfg.format);
      cfg.videoCodec =
          _enumByName(VideoCodecType.values, map['videoCodec'], cfg.videoCodec);
      cfg.audioCodec =
          _enumByName(AudioCodecType.values, map['audioCodec'], cfg.audioCodec);
      cfg.rateControl =
          _enumByName(RateControlMode.values, map['rateControl'], cfg.rateControl);
      cfg.crfValue = (map['crfValue'] as num?)?.toInt() ?? cfg.crfValue;
      cfg.cqpValue = (map['cqpValue'] as num?)?.toInt() ?? cfg.cqpValue;
      cfg.bitrateKbps = (map['bitrateKbps'] as num?)?.toInt() ?? cfg.bitrateKbps;
      cfg.maxBitrateKbps =
          (map['maxBitrateKbps'] as num?)?.toInt() ?? cfg.maxBitrateKbps;
      cfg.fps = (map['fps'] as num?)?.toInt() ?? cfg.fps;
      cfg.preset = _enumByName(PresetSpeed.values, map['preset'], cfg.preset);
      cfg.hwAcceleration =
          _enumByName(HwAccelType.values, map['hwAcceleration'], cfg.hwAcceleration);

      cfg.captureSource = _enumByName(
          CaptureSourceType.values, map['captureSource'], cfg.captureSource);
      cfg.captureMethod = _enumByName(
          ScreenCaptureMethod.values, map['captureMethod'], cfg.captureMethod);
      cfg.baseResolutionPreset = _enumByName(BaseResolutionPreset.values,
          map['baseResolutionPreset'], cfg.baseResolutionPreset);
      cfg.outputResolutionPreset = _enumByName(OutputResolutionPreset.values,
          map['outputResolutionPreset'], cfg.outputResolutionPreset);
      cfg.baseWidth = (map['baseWidth'] as num?)?.toInt() ?? cfg.baseWidth;
      cfg.baseHeight = (map['baseHeight'] as num?)?.toInt() ?? cfg.baseHeight;
      cfg.outputWidth = (map['outputWidth'] as num?)?.toInt() ?? cfg.outputWidth;
      cfg.outputHeight =
          (map['outputHeight'] as num?)?.toInt() ?? cfg.outputHeight;
      cfg.useOutputScaling =
          (map['useOutputScaling'] as bool?) ?? cfg.useOutputScaling;

      cfg.areaX = (map['areaX'] as num?)?.toInt() ?? cfg.areaX;
      cfg.areaY = (map['areaY'] as num?)?.toInt() ?? cfg.areaY;
      cfg.areaWidth = (map['areaWidth'] as num?)?.toInt() ?? cfg.areaWidth;
      cfg.areaHeight = (map['areaHeight'] as num?)?.toInt() ?? cfg.areaHeight;
      cfg.drawMouse = (map['drawMouse'] as bool?) ?? cfg.drawMouse;
      cfg.excludeMiniBarFromCapture =
          (map['excludeMiniBarFromCapture'] as bool?) ??
              cfg.excludeMiniBarFromCapture;
      cfg.autoStopMinutes =
          (map['autoStopMinutes'] as num?)?.toInt() ?? cfg.autoStopMinutes;

      cfg.recordSystemAudio =
          (map['recordSystemAudio'] as bool?) ?? cfg.recordSystemAudio;
      cfg.systemAudioVolume =
          (map['systemAudioVolume'] as num?)?.toInt() ?? cfg.systemAudioVolume;
      cfg.recordMicrophone =
          (map['recordMicrophone'] as bool?) ?? cfg.recordMicrophone;
      cfg.microphoneVolume =
          (map['microphoneVolume'] as num?)?.toInt() ?? cfg.microphoneVolume;
      cfg.selectedSpeakerDeviceId =
          (map['selectedSpeakerDeviceId'] as String?) ??
              cfg.selectedSpeakerDeviceId;
      cfg.selectedMicrophoneDeviceId =
          (map['selectedMicrophoneDeviceId'] as String?) ??
              cfg.selectedMicrophoneDeviceId;
      cfg.speakerAutoDucking =
          (map['speakerAutoDucking'] as bool?) ?? cfg.speakerAutoDucking;
      cfg.speakerGainDb =
          ((map['speakerGainDb'] as num?)?.toDouble() ?? cfg.speakerGainDb)
              .clamp(-30.0, 30.0);
      cfg.micGainDb =
          ((map['micGainDb'] as num?)?.toDouble() ?? cfg.micGainDb)
              .clamp(-30.0, 30.0);

      cfg.enableTrack1 = (map['enableTrack1'] as bool?) ?? cfg.enableTrack1;
      cfg.enableTrack2 = (map['enableTrack2'] as bool?) ?? cfg.enableTrack2;
      cfg.enableTrack3 = (map['enableTrack3'] as bool?) ?? cfg.enableTrack3;
      cfg.speakerTrack1 = (map['speakerTrack1'] as bool?) ?? cfg.speakerTrack1;
      cfg.speakerTrack2 = (map['speakerTrack2'] as bool?) ?? cfg.speakerTrack2;
      cfg.speakerTrack3 = (map['speakerTrack3'] as bool?) ?? cfg.speakerTrack3;
      cfg.micTrack1 = (map['micTrack1'] as bool?) ?? cfg.micTrack1;
      cfg.micTrack2 = (map['micTrack2'] as bool?) ?? cfg.micTrack2;
      cfg.micTrack3 = (map['micTrack3'] as bool?) ?? cfg.micTrack3;

      cfg.micHighPassFilter =
          (map['micHighPassFilter'] as bool?) ?? cfg.micHighPassFilter;
      cfg.micNoiseSuppression =
          (map['micNoiseSuppression'] as bool?) ?? cfg.micNoiseSuppression;
      cfg.micCompressor = (map['micCompressor'] as bool?) ?? cfg.micCompressor;
      cfg.micDeEsser = (map['micDeEsser'] as bool?) ?? cfg.micDeEsser;
      cfg.micEcho = (map['micEcho'] as bool?) ?? cfg.micEcho;
      cfg.micReverb = (map['micReverb'] as bool?) ?? cfg.micReverb;
      cfg.micAntiFeedback =
          (map['micAntiFeedback'] as bool?) ?? cfg.micAntiFeedback;

      cfg.autoCompressAfterRecord =
          (map['autoCompressAfterRecord'] as bool?) ??
              cfg.autoCompressAfterRecord;
      cfg.targetFileSizeMb =
          (map['targetFileSizeMb'] as num?)?.toDouble() ?? cfg.targetFileSizeMb;
      cfg.convertFormat = _enumByName(
          ContainerFormat.values, map['convertFormat'], cfg.convertFormat);
      cfg.convertVideoCodec = _enumByName(
          VideoCodecType.values, map['convertVideoCodec'], cfg.convertVideoCodec);
      cfg.convertAudioCodec = _enumByName(
          AudioCodecType.values, map['convertAudioCodec'], cfg.convertAudioCodec);
      cfg.convertAudioBitrateKbps =
          (map['convertAudioBitrateKbps'] as num?)?.toInt() ??
              cfg.convertAudioBitrateKbps;
      cfg.convertAudioSampleRate =
          (map['convertAudioSampleRate'] as num?)?.toInt() ??
              cfg.convertAudioSampleRate;
      cfg.convertHwAccel = _enumByName(
          HwAccelType.values, map['convertHwAccel'], cfg.convertHwAccel);
      cfg.convertResolutionPreset = _enumByName(OutputResolutionPreset.values,
          map['convertResolutionPreset'], cfg.convertResolutionPreset);

      cfg.recordCtrl = (map['recordCtrl'] as bool?) ?? cfg.recordCtrl;
      cfg.recordAlt = (map['recordAlt'] as bool?) ?? cfg.recordAlt;
      cfg.recordShift = (map['recordShift'] as bool?) ?? cfg.recordShift;
      cfg.recordVkCode =
          (map['recordVkCode'] as num?)?.toInt() ?? cfg.recordVkCode;
      cfg.recordKeyName =
          (map['recordKeyName'] as String?) ?? cfg.recordKeyName;

      cfg.pauseCtrl = (map['pauseCtrl'] as bool?) ?? cfg.pauseCtrl;
      cfg.pauseAlt = (map['pauseAlt'] as bool?) ?? cfg.pauseAlt;
      cfg.pauseShift = (map['pauseShift'] as bool?) ?? cfg.pauseShift;
      cfg.pauseVkCode =
          (map['pauseVkCode'] as num?)?.toInt() ?? cfg.pauseVkCode;
      cfg.pauseKeyName =
          (map['pauseKeyName'] as String?) ?? cfg.pauseKeyName;

      cfg.miniBarCtrl = (map['miniBarCtrl'] as bool?) ?? cfg.miniBarCtrl;
      cfg.miniBarAlt = (map['miniBarAlt'] as bool?) ?? cfg.miniBarAlt;
      cfg.miniBarShift = (map['miniBarShift'] as bool?) ?? cfg.miniBarShift;
      cfg.miniBarVkCode =
          (map['miniBarVkCode'] as num?)?.toInt() ?? cfg.miniBarVkCode;
      cfg.miniBarKeyName =
          (map['miniBarKeyName'] as String?) ?? cfg.miniBarKeyName;

      final lang = map['language'] as String?;
      if (lang == 'en') {
        LocalizationService.instance.setLanguage(LanguageMode.english);
      } else if (lang == 'vi') {
        LocalizationService.instance.setLanguage(LanguageMode.vietnamese);
      }

      onExtraLoaded((map['autoShowMiniBar'] as bool?) ?? true);
    } catch (_) {
      // Ignore corrupt settings file and keep defaults
    }
  }

  static Future<void> save(
    RecordingConfig cfg, {
    required bool autoShowMiniBar,
  }) async {
    try {
      final pDir = await ensurePortableDir();
      final sep = Platform.pathSeparator;
      final file = File('${pDir.path}${sep}settings.json');
      final tmp = File('${pDir.path}${sep}settings.json.tmp');

      final data = <String, dynamic>{
        'language': LocalizationService.instance.isVi ? 'vi' : 'en',
        'autoShowMiniBar': autoShowMiniBar,
        'format': cfg.format.name,
        'videoCodec': cfg.videoCodec.name,
        'audioCodec': cfg.audioCodec.name,
        'rateControl': cfg.rateControl.name,
        'crfValue': cfg.crfValue,
        'cqpValue': cfg.cqpValue,
        'bitrateKbps': cfg.bitrateKbps,
        'maxBitrateKbps': cfg.maxBitrateKbps,
        'fps': cfg.fps,
        'preset': cfg.preset.name,
        'hwAcceleration': cfg.hwAcceleration.name,
        'captureSource': cfg.captureSource.name,
        'captureMethod': cfg.captureMethod.name,
        'baseResolutionPreset': cfg.baseResolutionPreset.name,
        'outputResolutionPreset': cfg.outputResolutionPreset.name,
        'baseWidth': cfg.baseWidth,
        'baseHeight': cfg.baseHeight,
        'outputWidth': cfg.outputWidth,
        'outputHeight': cfg.outputHeight,
        'useOutputScaling': cfg.useOutputScaling,
        'areaX': cfg.areaX,
        'areaY': cfg.areaY,
        'areaWidth': cfg.areaWidth,
        'areaHeight': cfg.areaHeight,
        'drawMouse': cfg.drawMouse,
        'excludeMiniBarFromCapture': cfg.excludeMiniBarFromCapture,
        'autoStopMinutes': cfg.autoStopMinutes,
        'recordSystemAudio': cfg.recordSystemAudio,
        'systemAudioVolume': cfg.systemAudioVolume,
        'recordMicrophone': cfg.recordMicrophone,
        'microphoneVolume': cfg.microphoneVolume,
        'selectedSpeakerDeviceId': cfg.selectedSpeakerDeviceId,
        'selectedMicrophoneDeviceId': cfg.selectedMicrophoneDeviceId,
        'speakerAutoDucking': cfg.speakerAutoDucking,
        'speakerGainDb': cfg.speakerGainDb,
        'micGainDb': cfg.micGainDb,
        'enableTrack1': cfg.enableTrack1,
        'enableTrack2': cfg.enableTrack2,
        'enableTrack3': cfg.enableTrack3,
        'speakerTrack1': cfg.speakerTrack1,
        'speakerTrack2': cfg.speakerTrack2,
        'speakerTrack3': cfg.speakerTrack3,
        'micTrack1': cfg.micTrack1,
        'micTrack2': cfg.micTrack2,
        'micTrack3': cfg.micTrack3,
        'micHighPassFilter': cfg.micHighPassFilter,
        'micNoiseSuppression': cfg.micNoiseSuppression,
        'micCompressor': cfg.micCompressor,
        'micDeEsser': cfg.micDeEsser,
        'micEcho': cfg.micEcho,
        'micReverb': cfg.micReverb,
        'micAntiFeedback': cfg.micAntiFeedback,
        'autoCompressAfterRecord': cfg.autoCompressAfterRecord,
        'targetFileSizeMb': cfg.targetFileSizeMb,
        'convertFormat': cfg.convertFormat.name,
        'convertVideoCodec': cfg.convertVideoCodec.name,
        'convertAudioCodec': cfg.convertAudioCodec.name,
        'convertAudioBitrateKbps': cfg.convertAudioBitrateKbps,
        'convertAudioSampleRate': cfg.convertAudioSampleRate,
        'convertHwAccel': cfg.convertHwAccel.name,
        'convertResolutionPreset': cfg.convertResolutionPreset.name,
        'recordCtrl': cfg.recordCtrl,
        'recordAlt': cfg.recordAlt,
        'recordShift': cfg.recordShift,
        'recordVkCode': cfg.recordVkCode,
        'recordKeyName': cfg.recordKeyName,
        'pauseCtrl': cfg.pauseCtrl,
        'pauseAlt': cfg.pauseAlt,
        'pauseShift': cfg.pauseShift,
        'pauseVkCode': cfg.pauseVkCode,
        'pauseKeyName': cfg.pauseKeyName,
        'miniBarCtrl': cfg.miniBarCtrl,
        'miniBarAlt': cfg.miniBarAlt,
        'miniBarShift': cfg.miniBarShift,
        'miniBarVkCode': cfg.miniBarVkCode,
        'miniBarKeyName': cfg.miniBarKeyName,
      };

      await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert(data));
      if (file.existsSync()) {
        file.deleteSync();
      }
      tmp.renameSync(file.path);
    } catch (_) {
      // Ignore write failures safely
    }
  }

  static T _enumByName<T extends Enum>(
      List<T> values, Object? raw, T fallback) {
    if (raw is! String) return fallback;
    for (final v in values) {
      if (v.name == raw) return v;
    }
    return fallback;
  }
}
