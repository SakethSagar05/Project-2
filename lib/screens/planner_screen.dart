// Screen 11: Study planner (Featured AI Logic, F7). Runs fully on device.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/config.dart';
import '../data/repo.dart';
import '../logic/logic.dart';
import '../main.dart';
import '../planner/planner.dart';

class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  bool _showAi = true;
  double _cap = 6;
  List<BusyItem> _busy = [];
  PlanResult? _ai;
  PlanResult? _base;
  String? _error;
  List<PlanTask>? _lastTasks;
  List<WeeklyBlock>? _lastAvailability;

  @override
  void initState() {
    super.initState();
    _loadBusy();
    configVersion.addListener(_onConfig);
  }

  @override
  void dispose() {
    configVersion.removeListener(_onConfig);
    super.dispose();
  }

  // Remote Config planner_enabled flips live: regenerate with the new mode.
  void _onConfig() {
    if (!mounted) return;
    if (_lastTasks != null) {
      _generate(_lastTasks!, _lastAvailability!);
    } else {
      setState(() {});
    }
  }

  Future<void> _loadBusy() async {
    try {
      final b = await myAcceptedSessions();
      if (mounted) setState(() => _busy = b);
    } catch (_) {}
  }

  void _generate(List<PlanTask> tasks, List<WeeklyBlock> availability, {bool save = false}) {
    final input = PlannerInput(
      now: DateTime.now(),
      tasks: tasks,
      availability: availability,
      busy: _busy.map((b) => TimeRange(b.start, b.end, label: b.label)).toList(),
      maxHoursPerDay: _cap,
    );
    _lastTasks = tasks;
    _lastAvailability = availability;
    setState(() {
      _base = planDeadlineFirst(input);
      if (!plannerEnabled) {
        // Remote Config kill switch: fall back to the non-AI baseline.
        _ai = null;
        _showAi = false;
        _error = 'AI planner is turned off (Remote Config planner_enabled = false). '
            'Showing the deadline-first list.';
        return;
      }
      try {
        _ai = planSmart(input);
        _error = null;
      } catch (e) {
        // Fallback: if the planner fails, show deadline-first instead.
        _ai = null;
        _error = 'Planner error, so showing deadline-first instead: $e';
      }
    });
    final toSave = _ai ?? _base;
    if (save && toSave != null) savePlan(toSave).catchError((_) {});
  }

  Future<void> _addTask(List<String> courses) async {
    final title = TextEditingController();
    final hours = TextEditingController();
    String course = courses.isNotEmpty ? courses.first : 'General';
    int priority = 2;
    DateTime deadline = DateTime.now().add(const Duration(days: 3));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Add task'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(controller: title, decoration: const InputDecoration(labelText: 'Title')),
              DropdownButtonFormField<String>(
                initialValue: course,
                decoration: const InputDecoration(labelText: 'Course'),
                items: {...courses, 'General'}
                    .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                    .toList(),
                onChanged: (v) => set(() => course = v!),
              ),
              TextField(
                controller: hours,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Estimated hours', helperText: 'Leave blank if unsure (2 h default)'),
              ),
              DropdownButtonFormField<int>(
                initialValue: priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: const [
                  DropdownMenuItem(value: 1, child: Text('1 · High')),
                  DropdownMenuItem(value: 2, child: Text('2 · Medium')),
                  DropdownMenuItem(value: 3, child: Text('3 · Low')),
                ],
                onChanged: (v) => set(() => priority = v!),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Due ${DateFormat('EEE MMM d, h:mm a').format(deadline)}'),
                trailing: const Icon(Icons.edit_calendar),
                onTap: () async {
                  final d = await showDatePicker(
                      context: c,
                      initialDate: deadline,
                      firstDate: DateTime.now().subtract(const Duration(days: 7)),
                      lastDate: DateTime.now().add(const Duration(days: 90)));
                  if (d != null) set(() => deadline = DateTime(d.year, d.month, d.day, 23, 59));
                },
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      final h = hours.text.trim().isEmpty ? null : double.tryParse(hours.text.trim());
      if (hours.text.trim().isNotEmpty && h == null) throw AppException('Hours must be a number');
      await addTask(title.text, course, deadline, h, priority);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider).value ?? {};
    final courses = List<String>.from(me['courses'] ?? []);
    final availability = blocksFrom(me['availability']);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: tasksCol.orderBy('deadline').snapshots(),
      builder: (context, snap) {
        final tasks = (snap.data?.docs ?? [])
            .map((d) => PlanTask(
                  id: d.id,
                  title: d['title'] as String,
                  course: d['courseCode'] as String,
                  deadline: ts(d['deadline'])!,
                  estHours: (d['estHours'] as num?)?.toDouble(),
                  priority: (d['priority'] as num?)?.toInt() ?? 2,
                ))
            .toList();
        final shown = _showAi ? (_ai ?? _base) : _base;
        return Scaffold(
          appBar: AppBar(title: const Text('Study planner')),
          floatingActionButton: FloatingActionButton(
            tooltip: 'Add task',
            onPressed: () => _addTask(courses),
            child: const Icon(Icons.add_task),
          ),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
            // ---- tasks, grouped by course (C2)
            Text('Tasks (${tasks.length})', style: Theme.of(context).textTheme.titleMedium),
            if (tasks.isEmpty)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Add tasks with deadlines and hour estimates, then generate a plan.'),
              ),
            for (final c in {for (final t in tasks) t.course})
              ExpansionTile(
                title: Text(c),
                initiallyExpanded: true,
                children: [
                  for (final t in tasks.where((t) => t.course == c))
                    Dismissible(
                      key: ValueKey(t.id),
                      onDismissed: (_) => tasksCol.doc(t.id).delete(),
                      child: ListTile(
                        dense: true,
                        title: Text(t.title),
                        subtitle: Text(
                            'Due ${DateFormat('EEE MMM d').format(t.deadline)} · '
                            '${t.isEstimated ? 'no estimate (2 h default)' : '${t.hours} h'} · P${t.priority}'),
                      ),
                    ),
                ],
              ),
            const Divider(),
            // ---- live variation
            Row(children: [
              const Text('Max hours/day'),
              Expanded(
                child: Slider(
                  value: _cap,
                  min: 1,
                  max: 10,
                  divisions: 18,
                  label: _cap.toStringAsFixed(1),
                  onChanged: (v) => setState(() => _cap = v),
                  onChangeEnd: (_) {
                    if (_ai != null || _base != null) _generate(tasks, availability);
                  },
                ),
              ),
              Text('${_cap.toStringAsFixed(1)} h'),
            ]),
            Text('${availability.length} weekly free blocks · ${_busy.length} accepted group sessions treated as busy',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            FilledButton.icon(
              icon: const Icon(Icons.auto_awesome),
              label: Text(_ai == null && _base == null ? 'Generate plan' : 'Regenerate'),
              onPressed: tasks.isEmpty
                  ? null
                  : () async {
                      await _loadBusy();
                      _generate(tasks, availability, save: true);
                    },
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            if (shown != null) ...[
              const SizedBox(height: 12),
              if (_ai != null)
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('AI plan')),
                    ButtonSegment(value: false, label: Text('Deadline-first')),
                  ],
                  selected: {_showAi},
                  onSelectionChanged: (s) => setState(() => _showAi = s.first),
                ),
              const SizedBox(height: 12),
              _MetricsCard(ai: _ai, base: _base!),
              for (final u in shown.unscheduled)
                Card(
                  color: Colors.amber.shade50,
                  child: ListTile(
                    leading: const Icon(Icons.warning_amber, color: Colors.orange),
                    title: Text('Unscheduled: ${u.task.title}'),
                    subtitle: Text('${u.reason}.\n${u.suggestion}.'),
                    isThreeLine: true,
                  ),
                ),
              const SizedBox(height: 8),
              ..._dayGroups(shown),
            ],
          ]),
        );
      },
    );
  }

  List<Widget> _dayGroups(PlanResult r) {
    final out = <Widget>[];
    String? last;
    for (final b in r.blocks) {
      final day = DateFormat('EEEE MMM d').format(b.start);
      if (day != last) {
        final load = r.metrics.dailyHours[DateTime(b.start.year, b.start.month, b.start.day)] ?? 0;
        out.add(Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text('$day · ${load.toStringAsFixed(1)} h',
              style: const TextStyle(fontWeight: FontWeight.bold)),
        ));
        last = day;
      }
      out.add(Card(
        child: ListTile(
          dense: true,
          title: Text('${DateFormat('h:mm a').format(b.start)}–${DateFormat('h:mm a').format(b.end)} · ${b.task.course} · ${b.task.title}'),
          subtitle: Text(b.reason),
          trailing: b.estimated ? const Chip(label: Text('estimated')) : null,
        ),
      ));
    }
    if (r.blocks.isEmpty) out.add(const Text('No blocks could be placed.'));
    return out;
  }
}

