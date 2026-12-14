// Screens 9–10: session scheduler with conflict warnings (F5, C3) and the
// server-authoritative shared focus timer (F6, C4).
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/repo.dart';
import '../logic/logic.dart';
import '../main.dart';
import 'groups_screen.dart' show myName;

final _fmt = DateFormat('EEE MMM d · h:mm a');
final _hm = DateFormat('h:mm a');

class SessionList extends StatelessWidget {
  final String groupId;
  final Map<String, dynamic> group;
  const SessionList({super.key, required this.groupId, required this.group});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: sessionsCol(groupId).orderBy('start').snapshots(),
      builder: (context, snap) {
        if (snap.hasError) return Text('Join to view sessions (${snap.error})');
        if (!snap.hasData) return const LinearProgressIndicator();
        final docs = snap.data!.docs
            .where((d) => (ts(d['end']) ?? DateTime(0))
                .isAfter(DateTime.now().subtract(const Duration(hours: 12))))
            .toList();
        if (docs.isEmpty) return const Text('No upcoming sessions. Propose one.');
        return Column(children: [for (final d in docs) _SessionCard(groupId, group, d)]);
      },
    );
  }
}

class _SessionCard extends ConsumerWidget {
  final String groupId;
  final Map<String, dynamic> group;
  final QueryDocumentSnapshot<Map<String, dynamic>> d;
  const _SessionCard(this.groupId, this.group, this.d);

  Future<void> _act(BuildContext c, Future<void> Function() f, String ok) async {
    try {
      await f();
      if (c.mounted) showInfo(c, ok);
    } catch (e) {
      if (c.mounted) showError(c, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = d.data();
    final start = ts(s['start'])!, end = ts(s['end'])!;
    final accepted = List<String>.from(s['acceptedBy'] ?? []);
    final cancelled = s['status'] == 'cancelled';
    final canEdit = s['proposedBy'] == uid || group['ownerId'] == uid;
    final iAccepted = accepted.contains(uid);
    return Card(
      color: cancelled ? Colors.grey.shade200 : null,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${_fmt.format(start)} – ${_hm.format(end)}',
              style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('Room: ${s['room']} · proposed by ${s['proposedByName']}'),
          Text(cancelled
              ? 'Cancelled'
              : '${s['status'] == 'revised' ? 'Revised · ' : ''}Accepted by ${accepted.length} of ${group['memberCount']}'),
          if (!cancelled)
            Wrap(spacing: 6, children: [
              if (!iAccepted)
                FilledButton(
                  onPressed: () =>
                      _act(context, () => acceptSession(groupId, d.id), 'Session accepted'),
                  child: const Text('Accept'),
                ),
              if (iAccepted && s['proposedBy'] != uid)
                OutlinedButton(
                  onPressed: () => _act(context, () => declineSession(groupId, d.id), 'Declined'),
                  child: const Text('Decline'),
                ),
              if (canEdit)
                OutlinedButton(
                  onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => SessionEditor(
                                groupId: groupId,
                                groupName: group['name'] as String,
                                memberIds: List<String>.from(group['memberIds']),
                                names: Map<String, dynamic>.from(group['memberNames'] ?? {}),
                                sessionId: d.id,
                                initial: s,
                              ))),
                  child: const Text('Revise'),
                ),
              if (canEdit)
                TextButton(
                  onPressed: () => _act(context, () => cancelSession(groupId, d.id), 'Cancelled'),
                  child: const Text('Cancel'),
                ),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.timer_outlined),
                label: const Text('Focus timer'),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => TimerScreen(
                            sessionId: d.id, groupId: groupId, title: group['name'] as String))),
              ),
            ]),
        ]),
      ),
    );
  }
}

class SessionEditor extends ConsumerStatefulWidget {
  final String groupId;
  final String groupName;
  final List<String> memberIds;
  final Map<String, dynamic> names;
  final String? sessionId; // non-null = revise
  final Map<String, dynamic>? initial;

  const SessionEditor({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.memberIds,
    required this.names,
    this.sessionId,
    this.initial,
  });

