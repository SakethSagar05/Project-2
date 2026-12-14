// All Firestore reads/writes. Security rules (firestore.rules) re-check every
// write server-side, so a modified client cannot bypass capacity, membership,
// or timer rules.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../logic/logic.dart';
import '../planner/planner.dart';

class AppException implements Exception {
  final String message;
  AppException(this.message);
  @override
  String toString() => message;
}

final _db = FirebaseFirestore.instance;
FirebaseAnalytics get analytics => FirebaseAnalytics.instance;

String get uid => FirebaseAuth.instance.currentUser!.uid;

DocumentReference<Map<String, dynamic>> userRef([String? id]) =>
    _db.collection('users').doc(id ?? uid);
DocumentReference<Map<String, dynamic>> publicRef([String? id]) =>
    _db.collection('publicProfiles').doc(id ?? uid);
CollectionReference<Map<String, dynamic>> get roomsCol => _db.collection('rooms');
CollectionReference<Map<String, dynamic>> get groupsCol =>
    _db.collection('groups');
CollectionReference<Map<String, dynamic>> messagesCol(String gid) =>
    groupsCol.doc(gid).collection('messages');
CollectionReference<Map<String, dynamic>> sessionsCol(String gid) =>
    groupsCol.doc(gid).collection('sessions');
DocumentReference<Map<String, dynamic>> timerRef(String sid) =>
    _db.collection('timers').doc(sid);
CollectionReference<Map<String, dynamic>> get tasksCol =>
    userRef().collection('tasks');

DateTime? ts(dynamic v) => v is Timestamp ? v.toDate() : null;

List<WeeklyBlock> blocksFrom(dynamic v) => ((v as List?) ?? const [])
    .map((e) => WeeklyBlock.fromMap(Map<String, dynamic>.from(e as Map)))
    .toList();

// ------------------------------------------------------------------ profile
Future<void> saveProfile({
  required String name,
  required List<String> courses,
  required List<WeeklyBlock> availability,
  required String contactPref,
}) async {
  final u = FirebaseAuth.instance.currentUser!;
  final batch = _db.batch();
  batch.set(
      userRef(),
      {
        'name': name,
        'email': u.email,
        'courses': courses,
        'availability': availability.map((b) => b.toMap()).toList(),
        'contactPrefs': contactPref,
        'role': 'student',
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true));
  // Public profile exposes only name, courses and free/busy blocks — never
  // reasons, tasks or contact details.
  batch.set(publicRef(), {
    'displayName': name,
    'courses': courses,
    'freeBlocks': availability.map((b) => b.toMap()).toList(),
  });
  await batch.commit();
}

// -------------------------------------------------------------------- rooms
const demoRooms = [
  ('Library 2-East', 'Library North', 6, ['Whiteboard', 'Quiet', 'Outlets']),
  ('Library 3-West', 'Library North', 4, ['Quiet']),
  ('Classroom South 112', 'Classroom South', 8, ['Whiteboard', 'Projector']),
  ('Aderhold 210', 'Aderhold', 10, ['Whiteboard', 'Projector', 'Outlets']),
  ('Langdale 405', 'Langdale Hall', 5, ['Whiteboard']),
  ('Student Center Pod B', 'Student Center', 4, ['Outlets']),
];

/// Seeds synthetic rooms when the collection is empty (disclosed in demo).
Future<void> seedRooms() async {
  final batch = _db.batch();
  for (final r in demoRooms) {
    batch.set(roomsCol.doc(), {
      'name': r.$1,
      'building': r.$2,
      'capacity': r.$3,
      'amenities': r.$4,
      'occupancy': 0,
      'occupancyUpdatedAt': null,
      'status': 'open',
    });
  }
  await batch.commit();
}

const checkinHours = 2;