class _MetricsCard extends StatelessWidget {
  final PlanResult? ai;
  final PlanResult base;
  const _MetricsCard({required this.ai, required this.base});

  @override
  Widget build(BuildContext context) {
    TableRow row(String name, String Function(PlanMetrics) f) => TableRow(children: [
          Padding(padding: const EdgeInsets.all(4), child: Text(name)),
          Padding(padding: const EdgeInsets.all(4), child: Text(ai == null ? '—' : f(ai!.metrics))),
          Padding(padding: const EdgeInsets.all(4), child: Text(f(base.metrics))),
        ]);
    return Card(
      color: Colors.grey.shade100,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Metrics vs deadline-first', style: TextStyle(fontWeight: FontWeight.bold)),
          Table(children: [
            const TableRow(children: [
              Text(''),
              Text('AI plan', style: TextStyle(fontWeight: FontWeight.bold)),
              Text('Deadline-first', style: TextStyle(fontWeight: FontWeight.bold)),
            ]),
            row('Conflicts', (m) => '${m.conflicts}'),
            row('Deadline misses', (m) => '${m.deadlineMisses}'),
            row('Balance (std h)', (m) => m.balanceStdDev.toStringAsFixed(2)),
            row('Uncovered (h)', (m) => m.uncoveredHours.toStringAsFixed(1)),
          ]),
          const Text('Lower is better for all four. Hours are your estimates.',
              style: TextStyle(fontSize: 11, color: Colors.grey)),
        ]),
      ),
    );
  }
}
