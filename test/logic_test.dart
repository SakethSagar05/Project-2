import 'package:flutter_test/flutter_test.dart';
import 'package:focusnflow/logic/logic.dart';
import 'package:focusnflow/planner/planner.dart';

void main() {
  group('T1 auth validation', () {
    test('invalid email rejected', () {
      expect(validateEmail('maya@'), isNotNull);
      expect(validateEmail(''), isNotNull);
      expect(validateEmail('maya@student.gsu.edu'), isNull);
    });
    test('5-character password rejected, 6 accepted', () {
      expect(validatePassword('abcde'), isNotNull);
      expect(validatePassword('abcdef'), isNull);
    });
    test('courses parsed and validated', () {
      expect(parseCourses('csc4360, Math 2215'), ['CSC 4360', 'MATH 2215']);
      expect(validateCourses('CSC 4360, hello'), isNotNull);
      expect(validateCourses(''), isNotNull);
    });
  });

  group('T4 room status', () {
    final now = DateTime(2026, 12, 7, 12);
    test('20 min old occupancy is Stale, not Available', () {
      expect(
          roomStatus(
              occupancy: 1,
              capacity: 6,
              updatedAt: now.subtract(const Duration(minutes: 20)),
              now: now),
          RoomStatus.stale);
    });
    test('fresh and not full is Available; at capacity is Full', () {
      final u = now.subtract(const Duration(minutes: 3));
      expect(roomStatus(occupancy: 3, capacity: 6, updatedAt: u, now: now),
          RoomStatus.available);
      expect(roomStatus(occupancy: 8, capacity: 8, updatedAt: u, now: now),
          RoomStatus.full);
    });
    test('never updated is Unknown; closed is Unavailable', () {
      expect(roomStatus(occupancy: 0, capacity: 6, updatedAt: null, now: now),
          RoomStatus.unknown);
      expect(
          roomStatus(
              occupancy: 0, capacity: 6, updatedAt: now, now: now, closed: true),
          RoomStatus.closed);
    });
  });

  group('T5 session conflicts', () {
    final busy = [
      BusyItem('CSC 4360 Study Squad', DateTime(2026, 12, 10, 16),
          DateTime(2026, 12, 10, 18)),
    ];
    test('overlap names the clashing session', () {
      final c = findClash(
          DateTime(2026, 12, 10, 17), DateTime(2026, 12, 10, 19), busy);
      expect(c?.label, 'CSC 4360 Study Squad');
    });
    test('back-to-back is not a clash', () {
      expect(
          findClash(DateTime(2026, 12, 10, 18), DateTime(2026, 12, 10, 20), busy),
          isNull);
    });
    test('availability check flags a member busy at 7 PM', () {
      // Thursday free 14:00-19:00 only.
      const free = [WeeklyBlock(DateTime.thursday, 14 * 60, 19 * 60)];
      expect(
          fitsAvailability(
              DateTime(2026, 12, 10, 18), DateTime(2026, 12, 10, 20), free),
          isFalse);
      expect(
          fitsAvailability(
              DateTime(2026, 12, 10, 16), DateTime(2026, 12, 10, 18), free),
          isTrue);
    });
  });

  group('T6 shared timer maths', () {
    final start = DateTime(2026, 12, 10, 16);
    test('running timer counts down from server start time', () {
      final r = timerRemainingMs(
          state: 'running',
          durationMs: 50 * 60000,
          elapsedMs: 0,
          startedAt: start,
          serverNow: start.add(const Duration(minutes: 17, seconds: 46)));
      expect(fmtClock(r), '32:14');
    });
    test('paused timer ignores wall clock (reconnect shows same value)', () {
      final r = timerRemainingMs(
          state: 'paused',
          durationMs: 50 * 60000,
          elapsedMs: 10 * 60000,
          startedAt: start,
          serverNow: start.add(const Duration(hours: 3)));
      expect(r, 40 * 60000);
    });
    test('device that reconnects late computes the same remaining time', () {
      final a = timerRemainingMs(
          state: 'running',
          durationMs: 50 * 60000,
          elapsedMs: 5 * 60000,
          startedAt: start,
          serverNow: start.add(const Duration(minutes: 20)));
      // Device B clock is 30 s fast but its measured offset is -30 s.
      final b = timerRemainingMs(
          state: 'running',
          durationMs: 50 * 60000,
          elapsedMs: 5 * 60000,
          startedAt: start,
          serverNow: start
              .add(const Duration(minutes: 20, seconds: 30))
              .subtract(const Duration(seconds: 30)));
      expect(a, b);
      expect(a, 25 * 60000);
    });
    test('never below zero; done is zero', () {
      expect(
          timerRemainingMs(
              state: 'running',
              durationMs: 1000,
              elapsedMs: 0,
              startedAt: start,
              serverNow: start.add(const Duration(hours: 1))),
          0);
    });
  });

  group('C1 check-in countdown', () {
    test('hours and minutes', () {
      expect(fmtRemaining(const Duration(hours: 1, minutes: 42)), '1h 42m');
    });
    test('minutes only', () {
      expect(fmtRemaining(const Duration(minutes: 35)), '35m');
    });
    test('under a minute', () {
      expect(fmtRemaining(const Duration(seconds: 20)), 'less than 1m');
    });
  });
}