Future<void> checkIn(String roomId) async {
  final uRef = userRef();
  final rRef = roomsCol.doc(roomId);
  final cRef = rRef.collection('checkins').doc(uid);
  await _db.runTransaction((tx) async {
    final u = await tx.get(uRef);
    final r = await tx.get(rRef);
    final current = u.data()?['checkedInRoomId'] as String?;
    if (current != null && current != roomId) {
      final other = await tx.get(roomsCol.doc(current).collection('checkins').doc(uid));
      final exp = ts(other.data()?['expiresAt']);
      if (other.exists && exp != null && exp.isAfter(DateTime.now())) {
        throw AppException(
            'Already checked in at ${u.data()?['checkedInRoomName'] ?? 'another room'}. Check out first.');
      }
    }
    if ((await tx.get(cRef)).exists) throw AppException('You are already checked in here.');
    final occ = (r.data()?['occupancy'] as num? ?? 0).toInt();
    final cap = (r.data()?['capacity'] as num? ?? 0).toInt();
    if (occ >= cap) throw AppException('Room is full.');
    tx.set(cRef, {
      'uid': uid,
      'checkedInAt': FieldValue.serverTimestamp(),
      'expiresAt': Timestamp.fromDate(
          DateTime.now().add(const Duration(hours: checkinHours))),
    });
    tx.update(rRef, {
      'occupancy': occ + 1,
      'occupancyUpdatedAt': FieldValue.serverTimestamp(),
    });
    tx.set(uRef, {'checkedInRoomId': roomId, 'checkedInRoomName': r.data()?['name']},
        SetOptions(merge: true));
  });
  analytics.logEvent(name: 'room_checkin', parameters: {'room_id': roomId});
}

Future<void> checkOut(String roomId, {String? forUid}) async {
  final who = forUid ?? uid;
  final rRef = roomsCol.doc(roomId);
  final cRef = rRef.collection('checkins').doc(who);
  await _db.runTransaction((tx) async {
    final r = await tx.get(rRef);
    final c = await tx.get(cRef);
    if (!c.exists) return;
    final occ = (r.data()?['occupancy'] as num? ?? 0).toInt();
    tx.delete(cRef);
    tx.update(rRef, {
      'occupancy': occ > 0 ? occ - 1 : 0,
      'occupancyUpdatedAt': FieldValue.serverTimestamp(),
    });
    if (who == uid) {
      tx.set(userRef(), {'checkedInRoomId': null, 'checkedInRoomName': null},
          SetOptions(merge: true));
    }
  });
}

/// Clears check-ins whose expiry has passed (C1). Rules allow anyone signed
/// in to delete an *expired* check-in; this replaces the scheduled function.
Future<int> clearExpiredCheckins(String roomId) async {
  final q = await roomsCol
      .doc(roomId)
      .collection('checkins')
      .where('expiresAt', isLessThan: Timestamp.now())
      .get();
  for (final d in q.docs) {
    await checkOut(roomId, forUid: d.id);
  }
  return q.docs.length;
}

// ------------------------------------------------------------------- groups
Future<String> createGroup(String course, String name, int capacity, String ownerName) async {
  if (name.trim().isEmpty) throw AppException('Group name is required');
  if (capacity < 2 || capacity > 20) throw AppException('Capacity must be 2–20');
  final ref = await groupsCol.add({
    'courseCode': course,
    'name': name.trim(),
    'ownerId': uid,
    'ownerName': ownerName,
    'capacity': capacity,
    'memberCount': 1,
    'memberIds': [uid],
    'memberNames': {uid: ownerName},
    'createdAt': FieldValue.serverTimestamp(),
  });
  return ref.id;
}

/// Owner renames a group. Rules allow only the owner, and only the `name` field.
Future<void> renameGroup(String gid, String newName) async {
  final name = newName.trim();
  if (name.isEmpty) throw AppException('Group name is required');
  if (name.length > 60) throw AppException('Group name must be 60 characters or fewer');
  await groupsCol.doc(gid).update({'name': name});
}

Future<void> joinGroup(String gid, String myName) async {
  final ref = groupsCol.doc(gid);
  await _db.runTransaction((tx) async {
    final g = await tx.get(ref);
    final ids = List<String>.from(g.data()?['memberIds'] ?? []);
    if (ids.contains(uid)) return;
    final count = (g.data()?['memberCount'] as num).toInt();
    final cap = (g.data()?['capacity'] as num).toInt();
    if (count >= cap) throw AppException('Group is full');
    tx.update(ref, {
      'memberIds': FieldValue.arrayUnion([uid]),
      'memberCount': count + 1,
      'memberNames.$uid': myName,
    });
  });
  analytics.logEvent(name: 'group_join', parameters: {'group_id': gid});
}

