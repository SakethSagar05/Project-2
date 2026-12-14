// Screens 4–5: room list with filters + room detail with check in/out (F2, C1).
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/config.dart';
import '../data/repo.dart';
import '../logic/logic.dart';
import '../main.dart';

Color statusColor(RoomStatus s) => switch (s) {
      RoomStatus.available => Colors.green.shade600,
      RoomStatus.full => Colors.red.shade600,
      RoomStatus.stale => Colors.amber.shade700,
      RoomStatus.unknown => Colors.grey,
      RoomStatus.closed => Colors.grey.shade700,
    };

String ago(DateTime? t) {
  if (t == null) return 'never updated';
  final m = DateTime.now().difference(t).inMinutes;
  if (m < 1) return 'updated just now';
  if (m < 60) return 'updated $m min ago';
  return 'updated ${m ~/ 60} h ago';
}

RoomStatus statusOf(Map<String, dynamic> r) => roomStatus(
      occupancy: (r['occupancy'] as num? ?? 0).toInt(),
      capacity: (r['capacity'] as num? ?? 0).toInt(),
      updatedAt: ts(r['occupancyUpdatedAt']),
      now: DateTime.now(),
      closed: r['status'] == 'closed',
      staleAfterMinutes: staleMinutesConfig, // Remote Config
    );

class RoomsScreen extends StatefulWidget {
  const RoomsScreen({super.key});

  @override
  State<RoomsScreen> createState() => _RoomsScreenState();
}

class _RoomsScreenState extends State<RoomsScreen> {
  int _minSeats = 0;
  final Set<String> _amenities = {};
  bool _availableOnly = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Re-evaluate stale badges every 30 s even if no data changes.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    configVersion.addListener(_onConfig);
  }

  void _onConfig() => setState(() {});

  @override
  void dispose() {
    _tick?.cancel();
    configVersion.removeListener(_onConfig);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Rooms')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: roomsCol.orderBy('name').snapshots(),
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('Could not load rooms: ${snap.error}'));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final docs = snap.data!.docs;
          if (docs.isEmpty) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Text('No rooms yet.'),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: () => seedRooms().catchError((Object e) {
                    // The screen may be gone by the time the write fails.
                    if (context.mounted) showError(context, e);
                  }),
                  child: const Text('Load synthetic demo rooms'),
                ),
              ]),
            );
          }
          final allAmenities = <String>{
            for (final d in docs) ...List<String>.from(d['amenities'] ?? [])
          }.toList()
            ..sort();
          final filtered = docs.where((d) {
            final r = d.data();
            if ((r['capacity'] as num) < _minSeats) return false;
            final am = List<String>.from(r['amenities'] ?? []);
            if (!_amenities.every(am.contains)) return false;
            if (_availableOnly && statusOf(r) != RoomStatus.available) return false;
            return true;
          }).toList();
          return Column(children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(children: [
                for (final n in [0, 4, 6, 8])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(n == 0 ? 'Any size' : '$n+ seats'),
                      selected: _minSeats == n,
                      onSelected: (_) => setState(() => _minSeats = n),
                    ),
                  ),
                FilterChip(
                  label: const Text('Available now'),
                  selected: _availableOnly,
                  onSelected: (v) => setState(() => _availableOnly = v),
                ),
                for (final a in allAmenities)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: FilterChip(
                      label: Text(a),
                      selected: _amenities.contains(a),
                      onSelected: (v) => setState(
                          () => v ? _amenities.add(a) : _amenities.remove(a)),
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? const Center(child: Text('No rooms match these filters'))
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (context, i) {
                        final d = filtered[i];
                        final r = d.data();
                        final s = statusOf(r);
                        return Card(
                          margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                          child: ListTile(
                            title: Text(r['name'] as String),
                            subtitle: Row(children: [
                              Icon(Icons.circle, size: 10, color: statusColor(s)),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                    '${roomStatusLabel(s)} · ${r['occupancy']}/${r['capacity']} seats · ${ago(ts(r['occupancyUpdatedAt']))}'),
                              ),
                            ]),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => RoomDetailScreen(roomId: d.id))),
                          ),
                        );
                      },
                    ),
            ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Synthetic rooms · occupancy from in-app check-ins',
                  style: TextStyle(fontSize: 11, color: Colors.grey)),
            ),
          ]);
        },
      ),
    );
  }
}

