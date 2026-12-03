import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';

/// Saves UTF-8 text content as a file using the native system save dialog.
/// Returns the saved file URI/path string if saved, or `null` if cancelled.
Future<String?> saveTextFile({
  required String fileName,
  required String content,
  String dialogTitle = 'Save Workout Backup',
  List<String> allowedExtensions = const ['json'],
}) async {
  final bytes = Uint8List.fromList(utf8.encode(content));
  final savedUri = await FilePicker.saveFile(
    dialogTitle: dialogTitle,
    fileName: fileName,
    type: FileType.custom,
    allowedExtensions: allowedExtensions,
    bytes: bytes,
  );

  if (savedUri == null) {
    return null;
  }

  // On desktop platforms, FilePicker.saveFile returns the chosen file URI
  // without writing bytes automatically. On Android/iOS, bytes are written.
  if (!Platform.isAndroid && !Platform.isIOS && savedUri.isScheme('file')) {
    final file = File.fromUri(savedUri);
    await file.writeAsBytes(bytes);
  }

  return savedUri.toString();
}
