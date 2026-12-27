import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/periodization_models.dart';
import '../models/workout_template_model.dart';
import '../providers/history_provider.dart';
import '../providers/mesocycle_provider.dart';
import '../services/db_helpers.dart';
import 'template_edit_screen.dart';

class MesocycleSetupScreen extends StatefulWidget {
  final Mesocycle? existingMesocycle;

  const MesocycleSetupScreen({super.key, this.existingMesocycle});

  @override
  State<MesocycleSetupScreen> createState() => _MesocycleSetupScreenState();
}

class _DraftSlot {
  final int? id;
  final TextEditingController labelController;
  int? dayOfWeek;
  int? templateId;

  _DraftSlot({
    this.id,
    required String label,
    this.dayOfWeek,
    this.templateId,
  }) : labelController = TextEditingController(text: label);

  void dispose() {
    labelController.dispose();
  }
}

class _MesocycleSetupScreenState extends State<MesocycleSetupScreen> {
  late TextEditingController _nameController;
  late NutritionPhase _nutritionPhase;
  late int _accumulationWeeks;
  late bool _includeDeload;
  final List<_DraftSlot> _slots = [];
  List<WorkoutTemplate> _templates = [];
  bool _isLoadingTemplates = true;
  bool _isSaving = false;

  bool get _isEditing => widget.existingMesocycle != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingMesocycle;
    _nameController = TextEditingController(
      text: existing?.name ?? 'Cut Meso 1',
    );
    _nutritionPhase = existing?.nutritionPhase ?? NutritionPhase.deficit;
    _accumulationWeeks = existing?.accumulationWeeks ?? 4;
    _includeDeload = existing?.includeDeload ?? true;

    if (existing != null) {
      for (final slot in existing.slots) {
        _slots.add(
          _DraftSlot(
            id: slot.id,
            label: slot.label,
            dayOfWeek: slot.dayOfWeek,
            templateId: slot.templateId,
          ),
        );
      }
    }