  @override
  ConsumerState<SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends ConsumerState<SessionEditor> {
  late DateTime _start;
  int _minutes = 120;
  final _room = TextEditingController(text: 'Library 2-East');
  List<String>? _unavailable;
  String? _myClash;
  bool _checking = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      _start = ts(i['start'])!;
      _minutes = ts(i['end'])!.difference(_start).inMinutes;
      _room.text = i['room'] as String;
    } else {
      final n = DateTime.now().add(const Duration(days: 1));
      _start = DateTime(n.year, n.month, n.day, 18);
    }
    _check();
  }

  DateTime get _end => _start.add(Duration(minutes: _minutes));

  Future<void> _check() async {
    setState(() => _checking = true);
    try {
      final un = await unavailableMembers(widget.memberIds, widget.names, _start, _end);
      final clash =
          findClash(_start, _end, await myAcceptedSessions(excludeSessionId: widget.sessionId));
      if (mounted) {
        setState(() {
          _unavailable = un;
          _myClash = clash?.label;
        });
      }
    } catch (_) {
      // Offline: we still allow submit; server-side data is re-checked on accept.
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _pickDate() async {
    final d = await showDatePicker(
        context: context,
        initialDate: _start,
        firstDate: DateTime.now(),
        lastDate: DateTime.now().add(const Duration(days: 60)));
    if (d == null) return;
    setState(() => _start = DateTime(d.year, d.month, d.day, _start.hour, _start.minute));
    _check();
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_start));
    if (t == null) return;
    setState(() => _start = DateTime(_start.year, _start.month, _start.day, t.hour, t.minute));
    _check();
  }

  Future<void> _submit() async {
    setState(() => _saving = true);
    try {
      if (widget.sessionId == null) {
        await proposeSession(widget.groupId, widget.groupName, _start, _end, _room.text.trim(),
            myName(ref));
      } else {
        await reviseSession(widget.groupId, widget.sessionId!, _start, _end, _room.text.trim());
      }
      if (mounted) {
        showInfo(context, widget.sessionId == null
            ? 'Proposal sent to the group'
            : 'Revised. Members must re-accept.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasConflict = (_unavailable?.isNotEmpty ?? false) || _myClash != null;
    return Scaffold(
      appBar: AppBar(title: Text(widget.sessionId == null ? 'Propose session' : 'Revise session')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        ListTile(
          leading: const Icon(Icons.calendar_today),
          title: Text(DateFormat('EEE, MMM d').format(_start)),
          onTap: _pickDate,
        ),
        ListTile(
          leading: const Icon(Icons.schedule),
          title: Text('${_hm.format(_start)} – ${_hm.format(_end)}'),
          onTap: _pickTime,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            const Text('Length'),
            Expanded(
              child: Slider(
                value: _minutes.toDouble(),
                min: 30,
                max: 240,
                divisions: 7,
                label: '${_minutes ~/ 60}h ${_minutes % 60}m',
                onChanged: (v) => setState(() => _minutes = v.round()),
                onChangeEnd: (_) => _check(),
              ),
            ),
            Text('${(_minutes / 60).toStringAsFixed(1)} h'),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: TextField(
              controller: _room,
              decoration: const InputDecoration(labelText: 'Room', border: OutlineInputBorder())),
        ),
        const SizedBox(height: 16),
        if (_checking) const LinearProgressIndicator(),
        if (!_checking && hasConflict)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.red.shade50,
                border: Border.all(color: Colors.red.shade300),
                borderRadius: BorderRadius.circular(8)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Conflict found', style: TextStyle(fontWeight: FontWeight.bold)),
              if (_myClash != null) Text('You already accepted: $_myClash'),
              for (final n in _unavailable ?? []) Text('$n is not free at this time'),
              const Text('Try another time.', style: TextStyle(color: Colors.black54)),
            ]),
          ),
        if (!_checking && !hasConflict && _unavailable != null)
          const Text('✓ No conflicts: every member is free at this time',
              style: TextStyle(color: Colors.green)),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _saving || _myClash != null ? null : _submit,
          child: Text(widget.sessionId == null ? 'Send proposal' : 'Send revised proposal'),
        ),
        const SizedBox(height: 8),
        const Text(
            'Members see the change live in the group. Members who are busy are named here, but not why they are busy.',
            style: TextStyle(fontSize: 12, color: Colors.grey)),
      ]),
    );
  }
}

// ------------------------------------------------------------- focus timer
class TimerScreen extends ConsumerStatefulWidget {
  final String sessionId;
  final String groupId;
  final String title;
  const TimerScreen(
      {super.key, required this.sessionId, required this.groupId, required this.title});

  @override
  ConsumerState<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends ConsumerState<TimerScreen> {
  Duration _offset = Duration.zero;
  bool _offsetKnown = false;
  Timer? _tick;
  Timer? _beat;
  int _minutes = 50;
  bool _wasOffline = false;
  // Created once: build() runs every 250 ms for the countdown, and a new
  // stream per build would resubscribe forever and never deliver data.
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _timerStream =
      timerRef(widget.sessionId).snapshots(includeMetadataChanges: true);
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _presenceStream =
      timerRef(widget.sessionId).collection('presence').snapshots();

  @override
  void initState() {
    super.initState();
    _sync();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => setState(() {}));
    _beat = Timer.periodic(const Duration(seconds: 20), (_) => _heartbeat());
    _heartbeat();
  }

