// Screens 6–8: groups list, group detail, members-only chat (F3, F4, C2).
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/repo.dart';
import '../main.dart';
import 'session_screen.dart';

String myName(WidgetRef ref) => (ref.read(meProvider).value?['name'] as String?) ?? 'Student';
List<String> myCourses(WidgetRef ref) =>
    List<String>.from(ref.watch(meProvider).value?['courses'] ?? []);

class GroupsScreen extends ConsumerStatefulWidget {
  const GroupsScreen({super.key});

  @override
  ConsumerState<GroupsScreen> createState() => _GroupsScreenState();
}

class _GroupsScreenState extends ConsumerState<GroupsScreen> {
  String _search = '';

  Future<void> _create() async {
    final courses = myCourses(ref);
    String course = courses.isNotEmpty ? courses.first : '';
    final name = TextEditingController();
    final cap = TextEditingController(text: '6');
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Create course group'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: course,
              decoration: const InputDecoration(labelText: 'Course'),
              items: courses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
              onChanged: (v) => set(() => course = v!),
            ),
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Group name')),
            TextField(
                controller: cap,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Capacity (2–20)')),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Create')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await createGroup(course, name.text, int.tryParse(cap.text) ?? 0, myName(ref));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final courses = myCourses(ref);
    return Scaffold(
      appBar: AppBar(title: const Text('Groups')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('New group'),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search by course code or name',
                border: OutlineInputBorder()),
            onChanged: (v) => setState(() => _search = v.trim().toUpperCase()),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: groupsCol.orderBy('courseCode').snapshots(),
            builder: (context, snap) {
              if (snap.hasError) return Center(child: Text('${snap.error}'));
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              var docs = snap.data!.docs.where((d) {
                if (_search.isEmpty) return true;
                return (d['courseCode'] as String).toUpperCase().contains(_search) ||
                    (d['name'] as String).toUpperCase().contains(_search);
              }).toList();
              // C2: my groups first, then groups for my courses, then others.
              int rank(QueryDocumentSnapshot<Map<String, dynamic>> d) {
                if (List<String>.from(d['memberIds']).contains(uid)) return 0;
                if (courses.contains(d['courseCode'])) return 1;
                return 2;
              }
              docs.sort((a, b) => rank(a).compareTo(rank(b)));
              if (docs.isEmpty) {
                return const Center(
                    child: Text('No groups yet. Create one for your course.'));
              }
              return ListView(
                padding: const EdgeInsets.only(bottom: 80),
                children: [
                  for (final d in docs)
                    Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: CircleAvatar(
                            child: Text((d['courseCode'] as String).split(' ').first)),
                        title: Text(d['name'] as String),
                        subtitle: Text(
                            '${d['courseCode']} · ${d['memberCount']}/${d['capacity']} members'
                            '${rank(d) == 0 ? ' · Joined' : ''}'
                            '${d['ownerId'] == uid ? ' · Owner' : ''}'
                            '${d['memberCount'] >= d['capacity'] && rank(d) != 0 ? ' · Full' : ''}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => GroupDetailScreen(groupId: d.id))),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ]),
    );
  }
}

class GroupDetailScreen extends ConsumerWidget {
  final String groupId;
  const GroupDetailScreen({super.key, required this.groupId});

  /// Owner-only rename dialog (rules reject anyone else).
  Future<void> _rename(BuildContext context, String current) async {
    final ctrl = TextEditingController(text: current);
    final newName = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Rename group'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(labelText: 'Group name'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('Save')),
        ],
      ),
    );
    if (newName == null || newName.trim() == current || !context.mounted) return;
    await _act(context, () => renameGroup(groupId, newName), 'Group renamed');
  }

