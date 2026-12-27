import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_tracker/models/periodization_models.dart';
import 'package:workout_tracker/models/workout_model.dart';
import 'package:workout_tracker/models/workout_template_model.dart';
import 'package:workout_tracker/services/backup_service.dart';
import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Mesocycle & WorkoutCheckIn database operations', () {
    test('creates, loads, updates mesocycle slots and check-ins', () async {
      final db = await setupTestDb();

      final upperId = await db.insertTemplate(
        WorkoutTemplate(
          name: 'Upper',
          exercises: [
            TemplateExercise(
              name: 'Bench Press (Barbell)',
              orderIndex: 0,
              sets: [
                TemplateSet(reps: 8, weight: 80000.0, rpe: 7, setIndex: 0),
                TemplateSet(reps: 8, weight: 80000.0, rpe: 7, setIndex: 1),
              ],
            ),
          ],
        ),
      );
      final lowerId = await db.insertTemplate(
        WorkoutTemplate(name: 'Lower', exercises: []),
      );
      final fullId = await db.insertTemplate(
        WorkoutTemplate(name: 'Full Body', exercises: []),
      );

      final mesoId = await db.insertMesocycle(
        Mesocycle(
          name: 'Cut Meso 1',
          startDate: DateTime(2026, 12, 27),
          accumulationWeeks: 4,
          includeDeload: true,
          nutritionPhase: NutritionPhase.deficit,
          slots: [
            MesocycleSlot(
                slotOrder: 0, dayOfWeek: 1, label: 'Upper', templateId: upperId),
            MesocycleSlot(
                slotOrder: 1, dayOfWeek: 3, label: 'Lower', templateId: lowerId),
            MesocycleSlot(
                slotOrder: 2,
                dayOfWeek: 5,
                label: 'Full Body',
                templateId: fullId),
          ],
        ),
      );

      final active = await db.getActiveMesocycle();
      expect(active, isNotNull);
      expect(active!.id, mesoId);
      expect(active.name, 'Cut Meso 1');
      expect(active.nutritionPhase, NutritionPhase.deficit);
      expect(active.slots.length, 3);
      expect(active.slots[0].label, 'Upper');
      expect(active.slots[0].templateName, 'Upper');

      // Log a workout and attach a check-in
      final workoutId = await db.insertCompletedWorkout(
        CompletedWorkout(
          date: DateTime(2026, 12, 28),
          durationInSeconds: 2700,
          name: 'Upper',
          exercises: [
            CompletedExercise(
              workoutId: null,
              name: 'Bench Press (Barbell)',
              sets: [
                CompletedSet(exerciseId: null, reps: 9, weight: 80000.0, rpe: 8),
                CompletedSet(exerciseId: null, reps: 8, weight: 80000.0, rpe: 8),
                CompletedSet(exerciseId: null, reps: 8, weight: 80000.0, rpe: 9),
              ],
            ),
          ],
        ),
      );

      await db.insertWorkoutCheckIn(
        WorkoutCheckIn(
          workoutId: workoutId,
          mesocycleId: mesoId,
          mesocycleSlotId: active.slots[0].id,
          weekNumber: 1,
          preReadiness: 3,
          preMuscleSoreness: {'Chest': 2, 'Back': 1},
          postSessionRpe: 8,
          postFatigue: 2,
          postMuscleFeedback: {
            'Chest': const MuscleFeedback(workload: 2, jointPain: false),
          },
        ),
      );

      final savedCheckIn = await db.getWorkoutCheckInForWorkout(workoutId);
      expect(savedCheckIn, isNotNull);
      expect(savedCheckIn!.preReadiness, 3);
      expect(savedCheckIn.preMuscleSoreness['Back'], 1);
      expect(savedCheckIn.postSessionRpe, 8);
      expect(savedCheckIn.postMuscleFeedback['Chest']?.workload, 2);

      // Verify slot-scoped last completed sets & baseline set count
      final lastSets = await db.getLastCompletedSetsForMesocycleSlot(
        mesocycleId: mesoId,
        slotId: active.slots[0].id!,
        exerciseName: 'Bench Press (Barbell)',
      );
      expect(lastSets.length, 3);
      expect(lastSets.first.reps, 9);

      final baseline = await db.getBaselineSetCountForMesocycleSlot(
        mesocycleId: mesoId,
        slotId: active.slots[0].id!,
        exerciseName: 'Bench Press (Barbell)',
      );
      expect(baseline, 3);

      // Backup round-trip includes mesocycles & check-ins
      final backupService = BackupService(dbHelper: db);
      final jsonStr = await backupService.exportToJsonString();
      await (await db.database).close();

      final targetDb = await setupTestDb();
      final targetBackup = BackupService(dbHelper: targetDb);
      await targetBackup.importFromJsonString(
        jsonStr,
        mode: BackupImportMode.replace,
      );

      final restoredMeso = await targetDb.getActiveMesocycle();
      expect(restoredMeso, isNotNull);
      expect(restoredMeso!.name, 'Cut Meso 1');
      expect(restoredMeso.slots.length, 3);

      final restoredCheckIns =
          await targetDb.getCheckInsForMesocycle(restoredMeso.id!);
      expect(restoredCheckIns.length, 1);
      expect(restoredCheckIns.first.postSessionRpe, 8);
      expect(restoredCheckIns.first.preMuscleSoreness['Chest'], 2);
    });
  });
}
