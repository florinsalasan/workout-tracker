import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// Bring in your existing imports needed for the logic
import 'package:provider/provider.dart';
import '../models/periodization_models.dart';
import '../models/workout_model.dart';
import '../models/workout_template_model.dart';
import '../providers/history_provider.dart';
import '../providers/mesocycle_provider.dart';
import '../providers/user_preferences_provider.dart';
import '../services/apple_health_shortcut_service.dart';
import '../services/db_helpers.dart';
import '../services/health_connect_service.dart';
import '../services/periodization_engine.dart';
import '../widgets/post_workout_checkin_sheet.dart';
import 'package:workout_tracker/widgets/single_set_tracking.dart';

class WorkoutState extends ChangeNotifier {
  bool _isWorkoutActive = false;
  bool _isTemplateCreation = false;
  // This list holds the exercises that the user is currently tracking in their workout
  final List<OverlayExercise> _exercises = [];
  DateTime? _workoutStartTime;
  int _currentTabIndex = 0;
  bool _isOverlayCollapsed = false;
  late UserPreferences _userPreferences;
  Mesocycle? _activeMesocycle;
  MesocycleSlot? _activeMesocycleSlot;
  WorkoutCheckIn? _pendingPreCheckIn;
  String? _activeWorkoutName;

  bool get isWorkoutActive => _isWorkoutActive;
  List<OverlayExercise> get exercises => _exercises;
  int get currentTabIndex => _currentTabIndex;
  bool get isOverlayCollapsed => _isOverlayCollapsed;
  DateTime? get workoutStartTime => _workoutStartTime;
  Mesocycle? get activeMesocycle => _activeMesocycle;
  MesocycleSlot? get activeMesocycleSlot => _activeMesocycleSlot;
  WorkoutCheckIn? get pendingPreCheckIn => _pendingPreCheckIn;
  String? get activeWorkoutName => _activeWorkoutName;

  WorkoutState() {
    _userPreferences = UserPreferences();
    _userPreferences.addListener(_onWeightUnitChanged);
  }

  @override
  void dispose() {
    _userPreferences.removeListener(_onWeightUnitChanged);
    super.dispose();
  }

  void _onWeightUnitChanged() {
    // Notify listeners to rebuild widgets with new weight unit
    notifyListeners();
  }

  void setCurrentTabIndex(int index) {
    _currentTabIndex = index;
    notifyListeners();
  }

  void collapseOverlay() {
    _isOverlayCollapsed = true;
    notifyListeners();
  }

  void expandOverlay() {
    _isOverlayCollapsed = false;
    notifyListeners();
  }

  void startWorkout({bool isTemplateCreation = false}) {
    _isWorkoutActive = true;
    _workoutStartTime = DateTime.now();
    _isTemplateCreation = isTemplateCreation;
    notifyListeners();
  }

