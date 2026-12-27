import 'package:flutter/foundation.dart';
import '../models/periodization_models.dart';
import '../models/workout_model.dart';
import '../models/workout_template_model.dart';
import '../services/db_helpers.dart';
import '../services/periodization_engine.dart';
import 'user_preferences_provider.dart';

class MesocycleProvider extends ChangeNotifier {
  Mesocycle? _activeMesocycle;
  List<Mesocycle> _allMesocycles = [];
  List<WorkoutCheckIn> _activeCheckIns = [];
  bool _isLoading = false;
  int? _dismissedEarlyDeloadWeek;

  Mesocycle? get activeMesocycle => _activeMesocycle;
  List<Mesocycle> get allMesocycles => List.unmodifiable(_allMesocycles);
  List<WorkoutCheckIn> get activeCheckIns => List.unmodifiable(_activeCheckIns);
  bool get isLoading => _isLoading;

  List<WorkoutCheckIn> get currentWeekCheckIns {
    final meso = _activeMesocycle;
    if (meso == null) return const [];
    return _activeCheckIns
        .where((c) => c.weekNumber == meso.currentWeek)
        .toList();
  }

  Set<int> get completedSlotIdsThisWeek => currentWeekCheckIns
      .map((c) => c.mesocycleSlotId)
      .whereType<int>()
      .toSet();

  bool isSlotCompletedThisWeek(int? slotId) {
    if (slotId == null) return false;
    return completedSlotIdsThisWeek.contains(slotId);
  }

  bool get isCurrentWeekFullyCompleted {
    final meso = _activeMesocycle;
    if (meso == null || meso.slots.isEmpty) return false;
    final completed = completedSlotIdsThisWeek;
    return meso.slots.every((s) => s.id != null && completed.contains(s.id));
  }

  bool get isReadyToFinishMesocycle {
    final meso = _activeMesocycle;
    if (meso == null) return false;
    final onFinalWeek = meso.isDeloadWeek || meso.currentWeek >= meso.totalWeeks;
    return onFinalWeek && isCurrentWeekFullyCompleted;
  }

  MesocycleSlot? get nextIncompleteSlot {
    final meso = _activeMesocycle;
    if (meso == null || meso.slots.isEmpty) return null;
    final completed = completedSlotIdsThisWeek;
    for (final slot in meso.slots) {
      if (slot.id != null && !completed.contains(slot.id)) {
        return slot;
      }
    }
    return meso.slots.first;
  }

  EarlyDeloadAssessment get earlyDeloadAssessment {
    final meso = _activeMesocycle;
    if (meso == null || _dismissedEarlyDeloadWeek == meso.currentWeek) {
      return const EarlyDeloadAssessment(recommended: false, reasons: []);
    }
    return PeriodizationEngine.assessEarlyDeload(
      mesocycle: meso,
      mesocycleCheckIns: _activeCheckIns,
    );
  }

  void dismissEarlyDeloadBanner() {
    if (_activeMesocycle != null) {
      _dismissedEarlyDeloadWeek = _activeMesocycle!.currentWeek;
      notifyListeners();
    }
  }

