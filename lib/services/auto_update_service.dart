import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'app_settings_service.dart';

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
  static const String repoOwner = 'ghostminhtoan';
  static const String repoName = 'GMTPCrecorder';
  static const String windowsDownloadUrl =
      'https://github.com/ghostminhtoan/GMTPCrecorder/releases/download/release/GMTPC.recorder.exe';
  static const String betaWindowsDownloadUrl =
      'https://github.com/ghostminhtoan/GMTPCrecorder/releases/download/beta-flutter/GMTPC.recorder.exe';
  static const String betaAndroidDownloadUrl =
      'https://github.com/ghostminhtoan/GMTPCrecorder/releases/download/beta-flutter/GMTPC.recorder.apk';
  static const String gitHubReleaseApiUrl =
      'https://api.github.com/repos/ghostminhtoan/GMTPCrecorder/releases/tags/release';
  static const String gitHubBetaApiUrl =
      'https://api.github.com/repos/ghostminhtoan/GMTPCrecorder/releases/tags/beta-flutter';
  static const String gitHubReleaseWebUrl =
      'https://github.com/ghostminhtoan/GMTPCrecorder/releases/tag/release';
  static const String userAgent = 'GMTPC-Recorder-AutoUpdate/2.0';
  static const int parallelConnections = 16;

  String get targetFileName =>
      Platform.isWindows ? 'GMTPC.recorder.exe' : 'GMTPC.recorder.apk';

  String targetDownloadUrl({bool beta = false}) => beta
      ? (Platform.isWindows ? betaWindowsDownloadUrl : betaAndroidDownloadUrl)
      : (Platform.isWindows ? windowsDownloadUrl : gitHubReleaseWebUrl);

  Future<UpdateCheckResult> checkForUpdates({bool beta = false}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    final apiUrl = beta ? gitHubBetaApiUrl : gitHubReleaseApiUrl;
    final defaultTag = beta ? 'beta-flutter' : 'release';
    final fallbackUrl = targetDownloadUrl(beta: beta);
    try {
      final req = await client.getUrl(Uri.parse(apiUrl));
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(const Duration(seconds: 15));

      String tagName = defaultTag;
      DateTime? remoteDate;
      int remoteSize = 0;
      String downloadUrl = fallbackUrl;

      if (resp.statusCode == 200) {
        final body = await resp.transform(utf8.decoder).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        tagName = (data['tag_name'] as String?) ?? defaultTag;
        final assets = (data['assets'] as List<dynamic>?) ?? const [];
        for (final raw in assets) {
          final a = raw as Map<String, dynamic>;
          final name = (a['name'] as String? ?? '').toLowerCase();
          if (name.startsWith('zbackup.')) continue;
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

      final hasUpdate = beta || _compareWithLocalVersion(remoteDate, remoteSize);
      return UpdateCheckResult(
        hasUpdate: hasUpdate,
        tagName: tagName,
        remoteDateUtc: remoteDate,
        remoteSizeBytes: remoteSize,
        downloadUrl: downloadUrl,
        message: beta
            ? 'Sẵn sàng tải bản Beta ($tagName).'
            : (hasUpdate
                ? 'Đã phát hiện bản cập nhật mới ($tagName).'
                : 'Bạn đang sử dụng phiên bản mới nhất.'),
      );
    } catch (e) {
      return UpdateCheckResult(
        hasUpdate: false,
        tagName: defaultTag,
        downloadUrl: fallbackUrl,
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
    final baseDir = Platform.isAndroid
        ? (await getTemporaryDirectory()).path
        : '${Directory.systemTemp.path}${Platform.pathSeparator}GMTPC_AutoUpdate';
    final tempDir = Directory(baseDir);
    if (!tempDir.existsSync()) tempDir.createSync(recursive: true);
    final outPath = '${tempDir.path}${Platform.pathSeparator}$targetFileName';
    final tmpPath = '$outPath.tmp';
    final tmpFile = File(tmpPath);
    if (tmpFile.existsSync()) tmpFile.deleteSync();

    final probe = await _probeDownload(url);
    if (probe != null && probe.totalBytes > 256 * 1024 && probe.acceptsRanges) {
      final ok = await _downloadParallel16(
        url: probe.finalUrl,
        totalBytes: probe.totalBytes,
        tmpPath: tmpPath,
        onProgress: onProgress,
      );
      if (ok && tmpFile.existsSync()) {
        if (File(outPath).existsSync()) File(outPath).deleteSync();
        tmpFile.renameSync(outPath);
        return outPath;
      }
      if (tmpFile.existsSync()) tmpFile.deleteSync();
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      final resp = await req.close();
      if (resp.statusCode != 200) return null;

      final total = resp.contentLength;
      final sink = tmpFile.openWrite();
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
      if (File(outPath).existsSync()) File(outPath).deleteSync();
      tmpFile.renameSync(outPath);
      return outPath;
    } finally {
      client.close();
    }
  }

  Future<({String finalUrl, int totalBytes, bool acceptsRanges})?> _probeDownload(
      String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      var currentUri = Uri.parse(url);
      for (var i = 0; i < 6; i++) {
        final req = await client.openUrl('HEAD', currentUri);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
        final resp = await req.close().timeout(const Duration(seconds: 15));
        await resp.drain<void>();
        if (resp.isRedirect ||
            resp.statusCode == 301 ||
            resp.statusCode == 302 ||
            resp.statusCode == 303 ||
            resp.statusCode == 307 ||
            resp.statusCode == 308) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          if (loc == null || loc.isEmpty) break;
          currentUri = currentUri.resolve(loc);
          continue;
        }
        if (resp.statusCode == 200) {
          final len = resp.contentLength;
          final acceptRanges =
              (resp.headers.value(HttpHeaders.acceptRangesHeader) ?? '')
                  .toLowerCase()
                  .contains('bytes');
          return (
            finalUrl: currentUri.toString(),
            totalBytes: len,
            acceptsRanges: acceptRanges,
          );
        }
        break;
      }
    } catch (_) {
    } finally {
      client.close();
    }
    return null;
  }

  Future<bool> _downloadParallel16({
    required String url,
    required int totalBytes,
    required String tmpPath,
    required void Function(double percent, String statusText) onProgress,
  }) async {
    final raf = await File(tmpPath).open(mode: FileMode.write);
    await raf.truncate(totalBytes);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..maxConnectionsPerHost = parallelConnections;

    var received = 0;
    var failed = false;
    final sw = Stopwatch()..start();
    var lastReportMs = 0;
    final chunkSize = (totalBytes / parallelConnections).ceil();

    try {
      final tasks = <Future<void>>[];
      for (var i = 0; i < parallelConnections; i++) {
        final start = i * chunkSize;
        if (start >= totalBytes) break;
        final end = ((i + 1) * chunkSize - 1).clamp(start, totalBytes - 1);

        tasks.add(() async {
          final req = await client.getUrl(Uri.parse(url));
          req.headers.set(HttpHeaders.userAgentHeader, userAgent);
          req.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
          final resp = await req.close();
          if (resp.statusCode != 206 && resp.statusCode != 200) {
            failed = true;
            await resp.drain<void>();
            return;
          }
          var offset = start;
          await for (final data in resp) {
            await raf.setPosition(offset);
            await raf.writeFrom(data);
            offset += data.length;
            received += data.length;
            final nowMs = sw.elapsedMilliseconds;
            if (nowMs - lastReportMs >= 120 || received >= totalBytes) {
              lastReportMs = nowMs;
              final pct = (received / totalBytes * 100.0).clamp(0.0, 100.0);
              final mbRecv = (received / (1024 * 1024)).toStringAsFixed(1);
              final mbTotal = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
              final secs = nowMs / 1000.0;
              final speed = secs > 0.1
                  ? ((received / (1024 * 1024)) / secs).toStringAsFixed(1)
                  : '0.0';
              onProgress(pct, '$mbRecv / $mbTotal MB ($speed MB/s • 16x)');
            }
          }
        }());
      }
      await Future.wait(tasks);
      await raf.flush();
      return !failed && received >= totalBytes;
    } catch (_) {
      return false;
    } finally {
      await raf.close();
      client.close();
    }
  }

  Future<void> applyWindowsUpdateAndRestart(String downloadedExePath) async {
    if (!Platform.isWindows) return;
    final portableRoot = await AppSettingsService.resolvePortableRoot();
    final launcherExe =
        '$portableRoot${Platform.pathSeparator}GMTPC.recorder.exe';
    final targetExe = File(launcherExe).existsSync()
        ? launcherExe
        : Platform.resolvedExecutable;

    // Never use cmd.exe (often flagged by AV). Overwrite directly when SFX unlocked,
    // or fallback to hidden PowerShell Move-Item + Start-Process.
    try {
      await File(downloadedExePath).copy(targetExe);
      await File(downloadedExePath).delete();
      await Process.start(targetExe, const [], mode: ProcessStartMode.detached);
      exit(0);
    } catch (_) {
      final psCmd =
          "Start-Sleep -Milliseconds 1200; Move-Item -LiteralPath '$downloadedExePath' -Destination '$targetExe' -Force; Start-Process -FilePath '$targetExe'";
      await Process.start(
        'powershell.exe',
        ['-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-Command', psCmd],
        mode: ProcessStartMode.detached,
      );
      exit(0);
    }
  }

  Future<void> applyAndroidUpdate(String downloadedApkPath) async {
    if (!Platform.isAndroid) return;
    const channel = MethodChannel('gmtpc/updater');
    await channel.invokeMethod('installApk', {'path': downloadedApkPath});
  }
}