  Future<void> endWorkout(
      BuildContext context, HistoryProvider historyProvider) async {
    if (_workoutStartTime == null) {
      if (kDebugMode) {
        print("Something went wrong with start time of the workout");
      }
      return;
    }

    final incompleteOrZeroRepSets = _exercises.expand((exercise) => exercise
        .sets
        .where((set) => !set.isCompleted || set.reps == 0)
        .toList());

    bool shouldRemoveIncompleteSets = false;
    if (incompleteOrZeroRepSets.isNotEmpty && context.mounted) {
      shouldRemoveIncompleteSets = await _showIncompleteSetDialog(context);
    }

    final now = DateTime.now();
    final durationInSeconds = now.difference(_workoutStartTime!).inSeconds;

    final hasAnyCompletedSet = _exercises.any(
      (ex) => ex.sets.any((set) => set.isCompleted && set.reps > 0),
    );

    final mappedExercises = _exercises
        .map((exercise) => CompletedExercise(
              workoutId: null,
              name: exercise.name,
              sets: exercise.sets
                  .where((set) {
                    if (!shouldRemoveIncompleteSets) return true;
                    // If the user marked at least one set as completed, filter
                    // to completed sets with >0 reps. If no sets were explicitly
                    // checked off, keep sets with >0 reps so we never wipe out
                    // all sets in the workout.
                    return hasAnyCompletedSet
                        ? (set.isCompleted && set.reps > 0)
                        : (set.reps > 0);
                  })
                  .map(
                    (set) => CompletedSet(
                      exerciseId: null,
                      reps: set.reps,
                      weight: set.weight,
                      rpe: set.rpe,
                    ),
                  )
                  .toList(),
            ))
        .toList();

    final nonEmptyExercises =
        mappedExercises.where((e) => e.sets.isNotEmpty).toList();
    final finalExercises = shouldRemoveIncompleteSets && nonEmptyExercises.isNotEmpty
        ? nonEmptyExercises
        : mappedExercises;

    var completedWorkout = CompletedWorkout(
        date: now,
        exercises: finalExercises,
        durationInSeconds: durationInSeconds,
        name: _activeWorkoutName);

    WorkoutCheckIn? completedCheckIn;
    if (_activeMesocycle != null && context.mounted) {
      final exNames = finalExercises.map((e) => e.name).toList();
      final tagsByEx =
          await DatabaseHelper.instance.getTagsForExerciseNames(exNames);
      final muscles =
          PeriodizationEngine.distinctMusclesForExercises(exNames, tagsByEx);
      final baseCheckIn = _pendingPreCheckIn ??
          WorkoutCheckIn(
            mesocycleId: _activeMesocycle!.id,
            mesocycleSlotId: _activeMesocycleSlot?.id,
            weekNumber: _activeMesocycle!.currentWeek,
            isDeload: _activeMesocycle!.isDeloadWeek,
          );
      if (context.mounted) {
        completedCheckIn = await showPostWorkoutCheckInSheet(
          context: context,
          baseCheckIn: baseCheckIn,
          muscles: muscles,
          workoutTitle: _activeWorkoutName,
        );
      }
      completedCheckIn ??= baseCheckIn;
    }

    bool advancedMesocycleWeek = false;
    MesocycleProvider? mesocycleProvider;
    if (context.mounted) {
      try {
        mesocycleProvider =
            Provider.of<MesocycleProvider>(context, listen: false);
      } catch (_) {
        mesocycleProvider = null;
      }
    }

    try {
      final dbHelper = DatabaseHelper.instance;
      late int workoutId;

      if (_isTemplateCreation && context.mounted) {
        final templateName = await _showTemplateNameDialog(context);
        if (templateName != null) {
          workoutId = await dbHelper.insertCompletedWorkout(completedWorkout,
              templateName: templateName);
        } else {
          workoutId = await dbHelper.insertCompletedWorkout(completedWorkout);
        }
      } else {
        workoutId = await dbHelper.insertCompletedWorkout(completedWorkout);
      }

      completedWorkout = CompletedWorkout(
        id: workoutId,
        date: completedWorkout.date,
        exercises: completedWorkout.exercises,
        durationInSeconds: completedWorkout.durationInSeconds,
        name: completedWorkout.name,
      );

      await dbHelper.checkAndUpdatePersonalBests(workoutId);

      if (completedCheckIn != null) {
        final linkedCheckIn = completedCheckIn.copyWith(workoutId: workoutId);
        if (mesocycleProvider != null) {
          advancedMesocycleWeek = await mesocycleProvider
              .recordCompletedSessionCheckIn(linkedCheckIn);
        } else {
          await dbHelper.insertWorkoutCheckIn(linkedCheckIn);
        }
      }

      if (_userPreferences.healthConnectEnabled &&
          _userPreferences.healthConnectAutoSync) {
        await HealthConnectService.instance
            .writeWorkoutSession(completedWorkout);
      }

      // Verify the save by retrieving the workout
    } catch (e) {
      if (kDebugMode) {
        print("Error saving workout: $e");
      }
    }
    await historyProvider.loadTemplates();
    await historyProvider.addCompletedWorkout(completedWorkout);
    notifyListeners();
    cancelWorkout();

    if (context.mounted) {
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (AppleHealthShortcutService.isAppleShortcutPlatform &&
          _userPreferences.appleHealthShortcutEnabled) {
        messenger?.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              advancedMesocycleWeek
                  ? 'Workout saved & mesocycle advanced to next week!'
                  : 'Workout saved!',
            ),
            action: SnackBarAction(
              label: 'Log to Apple Health',
              onPressed: () {
                AppleHealthShortcutService.instance
                    .logWorkout(completedWorkout);
              },
            ),
          ),
        );
      } else if (advancedMesocycleWeek) {
        final nextWeekLabel =
            mesocycleProvider?.activeMesocycle?.weekLabel ?? 'the next week';
        messenger?.showSnackBar(
          SnackBar(
            content: Text('Week complete! Advanced to $nextWeekLabel.'),
          ),
        );
      }
    }
  }

  Future<String?> _showTemplateNameDialog(BuildContext context) async {
    final TextEditingController textController = TextEditingController();

    return await showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Name Your Template'),
        content: TextField(
          controller: textController,
          decoration: const InputDecoration(
            hintText: 'Enter template name',
          ),
          autofocus: true,
        ),
        actions: [
          TextButton(
            child: const Text('Cancel'),
            onPressed: () => Navigator.pop(context),
          ),
          TextButton(
            child: const Text('Save'),
            onPressed: () {
              final String templateName = textController.text.trim();
              Navigator.pop(context,
                  templateName.isNotEmpty ? templateName : 'Untitled Template');
            },
          ),
        ],
      ),
    );
  }

  Future<bool> _showIncompleteSetDialog(BuildContext context) async {
    return await showDialog(
          context: context,
          builder: (BuildContext context) => AlertDialog(
            title: const Text("Incomplete Sets"),
            content: const Text(
                'You have some incomplete sets or set with zero reps, would you like to remove these sets before saving the workout?'),
            actions: [
              TextButton(
                child: const Text('Keep all sets'),
                onPressed: () => Navigator.of(context).pop(false),
              ),
              FilledButton(
                child: const Text('Remove incomplete sets'),
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ],
          ),
        ) ??
        false;
  }

  void cancelWorkout() {
    // end workout without saving anything, can't think of a better name tbh
    _isWorkoutActive = false;
    _exercises.clear();
    _workoutStartTime = null;
    _activeMesocycle = null;
    _activeMesocycleSlot = null;
    _pendingPreCheckIn = null;
    _activeWorkoutName = null;
    notifyListeners();
  }

  void addExercise(String exerciseName, BuildContext context) async {
    final dbHelper = DatabaseHelper.instance;
    final lastSets = await dbHelper.getLastCompletedSets(exerciseName);

    // final weightUnit = UserPreferences().weightUnit;

    final exercise = OverlayExercise(name: exerciseName);
    if (lastSets.isEmpty) {
      exercise.addSet(0, 0, const PreviousSetData('0', '0'));
    } else {
      for (var set in lastSets) {
        // Weight values should be getting saved in db as grams, however conversion now happens
        // in other parts of the code. So leave this as is, don't touch.
        exercise.addSet(
          set.weight,
          set.reps,
          PreviousSetData(
            set.weight.toStringAsFixed(1),
            set.reps.toString(),
          ),
        );
      }
    }
    _exercises.add(exercise);
    notifyListeners();
  }

  void removeExercise(int index) {
    if (index < _exercises.length) {
      _exercises.removeAt(index);
      notifyListeners();
    }
  }

  Future<void> swapExercise(int exerciseIndex, String newExerciseName, BuildContext context) async {
    if (exerciseIndex >= _exercises.length) return;

    final currentExercise = _exercises[exerciseIndex];

    // No-op if the user picked the same exercise
    if (currentExercise.name == newExerciseName) return;

    // Fetch last-performed sets for the new exercise to use as previous-data hints
    final dbHelper = DatabaseHelper.instance;
    final lastSets = await dbHelper.getLastCompletedSets(newExerciseName);

    // Build the replacement exercise with the same name but carry over the user's
    // already-entered weight/reps/isCompleted values from the current sets.
    final newExercise = OverlayExercise(name: newExerciseName);
    for (int i = 0; i < currentExercise.sets.length; i++) {
      final existingSet = currentExercise.sets[i];

      // Use the new exercise's previous data for this slot if available,
      // otherwise fall back to '0'/'0'.
      final PreviousSetData previousData;
      if (i < lastSets.length) {
        previousData = PreviousSetData(
          lastSets[i].weight.toStringAsFixed(1),
          lastSets[i].reps.toString(),
        );
      } else {
        previousData = const PreviousSetData('0', '0');
      }

      newExercise.sets.add(ExerciseSet(
        weight: existingSet.weight,
        reps: existingSet.reps,
        isCompleted: existingSet.isCompleted,
        previousData: previousData,
      ));
    }

    _exercises[exerciseIndex] = newExercise;
    notifyListeners();
  }

  void removeSet(int exerciseIndex, int setIndex) {
    if (exerciseIndex < _exercises.length &&
        setIndex < _exercises[exerciseIndex].sets.length) {
      _exercises[exerciseIndex].sets.removeAt(setIndex);
      notifyListeners();
    }
  }

  void addSet(int exerciseIndex, double weight, int reps, {int? rpe}) {
    if (exerciseIndex < _exercises.length) {
      _exercises[exerciseIndex].addSet(
        weight,
        reps,
        PreviousSetData(weight.toString(), reps.toString()),
        rpe: rpe,
      );
      notifyListeners();
    }
  }

  void updateSetWithoutNotify(int exerciseIndex, int setIndex, double weight,
      int reps, bool isCompleted, {int? rpe}) {
    if (exerciseIndex < _exercises.length &&
        setIndex < _exercises[exerciseIndex].sets.length) {
      final set = _exercises[exerciseIndex].sets[setIndex];
      set.weight = weight;
      set.reps = reps;
      set.isCompleted = isCompleted;
      if (rpe != null || set.rpe != null) {
        set.rpe = rpe;
      }
    }
  }

  void updateSet(int exerciseIndex, int setIndex, double weight, int reps,
      bool isCompleted, {int? rpe}) {
    updateSetWithoutNotify(exerciseIndex, setIndex, weight, reps, isCompleted,
        rpe: rpe);
    notifyListeners();
  }

  void startWorkoutFromTemplate(WorkoutTemplate template) {
    startWorkout();
    _activeWorkoutName = template.name;
    for (var ex in template.exercises) {
      final overlayEx = OverlayExercise(name: ex.name);
      if (ex.sets.isEmpty) {
        overlayEx.addSet(0, 0, const PreviousSetData('0', '0'));
      } else {
        for (var s in ex.sets) {
          // Keep raw grams in PreviousSetData to match addExercise/swapExercise;
          // SetTrackingWidget converts from grams to the active display unit.
          overlayEx.addSet(
            s.weight,
            s.reps,
            PreviousSetData(
              s.weight.toStringAsFixed(1),
              s.reps.toString(),
            ),
            rpe: s.rpe,
          );
        }
      }
      _exercises.add(overlayEx);
    }
    notifyListeners();
  }

  /// Starts an autoregulated mesocycle workout populated with targets computed
  /// by [PeriodizationEngine.buildWorkoutPlan].
  void startMesocycleWorkout({
    required Mesocycle mesocycle,
    required MesocycleSlot slot,
    required List<AutofilledExercisePlan> plans,
    WorkoutCheckIn? preCheckIn,
  }) {
    _exercises.clear();
    startWorkout();
    _activeMesocycle = mesocycle;
    _activeMesocycleSlot = slot;
    _pendingPreCheckIn = preCheckIn;
    _activeWorkoutName = '${slot.label} • ${mesocycle.weekLabel}';

    for (final plan in plans) {
      final overlayEx = OverlayExercise(
        name: plan.exerciseName,
        targetRationale: plan.rationale,
        targetRpe: plan.targetRpe,
      );
      if (plan.sets.isEmpty) {
        overlayEx.addSet(0, 0, const PreviousSetData('0', '0'),
            rpe: plan.targetRpe);
      } else {
        for (final s in plan.sets) {
          overlayEx.addSet(
            s.weightGrams,
            s.reps,
            PreviousSetData(
              s.previousWeightGrams.toStringAsFixed(1),
              s.previousReps.toString(),
            ),
            rpe: s.targetRpe,
          );
        }
      }
      _exercises.add(overlayEx);
    }
    notifyListeners();
  }

  ExerciseSet getSet(int exerciseIndex, int setIndex) {
    return _exercises[exerciseIndex].sets[setIndex];
  }
}

class OverlayExercise {
  final String name;
  final List<ExerciseSet> sets;
  final String? targetRationale;
  final int? targetRpe;

  OverlayExercise({
    required this.name,
    this.targetRationale,
    this.targetRpe,
  }) : sets = [];

  void addSet(double weight, int reps, PreviousSetData previousData, {int? rpe}) {
    sets.add(
      ExerciseSet(
        weight: weight,
        reps: reps,
        rpe: rpe,
        isCompleted: false,
        previousData: previousData,
      ),
    );
  }
}

class ExerciseSet {
  double weight;
  int reps;
  int? rpe;
  bool isCompleted;
  final PreviousSetData previousData;

  ExerciseSet({
    required this.weight,
    required this.reps,
    this.rpe,
    required this.isCompleted,
    required this.previousData,
  });

  PreviousSetData get previousSetData => previousData;
}
