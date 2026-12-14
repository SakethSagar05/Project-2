// FocusNFlow — Featured AI Logic: Study Sequence Planner (F7, owner: Saketh).
//
// Pure Dart, no Flutter or Firebase imports, so it runs on device (private
// data never leaves the phone) and in plain unit tests.
//
// Two methods share the same inputs and the same metric code:
//   * planSmart()      constraint-based greedy scheduler + repair pass
//   * planDeadlineFirst()  non-AI baseline: sort by deadline, fill earliest slots
import 'dart:math' as math;

/// Time is discretised into 30-minute slots.
const int slotMinutes = 30;

/// Default estimate used when a task has no hour estimate.
const double defaultEstimateHours = 2.0;

/// Max chunk length (90 min = 3 slots); min chunk is 1 slot (30 min).
const int maxChunkSlots = 3;

class PlanTask {
  final String id;
  final String title;
  final String course;
  final DateTime deadline;
  final double? estHours; // null = missing estimate
  final int priority; // 1 = highest, 3 = lowest

  const PlanTask({
    required this.id,
    required this.title,
    required this.course,
    required this.deadline,
    required this.estHours,
    this.priority = 2,
  });

  bool get isEstimated => estHours == null || estHours! <= 0;
  double get hours => isEstimated ? defaultEstimateHours : estHours!;
}

/// A recurring weekly free block, e.g. Monday 09:00–12:00.
class WeeklyBlock {
  final int weekday; // DateTime.monday (1) .. DateTime.sunday (7)
  final int startMin; // minutes after midnight
  final int endMin;

  const WeeklyBlock(this.weekday, this.startMin, this.endMin);

  Map<String, dynamic> toMap() =>
      {'weekday': weekday, 'startMin': startMin, 'endMin': endMin};

  factory WeeklyBlock.fromMap(Map<String, dynamic> m) => WeeklyBlock(
      (m['weekday'] as num).toInt(),
      (m['startMin'] as num).toInt(),
      (m['endMin'] as num).toInt());
}

class TimeRange {
  final DateTime start;
  final DateTime end;
  final String label;

  const TimeRange(this.start, this.end, {this.label = ''});

  bool overlaps(TimeRange o) => start.isBefore(o.end) && o.start.isBefore(end);
  double get hours => end.difference(start).inMinutes / 60.0;
}

class PlannerInput {
  final DateTime now;
  final List<PlanTask> tasks;
  final List<WeeklyBlock> availability;
  final List<TimeRange> busy; // accepted group sessions
  final int horizonDays;
  final double maxHoursPerDay;

  const PlannerInput({
    required this.now,
    required this.tasks,
    required this.availability,
    this.busy = const [],
    this.horizonDays = 7,
    this.maxHoursPerDay = 6,
  });
}

class StudyBlock {
  final PlanTask task;
  final DateTime start;
  final DateTime end;
  final String reason;

  const StudyBlock(this.task, this.start, this.end, this.reason);

  double get hours => end.difference(start).inMinutes / 60.0;
  bool get estimated => task.isEstimated;
}

class UnscheduledTask {
  final PlanTask task;
  final double hoursShort;
  final String reason;
  final String suggestion;

  const UnscheduledTask(this.task, this.hoursShort, this.reason, this.suggestion);
}

class PlanMetrics {
  final int conflicts; // blocks overlapping busy time (target 0)
  final int deadlineMisses; // blocks that end after their task's deadline
  final double balanceStdDev; // std-dev of daily study hours (lower = better)
  final double uncoveredHours; // hours left unscheduled
  final Map<DateTime, double> dailyHours;

  const PlanMetrics({
    required this.conflicts,
    required this.deadlineMisses,
    required this.balanceStdDev,
    required this.uncoveredHours,
    required this.dailyHours,
  });
}

class PlanResult {
  final String method;
  final List<StudyBlock> blocks;
  final List<UnscheduledTask> unscheduled;
  final PlanMetrics metrics;

  const PlanResult(this.method, this.blocks, this.unscheduled, this.metrics);
}

// ---------------------------------------------------------------------------
// Slots
// ---------------------------------------------------------------------------

class _Slot {
  final DateTime start;
  final int day; // 0 .. horizonDays-1
  bool used = false;
  _Slot(this.start, this.day);
  DateTime get end => start.add(const Duration(minutes: slotMinutes));
}

DateTime _dayStart(DateTime d) => DateTime(d.year, d.month, d.day);

/// Expand weekly availability into concrete 30-min slots within the horizon,
/// dropping anything in the past or overlapping a busy (group session) range.
List<_Slot> _buildSlots(PlannerInput input) {
  final slots = <_Slot>[];
  final day0 = _dayStart(input.now);
  for (var d = 0; d < input.horizonDays; d++) {
    final day = DateTime(day0.year, day0.month, day0.day + d);
    final blocks = input.availability.where((b) => b.weekday == day.weekday).toList()
      ..sort((a, b) => a.startMin.compareTo(b.startMin));
    final seen = <int>{};
    for (final b in blocks) {
      for (var m = b.startMin; m + slotMinutes <= b.endMin; m += slotMinutes) {
        if (!seen.add(m)) continue; // overlapping weekly blocks
        final s = day.add(Duration(minutes: m));
        if (s.isBefore(input.now)) continue;
        final r = TimeRange(s, s.add(const Duration(minutes: slotMinutes)));
        if (input.busy.any(r.overlaps)) continue;
        slots.add(_Slot(s, d));
      }
    }
  }
  slots.sort((a, b) => a.start.compareTo(b.start));
  return slots;
}

