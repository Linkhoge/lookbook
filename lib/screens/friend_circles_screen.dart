import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/friend_circle_service.dart';

class FriendCirclesScreen extends StatefulWidget {
  const FriendCirclesScreen({super.key, this.topContent});

  final Widget? topContent;

  @override
  State<FriendCirclesScreen> createState() => _FriendCirclesScreenState();
}

class _FriendCirclesScreenState extends State<FriendCirclesScreen> {
  static const _ink = Color(0xFF1B2432);
  static const _muted = Color(0xFF7D818B);

  final _service = FriendCircleService();
  final _searchController = TextEditingController();
  List<QueryDocumentSnapshot<Map<String, dynamic>>> _results = [];
  bool _searching = false;
  String? _searchError;
  final Set<String> _working = {};
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _incoming;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _outgoing;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _friendsStream;

  @override
  void initState() {
    super.initState();
    _incoming = _service.incomingRequests();
    _outgoing = _service.outgoingRequests();
    _friendsStream = _service.friends();
    _service.ensureProfileIndex().catchError((Object error) {
      if (mounted) {
        setState(() => _searchError = 'Could not load your profile.');
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    if (_searching) return;
    setState(() {
      _searching = true;
      _searchError = null;
    });

    try {
      final results = await _service.search(_searchController.text);
      if (mounted) setState(() => _results = results);
    } catch (_) {
      if (mounted) setState(() => _searchError = 'Could not search usernames.');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _changeRequest(String id, String status) async {
    if (_working.contains(id)) return;
    setState(() => _working.add(id));

    try {
      await _service.setRequestStatus(id, status);
    } catch (_) {
      if (mounted) _message('Could not update the request.');
    } finally {
      if (mounted) setState(() => _working.remove(id));
    }
  }

  Future<void> _sendRequest(
    QueryDocumentSnapshot<Map<String, dynamic>> profile,
  ) async {
    final username = profile.data()['username'] as String? ?? 'Student';
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null || _working.contains(profile.id)) return;
    setState(() => _working.add(profile.id));

    try {
      final me = await FirebaseFirestore.instance
          .collection('publicProfiles')
          .doc(uid)
          .get();
      final myName = me.data()?['username'] as String? ?? 'Student';
      final result = await _service.sendRequest(
        recipientUid: profile.id,
        recipientName: username,
        senderName: myName,
      );
      if (mounted) {
        _message(
          result == 'accepted'
              ? 'You are friends now.'
              : 'Friend request sent.',
        );
      }
    } catch (_) {
      if (mounted) _message('Could not send the request.');
    } finally {
      if (mounted) setState(() => _working.remove(profile.id));
    }
  }

  void _message(String value) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(value)));
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(
        color: _ink,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  Widget _requestList({
    required Stream<QuerySnapshot<Map<String, dynamic>>> stream,
    required String status,
    required bool incoming,
  }) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Requests are unavailable.',
            style: TextStyle(color: _muted, fontSize: 12),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final docs = snapshot.data!.docs
            .where((doc) => doc.data()['status'] == status)
            .toList();
        if (docs.isEmpty) {
          return Text(
            incoming ? 'No requests right now.' : 'No outgoing requests.',
            style: const TextStyle(color: _muted, fontSize: 12),
          );
        }

        return Column(
          children: [
            for (final doc in docs)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                title: Text(
                  '@${doc.data()[incoming ? 'senderName' : 'recipientName'] ?? 'student'}',
                ),
                subtitle: Text(
                  incoming ? 'Wants to join your circle' : 'Request sent',
                ),
                trailing: incoming
                    ? Wrap(
                        spacing: 4,
                        children: [
                          TextButton(
                            onPressed: _working.contains(doc.id)
                                ? null
                                : () => _changeRequest(doc.id, 'declined'),
                            child: const Text('Decline'),
                          ),
                          TextButton(
                            onPressed: _working.contains(doc.id)
                                ? null
                                : () => _changeRequest(doc.id, 'accepted'),
                            child: const Text('Accept'),
                          ),
                        ],
                      )
                    : TextButton(
                        onPressed: _working.contains(doc.id)
                            ? null
                            : () => _changeRequest(doc.id, 'cancelled'),
                        child: const Text('Cancel'),
                      ),
              ),
          ],
        );
      },
    );
  }

  Widget _friends() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _friendsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Text(
            'Your friend circle is unavailable.',
            style: TextStyle(color: _muted, fontSize: 12),
          );
        }
        if (!snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Center(child: CircularProgressIndicator()),
          );
        }

        final uid = FirebaseAuth.instance.currentUser?.uid;
        final friends = snapshot.data!.docs
            .where((doc) => doc.data()['status'] == 'accepted')
            .toList();
        if (friends.isEmpty) {
          return const Text(
            'Your circle is empty. Search a username to add a friend.',
            style: TextStyle(color: _muted, fontSize: 12),
          );
        }

        return Column(
          children: [
            for (final doc in friends)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                title: Text(
                  '@${doc.data()[doc.data()['senderUid'] == uid ? 'recipientName' : 'senderName'] ?? 'student'}',
                ),
                subtitle: const Text('Friend'),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        if (widget.topContent != null) widget.topContent!,
        const Text(
          'Friends',
          style: TextStyle(
            color: _ink,
            fontSize: 20,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Find students by username and build your circle.',
          style: TextStyle(color: _muted, fontSize: 12),
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: const InputDecoration(
                  hintText: 'Search username',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Search',
              onPressed: _searching ? null : _search,
              icon: _searching
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
            ),
          ],
        ),
        if (_searchError != null) ...[
          const SizedBox(height: 8),
          Text(_searchError!, style: const TextStyle(color: Colors.red)),
        ],
        for (final profile in _results)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const CircleAvatar(child: Icon(Icons.person_outline)),
            title: Text('@${profile.data()['username'] ?? 'student'}'),
            trailing: TextButton(
              onPressed: _working.contains(profile.id)
                  ? null
                  : () => _sendRequest(profile),
              child: Text(_working.contains(profile.id) ? 'Sending' : 'Add'),
            ),
          ),
        _sectionTitle('Requests for you'),
        _requestList(stream: _incoming, status: 'pending', incoming: true),
        _sectionTitle('Sent requests'),
        _requestList(stream: _outgoing, status: 'pending', incoming: false),
        _sectionTitle('Your circle'),
        _friends(),
      ],
    );
  }
}
