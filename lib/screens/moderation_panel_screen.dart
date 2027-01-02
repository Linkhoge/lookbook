import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/moderation_service.dart';

class ModerationPanelScreen extends StatefulWidget {
  const ModerationPanelScreen({super.key});

  @override
  State<ModerationPanelScreen> createState() => _ModerationPanelScreenState();
}

class _ModerationPanelScreenState extends State<ModerationPanelScreen> {
  final _service = ModerationService();
  late final Future<bool> _isAdmin = _checkAdmin();
  late final _reports = _service.openReports();
  final Set<String> _working = {};

  Future<bool> _checkAdmin() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    final token = await user.getIdTokenResult(true);
    return token.claims?['admin'] == true;
  }

  Future<void> _update(String id, String status) async {
    if (_working.contains(id)) return;
    setState(() => _working.add(id));
    try {
      await _service.updateReport(
        reportId: id,
        status: status,
        moderatorNote: '',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('could not update report')),
        );
      }
    } finally {
      if (mounted) setState(() => _working.remove(id));
    }
  }

  Widget _body() {
    return StreamBuilder(
      stream: _reports,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('could not load reports'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final reports = snapshot.data!.docs;
        if (reports.isEmpty) {
          return const Center(child: Text('no open reports'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: reports.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final report = reports[index];
            final data = report.data();
            final busy = _working.contains(report.id);
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${data['targetType'] ?? 'content'} report · ${data['reason'] ?? 'other'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'target: ${data['targetId'] ?? data['targetUid'] ?? 'unknown'}',
                    ),
                    Text('reported account: ${data['targetUid'] ?? 'unknown'}'),
                    if ((data['details'] as String? ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(data['details'] as String),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _update(report.id, 'reviewed'),
                          child: const Text('mark reviewed'),
                        ),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => _update(report.id, 'dismissed'),
                          child: const Text('dismiss'),
                        ),
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => _update(report.id, 'actioned'),
                          child: const Text('take action'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _isAdmin,
      builder: (context, snapshot) {
        final allowed = snapshot.data == true;
        return Scaffold(
          appBar: AppBar(title: const Text('moderation')),
          body: snapshot.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : allowed
              ? _body()
              : const Center(child: Text('moderator access required')),
        );
      },
    );
  }
}
