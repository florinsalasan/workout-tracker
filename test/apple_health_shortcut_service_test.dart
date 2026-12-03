import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/models/workout_model.dart';
import 'package:workout_tracker/services/apple_health_shortcut_service.dart';

void main() {
  group('AppleHealthShortcutService', () {
    test('buildWorkoutPayload calculates start, end, durationMinutes, and counts', () {
      final service = AppleHealthShortcutService.withLauncher((_) async => true);
      final workout = CompletedWorkout(
        date: DateTime(2026, 12, 2, 19, 30, 0),
        durationInSeconds: 3600,
        name: 'Upper Body',
        exercises: [
          CompletedExercise(
            workoutId: null,
            name: 'Bench Press',
            sets: [
              CompletedSet(exerciseId: null, reps: 8, weight: 80000),
              CompletedSet(exerciseId: null, reps: 8, weight: 80000),
            ],
          ),
          CompletedExercise(
            workoutId: null,
            name: 'Pull Up',
            sets: [
              CompletedSet(exerciseId: null, reps: 10, weight: 0),
            ],
          ),
        ],
      );

      final payload = service.buildWorkoutPayload(workout);
      expect(payload['activity'], 'Traditional Strength Training');
      expect(payload['start'], '2026-12-02T18:30:00');
      expect(payload['end'], '2026-12-02T19:30:00');
      expect(payload['durationMinutes'], 60);
      expect(payload['title'], 'Upper Body');
      expect(payload['exercises'], 2);
      expect(payload['sets'], 3);
    });

    test('buildShortcutUri uses %20 encoding and valid shortcuts:// scheme', () {
      final service = AppleHealthShortcutService.withLauncher((_) async => true);
      final workout = CompletedWorkout(
        date: DateTime(2026, 12, 2, 18, 0, 0),
        durationInSeconds: 2700,
        name: 'Push Day',
        exercises: const [],
      );

      final uri = service.buildShortcutUri(
        workout,
        shortcutName: 'Log Workout Tracker',
      );

      expect(uri.scheme, 'shortcuts');
      expect(uri.host, 'run-shortcut');
      // Apple Shortcuts requires %20 for spaces, not '+'
      expect(uri.toString(), contains('name=Log%20Workout%20Tracker'));
      expect(uri.toString(), contains('input=text'));

      final decodedText = uri.queryParameters['text']!;
      final parsed = jsonDecode(decodedText) as Map<String, dynamic>;
      expect(parsed['durationMinutes'], 45);
      expect(parsed['title'], 'Push Day');
    });

    test('logWorkout invokes launcher and handles failure cleanly', () async {
      Uri? captured;
      final okService = AppleHealthShortcutService.withLauncher((uri) async {
        captured = uri;
        return true;
      });

      final workout = CompletedWorkout(
        date: DateTime(2026, 12, 2, 10, 0, 0),
        durationInSeconds: 30, // < 1 min should clamp to 1 min
        exercises: const [],
      );

      final launched = await okService.logWorkout(
        workout,
        shortcutName: 'My Health Shortcut',
      );
      expect(launched, isTrue);
      expect(captured, isNotNull);
      final parsed =
          jsonDecode(captured!.queryParameters['text']!) as Map<String, dynamic>;
      expect(parsed['durationMinutes'], 1);
      expect(parsed['title'], 'Strength Workout');

      final failingService = AppleHealthShortcutService.withLauncher(
        (_) async => throw Exception('not supported'),
      );
      expect(
        await failingService.sendTestWorkout(shortcutName: 'Test'),
        isFalse,
      );
    });
  });
}