class RoomDetailScreen extends ConsumerStatefulWidget {
  final String roomId;
  const RoomDetailScreen({super.key, required this.roomId});

  @override
  ConsumerState<RoomDetailScreen> createState() => _RoomDetailScreenState();
}

class _RoomDetailScreenState extends ConsumerState<RoomDetailScreen> {
  bool _busy = false;
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    // Refresh the "expires in" countdown once a minute.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    clearExpiredCheckins(widget.roomId).then((n) {
      if (n > 0 && mounted) showInfo(context, 'Cleared $n expired check-in(s)');
    }).catchError((_) {});
  }

  Future<void> _run(Future<void> Function() f, String ok) async {
    setState(() => _busy = true);
    try {
      await f();
      if (mounted) showInfo(context, ok);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider).value;
    final here = me?['checkedInRoomId'] == widget.roomId;
    return Scaffold(
      appBar: AppBar(title: const Text('Room')),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: roomsCol.doc(widget.roomId).snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final r = snap.data!.data();
          if (r == null) return const Center(child: Text('Room not found'));
          final s = statusOf(r);
          final t = Theme.of(context);
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(r['name'] as String, style: t.textTheme.headlineSmall),
            Text(r['building'] as String),
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.circle, size: 14, color: statusColor(s)),
              const SizedBox(width: 8),
              Text(roomStatusLabel(s), style: t.textTheme.titleMedium),
              const SizedBox(width: 8),
              Text('${r['occupancy']}/${r['capacity']} seats'),
            ]),
            Text(ago(ts(r['occupancyUpdatedAt'])), style: t.textTheme.bodySmall),
            if (s == RoomStatus.stale)
              Text(
                  'Last update is older than $staleMinutesConfig min, so the count may be wrong.',
                  style: const TextStyle(color: Colors.orange)),
            if (s == RoomStatus.unknown)
              const Text('No one has checked in yet, so occupancy is unknown.'),
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              for (final a in List<String>.from(r['amenities'] ?? [])) Chip(label: Text(a)),
            ]),
            const SizedBox(height: 16),
            StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: roomsCol.doc(widget.roomId).collection('checkins').snapshots(),
              builder: (context, cs) {
                final active = (cs.data?.docs ?? [])
                    .where((d) => (ts(d['expiresAt']) ?? DateTime(0)).isAfter(DateTime.now()))
                    .length;
                return Text('Active check-ins right now: $active',
                    style: t.textTheme.bodyMedium);
              },
            ),
            if (here)
              StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: roomsCol
                    .doc(widget.roomId)
                    .collection('checkins')
                    .doc(uid)
                    .snapshots(),
                builder: (context, cs) {
                  final exp = ts(cs.data?.data()?['expiresAt']);
                  if (exp == null) return const SizedBox.shrink();
                  final left = exp.difference(DateTime.now());
                  return Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        left.isNegative
                            ? 'Your check-in has expired'
                            : 'Your check-in expires in ${fmtRemaining(left)}',
                        style: t.textTheme.bodyMedium),
                  );
                },
              ),
            const SizedBox(height: 24),
            if (here)
              FilledButton.tonal(
                onPressed: _busy
                    ? null
                    : () => _run(() => checkOut(widget.roomId), 'Checked out'),
                child: const Text('Check out'),
              )
            else
              FilledButton(
                onPressed: _busy || s == RoomStatus.closed
                    ? null
                    : () => _run(() => checkIn(widget.roomId),
                        'Checked in. Expires in $checkinHours h'),
                child: const Text('Check in'),
              ),
            const SizedBox(height: 8),
            Text('Check-ins expire after $checkinHours hours so abandoned seats free up.',
                style: t.textTheme.bodySmall),
          ]);
        },
      ),
    );
  }
}
