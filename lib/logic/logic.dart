// Pure, testable rules shared by the UI: validation (T1), room status (T4),
// session conflicts (T5) and the shared timer maths (T6).
import '../planner/planner.dart';

// ---------------------------------------------------------------- validation
final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

String? validateEmail(String? v) {
  final s = (v ?? '').trim();
  if (s.isEmpty) return 'Email is required';
  if (!_emailRe.hasMatch(s)) return 'Enter a valid email address';
  return null;
}

String? validatePassword(String? v) {
  final s = v ?? '';
  if (s.isEmpty) return 'Password is required';
  if (s.length < 6) return 'Password must be at least 6 characters';
  return null;
}

String? validateName(String? v) =>
    (v ?? '').trim().isEmpty ? 'Name is required' : null;

/// "csc4360, Math 2215" -> ["CSC 4360", "MATH 2215"]
List<String> parseCourses(String raw) {
  final out = <String>[];
  for (final part in raw.split(',')) {
    final m = RegExp(r'^\s*([A-Za-z]{2,4})\s*-?\s*(\d{4})\s*$').firstMatch(part);
    if (m != null) {
      final c = '${m.group(1)!.toUpperCase()} ${m.group(2)}';
      if (!out.contains(c)) out.add(c);
    }
  }
  return out;
}

String? validateCourses(String? v) {
  final raw = (v ?? '').trim();
  if (raw.isEmpty) return 'Add at least one course';
  final parsed = parseCourses(raw);
  final parts = raw.split(',').where((p) => p.trim().isNotEmpty).length;
  if (parsed.length != parts) return 'Use course codes like CSC 4360, MATH 2215';
  return null;
}

// --------------------------------------------------------------- room status
const int staleMinutes = 15;

enum RoomStatus { available, full, stale, unknown, closed }

RoomStatus roomStatus({
  required int occupancy,
  required int capacity,
  required DateTime? updatedAt,
  required DateTime now,
  bool closed = false,
  int staleAfterMinutes = staleMinutes,
}) {
  if (closed) return RoomStatus.closed;
  if (updatedAt == null) return RoomStatus.unknown;
  if (now.difference(updatedAt).inMinutes >= staleAfterMinutes) {
    return RoomStatus.stale; // never show a false "Available"
  }
  return occupancy >= capacity ? RoomStatus.full : RoomStatus.available;
}

/// Time left on a check-in as "1h 42m", "35m" or "less than 1m".
String fmtRemaining(Duration d) {
  if (d.inMinutes < 1) return 'less than 1m';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}

String roomStatusLabel(RoomStatus s) => switch (s) {
      RoomStatus.available => 'Available',
      RoomStatus.full => 'Full',
      RoomStatus.stale => 'Stale',
      RoomStatus.unknown => 'Unknown',
      RoomStatus.closed => 'Unavailable',
    };

// ----------------------------------------------------------- session conflicts
class BusyItem {
  final String label;
  final DateTime start;
  final DateTime end;
  const BusyItem(this.label, this.start, this.end);
}

/// First accepted session that overlaps [start, end), or null.
BusyItem? findClash(DateTime start, DateTime end, Iterable<BusyItem> busy) {
  for (final b in busy) {
    if (start.isBefore(b.end) && b.start.isBefore(end)) return b;
  }
  return null;
}

/// True when [start, end) lies fully inside the member's weekly free blocks.
/// Empty availability = unknown, treated as free (no false warnings).
bool fitsAvailability(DateTime start, DateTime end, List<WeeklyBlock> free) {
  if (free.isEmpty) return true;
  if (start.day != end.day && end.difference(start).inHours >= 24) return false;
  final s = start.hour * 60 + start.minute;
  final e = end.day == start.day ? end.hour * 60 + end.minute : 24 * 60;
  // Merge the day's blocks and check coverage.
  final day = free.where((b) => b.weekday == start.weekday).toList()
    ..sort((a, b) => a.startMin.compareTo(b.startMin));
  var cursor = s;
  for (final b in day) {
    if (b.startMin > cursor) break;
    if (b.endMin > cursor) cursor = b.endMin;
    if (cursor >= e) return true;
  }
  return cursor >= e;
}

// ------------------------------------------------------------- shared timer
/// Remaining milliseconds from server-authoritative timer state.
/// [serverNow] = device clock + measured server offset.
int timerRemainingMs({
  required String state,
  required int durationMs,
  required int elapsedMs,
  required DateTime? startedAt,
  required DateTime serverNow,
}) {
  var elapsed = elapsedMs;
  if (state == 'running' && startedAt != null) {
    elapsed += serverNow.difference(startedAt).inMilliseconds;
  }
  final r = durationMs - elapsed;
  if (state == 'done') return 0;
  return r < 0 ? 0 : (r > durationMs ? durationMs : r);
}

String fmtClock(int ms) {
  final total = (ms / 1000).ceil();
  final m = total ~/ 60;
  final s = total % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}
