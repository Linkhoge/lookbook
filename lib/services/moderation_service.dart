import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ModerationService {
  ModerationService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String get _uid {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('sign in to manage safety settings');
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _blocks =>
      _firestore.collection('users').doc(_uid).collection('blocked');

  Stream<QuerySnapshot<Map<String, dynamic>>> blockedUsers() =>
      _blocks.snapshots();

  Future<void> block(String targetUid) async {
    if (targetUid == _uid) throw ArgumentError('you cannot block yourself');
    await _blocks.doc(targetUid).set({
      'targetUid': targetUid,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unblock(String targetUid) => _blocks.doc(targetUid).delete();

  Future<void> report({
    required String targetUid,
    required String targetType,
    required String targetId,
    required String reason,
    String details = '',
  }) async {
    if (targetUid == _uid) throw ArgumentError('you cannot report yourself');
    await _firestore.collection('reports').add({
      'reporterUid': _uid,
      'targetUid': targetUid,
      'targetType': targetType,
      'targetId': targetId,
      'reason': reason,
      'details': details.trim(),
      'status': 'open',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
