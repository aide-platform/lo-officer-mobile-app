import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Saves files into the phone's public Downloads folder, the way a browser
/// download works on aide-ui (`saveBlob`). Android uses the native channel in
/// `MainActivity.kt` (MediaStore on Android 10+). iOS has no shared Downloads
/// folder, so the file goes to app Documents and the share sheet opens
/// ("Save to Files").
class DeviceDownloads {
  DeviceDownloads._();

  static const _channel = MethodChannel('com.bel.liaison_officer/downloads');

  /// Returns a handle for [open], or null when the platform has none.
  static Future<String?> save({
    required List<int> bytes,
    required String filename,
    String mimeType = 'application/pdf',
  }) async {
    final name = safeFileName(filename);
    if (Platform.isAndroid) {
      return _channel.invokeMethod<String>('saveToDownloads', {
        'bytes': Uint8List.fromList(bytes),
        'name': name,
        'mime': mimeType,
      });
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes);
    await Share.shareXFiles(
      [XFile(file.path, mimeType: mimeType)],
      sharePositionOrigin: shareOrigin(),
    );
    return null;
  }

  /// Opens a file without leaving a copy in shared storage (VAPT LO-R1-31).
  /// It is kept in the app's private cache until the next attachment is opened
  /// or the officer signs out. iOS shows the share sheet. False when no app on
  /// the phone can open the file.
  static Future<bool> openPrivately({
    required List<int> bytes,
    required String filename,
    String mimeType = 'application/pdf',
  }) async {
    await clearPrivate();
    final name = safeFileName(filename);
    final dir = await (await _privateDir()).create(recursive: true);
    final file = File('${dir.path}/$name');
    await file.writeAsBytes(bytes, flush: true);
    if (Platform.isAndroid) {
      final ok = await _channel.invokeMethod<bool>('openPrivate', {
        'name': name,
        'mime': mimeType,
      });
      return ok ?? false;
    }
    await Share.shareXFiles(
      [XFile(file.path, mimeType: mimeType)],
      sharePositionOrigin: shareOrigin(),
    );
    return true;
  }

  /// Deletes the files that [openPrivately] kept.
  static Future<void> clearPrivate() async {
    final dir = await _privateDir();
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  /// The same folder as `attachment_paths.xml` and `AppChannels.kt`.
  static Future<Directory> _privateDir() async =>
      Directory('${(await getTemporaryDirectory()).path}/attachments');

  /// File names can come from the server (help desk attachments), so keep
  /// only the last path segment and drop characters that are unsafe in file
  /// names. A name with nothing usable left becomes "download".
  static String safeFileName(String raw) {
    final last = raw.replaceAll('\\', '/').split('/').last;
    final cleaned = last
        .replaceAll(RegExp(r'[\x00-\x1F:*?"<>|]'), '_')
        .trim()
        .replaceFirst(RegExp(r'^\.+'), '');
    final short = cleaned.length > 150 ? cleaned.substring(0, 150) : cleaned;
    return short.trim().isEmpty ? 'download' : short;
  }

  /// Anchor for the iOS / iPad share sheet. iOS 26+ rejects a zero rect
  /// ("sharePositionOrigin: argument must be set"), so anchor to the lower
  /// middle of the screen when the caller has no button rect.
  static Rect shareOrigin() {
    final views = PlatformDispatcher.instance.views;
    if (views.isEmpty) return const Rect.fromLTWH(0, 0, 1, 1);
    final view = views.first;
    final size = view.physicalSize / view.devicePixelRatio;
    if (size.isEmpty) return const Rect.fromLTWH(0, 0, 1, 1);
    return Rect.fromLTWH(size.width / 2 - 1, size.height * 0.8, 2, 2);
  }

  /// Opens a saved file in the default viewer. False when no app can open it.
  static Future<bool> open(
    String handle, {
    String mimeType = 'application/pdf',
  }) async {
    if (!Platform.isAndroid) return false;
    final ok = await _channel.invokeMethod<bool>('open', {
      'uri': handle,
      'mime': mimeType,
    });
    return ok ?? false;
  }
}
