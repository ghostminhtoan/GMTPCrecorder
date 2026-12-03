import 'dart:convert';
import 'dart:io';

class UpdateCheckResult {
  final bool hasUpdate;
  final String tagName;
  final DateTime? remoteDateUtc;
  final int remoteSizeBytes;
  final String downloadUrl;
  final String message;

  const UpdateCheckResult({
    required this.hasUpdate,
    required this.tagName,
    this.remoteDateUtc,
    this.remoteSizeBytes = 0,
    required this.downloadUrl,
    required this.message,
  });
}

class AutoUpdateService {
  static const String windowsDownloadUrl =
      'https://github.com/ghostminhtoan/recordvideoaudio-GMTPC-MultiOS/releases/download/release/RecordVideoAudio.GMTPC.exe';
  static const String gitHubReleaseApiUrl =
      'https://api.github.com/repos/ghostminhtoan/recordvideoaudio-GMTPC-MultiOS/releases/tags/release';
  static const String gitHubReleaseWebUrl =
      'https://github.com/ghostminhtoan/recordvideoaudio-GMTPC-MultiOS/releases/tag/release';
  static const String userAgent = 'GMTPC-RecordVideoAudio-AutoUpdate/1.0';

  String get targetFileName =>
      Platform.isWindows ? 'GMTPC.recorder.exe' : 'GMTPC.recorder.apk';

  String get targetDownloadUrl =>
      Platform.isWindows ? windowsDownloadUrl : gitHubReleaseWebUrl;

  Future<UpdateCheckResult> checkForUpdates() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(gitHubReleaseApiUrl));
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 15));

      String tagName = 'release';
      DateTime? remoteDate;
      int remoteSize = 0;
      String downloadUrl = targetDownloadUrl;

      if (resp.statusCode == 200) {
        final body = await resp.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        tagName = (data['tag_name'] as String?) ?? 'release';
        final assets = (data['assets'] as List<dynamic>?) ?? const [];
        for (final raw in assets) {
          final a = raw as Map<String, dynamic>;
          final name = (a['name'] as String? ?? '').toLowerCase();
          final matchesPlatform = Platform.isWindows
              ? name.endsWith('.exe')
              : name.endsWith('.apk');
          if (matchesPlatform) {
            remoteSize = (a['size'] as num?)?.toInt() ?? 0;
            final updatedAt = a['updated_at'] as String?;
            if (updatedAt != null) {
              remoteDate = DateTime.tryParse(updatedAt)?.toUtc();
            }
            downloadUrl = (a['browser_download_url'] as String?) ?? downloadUrl;
            break;
          }
        }
      }

      final hasUpdate = _compareWithLocalVersion(remoteDate, remoteSize);
      return UpdateCheckResult(
        hasUpdate: hasUpdate,
        tagName: tagName,
        remoteDateUtc: remoteDate,
        remoteSizeBytes: remoteSize,
        downloadUrl: downloadUrl,
        message: hasUpdate
            ? 'Đã phát hiện bản cập nhật mới ($tagName).'
            : 'Bạn đang sử dụng phiên bản mới nhất.',
      );
    } catch (e) {
      return UpdateCheckResult(
        hasUpdate: false,
        tagName: 'release',
        downloadUrl: targetDownloadUrl,
        message: 'Không thể kết nối GitHub Release: $e',
      );
    } finally {
      client.close();
    }
  }

  bool _compareWithLocalVersion(DateTime? remoteDateUtc, int remoteSize) {
    if (!Platform.isWindows) {
      return remoteDateUtc != null || remoteSize > 0;
    }
    try {
      final exeFile = File(Platform.resolvedExecutable);
      if (!exeFile.existsSync()) return remoteDateUtc != null;
      final localDate = exeFile.lastModifiedSync().toUtc();
      final localSize = exeFile.lengthSync();
      if (remoteDateUtc != null &&
          remoteDateUtc.isAfter(localDate.add(const Duration(minutes: 2)))) {
        return true;
      }
      if (remoteSize > 0 && (remoteSize - localSize).abs() > 102400) {
        return true;
      }
      return false;
    } catch (_) {
      return remoteDateUtc != null || remoteSize > 0;
    }
  }

  Future<String?> downloadUpdate({
    required String url,
    required void Function(double percent, String statusText) onProgress,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      final resp = await req.close();
      if (resp.statusCode != 200) return null;

      final total = resp.contentLength;
      final tempDir =
          Directory('${Directory.systemTemp.path}\\GMTPC_AutoUpdate');
      if (!tempDir.existsSync()) tempDir.createSync(recursive: true);
      final outPath = '${tempDir.path}\\$targetFileName';
      final sink = File(outPath).openWrite();

      var received = 0;
      final sw = Stopwatch()..start();
      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final pct = (received / total) * 100.0;
          final mbRecv = (received / (1024 * 1024)).toStringAsFixed(1);
          final mbTotal = (total / (1024 * 1024)).toStringAsFixed(1);
          final secs = sw.elapsedMilliseconds / 1000.0;
          final speed = secs > 0.1
              ? ((received / (1024 * 1024)) / secs).toStringAsFixed(1)
              : '0.0';
          onProgress(pct, '$mbRecv MB / $mbTotal MB ($speed MB/s)');
        }
      }
      await sink.close();
      return outPath;
    } finally {
      client.close();
    }
  }

  Future<void> applyWindowsUpdateAndRestart(String downloadedExePath) async {
    if (!Platform.isWindows) return;
    final currentExe = Platform.resolvedExecutable;
    final batPath =
        '${Directory.systemTemp.path}\\GMTPC_AutoUpdate\\apply_update.bat';
    final batContent = '''
@echo off
timeout /t 2 /nobreak > nul
:retry
move /y "$downloadedExePath" "$currentExe" > nul 2>&1
if errorlevel 1 (
  timeout /t 1 /nobreak > nul
  goto retry
)
start "" "$currentExe"
del "%~f0"
''';
    await File(batPath).writeAsString(batContent);
    await Process.start('cmd.exe', ['/c', batPath],
        mode: ProcessStartMode.detached);
    exit(0);
  }
}