/// Member leaving (who == me) or owner removing a member.
Future<void> removeMember(String gid, String who) async {
  final ref = groupsCol.doc(gid);
  await _db.runTransaction((tx) async {
    final g = await tx.get(ref);
    final ids = List<String>.from(g.data()?['memberIds'] ?? []);
    if (!ids.contains(who)) return;
    if (g.data()?['ownerId'] == who) throw AppException('The owner cannot leave their own group');
    tx.update(ref, {
      'memberIds': FieldValue.arrayRemove([who]),
      'memberCount': (g.data()?['memberCount'] as num).toInt() - 1,
      'memberNames.$who': FieldValue.delete(),
    });
  });
}

// --------------------------------------------------------------------- chat
Future<void> sendMessage(String gid, String text, String myName) async {
  final t = text.trim();
  if (t.isEmpty) return;
  if (t.length > 1000) throw AppException('Message is too long');
  // Not awaited: with offline persistence the write is queued locally and
  // shown as pending until the server acknowledges it (T8).
  messagesCol(gid).add({
    'senderId': uid,
    'senderName': myName,
    'text': t,
    'createdAt': FieldValue.serverTimestamp(),
    'clientAt': Timestamp.now(),
    'deleted': false,
  });
}

Future<void> deleteMessage(String gid, String mid) =>
    messagesCol(gid).doc(mid).update({'deleted': true, 'text': ''});

// ----------------------------------------------------------------- sessions
/// Every session I have accepted across all my groups (for conflict checks
/// and as busy time for the planner).
Future<List<BusyItem>> myAcceptedSessions({String? excludeSessionId}) async {
  final groups = await groupsCol.where('memberIds', arrayContains: uid).get();
  final out = <BusyItem>[];
  for (final g in groups.docs) {
    final s = await sessionsCol(g.id).where('acceptedBy', arrayContains: uid).get();
    for (final d in s.docs) {
      if (d.id == excludeSessionId || d.data()['status'] == 'cancelled') continue;
      out.add(BusyItem('${g.data()['name']} (${_fmtRange(ts(d['start'])!, ts(d['end'])!)})',
          ts(d['start'])!, ts(d['end'])!));
    }
  }
  return out;
}

String _two(int v) => v.toString().padLeft(2, '0');
String _fmtRange(DateTime s, DateTime e) =>
    '${s.month}/${s.day} ${_two(s.hour)}:${_two(s.minute)}–${_two(e.hour)}:${_two(e.minute)}';

/// Members whose weekly availability does not cover the proposed time.
Future<List<String>> unavailableMembers(
    List<String> memberIds, Map<String, dynamic> names, DateTime s, DateTime e) async {
  final out = <String>[];
  for (final m in memberIds) {
    final p = await publicRef(m).get();
    if (!fitsAvailability(s, e, blocksFrom(p.data()?['freeBlocks']))) {
      out.add((names[m] as String?) ?? (p.data()?['displayName'] as String?) ?? 'A member');
    }
  }
  return out;
}

void _validateTimes(DateTime s, DateTime e) {
  if (!e.isAfter(s)) throw AppException('End must be after start');
  if (s.isBefore(DateTime.now())) throw AppException('Start time is in the past');
  if (e.difference(s).inHours > 6) throw AppException('Sessions can be at most 6 hours');
}

