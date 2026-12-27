import 'package:flutter_test/flutter_test.dart';
import 'package:workout_tracker/models/periodization_models.dart';
import 'package:workout_tracker/models/workout_model.dart';
import 'package:workout_tracker/models/workout_template_model.dart';
import 'package:workout_tracker/services/mass_unit_conversions.dart';
import 'package:workout_tracker/services/periodization_engine.dart';

void main() {
  group('PeriodizationEngine — muscle & target helpers', () {
    test('extracts specific muscle group ahead of umbrella tags', () {
      expect(
        PeriodizationEngine.primaryMuscleFromTags(
            ['Legs', 'Quads', 'Glutes', 'Barbell', 'Compound']),
        'Quads',
      );
      expect(
        PeriodizationEngine.primaryMuscleFromTags(
            ['Arms', 'Biceps', 'Dumbbell', 'Isolation']),
        'Biceps',
      );
      expect(
        PeriodizationEngine.primaryMuscleFromTags(
            ['Legs', 'Machine', 'Isolation']),
        'Legs',
      );
      expect(PeriodizationEngine.primaryMuscleFromTags([]), 'General');
    });

    test('targetRpeForWeek ramps smoothly from 7 (3 RIR) to 10 (0 RIR)', () {
      expect(
        PeriodizationEngine.targetRpeForWeek(
            currentWeek: 1, accumulationWeeks: 4, isDeload: false),
        7,
      );
      expect(
        PeriodizationEngine.targetRpeForWeek(
            currentWeek: 2, accumulationWeeks: 4, isDeload: false),
        8,
      );
      expect(
        PeriodizationEngine.targetRpeForWeek(
            currentWeek: 3, accumulationWeeks: 4, isDeload: false),
        9,
      );
      expect(
        PeriodizationEngine.targetRpeForWeek(
            currentWeek: 4, accumulationWeeks: 4, isDeload: false),
        10,
      );
      expect(
        PeriodizationEngine.targetRpeForWeek(
            currentWeek: 5, accumulationWeeks: 4, isDeload: true),
        6,
      );
    });
  });

  group('PeriodizationEngine — accumulation & deficit autoregulation', () {
    final upperTemplate = WorkoutTemplate(
      id: 1,
      name: 'Upper',
      exercises: [
        TemplateExercise(
          name: 'Bench Press (Barbell)',
          orderIndex: 0,
          sets: [
            TemplateSet(reps: 8, weight: 80000.0, rpe: 7, setIndex: 0),
            TemplateSet(reps: 8, weight: 80000.0, rpe: 7, setIndex: 1),
            TemplateSet(reps: 8, weight: 80000.0, rpe: 7, setIndex: 2),
          ],
        ),
        TemplateExercise(
          name: 'Cable Crossover',
          orderIndex: 1,
          sets: [
            TemplateSet(reps: 12, weight: 20000.0, rpe: 7, setIndex: 0),
            TemplateSet(reps: 12, weight: 20000.0, rpe: 7, setIndex: 1),
          ],
        ),
      ],
    );

    final tags = <String, List<String>>{
      'Bench Press (Barbell)': ['Chest', 'Triceps', 'Barbell', 'Compound'],
      'Cable Crossover': ['Chest', 'Cable', 'Isolation'],
    };

    test('Week 2 in a deficit adds +1 set ONLY to one chest exercise (isolation preferred) when healed early', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Cut Meso 1',
        startDate: DateTime(2026, 12, 1),
        accumulationWeeks: 4,
        includeDeload: true,
        currentWeek: 2,
        nutritionPhase: NutritionPhase.deficit,
      );

      final lastSets = {
        'Bench Press (Barbell)': [
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
        ],
        'Cable Crossover': [
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 7),
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 7),
        ],
      };

      final pre = WorkoutCheckIn(
        preReadiness: 3, // Normal
        preMuscleSoreness: {'Chest': 1}, // Healed early
      );
      final prevPost = WorkoutCheckIn(
        postSessionRpe: 7,
        postFatigue: 2, // Normal
        postMuscleFeedback: {'Chest': const MuscleFeedback(workload: 2)},
      );

      final plans = PeriodizationEngine.buildWorkoutPlan(
        mesocycle: meso,
        template: upperTemplate,
        preCheckIn: pre,
        previousCheckIn: prevPost,
        lastSetsByExercise: lastSets,
        baselineSetsByExercise: {
          'Bench Press (Barbell)': 3,
          'Cable Crossover': 2,
        },
        tagsByExercise: tags,
        weightUnit: 'kg',
        intensityMode: 'rir',
      );

      expect(plans.length, 2);
      // Bench stays 3 sets, progresses +1 rep in deficit
      expect(plans[0].sets.length, 3);
      expect(plans[0].setDelta, 0);
      expect(plans[0].sets.first.reps, 9);
      expect(plans[0].targetRpe, 8);

      // Cable Crossover (isolation) gets the +1 set in deficit
      expect(plans[1].sets.length, 3);
      expect(plans[1].setDelta, 1);
      expect(plans[1].sets.first.reps, 13);
      expect(plans[1].rationale, contains('+1 set'));
    });

    test('Deficit does NOT add sets if previous fatigue was high even if healed early', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Cut Meso 1',
        startDate: DateTime(2026, 12, 1),
        currentWeek: 2,
        nutritionPhase: NutritionPhase.deficit,
      );

      final lastSets = {
        'Bench Press (Barbell)': [
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
        ],
        'Cable Crossover': [
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 7),
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 7),
        ],
      };

      final pre = WorkoutCheckIn(
        preReadiness: 3,
        preMuscleSoreness: {'Chest': 1},
      );
      final prevPost = WorkoutCheckIn(
        postSessionRpe: 9,
        postFatigue: 3, // Very Tired
        postMuscleFeedback: {'Chest': const MuscleFeedback(workload: 3)},
      );

      final plans = PeriodizationEngine.buildWorkoutPlan(
        mesocycle: meso,
        template: upperTemplate,
        preCheckIn: pre,
        previousCheckIn: prevPost,
        lastSetsByExercise: lastSets,
        tagsByExercise: tags,
        weightUnit: 'kg',
      );

      expect(plans[0].sets.length, 3);
      expect(plans[1].sets.length, 2);
    });

    test('Very sore muscle trims -1 set and holds weight & reps', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Cut Meso 1',
        startDate: DateTime(2026, 12, 1),
        currentWeek: 3,
        nutritionPhase: NutritionPhase.deficit,
      );

      final lastSets = {
        'Bench Press (Barbell)': [
          CompletedSet(exerciseId: 1, reps: 9, weight: 80000.0, rpe: 8),
          CompletedSet(exerciseId: 1, reps: 9, weight: 80000.0, rpe: 8),
          CompletedSet(exerciseId: 1, reps: 9, weight: 80000.0, rpe: 8),
        ],
        'Cable Crossover': [
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 8),
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 8),
        ],
      };

      final pre = WorkoutCheckIn(
        preReadiness: 3,
        preMuscleSoreness: {'Chest': 4}, // Very sore
      );

      final plans = PeriodizationEngine.buildWorkoutPlan(
        mesocycle: meso,
        template: upperTemplate,
        preCheckIn: pre,
        lastSetsByExercise: lastSets,
        tagsByExercise: tags,
        weightUnit: 'kg',
      );

      // Highest-set chest exercise (Bench: 3 sets) trims to 2 sets
      expect(plans[0].sets.length, 2);
      expect(plans[0].setDelta, -1);
      // Weight & reps held
      expect(plans[0].sets.first.weightGrams, 80000.0);
      expect(plans[0].sets.first.reps, 9);
      expect(plans[0].rationale, contains('-1 set'));
      expect(plans[0].rationale, contains('hold load & reps'));
    });

    test('Surplus progresses barbell compound weight when hitting target', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Bulk Meso',
        startDate: DateTime(2026, 12, 1),
        currentWeek: 2,
        nutritionPhase: NutritionPhase.surplus,
      );

      final lastSets = {
        'Bench Press (Barbell)': [
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
          CompletedSet(exerciseId: 1, reps: 8, weight: 80000.0, rpe: 7),
        ],
        'Cable Crossover': [
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 7),
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 7),
        ],
      };

      final plans = PeriodizationEngine.buildWorkoutPlan(
        mesocycle: meso,
        template: upperTemplate,
        preCheckIn: WorkoutCheckIn(
            preReadiness: 3, preMuscleSoreness: {'Chest': 2}),
        lastSetsByExercise: lastSets,
        tagsByExercise: tags,
        weightUnit: 'kg',
      );

      // Bench bumps by +2.5 kg (82500g)
      expect(plans[0].sets.first.weightGrams, 82500.0);
      expect(plans[0].sets.first.reps, 8);
    });

    test('Classic RP deload cuts sets ~50%, drops load ~15% rounded to gym step, targets RPE 6', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Cut Meso 1',
        startDate: DateTime(2026, 12, 1),
        accumulationWeeks: 4,
        includeDeload: true,
        currentWeek: 5, // Deload week
        nutritionPhase: NutritionPhase.deficit,
      );

      final lastSets = {
        'Bench Press (Barbell)': [
          CompletedSet(exerciseId: 1, reps: 8, weight: 100000.0, rpe: 10),
          CompletedSet(exerciseId: 1, reps: 8, weight: 100000.0, rpe: 10),
          CompletedSet(exerciseId: 1, reps: 8, weight: 100000.0, rpe: 10),
          CompletedSet(exerciseId: 1, reps: 8, weight: 100000.0, rpe: 10),
        ],
        'Cable Crossover': [
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 10),
          CompletedSet(exerciseId: 2, reps: 12, weight: 20000.0, rpe: 10),
        ],
      };

      final plans = PeriodizationEngine.buildWorkoutPlan(
        mesocycle: meso,
        template: upperTemplate,
        lastSetsByExercise: lastSets,
        tagsByExercise: tags,
        weightUnit: 'kg',
      );

      // 4 sets -> 2 sets, 100kg * 0.85 = 85kg
      expect(plans[0].isDeload, isTrue);
      expect(plans[0].sets.length, 2);
      expect(plans[0].sets.first.weightGrams, 85000.0);
      expect(plans[0].sets.first.targetRpe, 6);

      // 2 sets -> 1 set, 20kg * 0.85 = 17.0 -> rounded to nearest 1.25 kg = 17.5kg
      expect(plans[1].sets.length, 1);
      final cableKg = WeightConverter.convertFromGrams(
          plans[1].sets.first.weightGrams.round(), 'kg');
      expect(cableKg, closeTo(17.5, 0.01));
    });
  });

  group('PeriodizationEngine — early deload detection', () {
    test('recommends early deload after 2 consecutive high-fatigue sessions', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Cut Meso 1',
        startDate: DateTime(2026, 12, 1),
        currentWeek: 3,
        nutritionPhase: NutritionPhase.deficit,
      );

      final checkIns = [
        WorkoutCheckIn(
            weekNumber: 2, preReadiness: 2, postSessionRpe: 9, postFatigue: 3),
        WorkoutCheckIn(
            weekNumber: 3, preReadiness: 2, postSessionRpe: 9, postFatigue: 4),
      ];

      final assessment = PeriodizationEngine.assessEarlyDeload(
        mesocycle: meso,
        mesocycleCheckIns: checkIns,
      );

      expect(assessment.recommended, isTrue);
      expect(assessment.reasons, isNotEmpty);
    });

    test('does not recommend early deload when recovery is normal', () {
      final meso = Mesocycle(
        id: 1,
        name: 'Cut Meso 1',
        startDate: DateTime(2026, 12, 1),
        currentWeek: 3,
        nutritionPhase: NutritionPhase.deficit,
      );

      final checkIns = [
        WorkoutCheckIn(
          weekNumber: 2,
          preReadiness: 3,
          preMuscleSoreness: {'Chest': 2, 'Back': 2},
          postSessionRpe: 8,
          postFatigue: 2,
        ),
      ];

      final assessment = PeriodizationEngine.assessEarlyDeload(
        mesocycle: meso,
        mesocycleCheckIns: checkIns,
      );

      expect(assessment.recommended, isFalse);
      expect(assessment.reasons, isEmpty);
    });
  });
}