    _loadTemplates();
  }

  @override
  void dispose() {
    _nameController.dispose();
    for (final s in _slots) {
      s.dispose();
    }
    super.dispose();
  }

  Future<void> _loadTemplates() async {
    final templates = await DatabaseHelper.instance.getAllTemplates();
    if (!mounted) return;
    setState(() {
      _templates = templates;
      _isLoadingTemplates = false;
      if (!_isEditing && _slots.isEmpty) {
        _applyPresetThreeDaySplit();
      } else {
        // Ensure every slot references a valid template id if templates changed
        final validIds = _templates.map((t) => t.id).whereType<int>().toSet();
        for (final slot in _slots) {
          if (slot.templateId != null && !validIds.contains(slot.templateId)) {
            slot.templateId =
                _templates.isNotEmpty ? _templates.first.id : null;
          }
        }
      }
    });
  }

  int? _findBestTemplateId(List<String> keywords, int fallbackIndex) {
    if (_templates.isEmpty) return null;
    for (final kw in keywords) {
      for (final t in _templates) {
        if (t.name.toLowerCase().contains(kw)) {
          return t.id;
        }
      }
    }
    return _templates[fallbackIndex % _templates.length].id;
  }

  void _applyPresetThreeDaySplit() {
    for (final s in _slots) {
      s.dispose();
    }
    _slots.clear();
    _slots.addAll([
      _DraftSlot(
        label: 'Upper',
        dayOfWeek: 1, // Mon
        templateId: _findBestTemplateId(['upper', 'push', 'chest'], 0),
      ),
      _DraftSlot(
        label: 'Lower',
        dayOfWeek: 3, // Wed
        templateId: _findBestTemplateId(['lower', 'leg', 'squat'], 1),
      ),
      _DraftSlot(
        label: 'Full Body',
        dayOfWeek: 5, // Fri
        templateId: _findBestTemplateId(['full', 'total'], 2),
      ),
    ]);
  }

  void _addSlot() {
    setState(() {
      final usedDays = _slots.map((s) => s.dayOfWeek).whereType<int>().toSet();
      int? suggestedDay;
      for (int d = 1; d <= 7; d++) {
        if (!usedDays.contains(d)) {
          suggestedDay = d;
          break;
        }
      }
      _slots.add(
        _DraftSlot(
          label: 'Day ${_slots.length + 1}',
          dayOfWeek: suggestedDay,
          templateId: _templates.isNotEmpty ? _templates.first.id : null,
        ),
      );
    });
  }

  void _removeSlot(int index) {
    setState(() {
      _slots[index].dispose();
      _slots.removeAt(index);
    });
  }

  Future<void> _createTemplateInline({int? assignToSlotIndex}) async {
    final beforeIds = _templates.map((t) => t.id).whereType<int>().toSet();
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const TemplateEditScreen()),
    );
    if (!mounted) return;
    await context.read<HistoryProvider>().loadTemplates();
    final updated = await DatabaseHelper.instance.getAllTemplates();
    if (!mounted) return;
    setState(() {
      _templates = updated;
      if (assignToSlotIndex != null && assignToSlotIndex < _slots.length) {
        final newlyCreated = updated
            .where((t) => t.id != null && !beforeIds.contains(t.id))
            .toList();
        if (newlyCreated.isNotEmpty) {
          _slots[assignToSlotIndex].templateId = newlyCreated.last.id;
        }
      }
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a mesocycle name.')),
      );
      return;
    }
    if (_slots.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Add at least one workout day to your weekly plan.')),
      );
      return;
    }
    final missingTemplate = _slots.any((s) => s.templateId == null);
    if (missingTemplate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Assign a workout template to every scheduled day (or create one first).',
          ),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final mesoSlots = <MesocycleSlot>[];
      for (int i = 0; i < _slots.length; i++) {
        final draft = _slots[i];
        final label = draft.labelController.text.trim();
        mesoSlots.add(
          MesocycleSlot(
            id: draft.id,
            mesocycleId: widget.existingMesocycle?.id,
            slotOrder: i,
            dayOfWeek: draft.dayOfWeek,
            label: label.isNotEmpty ? label : 'Day ${i + 1}',
            templateId: draft.templateId!,
          ),
        );
      }

      final provider = context.read<MesocycleProvider>();
      if (_isEditing) {
        final updated = widget.existingMesocycle!.copyWith(
          name: name,
          nutritionPhase: _nutritionPhase,
          accumulationWeeks: _accumulationWeeks,
          includeDeload: _includeDeload,
          slots: mesoSlots,
        );
        await provider.updateMesocycle(updated, updateSlots: true);
      } else {
        final meso = Mesocycle(
          name: name,
          startDate: DateTime.now(),
          accumulationWeeks: _accumulationWeeks,
          includeDeload: _includeDeload,
          currentWeek: 1,
          nutritionPhase: _nutritionPhase,
          status: MesocycleStatus.active,
          slots: mesoSlots,
        );
        await provider.createMesocycle(meso);
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  String _phaseDescription(NutritionPhase phase) {
    switch (phase) {
      case NutritionPhase.deficit:
        return 'Conservative set additions & rep-first progression to protect recovery while cutting.';
      case NutritionPhase.maintenance:
        return 'Balanced volume progression and steady load/rep increases.';
      case NutritionPhase.surplus:
        return 'Standard RP volume ramp and earlier load jumps while energy & recovery are high.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit Mesocycle' : 'New Mesocycle'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _isSaving ? null : _save,
              child: Text(_isSaving ? 'Saving...' : 'Save'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: _isLoadingTemplates
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // 1. Name
                  TextField(
                    controller: _nameController,
                    decoration: const InputDecoration(
                      labelText: 'Mesocycle Name',
                      hintText: 'e.g. Cut Meso 1',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 2. Nutrition Phase
                  Text(
                    'Nutrition Phase',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<NutritionPhase>(
                    segments: const [
                      ButtonSegment(
                        value: NutritionPhase.deficit,
                        label: Text('Cut'),
                        icon: Icon(Icons.trending_down, size: 16),
                      ),
                      ButtonSegment(
                        value: NutritionPhase.maintenance,
                        label: Text('Maint.'),
                        icon: Icon(Icons.horizontal_rule, size: 16),
                      ),
                      ButtonSegment(
                        value: NutritionPhase.surplus,
                        label: Text('Bulk'),
                        icon: Icon(Icons.trending_up, size: 16),
                      ),
                    ],
                    selected: {_nutritionPhase},
                    onSelectionChanged: (selection) {
                      setState(() => _nutritionPhase = selection.first);
                    },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _phaseDescription(_nutritionPhase),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),

                  // 3. Mesocycle Length & Deload
                  Text(
                    'Mesocycle Length',
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Expanded(child: Text('Accumulation weeks')),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 3, label: Text('3')),
                          ButtonSegment(value: 4, label: Text('4')),
                          ButtonSegment(value: 5, label: Text('5')),
                          ButtonSegment(value: 6, label: Text('6')),
                        ],
                        selected: {_accumulationWeeks},
                        onSelectionChanged: (s) =>
                            setState(() => _accumulationWeeks = s.first),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Include Classic RP Deload Week'),
                    subtitle: Text(
                      _includeDeload
                          ? '$_accumulationWeeks weeks (3 → 0 RIR) + 1 deload week (~50% sets, 85% load)'
                          : '$_accumulationWeeks accumulation weeks without a scheduled deload',
                    ),
                    value: _includeDeload,
                    onChanged: (val) => setState(() => _includeDeload = val),
                  ),
                  const Divider(height: 32),

                  // 4. Weekly Schedule
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Weekly Schedule',
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      if (!_isEditing)
                        TextButton.icon(
                          onPressed: () =>
                              setState(_applyPresetThreeDaySplit),
                          icon: const Icon(Icons.auto_fix_high, size: 18),
                          label: const Text('3x U/L/Full'),
                        ),
                    ],
                  ),
                  Text(
                    'Weekdays are flexible hints — completing any slot checks it off for the week.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (_templates.isEmpty)
                    Card(
                      elevation: 0,
                      color: theme.colorScheme.surfaceContainerHighest,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'You need at least one workout template to assign to your weekly days.',
                              style: TextStyle(fontWeight: FontWeight.w500),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: () => _createTemplateInline(),
                              icon: const Icon(Icons.add),
                              label: const Text('Create First Template'),
                            ),
                          ],
                        ),
                      ),
                    ),

                  const SizedBox(height: 8),
                  ..._slots.asMap().entries.map((entry) {
                    final index = entry.key;
                    final slot = entry.value;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 12),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        side: BorderSide(color: theme.dividerColor),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 14,
                                  child: Text(
                                    '${index + 1}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  flex: 3,
                                  child: TextField(
                                    controller: slot.labelController,
                                    decoration: const InputDecoration(
                                      labelText: 'Day Label',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 2,
                                  child: DropdownButtonFormField<int?>(
                                    initialValue: slot.dayOfWeek,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Day',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: [
                                      const DropdownMenuItem<int?>(
                                        value: null,
                                        child: Text('Flex'),
                                      ),
                                      ...List.generate(
                                        7,
                                        (d) => DropdownMenuItem<int?>(
                                          value: d + 1,
                                          child: Text(
                                              MesocycleSlot.weekdayShortNames[d]),
                                        ),
                                      ),
                                    ],
                                    onChanged: (val) =>
                                        setState(() => slot.dayOfWeek = val),
                                  ),
                                ),
                                if (_slots.length > 1)
                                  IconButton(
                                    tooltip: 'Remove day',
                                    icon: const Icon(Icons.delete_outline),
                                    onPressed: () => _removeSlot(index),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: DropdownButtonFormField<int?>(
                                    initialValue: slot.templateId,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Workout Template',
                                      border: OutlineInputBorder(),
                                    ),
                                    items: _templates
                                        .map(
                                          (t) => DropdownMenuItem<int?>(
                                            value: t.id,
                                            child: Text(
                                              t.name,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (val) =>
                                        setState(() => slot.templateId = val),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                IconButton.outlined(
                                  tooltip: 'Create new template',
                                  onPressed: () => _createTemplateInline(
                                      assignToSlotIndex: index),
                                  icon: const Icon(Icons.add),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }),

                  OutlinedButton.icon(
                    onPressed: _slots.length >= 7 ? null : _addSlot,
                    icon: const Icon(Icons.add),
                    label: const Text('Add Training Day'),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
      ),
    );
  }
}