Future<void> proposeSession(String gid, String groupName, DateTime s, DateTime e,
    String room, String myName) async {
  _validateTimes(s, e);
  final clash = findClash(s, e, await myAcceptedSessions());
  if (clash != null) throw AppException('Clashes with your session: ${clash.label}');
  await sessionsCol(gid).add({
    'groupId': gid,
    'groupName': groupName,
    'room': room,
    'start': Timestamp.fromDate(s),
    'end': Timestamp.fromDate(e),
    'proposedBy': uid,
    'proposedByName': myName,
    'status': 'proposed',
    'acceptedBy': [uid],
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

Future<void> reviseSession(String gid, String sid, DateTime s, DateTime e, String room) async {
  _validateTimes(s, e);
  final clash = findClash(s, e, await myAcceptedSessions(excludeSessionId: sid));
  if (clash != null) throw AppException('Clashes with your session: ${clash.label}');
  // Revising resets acceptances: everyone must re-accept the new time.
  await sessionsCol(gid).doc(sid).update({
    'start': Timestamp.fromDate(s),
    'end': Timestamp.fromDate(e),
    'room': room,
    'status': 'revised',
    'acceptedBy': [uid],
    'updatedAt': FieldValue.serverTimestamp(),
  });
}

Future<void> acceptSession(String gid, String sid) async {
  final d = await sessionsCol(gid).doc(sid).get();
  final s = ts(d['start'])!, e = ts(d['end'])!;
  final clash = findClash(s, e, await myAcceptedSessions(excludeSessionId: sid));
  if (clash != null) {
    throw AppException('Can\'t accept — overlaps ${clash.label}');
  }
  await sessionsCol(gid).doc(sid).update({'acceptedBy': FieldValue.arrayUnion([uid])});
  analytics.logEvent(name: 'session_accept', parameters: {'group_id': gid});
}

Future<void> declineSession(String gid, String sid) =>
    sessionsCol(gid).doc(sid).update({'acceptedBy': FieldValue.arrayRemove([uid])});

Future<void> cancelSession(String gid, String sid) => sessionsCol(gid)
    .doc(sid)
    .update({'status': 'cancelled', 'updatedAt': FieldValue.serverTimestamp()});

// -------------------------------------------------------------------- timer
// Server-authoritative: startedAt / updatedAt are server timestamps, and the
// rules check them against request.time, so a client cannot fake progress.
Future<void> timerStart(String sid, String gid, int minutes) async {
  await timerRef(sid).set({
    'groupId': gid,
    'state': 'running',
    'durationMs': minutes * 60000,
    'elapsedMs': 0,
    'startedAt': FieldValue.serverTimestamp(),
    'updatedAt': FieldValue.serverTimestamp(),
    'updatedBy': uid,
  });
  analytics.logEvent(name: 'timer_start', parameters: {'minutes': minutes});
}

Future<void> timerPause(String sid, int elapsedNowMs) => timerRef(sid).update({
      'state': 'paused',
      'elapsedMs': elapsedNowMs,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });

Future<void> timerResume(String sid) => timerRef(sid).update({
      'state': 'running',
      'startedAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });

Future<void> timerEnd(String sid, int elapsedNowMs) => timerRef(sid).update({
      'state': 'done',
      'elapsedMs': elapsedNowMs,
      'updatedAt': FieldValue.serverTimestamp(),
      'updatedBy': uid,
    });

Future<void> heartbeat(String sid, String myName) =>
    timerRef(sid).collection('presence').doc(uid).set({
      'name': myName,
      'lastSeen': FieldValue.serverTimestamp(),
    });

/// Measures (server time − device time) by writing a server timestamp and
/// reading it back. Used so every device computes the same remaining time.
Future<Duration> measureClockOffset() async {
  final ref = userRef().collection('meta').doc('clock');
  final t0 = DateTime.now();
  await ref.set({'at': FieldValue.serverTimestamp()});
  final snap = await ref.get(const GetOptions(source: Source.server));
  final t1 = DateTime.now();
  final server = ts(snap.data()?['at']);
  if (server == null) return Duration.zero;
  final mid = t0.add(t1.difference(t0) ~/ 2);
  return server.difference(mid);
}

// ------------------------------------------------------------------ planner
Future<void> addTask(String title, String course, DateTime deadline, double? hours, int priority) async {
  if (title.trim().isEmpty) throw AppException('Title is required');
  if (hours != null && (hours <= 0 || hours > 40)) throw AppException('Hours must be 0.5–40');
  await tasksCol.add({
    'title': title.trim(),
    'courseCode': course,
    'deadline': Timestamp.fromDate(deadline),
    'estHours': hours,
    'priority': priority,
    'createdAt': FieldValue.serverTimestamp(),
  });
}

Future<void> savePlan(PlanResult r) async {
  await userRef().collection('plans').add({
    'generatedAt': FieldValue.serverTimestamp(),
    'method': r.method,
    'blocks': r.blocks
        .map((b) => {
              'taskId': b.task.id,
              'start': Timestamp.fromDate(b.start),
              'end': Timestamp.fromDate(b.end),
              'reason': b.reason,
            })
        .toList(),
    'unscheduled': r.unscheduled
        .map((u) => {'taskId': u.task.id, 'hoursShort': u.hoursShort, 'reason': u.reason})
        .toList(),
    'metrics': {
      'conflicts': r.metrics.conflicts,
      'deadlineMisses': r.metrics.deadlineMisses,
      'balanceStdDev': r.metrics.balanceStdDev,
      'uncoveredHours': r.metrics.uncoveredHours,
    },
  });
  analytics.logEvent(name: 'plan_generated', parameters: {'method': r.method});
}
