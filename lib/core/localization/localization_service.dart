import 'package:flutter/foundation.dart';

enum LanguageMode { vietnamese, english }

class LocalizationService extends ChangeNotifier {
  LocalizationService._();
  static final LocalizationService instance = LocalizationService._();

  LanguageMode _currentLanguage = LanguageMode.vietnamese;
  LanguageMode get currentLanguage => _currentLanguage;

  bool get isVi => _currentLanguage == LanguageMode.vietnamese;

  void toggleLanguage() {
    _currentLanguage = _currentLanguage == LanguageMode.vietnamese
        ? LanguageMode.english
        : LanguageMode.vietnamese;
    notifyListeners();
  }

  void setLanguage(LanguageMode mode) {
    if (_currentLanguage == mode) return;
    _currentLanguage = mode;
    notifyListeners();
  }

  String tr(String vi, String en) => isVi ? vi : en;

  String getText(String key) {
    final map = isVi ? _viStrings : _enStrings;
    return map[key] ?? key;
  }

  static const Map<String, String> _viStrings = {
    'AppTitle': 'GMTPC recorder',
    'Subtitle': 'QUAY MÀN HÌNH & ÂM THANH ĐA NỀN TẢNG (WINDOWS / ANDROID)',
    'ContainerFormat': 'Định dạng lưu trữ (Container)',
    'VideoCodec': 'Bộ mã hóa Video (Codec)',
    'AudioCodec': 'Bộ mã hóa Âm thanh',
    'RateControl': 'Kiểm soát Bitrate (Rate Control)',
    'Fps': 'Tốc độ khung hình (FPS)',
    'Preset': 'Tốc độ nén (Preset)',
    'HwAcceleration': 'Tăng tốc phần cứng (GPU)',
    'CaptureSource': 'Nguồn quay (Capture Target)',
    'AudioMixer': 'Bàn trộn âm thanh & Ma trận OBS',
    'SystemAudio': 'Âm thanh Hệ thống (Loa)',
    'Microphone': 'Micro thu âm',
    'LiveCommandPreview': 'LỆNH PIPELINE TRỰC TIẾP',
    'BtnStart': 'BẮT ĐẦU QUAY',
    'BtnStop': 'DỪNG & LƯU',
    'BtnPause': 'TẠM DỪNG',
    'BtnResume': 'TIẾP TỤC',
    'BtnOpenFolder': 'Mở Thư Mục',
    'BtnCopyCommand': 'Chép Lệnh',
    'StateIdle': 'SẴN SÀNG',
    'StateRecording': 'ĐANG QUAY',
    'StatePaused': 'TẠM DỪNG',
    'StateFinalizing': 'ĐANG ĐÓNG GÓI',
    'SavedTo': 'Đã lưu tại',
    'AutoUpdateTitle': 'CẬP NHẬT PHẦN MỀM TỰ ĐỘNG',
    'CheckUpdate': 'Kiểm tra bản mới',
    'DownloadAndInstall': 'Tải & Cài đặt ngay',
    'OpenBrowserDownload': 'Mở trang GitHub Release',
  };

  static const Map<String, String> _enStrings = {
    'AppTitle': 'GMTPC recorder',
    'Subtitle': 'CROSS-PLATFORM SCREEN & STUDIO AUDIO RECORDER (WINDOWS / ANDROID)',
    'ContainerFormat': 'Container Format',
    'VideoCodec': 'Video Codec',
    'AudioCodec': 'Audio Codec',
    'RateControl': 'Rate Control Mode',
    'Fps': 'Frame Rate (FPS)',
    'Preset': 'Encoder Preset',
    'HwAcceleration': 'Hardware Acceleration',
    'CaptureSource': 'Capture Target',
    'AudioMixer': 'Audio Mixer & OBS Matrix',
    'SystemAudio': 'System Audio (Loopback)',
    'Microphone': 'Microphone Input',
    'LiveCommandPreview': 'LIVE PIPELINE COMMAND',
    'BtnStart': 'START RECORD',
    'BtnStop': 'STOP & SAVE',
    'BtnPause': 'PAUSE',
    'BtnResume': 'RESUME',
    'BtnOpenFolder': 'Open Folder',
    'BtnCopyCommand': 'Copy Cmd',
    'StateIdle': 'IDLE / READY',
    'StateRecording': 'RECORDING',
    'StatePaused': 'PAUSED',
    'StateFinalizing': 'FINALIZING',
    'SavedTo': 'Saved to',
    'AutoUpdateTitle': 'AUTOMATIC SOFTWARE UPDATE',
    'CheckUpdate': 'Check for Updates',
    'DownloadAndInstall': 'Download & Install',
    'OpenBrowserDownload': 'Open GitHub Release',
  };
}