/// Days that have any availability at all — used for the balance metric.
Set<int> _availableDays(PlannerInput input) {
  final day0 = _dayStart(input.now);
  final out = <int>{};
  for (var d = 0; d < input.horizonDays; d++) {
    final day = DateTime(day0.year, day0.month, day0.day + d);
    if (input.availability.any((b) => b.weekday == day.weekday)) out.add(d);
  }
  return out;
}

String _fmtH(double h) =>
    h == h.roundToDouble() ? '${h.toInt()} h' : '${h.toStringAsFixed(1)} h';

// ---------------------------------------------------------------------------
// Metrics (shared by both methods so the comparison is fair)
// ---------------------------------------------------------------------------

PlanMetrics computeMetrics(
    PlannerInput input, List<StudyBlock> blocks, List<UnscheduledTask> unscheduled) {
  final busyRanges = input.busy;
  var conflicts = 0;
  var misses = 0;
  for (final b in blocks) {
    final r = TimeRange(b.start, b.end);
    if (busyRanges.any(r.overlaps)) conflicts++;
    if (b.end.isAfter(b.task.deadline)) misses++;
  }

  final day0 = _dayStart(input.now);
  final daily = <DateTime, double>{};
  final days = _availableDays(input);
  for (final d in days) {
    daily[DateTime(day0.year, day0.month, day0.day + d)] = 0;
  }
  for (final b in blocks) {
    final k = _dayStart(b.start);
    daily[k] = (daily[k] ?? 0) + b.hours;
  }
  final values = daily.values.toList();
  var std = 0.0;
  if (values.isNotEmpty) {
    final mean = values.reduce((a, b) => a + b) / values.length;
    std = math.sqrt(
        values.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
            values.length);
  }
  final uncovered = unscheduled.fold<double>(0, (s, u) => s + u.hoursShort);
  return PlanMetrics(
    conflicts: conflicts,
    deadlineMisses: misses,
    balanceStdDev: std,
    uncoveredHours: uncovered,
    dailyHours: daily,
  );
}

// ---------------------------------------------------------------------------
// Featured AI method: constraint-based greedy + load-balancing repair pass
// ---------------------------------------------------------------------------

class _Placed {
  final PlanTask task;
  List<_Slot> slots;
  String reason;
  _Placed(this.task, this.slots, this.reason);
  int get day => slots.first.day;
}

