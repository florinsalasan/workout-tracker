import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/workout_model.dart';
import '../providers/user_preferences_provider.dart';

typedef ShortcutUrlLauncher = Future<bool> Function(Uri uri);

/// Triggers an Apple Shortcut via `shortcuts://run-shortcut` to log completed
/// workouts into Apple Health without requiring a paid Apple Developer account
/// or native HealthKit entitlements. Works from both iOS Safari PWA and native iOS.
class AppleHealthShortcutService {
  static AppleHealthShortcutService _instance =
      AppleHealthShortcutService._internal();
  static AppleHealthShortcutService get instance => _instance;

  @visibleForTesting
  static set instance(AppleHealthShortcutService service) =>
      _instance = service;

  final ShortcutUrlLauncher _launcher;

  AppleHealthShortcutService._internal() : _launcher = _defaultLauncher;

  @visibleForTesting
  AppleHealthShortcutService.withLauncher(this._launcher);

  static Future<bool> _defaultLauncher(Uri uri) async {
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  /// Whether Apple Health Shortcut integration should be offered on this platform.
  /// Shown on Web (iOS Safari PWA) and native iOS.
  static bool get isAppleShortcutPlatform {
    if (kIsWeb) return true;
    return defaultTargetPlatform == TargetPlatform.iOS;
  }

  /// Builds the JSON payload passed as `Shortcut Input` to Apple Shortcuts.
  /// Inside Apple Shortcuts, use "Get Dictionary from Input" to read these keys:
  /// - `activity`: "Traditional Strength Training"
  /// - `start`: ISO-8601 local start timestamp (e.g., "2026-12-02T18:00:00")
  /// - `end`: ISO-8601 local end timestamp
  /// - `durationMinutes`: rounded duration in minutes (minimum 1)
  /// - `title`: workout title
  /// - `exercises`: number of exercises
  /// - `sets`: total number of sets
  Map<String, dynamic> buildWorkoutPayload(CompletedWorkout workout) {
    final endTime = workout.date;
    final effectiveDurationSeconds =
        workout.durationInSeconds > 0 ? workout.durationInSeconds : 60;
    final startTime =
        endTime.subtract(Duration(seconds: effectiveDurationSeconds));
    final durationMinutes =
        (effectiveDurationSeconds / 60).round().clamp(1, 1440);

    final totalSets = workout.exercises.fold<int>(
      0,
      (sum, ex) => sum + ex.sets.length,
    );

    final title = (workout.name != null && workout.name!.trim().isNotEmpty)
        ? workout.name!.trim()
        : 'Strength Workout';

    return {
      'activity': 'Traditional Strength Training',
      'start': _formatLocalIso(startTime),
      'end': _formatLocalIso(endTime),
      'durationMinutes': durationMinutes,
      'title': title,
      'exercises': workout.exercises.length,
      'sets': totalSets,
    };
  }

  /// Builds the `shortcuts://run-shortcut` URI using `%20` percent-encoding
  /// (Apple Shortcuts requires `%20` rather than `+` for spaces in names).
  Uri buildShortcutUri(
    CompletedWorkout workout, {
    String? shortcutName,
  }) {
    final effectiveName =
        (shortcutName ?? UserPreferences().appleHealthShortcutName).trim();
    final name = effectiveName.isNotEmpty
        ? effectiveName
        : UserPreferences.defaultAppleHealthShortcutName;
    final payloadJson = jsonEncode(buildWorkoutPayload(workout));

    final encodedName = Uri.encodeComponent(name);
    final encodedText = Uri.encodeComponent(payloadJson);

    return Uri.parse(
      'shortcuts://run-shortcut?name=$encodedName&input=text&text=$encodedText',
    );
  }

  /// Opens the configured Apple Shortcut with the workout payload.
  Future<bool> logWorkout(
    CompletedWorkout workout, {
    String? shortcutName,
  }) async {
    try {
      final uri = buildShortcutUri(workout, shortcutName: shortcutName);
      return await _launcher(uri);
    } catch (e) {
      if (kDebugMode) {
        print('AppleHealthShortcutService.logWorkout error: $e');
      }
      return false;
    }
  }

  /// Sends a 1-minute sample workout so the user can test their Shortcut setup
  /// and grant Apple Health write permission once.
  Future<bool> sendTestWorkout({String? shortcutName}) {
    final sample = CompletedWorkout(
      date: DateTime.now(),
      durationInSeconds: 60,
      name: 'Test Strength Workout',
      exercises: const [],
    );
    return logWorkout(sample, shortcutName: shortcutName);
  }

  static String _formatLocalIso(DateTime dt) {
    final y = dt.year.toString().padLeft(4, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$y-$m-${d}T$h:$min:$s';
  }
}
