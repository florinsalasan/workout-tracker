import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Builds a widget that loads a non-bundled SVG frame directly over HTTPS on Web.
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
  return SvgPicture.network(
    cdnUrl,
    width: width,
    height: height,
    fit: fit,
    colorFilter: colorFilter,
    placeholderBuilder: (_) => placeholderBuilder(true),
  );
}
