import 'dart:io';

import 'ffmpeg_pipeline_service.dart';

/// Dịch vụ tách giọng nói AI (loại bỏ nhạc nền & tạp âm) cho file WAV micro
/// trước khi gộp vào các track video.
class AiVocalIsolationService {
  /// Chạy tách giọng nói trên [micWavPath] và ghi đè kết quả sạch vào chính file đó.
  /// Ưu tiên `demucs` (AI two-stems vocals); nếu chưa cài đặt sẽ fallback sang
  /// chuỗi filter FFmpeg lọc dải tần giọng nói + khử nhiễu đa tầng.
  static Future<bool> isolateVocalsInPlace(String micWavPath) async {
    final inputFile = File(micWavPath);
    if (!inputFile.existsSync() || inputFile.lengthSync() <= 44) {
      return false;
    }

    final tempDir = Directory.systemTemp.createTempSync('gmtpc_ai_vocal_');
    try {
      // 1. Thử chạy Demucs (--two-stems=vocals) nếu có sẵn trong PATH
      final demucsSuccess = await _tryDemucs(micWavPath, tempDir);
      if (demucsSuccess) {
        return true;
      }

      // 2. Fallback: FFmpeg lọc dải giọng nói + khử nhiễu 2 tầng
      return await _fallbackFfmpegIsolation(micWavPath, tempDir);
    } finally {
      try {
        if (tempDir.existsSync()) {
          tempDir.deleteSync(recursive: true);
        }
      } catch (_) {}
    }
  }

  static Future<bool> _tryDemucs(String micWavPath, Directory tempDir) async {
    try {
      final result = await Process.run(
        'demucs',
        ['--two-stems=vocals', '--float32', '-o', tempDir.path, micWavPath],
      );
      if (result.exitCode != 0) return false;

      final vocalFile = tempDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.toLowerCase().endsWith('vocals.wav'))
          .firstOrNull;
      if (vocalFile == null || vocalFile.lengthSync() <= 44) return false;

      // Chuẩn hóa về 48kHz Stereo PCM 16-bit để khớp pipeline mà không méo tiếng
      final ffmpeg = FFmpegPipelineService().resolveFFmpegPath();
      final normPath =
          '${tempDir.path}${Platform.pathSeparator}vocals_48k.wav';
      final normRes = await Process.run(ffmpeg, [
        '-y',
        '-hide_banner',
        '-i',
        vocalFile.path,
        '-ar',
        '48000',
        '-ac',
        '2',
        '-c:a',
        'pcm_s16le',
        normPath,
      ]);
      if (normRes.exitCode == 0 && File(normPath).existsSync()) {
        File(normPath).copySync(micWavPath);
        return true;
      }

      vocalFile.copySync(micWavPath);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _fallbackFfmpegIsolation(
    String micWavPath,
    Directory tempDir,
  ) async {
    try {
      final ffmpeg = FFmpegPipelineService().resolveFFmpegPath();
      final outPath =
          '${tempDir.path}${Platform.pathSeparator}isolated_mic.wav';
      final result = await Process.run(ffmpeg, [
        '-y',
        '-hide_banner',
        '-i',
        micWavPath,
        '-af',
        'highpass=f=80,afftdn=nf=-25:tn=1',
        '-ar',
        '48000',
        '-ac',
        '2',
        '-c:a',
        'pcm_s16le',
        outPath,
      ]);
      if (result.exitCode != 0) return false;

      final outFile = File(outPath);
      if (!outFile.existsSync() || outFile.lengthSync() <= 44) return false;

      outFile.copySync(micWavPath);
      return true;
    } catch (_) {
      return false;
    }
  }
}
