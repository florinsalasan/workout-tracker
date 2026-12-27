import 'package:flutter/material.dart';
import '../models/periodization_models.dart';

/// Fast post-workout feedback sheet capturing session RPE, overall fatigue,
/// and per-muscle workload & joint-discomfort ratings.
///
/// Merges with [preCheckIn] (if any) and returns the completed [WorkoutCheckIn],
/// or `preCheckIn` unchanged if skipped.
Future<WorkoutCheckIn?> showPostWorkoutCheckInSheet({
  required BuildContext context,
  required WorkoutCheckIn baseCheckIn,
  required List<String> muscles,
  String? workoutTitle,
}) async {
  return await showModalBottomSheet<WorkoutCheckIn?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _PostWorkoutCheckInSheet(
      baseCheckIn: baseCheckIn,
      muscles: muscles,
      workoutTitle: workoutTitle,
    ),
  );
}

class _PostWorkoutCheckInSheet extends StatefulWidget {
  final WorkoutCheckIn baseCheckIn;
  final List<String> muscles;
  final String? workoutTitle;

  const _PostWorkoutCheckInSheet({
    required this.baseCheckIn,
    required this.muscles,
    this.workoutTitle,
  });

  @override
  State<_PostWorkoutCheckInSheet> createState() =>
      _PostWorkoutCheckInSheetState();
}

class _PostWorkoutCheckInSheetState extends State<_PostWorkoutCheckInSheet> {
  int _sessionRpe = 8;
  int _fatigue = 2; // Default: Normal
  late Map<String, MuscleFeedback> _muscleFeedback;

  @override
  void initState() {
    super.initState();
    _sessionRpe = widget.baseCheckIn.isDeload ? 6 : 8;
    _muscleFeedback = {
      for (final m in widget.muscles) m: const MuscleFeedback(workload: 2),
    };
  }

  void _save() {
    final updated = widget.baseCheckIn.copyWith(
      postSessionRpe: _sessionRpe,
      postFatigue: _fatigue,
      postMuscleFeedback: _muscleFeedback,
      createdAt: DateTime.now(),
    );
    Navigator.of(context).pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Post-Workout Check-In',
                style: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (widget.workoutTitle != null &&
                  widget.workoutTitle!.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  widget.workoutTitle!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 16),

              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    // 1. Session RPE
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Session RPE',
                          style: theme.textTheme.titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        Chip(
                          visualDensity: VisualDensity.compact,
                          label: Text(
                            'RPE $_sessionRpe / 10',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      value: _sessionRpe.toDouble(),
                      min: 1,
                      max: 10,
                      divisions: 9,
                      label: '$_sessionRpe',
                      onChanged: (v) =>
                          setState(() => _sessionRpe = v.round()),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('1 (Very Easy)',
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                        Text('7-8 (Hard)',
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                        Text('10 (Max)',
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant)),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // 2. Systemic Fatigue / Tiredness
                    Text(
                      'How tired / fatigued do you feel?',
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [1, 2, 3, 4].map((level) {
                        return ChoiceChip(
                          label: Text(WorkoutCheckIn.fatigueLabel(level)),
                          selected: _fatigue == level,
                          onSelected: (_) => setState(() => _fatigue = level),
                        );
                      }).toList(),
                    ),

                    // 3. Per-Muscle Workload & Joint Stress
                    if (widget.muscles.isNotEmpty) ...[
                      const SizedBox(height: 20),
                      Text(
                        'Muscle Workload & Joint Check',
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Defaults to "Just right" — only tap anything that stood out.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...widget.muscles.map((muscle) {
                        final fb = _muscleFeedback[muscle] ??
                            const MuscleFeedback(workload: 2);
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            side: BorderSide(color: theme.dividerColor),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      muscle,
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                              fontWeight: FontWeight.bold),
                                    ),
                                    FilterChip(
                                      visualDensity: VisualDensity.compact,
                                      avatar: Icon(
                                        Icons.healing,
                                        size: 16,
                                        color: fb.jointPain
                                            ? theme.colorScheme.error
                                            : null,
                                      ),
                                      label: const Text(
                                        'Joint pain',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                      selected: fb.jointPain,
                                      onSelected: (selected) {
                                        setState(() {
                                          _muscleFeedback[muscle] =
                                              fb.copyWith(jointPain: selected);
                                        });
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [1, 2, 3, 4].map((w) {
                                    return ChoiceChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        MuscleFeedback.workloadLabel(w),
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      selected: fb.workload == w,
                                      onSelected: (_) {
                                        setState(() {
                                          _muscleFeedback[muscle] =
                                              fb.copyWith(workload: w);
                                        });
                                      },
                                    );
                                  }).toList(),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context).pop(widget.baseCheckIn),
                    child: const Text('Skip'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _save,
                      icon: const Icon(Icons.check),
                      label: const Text('Save Feedback'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
