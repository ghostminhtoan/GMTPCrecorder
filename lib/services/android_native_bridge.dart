import 'dart:io';

import 'package:flutter/services.dart';

class AndroidNativeBridge {
  AndroidNativeBridge._();
  static final AndroidNativeBridge instance = AndroidNativeBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.gmtpc.recorder/native');

  Future<bool> startScreenRecording({
    required String outputPath,
    required int width,
    required int height,
    required int fps,
    required int bitrateBps,
    required bool recordMic,
    required bool useHevc,
  }) async {
    if (!Platform.isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>('startRecording', {
      'outputPath': outputPath,
      'width': width,
      'height': height,
      'fps': fps,
      'bitrate': bitrateBps,
      'recordMic': recordMic,
      'useHevc': useHevc,
    });
    return ok ?? false;
  }

  Future<void> pauseRecording() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('pauseRecording');
  }

  Future<void> resumeRecording() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('resumeRecording');
  }

  Future<void> stopRecording() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('stopRecording');
  }

  Future<void> playWavBytes(Uint8List wavBytes) async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('playWavBytes', {'wavBytes': wavBytes});
  }

  Future<void> requestPermissions() async {
    if (!Platform.isAndroid) return;
    await _channel.invokeMethod('requestPermissions');
  }
}
