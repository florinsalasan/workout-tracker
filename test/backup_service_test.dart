import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_tracker/models/workout_model.dart';
import 'package:workout_tracker/models/workout_template_model.dart';
import 'package:workout_tracker/providers/user_preferences_provider.dart';
import 'package:workout_tracker/services/backup_service.dart';
import 'package:workout_tracker/services/db_helpers.dart';
import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BackupService', () {
    test('exports and restores full backup in replace mode', () async {
      final sourceDb = await setupTestDb();

      // Seed custom exercise, tag, workout, template, and body weight
      final exId = await sourceDb.insertExercise(
        Exercise(name: 'Zercher Squat', isCustom: true),
      );
      await sourceDb.insertTag('Legs');
      final tags = await sourceDb.getAllTags();
      await sourceDb.addTagToExercise(exId, tags.first['id'] as int);

      final workoutDate = DateTime(2026, 11, 10, 18, 30);
      await sourceDb.insertCompletedWorkout(
        CompletedWorkout(
          date: workoutDate,
          durationInSeconds: 3200,
          name: 'Leg Day',
          exercises: [
            CompletedExercise(
              workoutId: null,
              name: 'Zercher Squat',
              sets: [
                CompletedSet(exerciseId: null, reps: 5, weight: 100000.0, rpe: 8),
                CompletedSet(exerciseId: null, reps: 5, weight: 105000.0, rpe: 9),
              ],
            ),
          ],
        ),
      );

      await sourceDb.insertTemplate(
        WorkoutTemplate(
          name: 'Heavy Legs',
          exercises: [
            TemplateExercise(
              name: 'Zercher Squat',
              orderIndex: 0,
              sets: [
                TemplateSet(reps: 5, weight: 100000.0, rpe: 8, setIndex: 0),
              ],
            ),
          ],
        ),
      );

      await sourceDb.logBodyWeight(84500);

      final prefs = UserPreferences();
      await prefs.setWeightUnit('kg');
      await prefs.setIntensityMode('rpe');
      await prefs.saveHeightFromUI(182.0);

      final sourceService = BackupService(dbHelper: sourceDb, preferences: prefs);
      final jsonStr = await sourceService.exportToJsonString();

      // Verify preview
      final preview = sourceService.parseAndPreview(jsonStr);
      expect(preview.formatVersion, 1);
      expect(preview.workoutCount, 1);
      expect(preview.templateCount, 1);
      expect(preview.customExerciseCount, 1);
      expect(preview.bodyWeightLogCount, 1);
      expect(preview.hasPreferences, isTrue);

      await (await sourceDb.database).close();

      // Restore into a brand-new database (simulating iPhone PWA)
      final targetDb = await setupTestDb();
      // Add an unrelated workout that should be wiped in replace mode
      await targetDb.insertCompletedWorkout(
        CompletedWorkout(
          date: DateTime(2025, 1, 1),
          durationInSeconds: 600,
          name: 'Old Workout',
          exercises: [],
        ),
      );

      await prefs.setWeightUnit('lbs');
      await prefs.setIntensityMode('none');

      final targetService = BackupService(dbHelper: targetDb, preferences: prefs);
      final result = await targetService.importFromJsonString(
        jsonStr,
        mode: BackupImportMode.replace,
      );

      expect(result.workoutsImported, 1);
      expect(result.workoutsSkipped, 0);
      expect(result.templatesImported, 1);
      expect(result.exercisesAdded, 1);
      expect(result.bodyWeightEntriesImported, 1);
      expect(result.preferencesRestored, isTrue);

      final restoredWorkouts = await targetDb.getAllCompletedWorkouts();
      expect(restoredWorkouts.length, 1);
      expect(restoredWorkouts.first.name, 'Leg Day');
      expect(restoredWorkouts.first.durationInSeconds, 3200);
      expect(restoredWorkouts.first.exercises.first.name, 'Zercher Squat');
      expect(restoredWorkouts.first.exercises.first.sets.length, 2);
      expect(restoredWorkouts.first.exercises.first.sets[1].weight, 105000.0);
      expect(restoredWorkouts.first.exercises.first.sets[1].rpe, 9);

      final restoredTemplates = await targetDb.getAllTemplates();
      expect(restoredTemplates.length, 1);
      expect(restoredTemplates.first.name, 'Heavy Legs');

      final restoredExercises = await targetDb.getAllExercises();
      final zercher = restoredExercises.firstWhere((e) => e.name == 'Zercher Squat');
      expect(zercher.isCustom, isTrue);
      final restoredTags = await targetDb.getExerciseTags(zercher.id!);
      expect(restoredTags, contains('Legs'));

      // Verify personal bests were rebuilt
      final pbs = await targetDb.getExercisePersonalBests(zercher.id!);
      expect(pbs['heaviest_weight']?['weight'], 105000.0);

      // Verify preferences restored
      expect(prefs.weightUnit, 'kg');
      expect(prefs.intensityMode, 'rpe');

      await (await targetDb.database).close();
    });

    test('merge mode skips duplicate workouts, templates, and weight entries', () async {
      final db = await setupTestDb();
      await db.insertExercise(Exercise(name: 'Bench Press', isCustom: false));

      final wDate = DateTime(2026, 11, 20, 17, 0);
      await db.insertCompletedWorkout(
        CompletedWorkout(
          date: wDate,
          durationInSeconds: 2400,
          name: 'Push Day',
          exercises: [
            CompletedExercise(
              workoutId: null,
              name: 'Bench Press',
              sets: [CompletedSet(exerciseId: null, reps: 8, weight: 80000.0)],
            ),
          ],
        ),
      );
      await db.insertTemplate(
        WorkoutTemplate(
          name: 'Push Template',
          exercises: [
            TemplateExercise(
              name: 'Bench Press',
              orderIndex: 0,
              sets: [TemplateSet(reps: 8, weight: 80000.0, setIndex: 0)],
            ),
          ],
        ),
      );
      await db.logBodyWeight(80000);

      final service = BackupService(dbHelper: db);
      final jsonStr = await service.exportToJsonString(includePreferences: false);

      // Merge the same backup back in -> everything should be skipped
      final mergeSame = await service.importFromJsonString(
        jsonStr,
        mode: BackupImportMode.merge,
      );
      expect(mergeSame.workoutsImported, 0);
      expect(mergeSame.workoutsSkipped, 1);
      expect(mergeSame.templatesImported, 0);
      expect(mergeSame.templatesSkipped, 1);
      expect(mergeSame.bodyWeightEntriesImported, 0);

      // Add a second distinct workout to the backup JSON and merge again
      final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;
      (decoded['workouts'] as List).add({
        'date': DateTime(2026, 11, 22, 17, 0).toIso8601String(),
        'durationInSeconds': 1800,
        'name': 'Quick Push',
        'exercises': [
          {
            'name': 'Bench Press',
            'sets': [
              {'reps': 5, 'weight': 90000.0, 'rpe': 8},
            ],
          }
        ],
      });

      final mergeNew = await service.importFromJsonString(
        jsonEncode(decoded),
        mode: BackupImportMode.merge,
      );
      expect(mergeNew.workoutsImported, 1);
      expect(mergeNew.workoutsSkipped, 1);

      final allWorkouts = await db.getAllCompletedWorkouts();
      expect(allWorkouts.length, 2);

      await (await db.database).close();
    });

    test('parseAndPreview throws FormatException on invalid backup files', () async {
      final db = await setupTestDb();
      final service = BackupService(dbHelper: db);

      expect(
        () => service.parseAndPreview('not valid json'),
        throwsFormatException,
      );
      expect(
        () => service.parseAndPreview('{"format": "other_app", "version": 1}'),
        throwsFormatException,
      );
      expect(
        () => service.parseAndPreview(
          '{"format": "workout_tracker_backup", "version": 99}',
        ),
        throwsFormatException,
      );

      await (await db.database).close();
    });
  });
}