  /// Yes/no dialog used before destructive actions (leave, remove member).
  Future<bool> _confirm(
      BuildContext context, String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(action)),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _act(BuildContext context, Future<void> Function() f, [String? ok]) async {
    try {
      await f();
      if (ok != null && context.mounted) showInfo(context, ok);
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: groupsCol.doc(groupId).snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }
        final g = snap.data!.data();
        if (g == null) return const Scaffold(body: Center(child: Text('Group not found')));
        final ids = List<String>.from(g['memberIds']);
        final names = Map<String, dynamic>.from(g['memberNames'] ?? {});
        final isMember = ids.contains(uid);
        // Owner = the user who created the group; used to show rename/remove controls.
        final isOwner = g['ownerId'] == uid;
        final full = (g['memberCount'] as num) >= (g['capacity'] as num);
        final t = Theme.of(context);
        return Scaffold(
          appBar: AppBar(
            title: Text(g['name'] as String),
            actions: [
              if (isOwner)
                IconButton(
                  tooltip: 'Rename group',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _rename(context, g['name'] as String),
                ),
            ],
          ),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Text('${g['courseCode']} · ${g['memberCount']} of ${g['capacity']} members · Owner: ${g['ownerName']}'),
            const SizedBox(height: 8),
            Chip(
                label: Text(isOwner
                    ? 'You are the owner'
                    : isMember
                        ? 'You are a member'
                        : 'Not a member')),
            const SizedBox(height: 8),
            if (!isMember) ...[
              FilledButton(
                onPressed: full
                    ? null
                    : () => _act(context, () => joinGroup(groupId, myName(ref)), 'Joined'),
                child: Text(full ? 'Group is full' : 'Join group'),
              ),
              const SizedBox(height: 16),
              const ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Join to view'),
                subtitle: Text('Chat and sessions are visible to members only.'),
              ),
            ],
            if (isMember) ...[
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Chat'),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) =>
                                ChatScreen(groupId: groupId, title: g['name'] as String))),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.event),
                    label: const Text('Propose'),
                    onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => SessionEditor(
                                groupId: groupId,
                                groupName: g['name'] as String,
                                memberIds: ids,
                                names: names))),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              Text('Sessions', style: t.textTheme.titleMedium),
              SessionList(groupId: groupId, group: g),
            ],
            const SizedBox(height: 16),
            Text('Members', style: t.textTheme.titleMedium),
            for (final m in ids)
              ListTile(
                dense: true,
                leading: const Icon(Icons.person_outline),
                title: Text('${names[m] ?? 'Member'}${m == g['ownerId'] ? ' (owner)' : ''}'
                    '${m == uid ? ' · you' : ''}'),
                trailing: isOwner && m != uid
                    ? IconButton(
                        tooltip: 'Remove member',
                        icon: const Icon(Icons.person_remove_outlined),
                        onPressed: () async {
                          final go = await _confirm(context, 'Remove member?',
                              'Remove ${names[m] ?? 'member'} from this group?', 'Remove');
                          if (!go || !context.mounted) return;
                          await _act(context, () => removeMember(groupId, m),
                              'Removed ${names[m] ?? 'member'}');
                        },
                      )
                    : null,
              ),
            if (isMember && !isOwner)
              TextButton.icon(
                icon: const Icon(Icons.exit_to_app),
                label: const Text('Leave group'),
                onPressed: () async {
                  final go = await _confirm(context, 'Leave group?',
                      'You will lose access to the chat and sessions until you rejoin.', 'Leave');
                  if (!go || !context.mounted) return;
                  await _act(context, () => removeMember(groupId, uid), 'You left the group');
                  if (context.mounted) Navigator.pop(context);
                },
              ),
          ]),
        );
      },
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  final String groupId;
  final String title;
  const ChatScreen({super.key, required this.groupId, required this.title});

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();

  Future<void> _send() async {
    final t = _text.text;
    _text.clear();
    try {
      await sendMessage(widget.groupId, t, myName(ref));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fmt = DateFormat('MMM d, h:mm a');
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Expanded(
          child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: messagesCol(widget.groupId)
                .orderBy('createdAt', descending: true)
                .limit(200)
                .snapshots(includeMetadataChanges: true),
            builder: (context, snap) {
              if (snap.hasError) {
                // T2: rules deny reads for non-members.
                return const Center(child: Text('Join to view this chat'));
              }
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final docs = snap.data!.docs;
              final offline = snap.data!.metadata.isFromCache;
              return Column(children: [
                if (offline)
                  Container(
                    width: double.infinity,
                    color: Colors.amber.shade100,
                    padding: const EdgeInsets.all(6),
                    child: const Text('Offline — messages will send when you reconnect',
                        textAlign: TextAlign.center),
                  ),
                Expanded(
                  child: ListView.builder(
                    reverse: true,
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final d = docs[i];
                      final m = d.data();
                      final mine = m['senderId'] == uid;
                      final pending = d.metadata.hasPendingWrites;
                      final deleted = m['deleted'] == true;
                      final at = ts(m['createdAt']) ?? ts(m['clientAt']);
                      return Align(
                        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                        child: GestureDetector(
                          onLongPress: mine && !deleted
                              ? () => deleteMessage(widget.groupId, d.id)
                                      .catchError((Object e) {
                                    if (context.mounted) showError(context, e);
                                  })
                              : null,
                          child: Container(
                            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            padding: const EdgeInsets.all(10),
                            constraints: const BoxConstraints(maxWidth: 280),
                            decoration: BoxDecoration(
                              color: mine
                                  ? Theme.of(context).colorScheme.primaryContainer
                                  : Colors.grey.shade200,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!mine)
                                  Text(m['senderName'] as String? ?? '',
                                      style: const TextStyle(
                                          fontSize: 11, fontWeight: FontWeight.bold)),
                                Text(deleted ? 'message removed' : m['text'] as String,
                                    style: deleted
                                        ? const TextStyle(
                                            fontStyle: FontStyle.italic, color: Colors.grey)
                                        : null),
                                Text(
                                    pending
                                        ? 'Pending…'
                                        : (at == null ? '' : fmt.format(at)),
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: pending ? Colors.orange : Colors.grey)),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ]);
            },
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  maxLength: 1000,
                  decoration: const InputDecoration(
                      hintText: 'Message', counterText: '', border: OutlineInputBorder()),
                  onSubmitted: (_) => _send(),
                ),
              ),
              IconButton(icon: const Icon(Icons.send), onPressed: _send, tooltip: 'Send'),
            ]),
          ),
        ),
        const Text('Long-press your own message to delete it',
            style: TextStyle(fontSize: 10, color: Colors.grey)),
      ]),
    );
  }
}
