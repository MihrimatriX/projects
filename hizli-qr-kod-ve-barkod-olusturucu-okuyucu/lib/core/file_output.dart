import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// Kaydetme/paylaşım sonucunu bildirir: masaüstünde yol, hata olursa mesaj.
Future<void> runExport(
    BuildContext context, Future<String?> Function() action) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final path = await action();
    if (path != null) {
      messenger.showSnackBar(SnackBar(content: Text('Kaydedildi: $path')));
    }
  } on FormatException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('Dışa aktarılamadı: $e')));
  }
}

/// Üretilen dosyaları kullanıcıya verir.
///
/// Masaüstünde (Windows/macOS/Linux) "Farklı kaydet" iletişim kutusu açılır;
/// önceden burada da paylaşım sayfası açılıyordu ve "İndir PNG" dosya
/// kaydetmiyordu. Mobil ve web'de sistem paylaşım sayfası kullanılır.
abstract final class FileOutput {
  static bool get isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS ||
          defaultTargetPlatform == TargetPlatform.linux);

  /// Masaüstünde kaydedilen dosyanın yolunu döndürür; iptal edilirse veya
  /// paylaşım sayfası kullanıldıysa `null`.
  static Future<String?> saveOrShare({
    required Uint8List bytes,
    required String fileName,
    required String mimeType,
    String? text,
  }) async {
    if (isDesktop) {
      final ext = _ext(fileName);
      final extensions = ext.isEmpty ? null : [ext];
      final uri = await FilePicker.saveFile(
        dialogTitle: 'Kaydet',
        fileName: fileName,
        bytes: bytes,
        mimeType: mimeType,
        windowsOptions: WindowsOptions(saveExtensions: extensions),
        linuxOptions: LinuxOptions(saveExtensions: extensions),
        darwinOptions: DarwinOptions(saveExtensions: extensions),
      );
      if (uri == null) return null;
      final path = uri.toFilePath();
      await writeBytes(path, bytes);
      return path;
    }
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(bytes, mimeType: mimeType, name: fileName)],
        text: text,
      ),
    );
    return null;
  }

  static String _ext(String name) {
    final base = name.split(RegExp(r'[\\/]')).last;
    final dot = base.lastIndexOf('.');
    return dot <= 0 ? '' : base.substring(dot + 1);
  }

  /// file_picker yazarken `flush` etmez; dosyanın diske indiğinden emin olmak için biz de yazarız.
  static Future<void> writeBytes(String path, Uint8List bytes) =>
      File(path).writeAsBytes(bytes, flush: true);
}
