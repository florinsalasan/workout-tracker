import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

/// Triggers a browser file download on Web (works in iOS Safari PWA & desktop).
/// Returns [fileName] on success.
Future<String?> saveTextFile({
  required String fileName,
  required String content,
  String dialogTitle = 'Save Workout Backup',
  List<String> allowedExtensions = const ['json'],
}) async {
  final bytes = Uint8List.fromList(utf8.encode(content));
  final blobParts = <web.BlobPart>[bytes.toJS].toJS;
  final blob = web.Blob(
    blobParts,
    web.BlobPropertyBag(type: 'application/json;charset=utf-8'),
  );
  final url = web.URL.createObjectURL(blob);
  final anchor = web.document.createElement('a') as web.HTMLAnchorElement
    ..href = url
    ..download = fileName
    ..style.display = 'none';

  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  // Defer revocation slightly so iOS Safari can start the download reliably.
  Future<void>.delayed(const Duration(seconds: 1), () {
    web.URL.revokeObjectURL(url);
  });

  return fileName;
}
