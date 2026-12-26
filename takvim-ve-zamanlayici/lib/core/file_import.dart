import 'dart:convert';

import 'package:file_picker/file_picker.dart';

Future<String?> pickTextFileContent({List<String>? extensions}) async {
  final file = await FilePicker.pickFile(
    type: extensions != null ? FileType.custom : FileType.any,
    allowedExtensions: extensions,
  );
  if (file == null) return null;
  return utf8.decode(await file.readAsBytes(), allowMalformed: true); // Türkçe karakterler için UTF-8
}
