// Screen 3: profile setup / edit — courses, weekly availability, contact
// preference (F1). Availability is private; only free/busy is public.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/repo.dart';
import '../logic/logic.dart';
import '../main.dart';
import '../planner/planner.dart';

const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _parts = [
  ('Morning', 9 * 60, 12 * 60),
  ('Afternoon', 14 * 60, 18 * 60),
  ('Evening', 18 * 60, 22 * 60),
];

class ProfileScreen extends ConsumerStatefulWidget {
  final bool firstRun;
  const ProfileScreen({super.key, this.firstRun = false});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _courses = TextEditingController();
  String _contact = 'In-app chat';
  // [day 0..6][part 0..2]
  final _grid = List.generate(7, (_) => List.filled(3, false));
  bool _loaded = false;
  bool _saving = false;
  String? _gridError;

  void _load(Map<String, dynamic>? me) {
    if (me == null && _name.text.isEmpty) {
      // First run (e.g. Google sign-in): suggest the account's display name.
      _name.text = FirebaseAuth.instance.currentUser?.displayName ?? '';
    }
    if (_loaded || me == null) return;
    _loaded = true;
    _name.text = (me['name'] as String?) ??
        FirebaseAuth.instance.currentUser?.displayName ??
        '';
    _courses.text = ((me['courses'] as List?) ?? []).join(', ');
    _contact = (me['contactPrefs'] as String?) ?? _contact;
    for (final b in blocksFrom(me['availability'])) {
      final p = _parts.indexWhere((x) => x.$2 == b.startMin && x.$3 == b.endMin);
      if (p >= 0) _grid[b.weekday - 1][p] = true;
    }
  }

  Future<void> _save() async {
    final anySlot = _grid.any((d) => d.any((x) => x));
    setState(() => _gridError = anySlot ? null : 'Pick at least one free block');
    if (!_form.currentState!.validate() || !anySlot) return;
    setState(() => _saving = true);
    try {
      final blocks = <WeeklyBlock>[];
      for (var d = 0; d < 7; d++) {
        for (var p = 0; p < 3; p++) {
          if (_grid[d][p]) blocks.add(WeeklyBlock(d + 1, _parts[p].$2, _parts[p].$3));
        }
      }
      await saveProfile(
        name: _name.text.trim(),
        courses: parseCourses(_courses.text),
        availability: blocks,
        contactPref: _contact,
      );
      if (mounted && !widget.firstRun) showInfo(context, 'Profile saved');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    _load(ref.watch(meProvider).value);
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.firstRun ? 'Set up your profile' : 'Profile'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
          ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(FirebaseAuth.instance.currentUser?.email ?? '',
                style: t.textTheme.bodySmall),
            const SizedBox(height: 12),
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'Display name', border: OutlineInputBorder()),
              validator: validateName,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _courses,
              decoration: const InputDecoration(
                  labelText: 'Courses (comma separated)',
                  hintText: 'CSC 4360, MATH 2215',
                  border: OutlineInputBorder()),
              validator: validateCourses,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _contact,
              decoration: const InputDecoration(
                  labelText: 'Contact preference', border: OutlineInputBorder()),
              items: const ['In-app chat', 'Email', 'Push notifications only']
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => _contact = v!),
            ),
            const SizedBox(height: 20),
            Text('Weekly free time', style: t.textTheme.titleMedium),
            Text('Private. Group members only see whether you are free, never why.',
                style: t.textTheme.bodySmall),
            const SizedBox(height: 8),
            Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              columnWidths: const {0: FixedColumnWidth(44)},
              children: [
                TableRow(children: [
                  const SizedBox(),
                  for (final p in _parts)
                    Center(child: Text(p.$1, style: t.textTheme.labelSmall)),
                ]),
                for (var d = 0; d < 7; d++)
                  TableRow(children: [
                    Text(_dayNames[d]),
                    for (var p = 0; p < 3; p++)
                      Padding(
                        padding: const EdgeInsets.all(2),
                        child: FilterChip(
                          label: Text(
                              '${_parts[p].$2 ~/ 60}–${_parts[p].$3 ~/ 60}',
                              style: const TextStyle(fontSize: 11)),
                          selected: _grid[d][p],
                          showCheckmark: false,
                          onSelected: (v) => setState(() => _grid[d][p] = v),
                        ),
                      ),
                  ]),
              ],
            ),
            if (_gridError != null)
              Text(_gridError!, style: TextStyle(color: t.colorScheme.error)),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(widget.firstRun ? 'Continue' : 'Save profile'),
            ),
            if (!widget.firstRun) ...[
              const Divider(height: 40),
              Text('Demo data', style: t.textTheme.titleSmall),
              const Text(
                  'Rooms are synthetic. Occupancy comes from check-ins in this app, not campus sensors.'),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('Developer tools'),
                children: [
                  ListTile(
                    leading: const Icon(Icons.bug_report_outlined),
                    title: const Text('Force test crash'),
                    subtitle: const Text('Sends a crash report to Firebase Crashlytics'),
                    onTap: () => FirebaseCrashlytics.instance.crash(),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
