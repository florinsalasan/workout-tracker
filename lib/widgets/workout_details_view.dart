import 'package:flutter/material.dart';
import 'package:workout_tracker/models/periodization_models.dart';
import 'package:workout_tracker/models/workout_model.dart';
import 'package:workout_tracker/providers/user_preferences_provider.dart';
import 'package:workout_tracker/services/apple_health_shortcut_service.dart';
import 'package:workout_tracker/services/db_helpers.dart';
import 'package:workout_tracker/services/mass_unit_conversions.dart';
import '../screens/workout_edit_screen.dart';
import '../services/date_time_utils.dart';

class WorkoutDetailsView extends StatefulWidget {
  final CompletedWorkout workout;

  const WorkoutDetailsView({super.key, required this.workout});

  @override
  State<WorkoutDetailsView> createState() => _WorkoutDetailsViewState();
}

class _WorkoutDetailsViewState extends State<WorkoutDetailsView> {
  late CompletedWorkout _workout;
  WorkoutCheckIn? _checkIn;

  @override
  void initState() {
    super.initState();
    _workout = widget.workout;
    _loadCheckIn();
  }

  Future<void> _loadCheckIn() async {
    if (_workout.id == null) return;
    final ci =
        await DatabaseHelper.instance.getWorkoutCheckInForWorkout(_workout.id!);
    if (mounted) {
      setState(() => _checkIn = ci);
    }
  }

  Future<void> _logToAppleHealthShortcut() async {
    final launched =
        await AppleHealthShortcutService.instance.logWorkout(_workout);
    if (!mounted) return;
    if (!launched) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Could not open Apple Shortcuts. Make sure your shortcut is set up in Profile → Apple Health (Shortcuts).',
          ),
        ),
      );
    }
  }

  Future<void> _openEdit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => WorkoutEditScreen(workout: _workout),
      ),
    );
    // If the edit was saved, reload the workout from DB so the view reflects
    // the changes without needing to pop and re-open.
    // Use getAllCompletedWorkouts (same path as the history list) so weights
    // come back as raw grams — getCompletedWorkout pre-converts to display
    // units which would cause a double-conversion in _buildSetItem.
    if (saved == true && mounted) {
      final all = await DatabaseHelper.instance.getAllCompletedWorkouts();
      final updated = all.where((w) => w.id == _workout.id).firstOrNull;
      if (updated != null && mounted) {
        setState(() => _workout = updated);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Workout Details'),
        actions: [
          if (AppleHealthShortcutService.isAppleShortcutPlatform)
            IconButton(
              icon: const Icon(Icons.favorite_border),
              tooltip: 'Log to Apple Health (Shortcuts)',
              onPressed: _logToAppleHealthShortcut,
            ),
          IconButton(
            icon: const Icon(Icons.edit),
            tooltip: 'Edit workout',
            onPressed: _openEdit,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildHeader(context),
            if (_checkIn != null &&
                (_checkIn!.hasPreData || _checkIn!.hasPostData)) ...[
              const SizedBox(height: 16),
              _buildCheckInCard(context, _checkIn!),
            ],
            const SizedBox(height: 24),
            _buildExerciseList(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          formatDate(_workout),
          style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Duration: ${formatDuration(_workout.durationInSeconds)}',
          style: TextStyle(
            fontSize: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _buildCheckInCard(BuildContext context, WorkoutCheckIn checkIn) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome,
                    size: 18, color: theme.colorScheme.secondary),
                const SizedBox(width: 8),
                Text(
                  'Recovery & Session Check-In',
                  style: theme.textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                if (checkIn.weekNumber != null) ...[
                  const Spacer(),
                  Text(
                    checkIn.isDeload
                        ? 'W${checkIn.weekNumber} • Deload'
                        : 'Week ${checkIn.weekNumber}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (checkIn.preReadiness != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Readiness: ${WorkoutCheckIn.readinessLabel(checkIn.preReadiness!)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (checkIn.postSessionRpe != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Session RPE: ${checkIn.postSessionRpe}/10',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                if (checkIn.postFatigue != null)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      'Fatigue: ${WorkoutCheckIn.fatigueLabel(checkIn.postFatigue!)}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
            if (checkIn.preMuscleSoreness.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Pre-workout soreness: ${checkIn.preMuscleSoreness.entries.map((e) => '${e.key} (${WorkoutCheckIn.sorenessLabel(e.value)})').join(', ')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (checkIn.postMuscleFeedback.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                'Post-workout feedback: ${checkIn.postMuscleFeedback.entries.map((e) => '${e.key}: ${MuscleFeedback.workloadLabel(e.value.workload)}${e.value.jointPain ? ' (joint pain)' : ''}').join(', ')}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExerciseList(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          "Exercises",
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        ..._workout.exercises
            .map((exercise) => _buildExerciseItem(context, exercise))
      ],
    );
  }

  Widget _buildExerciseItem(BuildContext context, CompletedExercise exercise) {
    // Replaced the BoxDecoration container with a Material Card
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: Theme.of(context).dividerColor),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              exercise.name,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 8),
            if (exercise.sets.isEmpty)
              Text(
                'No sets recorded',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontStyle: FontStyle.italic,
                ),
              )
            else
              ...exercise.sets.map((set) => _buildSetItem(set)),
          ],
        ),
      ),
    );
  }

  Widget _buildSetItem(CompletedSet set) {
    final weightUnit = UserPreferences().weightUnit;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Icon(
            Icons.check_circle, // Swapped Cupertino check for Material check
            size: 16,
            color: Colors.green, // Standard Material green
          ),
          const SizedBox(width: 8),
          Text(
              '${WeightConverter.convertFromGrams(set.weight.round(), weightUnit).toStringAsFixed(1)} $weightUnit x ${set.reps} reps'),
        ],
      ),
    );
  }
}