  Future<void> loadMesocycles() async {
    _isLoading = true;
    notifyListeners();
    try {
      final db = DatabaseHelper.instance;
      _activeMesocycle = await db.getActiveMesocycle();
      _allMesocycles = await db.getAllMesocycles();
      if (_activeMesocycle?.id != null) {
        _activeCheckIns =
            await db.getCheckInsForMesocycle(_activeMesocycle!.id!);
      } else {
        _activeCheckIns = [];
      }
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<int> createMesocycle(Mesocycle mesocycle) async {
    final id = await DatabaseHelper.instance.insertMesocycle(mesocycle);
    _dismissedEarlyDeloadWeek = null;
    await loadMesocycles();
    return id;
  }

  Future<void> updateMesocycle(Mesocycle mesocycle,
      {bool updateSlots = false}) async {
    await DatabaseHelper.instance
        .updateMesocycle(mesocycle, updateSlots: updateSlots);
    await loadMesocycles();
  }

  Future<void> deleteMesocycle(int id) async {
    await DatabaseHelper.instance.deleteMesocycle(id);
    await loadMesocycles();
  }

  /// Saves a check-in for a completed workout and advances the mesocycle week
  /// automatically once all weekly slots in an accumulation week are done.
  /// Returns `true` if the mesocycle advanced to a new week.
  Future<bool> recordCompletedSessionCheckIn(WorkoutCheckIn checkIn) async {
    final db = DatabaseHelper.instance;
    await db.insertWorkoutCheckIn(checkIn);

    bool advancedWeek = false;
    final meso = _activeMesocycle;
    if (meso != null &&
        meso.id != null &&
        checkIn.mesocycleId == meso.id) {
      _activeCheckIns = await db.getCheckInsForMesocycle(meso.id!);

      // Automatically advance from accumulation week N -> N+1 once every slot
      // for the week has been logged. Stay on the final/deload week so the user
      // gets a clean "Mesocycle Complete" summary and rollover action.
      final onFinalWeek =
          meso.isDeloadWeek || meso.currentWeek >= meso.totalWeeks;
      if (!onFinalWeek && isCurrentWeekFullyCompleted) {
        final nextWeek = meso.currentWeek + 1;
        await db.updateMesocycle(
          meso.copyWith(currentWeek: nextWeek),
        );
        advancedWeek = true;
      }
    }

    await loadMesocycles();
    return advancedWeek;
  }

  Future<void> triggerEarlyDeload() async {
    final meso = _activeMesocycle;
    if (meso == null || meso.id == null) return;
    await DatabaseHelper.instance.updateMesocycle(
      meso.copyWith(deloadTriggeredEarly: true),
    );
    await loadMesocycles();
  }

  Future<void> cancelEarlyDeload() async {
    final meso = _activeMesocycle;
    if (meso == null || meso.id == null) return;
    await DatabaseHelper.instance.updateMesocycle(
      meso.copyWith(deloadTriggeredEarly: false),
    );
    await loadMesocycles();
  }

  Future<void> advanceWeekManually() async {
    final meso = _activeMesocycle;
    if (meso == null || meso.id == null) return;
    if (meso.currentWeek < meso.totalWeeks) {
      await DatabaseHelper.instance.updateMesocycle(
        meso.copyWith(currentWeek: meso.currentWeek + 1),
      );
      await loadMesocycles();
    }
  }

  Future<void> finishActiveMesocycle({
    bool startNextMesocycle = false,
    String? nextName,
    NutritionPhase? nextNutritionPhase,
    int? nextAccumulationWeeks,
    bool? nextIncludeDeload,
  }) async {
    final meso = _activeMesocycle;
    if (meso == null || meso.id == null) return;

    final db = DatabaseHelper.instance;
    await db.updateMesocycle(
      meso.copyWith(
        status: MesocycleStatus.completed,
        endDate: DateTime.now(),
      ),
    );

    if (startNextMesocycle) {
      final clonedSlots = meso.slots
          .asMap()
          .entries
          .map((e) => MesocycleSlot(
                slotOrder: e.key,
                dayOfWeek: e.value.dayOfWeek,
                label: e.value.label,
                templateId: e.value.templateId,
              ))
          .toList();

      final newMeso = Mesocycle(
        name: (nextName != null && nextName.trim().isNotEmpty)
            ? nextName.trim()
            : _suggestNextMesocycleName(meso.name),
        startDate: DateTime.now(),
        accumulationWeeks: nextAccumulationWeeks ?? meso.accumulationWeeks,
        includeDeload: nextIncludeDeload ?? meso.includeDeload,
        currentWeek: 1,
        nutritionPhase: nextNutritionPhase ?? meso.nutritionPhase,
        status: MesocycleStatus.active,
        slots: clonedSlots,
      );
      await db.insertMesocycle(newMeso);
    }

    _dismissedEarlyDeloadWeek = null;
    await loadMesocycles();
  }

  /// Resolves the distinct primary muscle groups in [template] using DB tags.
  Future<List<String>> getMusclesForTemplate(WorkoutTemplate template) async {
    final names = template.exercises.map((e) => e.name).toList();
    final tagsByExercise =
        await DatabaseHelper.instance.getTagsForExerciseNames(names);
    return PeriodizationEngine.distinctMusclesForExercises(
      names,
      tagsByExercise,
    );
  }

  /// Computes the autofilled exercise plan for [slot] using historical data,
  /// exercise tags, previous check-in feedback, and today's [preCheckIn].
  Future<List<AutofilledExercisePlan>> buildAutofillPlanForSlot({
    required Mesocycle mesocycle,
    required MesocycleSlot slot,
    required WorkoutTemplate template,
    WorkoutCheckIn? preCheckIn,
  }) async {
    final db = DatabaseHelper.instance;
    final exerciseNames = template.exercises.map((e) => e.name).toList();
    final tagsByExercise = await db.getTagsForExerciseNames(exerciseNames);

    final lastSetsByExercise = <String, List<CompletedSet>>{};
    final baselineSetsByExercise = <String, int>{};

    if (mesocycle.id != null && slot.id != null) {
      for (final name in exerciseNames) {
        lastSetsByExercise[name] = await db.getLastCompletedSetsForMesocycleSlot(
          mesocycleId: mesocycle.id!,
          slotId: slot.id!,
          exerciseName: name,
        );
        final baseline = await db.getBaselineSetCountForMesocycleSlot(
          mesocycleId: mesocycle.id!,
          slotId: slot.id!,
          exerciseName: name,
        );
        if (baseline != null) {
          baselineSetsByExercise[name] = baseline;
        }
      }
    }

    // Find the most recent non-deload check-in for this slot (or latest in meso)
    WorkoutCheckIn? previousCheckIn;
    if (mesocycle.id != null) {
      final allCheckIns = await db.getCheckInsForMesocycle(mesocycle.id!);
      final nonDeload = allCheckIns.where((c) => !c.isDeload).toList();
      final slotMatches =
          nonDeload.where((c) => c.mesocycleSlotId == slot.id).toList();
      if (slotMatches.isNotEmpty) {
        previousCheckIn = slotMatches.last;
      } else if (nonDeload.isNotEmpty) {
        previousCheckIn = nonDeload.last;
      }
    }

    final prefs = UserPreferences();
    return PeriodizationEngine.buildWorkoutPlan(
      mesocycle: mesocycle,
      template: template,
      preCheckIn: preCheckIn,
      previousCheckIn: previousCheckIn,
      lastSetsByExercise: lastSetsByExercise,
      baselineSetsByExercise: baselineSetsByExercise,
      tagsByExercise: tagsByExercise,
      weightUnit: prefs.weightUnit,
      intensityMode: prefs.intensityMode,
    );
  }

  static String _suggestNextMesocycleName(String currentName) {
    final match = RegExp(r'^(.*?)(\d+)\s*$').firstMatch(currentName.trim());
    if (match != null) {
      final prefix = match.group(1)!;
      final numVal = int.tryParse(match.group(2)!) ?? 1;
      return '$prefix${numVal + 1}';
    }
    return '${currentName.trim()} 2';
  }
}