  void _heartbeat() =>
      heartbeat(widget.sessionId, myName(ref)).catchError((_) {});

  Future<void> _sync() async {
    try {
      final o = await measureClockOffset();
      if (mounted) {
        setState(() {
          _offset = o;
          _offsetKnown = true;
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _tick?.cancel();
    _beat?.cancel();
    super.dispose();
  }

  DateTime get _serverNow => DateTime.now().add(_offset);

  int _remaining(Map<String, dynamic> t) => timerRemainingMs(
        state: t['state'] as String,
        durationMs: (t['durationMs'] as num).toInt(),
        elapsedMs: (t['elapsedMs'] as num).toInt(),
        startedAt: ts(t['startedAt']),
        serverNow: _serverNow,
      );

  Future<void> _do(Future<void> f) async {
    try {
      await f;
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Focus · ${widget.title}')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: _timerStream,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Members only (${snap.error})'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final offline = snap.data!.metadata.isFromCache;
          if (_wasOffline && !offline) {
            // Reconnected: re-measure clock offset and resync to server state.
            WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
          }
          _wasOffline = offline;
          final t = snap.data!.data();
          final theme = Theme.of(context);

          if (t == null || t['startedAt'] == null && t['state'] == 'running') {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('No timer running', style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                DropdownButton<int>(
                  value: _minutes,
                  items: [1, 25, 50, 90]
                      .map((m) => DropdownMenuItem(value: m, child: Text('$m minutes')))
                      .toList(),
                  onChanged: (v) => setState(() => _minutes = v!),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Start for everyone'),
                  onPressed: () => _do(timerStart(widget.sessionId, widget.groupId, _minutes)),
                ),
              ]),
            );
          }

          final state = t['state'] as String;
          final remaining = _remaining(t);
          final duration = (t['durationMs'] as num).toInt();
          final finished = state == 'done' || remaining == 0;
          final elapsedNow = duration - remaining;
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (offline)
                Chip(
                  avatar: const Icon(Icons.wifi_off, size: 16),
                  label: const Text('Reconnecting… showing last known server state'),
                  backgroundColor: Colors.amber.shade100,
                ),
              SizedBox(
                width: 220,
                height: 220,
                child: Stack(alignment: Alignment.center, children: [
                  SizedBox(
                    width: 220,
                    height: 220,
                    child: CircularProgressIndicator(
                        value: duration == 0 ? 0 : remaining / duration, strokeWidth: 10),
                  ),
                  Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(fmtClock(remaining),
                        style: theme.textTheme.displayMedium
                            ?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                    Text('of ${fmtClock(duration)}'),
                    Text(finished ? 'Finished' : state == 'paused' ? 'Paused' : 'Running'),
                  ]),
                ]),
              ),
              const SizedBox(height: 16),
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _presenceStream,
                builder: (context, ps) {
                  final here = (ps.data?.docs ?? [])
                      .where((d) => (ts(d['lastSeen']) ?? DateTime(0))
                          .isAfter(_serverNow.subtract(const Duration(seconds: 60))))
                      .map((d) => d['name'] as String)
                      .toList();
                  return Text(
                      '${here.length} member${here.length == 1 ? '' : 's'} here · ${offline ? 'offline' : 'synced'}'
                      '${here.isEmpty ? '' : '\n${here.join(', ')}'}',
                      textAlign: TextAlign.center);
                },
              ),
              const SizedBox(height: 16),
              if (!finished)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  if (state == 'running')
                    FilledButton(
                      onPressed: () => _do(timerPause(widget.sessionId, elapsedNow)),
                      child: const Text('Pause'),
                    )
                  else
                    FilledButton(
                      onPressed: () => _do(timerResume(widget.sessionId)),
                      child: const Text('Resume'),
                    ),
                  const SizedBox(width: 12),
                  OutlinedButton(
                    onPressed: () => _do(timerEnd(widget.sessionId, elapsedNow)),
                    child: const Text('End'),
                  ),
                ])
              else
                FilledButton.icon(
                  icon: const Icon(Icons.replay),
                  label: const Text('Start a new timer'),
                  onPressed: () => _do(timerStart(widget.sessionId, widget.groupId, _minutes)),
                ),
              const SizedBox(height: 16),
              Text(
                _offsetKnown
                    ? 'Clock synced to server (offset ${_offset.inMilliseconds} ms)'
                    : 'Measuring server clock…',
                style: theme.textTheme.bodySmall,
              ),
              Text('Last change by ${t['updatedBy'] == uid ? 'you' : 'a member'}',
                  style: theme.textTheme.bodySmall),
            ]),
          );
        },
      ),
    );
  }
}