PlanResult planSmart(PlannerInput input) {
  final slots = _buildSlots(input);
  final capSlots = (input.maxHoursPerDay * 60 / slotMinutes).floor();
  final load = <int, int>{};
  final placed = <_Placed>[];
  final unscheduled = <UnscheduledTask>[];

  int freeBefore(DateTime deadline) =>
      slots.where((s) => !s.used && !s.end.isAfter(deadline)).length;

  // 1. Validate tasks. A deadline already in the past cannot be planned.
  final candidates = <PlanTask>[];
  for (final t in input.tasks) {
    if (!t.deadline.isAfter(input.now)) {
      unscheduled.add(UnscheduledTask(t, t.hours, 'Deadline has already passed',
          'Ask for an extension or remove the task'));
    } else {
      candidates.add(t);
    }
  }

  // 2. Score: urgency = hours needed ÷ free hours before deadline, weighted by
  //    priority. Most urgent tasks claim slots first.
  double weight(PlanTask t) {
    final free = freeBefore(t.deadline) * slotMinutes / 60.0;
    final urgency = free <= 0 ? double.infinity : t.hours / free;
    const pw = {1: 1.5, 2: 1.2, 3: 1.0};
    return urgency * (pw[t.priority] ?? 1.0);
  }

  final scores = {for (final t in candidates) t.id: weight(t)};
  candidates.sort((a, b) {
    final c = scores[b.id]!.compareTo(scores[a.id]!);
    return c != 0 ? c : a.deadline.compareTo(b.deadline);
  });

  // Find the earliest run of `len` contiguous unused slots on `day` before
  // `deadline`.
  List<_Slot>? findRun(int day, int len, DateTime deadline) {
    final daySlots = slots.where((s) => s.day == day).toList();
    for (var i = 0; i + len <= daySlots.length; i++) {
      final run = daySlots.sublist(i, i + len);
      var ok = true;
      for (var j = 0; j < run.length; j++) {
        if (run[j].used || run[j].end.isAfter(deadline)) {
          ok = false;
          break;
        }
        if (j > 0 && run[j].start != run[j - 1].end) {
          ok = false;
          break;
        }
      }
      if (ok) return run;
    }
    return null;
  }

  // 3. Greedy placement: each chunk (30–90 min) goes to the lightest day that
  //    still respects the deadline and the daily cap.
  for (final t in candidates) {
    var remaining = (t.hours * 60 / slotMinutes).ceil();
    final urgency = scores[t.id]!;
    while (remaining > 0) {
      final days = slots
          .where((s) => !s.used && !s.end.isAfter(t.deadline))
          .map((s) => s.day)
          .toSet()
          .where((d) => (load[d] ?? 0) < capSlots)
          .toList()
        ..sort((a, b) {
          final c = (load[a] ?? 0).compareTo(load[b] ?? 0);
          return c != 0 ? c : a.compareTo(b);
        });
      List<_Slot>? run;
      for (final d in days) {
        final maxLen = math.min(
            math.min(maxChunkSlots, remaining), capSlots - (load[d] ?? 0));
        for (var len = maxLen; len >= 1 && run == null; len--) {
          run = findRun(d, len, t.deadline);
        }
        if (run != null) break;
      }
      if (run == null) break;
      for (final s in run) {
        s.used = true;
      }
      load[run.first.day] = (load[run.first.day] ?? 0) + run.length;
      remaining -= run.length;
      final daysLeft = t.deadline.difference(run.first.start).inHours / 24;
      final why = urgency >= 0.5
          ? 'High urgency (needs ${(math.min(urgency, 9.99) * 100).round()}% of free time before deadline)'
          : 'Deadline in ${daysLeft.toStringAsFixed(1)} days';
      placed.add(_Placed(t, run, '$why; placed on a lighter day'));
    }
    if (remaining > 0) {
      final short = remaining * slotMinutes / 60.0;
      unscheduled.add(UnscheduledTask(
        t,
        short,
        'Needs ${_fmtH(short)} more than the free time before its deadline',
        'Lower the estimate, extend the deadline, or raise the daily cap',
      ));
    }
  }

  // 4. Repair pass: move chunks off the busiest day when that lowers the peak.
  for (var iter = 0; iter < 200; iter++) {
    if (load.isEmpty) break;
    final maxDay = load.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    final maxLoad = load[maxDay]!;
    var moved = false;
    for (final p in placed.where((p) => p.day == maxDay).toList()) {
      final len = p.slots.length;
      final targets = slots
          .where((s) => !s.used && !s.end.isAfter(p.task.deadline))
          .map((s) => s.day)
          .toSet()
          .where((d) => d != maxDay && (load[d] ?? 0) + len < maxLoad)
          .toList()
        ..sort((a, b) => (load[a] ?? 0).compareTo(load[b] ?? 0));
      for (final d in targets) {
        final run = findRun(d, len, p.task.deadline);
        if (run == null) continue;
        for (final s in p.slots) {
          s.used = false;
        }
        for (final s in run) {
          s.used = true;
        }
        load[maxDay] = maxLoad - len;
        load[d] = (load[d] ?? 0) + len;
        p.slots = run;
        p.reason = '${p.reason}; moved off the busiest day';
        moved = true;
        break;
      }
      if (moved) break;
    }
    if (!moved) break;
  }

  final blocks = placed
      .map((p) => StudyBlock(p.task, p.slots.first.start, p.slots.last.end,
          p.task.isEstimated ? '${p.reason}; estimated (default ${_fmtH(defaultEstimateHours)})' : p.reason))
      .toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  return PlanResult('AI plan', blocks, unscheduled,
      computeMetrics(input, blocks, unscheduled));
}

// ---------------------------------------------------------------------------
// Non-AI baseline: deadline-first, earliest slots, no load balancing
// ---------------------------------------------------------------------------

PlanResult planDeadlineFirst(PlannerInput input) {
  final slots = _buildSlots(input);
  final capSlots = (input.maxHoursPerDay * 60 / slotMinutes).floor();
  final load = <int, int>{};
  final blocks = <StudyBlock>[];
  final unscheduled = <UnscheduledTask>[];

  final tasks = [...input.tasks]..sort((a, b) => a.deadline.compareTo(b.deadline));
  for (final t in tasks) {
    var remaining = (t.hours * 60 / slotMinutes).ceil();
    _Slot? runStart;
    _Slot? runEnd;
    void flush() {
      if (runStart != null) {
        blocks.add(StudyBlock(t, runStart!.start, runEnd!.end, 'Earliest free slot'));
      }
      runStart = null;
      runEnd = null;
    }

    for (final s in slots) {
      if (remaining == 0) break;
      if (s.used || (load[s.day] ?? 0) >= capSlots) continue;
      if (runEnd != null && s.start != runEnd!.end) flush();
      s.used = true;
      load[s.day] = (load[s.day] ?? 0) + 1;
      runStart ??= s;
      runEnd = s;
      remaining--;
    }
    flush();
    if (remaining > 0) {
      final short = remaining * slotMinutes / 60.0;
      unscheduled.add(UnscheduledTask(
          t, short, 'Ran out of free slots', 'Not handled by baseline'));
    }
  }
  blocks.sort((a, b) => a.start.compareTo(b.start));
  return PlanResult('Deadline-first', blocks, unscheduled,
      computeMetrics(input, blocks, unscheduled));
}
