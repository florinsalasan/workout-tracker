import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workout_tracker/models/periodization_models.dart';
import 'package:workout_tracker/models/workout_template_model.dart';
import 'package:workout_tracker/providers/history_provider.dart';
import 'package:workout_tracker/providers/mesocycle_provider.dart';
import 'package:workout_tracker/providers/workout_provider.dart';
import 'package:workout_tracker/screens/screen_home.dart';
import 'package:workout_tracker/services/db_helpers.dart';
import 'package:workout_tracker/widgets/post_workout_checkin_sheet.dart';
import 'package:workout_tracker/widgets/pre_workout_checkin_sheet.dart';
import 'test_db_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await setupTestDb();
  });

  Future<void> pumpAndFlush(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() async {
      await Future.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('HomeScreen displays active mesocycle and autofills workout after pre-check-in',
      (tester) async {
    final db = DatabaseHelper.instance;
    late MesocycleProvider mesoProvider;

    await tester.runAsync(() async {
      // Seed exercise + tag so muscle lookup works
      final benchId = await db.insertExercise(
        Exercise(name: 'Bench Press (Barbell)', isCustom: false),
      );
      await db.insertTag('Chest');
      final tags = await db.getAllTags();
      await db.addTagToExercise(benchId, tags.first['id'] as int);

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

      mesoProvider = MesocycleProvider();
      await mesoProvider.createMesocycle(
        Mesocycle(
          name: 'Cut Meso 1',
          startDate: DateTime(2026, 12, 27),
          accumulationWeeks: 4,
          includeDeload: true,
          nutritionPhase: NutritionPhase.deficit,
          slots: [
            MesocycleSlot(
              slotOrder: 0,
              dayOfWeek: 1,
              label: 'Upper',
              templateId: upperId,
            ),
          ],
        ),
      );
    });

    final workoutState = WorkoutState();
    final historyProvider = HistoryProvider();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<WorkoutState>.value(value: workoutState),
          ChangeNotifierProvider<HistoryProvider>.value(value: historyProvider),
          ChangeNotifierProvider<MesocycleProvider>.value(value: mesoProvider),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await pumpAndFlush(tester);

    expect(find.text('Cut Meso 1'), findsOneWidget);
    expect(find.text('Cut'), findsOneWidget);
    expect(find.textContaining('Mon • Upper'), findsOneWidget);

    // Tap the scheduled slot to open Pre-Workout Check-In
    await tester.tap(find.textContaining('Mon • Upper'));
    await pumpAndFlush(tester);
    await pumpAndFlush(tester);

    expect(find.text('Pre-Workout Check-In'), findsOneWidget);
    expect(find.text('Chest'), findsOneWidget);

    // Tap "Autofill & Start" and pump between real-async DB queries
    await tester.tap(find.text('Autofill & Start'));
    for (int i = 0; i < 10 && !workoutState.isWorkoutActive; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() async {
        await Future.delayed(const Duration(milliseconds: 30));
      });
    }
    await tester.pump();

    expect(workoutState.isWorkoutActive, isTrue);
    expect(workoutState.activeMesocycle?.name, 'Cut Meso 1');
    expect(workoutState.exercises.length, 1);
    expect(workoutState.exercises.first.name, 'Bench Press (Barbell)');
    expect(workoutState.exercises.first.sets.length, 2);
    expect(workoutState.exercises.first.targetRationale, isNotNull);
  });

  testWidgets('Pre & Post check-in sheets return updated ratings', (tester) async {
    final meso = Mesocycle(
      id: 1,
      name: 'Cut Meso 1',
      startDate: DateTime(2026, 12, 27),
      currentWeek: 2,
      nutritionPhase: NutritionPhase.deficit,
    );
    const slot = MesocycleSlot(
      id: 10,
      mesocycleId: 1,
      slotOrder: 0,
      label: 'Lower',
      templateId: 1,
    );

    WorkoutCheckIn? preCaptured;
    WorkoutCheckIn? postCaptured;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                ElevatedButton(
                  onPressed: () async {
                    final res = await showPreWorkoutCheckInSheet(
                      context: context,
                      mesocycle: meso,
                      slot: slot,
                      muscles: const ['Quads', 'Hamstrings'],
                      intensityMode: 'rir',
                    );
                    preCaptured = res.checkIn;
                  },
                  child: const Text('Open Pre'),
                ),
                ElevatedButton(
                  onPressed: () async {
                    postCaptured = await showPostWorkoutCheckInSheet(
                      context: context,
                      baseCheckIn: preCaptured ?? WorkoutCheckIn(),
                      muscles: const ['Quads'],
                      workoutTitle: 'Lower • Week 2 of 4',
                    );
                  },
                  child: const Text('Open Post'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Open Pre sheet and select Fresh + Very sore for Quads
    await tester.tap(find.text('Open Pre'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fresh'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Very sore').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Very sore').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Autofill & Start'));
    await tester.pumpAndSettle();

    expect(preCaptured, isNotNull);
    expect(preCaptured!.preReadiness, 4);
    expect(preCaptured!.preMuscleSoreness['Quads'], 4);

    // Open Post sheet and select Very Tired + Joint pain
    await tester.tap(find.text('Open Post'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Very Tired'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Very Tired'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Joint pain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Joint pain'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save Feedback'));
    await tester.pumpAndSettle();

    expect(postCaptured, isNotNull);
    expect(postCaptured!.preReadiness, 4); // preserved from pre-check-in
    expect(postCaptured!.postFatigue, 3);
    expect(postCaptured!.postMuscleFeedback['Quads']?.jointPain, isTrue);
  });
}
