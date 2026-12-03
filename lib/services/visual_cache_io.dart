import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

Directory? _cacheDir;

Future<Directory> _getCacheDirectory() async {
  if (_cacheDir != null) return _cacheDir!;
  try {
    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docDir.path}/illustrations_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _cacheDir = dir;
    return dir;
  } catch (_) {
    final dir = Directory(Directory.systemTemp.path);
    _cacheDir = dir;
    return dir;
  }
}

/// Fetches the SVG file from disk cache or downloads it from CDN if needed.
Future<File?> getCachedOrDownloadFrameFile(
  String slug,
  int frameIndex,
  String cdnUrl,
) async {
  try {
    final dir = await _getCacheDirectory();
    final file = File('${dir.path}/$slug-frame-$frameIndex.svg');
    if (await file.exists() && await file.length() > 50) {
      return file;
    }

    final url = Uri.parse(cdnUrl);
    final response = await http.get(url).timeout(const Duration(seconds: 10));
    if (response.statusCode == 200 && response.body.isNotEmpty) {
      await file.writeAsString(response.body);
      return file;
    }
  } catch (_) {
    // Network or file I/O error
  }
  return null;
}

/// Builds a widget that resolves a non-bundled SVG frame from disk cache or CDN.
Widget buildRemoteFrameWidget({
  required String slug,
  required int frameIndex,
  required String cdnUrl,
  double? width,
  double? height,
  ColorFilter? colorFilter,
  BoxFit fit = BoxFit.contain,
  required Widget Function(bool showLoading) placeholderBuilder,
  required Widget Function() fallbackBuilder,
}) {
  return FutureBuilder<File?>(
    future: getCachedOrDownloadFrameFile(slug, frameIndex, cdnUrl),
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return placeholderBuilder(true);
      }
      if (snapshot.hasData && snapshot.data != null) {
        return SvgPicture.file(
          snapshot.data!,
          width: width,
          height: height,
          fit: fit,
          colorFilter: colorFilter,
          placeholderBuilder: (_) => placeholderBuilder(false),
        );
      }
      return fallbackBuilder();
    },
  );
}
