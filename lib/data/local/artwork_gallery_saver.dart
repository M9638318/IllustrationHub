import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Saves a downloaded original image into Android's public Pictures collection.
/// The image bytes remain in the app's offline cache as a fallback on desktop
/// platforms where an Android MediaStore implementation is unavailable.
class ArtworkGallerySaver {
  ArtworkGallerySaver._();

  static const MethodChannel _channel =
      MethodChannel('com.illustrationhub/artwork_gallery');

  static bool get isSupported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<String> saveFile({
    required String path,
    required String displayName,
    required String mimeType,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('系统相册保存目前仅支持 Android');
    }
    final result = await _channel.invokeMethod<String>('saveImage', {
      'path': path,
      'displayName': displayName,
      'mimeType': mimeType,
    });
    if (result == null || result.isEmpty) {
      throw StateError('系统相册没有返回保存位置');
    }
    return result;
  }
}
