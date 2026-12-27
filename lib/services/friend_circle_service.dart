import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class FriendCircleService {
  FriendCircleService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String get _uid {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('Sign in to use friend circles.');
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _requests =>
      _firestore.collection('friendRequests');

  Future<void> ensureProfileIndex() async {
    final uid = _uid;
    final profile = await _firestore.collection('users').doc(uid).get();
    final username = profile.data()?['username'];
    if (username is! String || username.trim().isEmpty) return;

    final cleanName = username.trim();
    await _firestore.collection('publicProfiles').doc(uid).set({
      'username': cleanName,
      'usernameLower': cleanName.toLowerCase(),
    });
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> search(
    String value,
  ) async {
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return [];

    final result = await _firestore
        .collection('publicProfiles')
        .where('usernameLower', isGreaterThanOrEqualTo: query)
        .where('usernameLower', isLessThan: '$query\uf8ff')
        .limit(20)
        .get();

    return result.docs.where((doc) => doc.id != _uid).toList();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> incomingRequests() {
    return _requests.where('recipientUid', isEqualTo: _uid).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> outgoingRequests() {
    return _requests.where('senderUid', isEqualTo: _uid).snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> friends() {
    return _requests.where('participants', arrayContains: _uid).snapshots();
  }

  Future<String> sendRequest({
    required String recipientUid,
    required String recipientName,
    required String senderName,
  }) async {
    final senderUid = _uid;
    if (recipientUid == senderUid) return 'pending';

    final reverse = _requests.doc('${recipientUid}_$senderUid');
    final reverseSnapshot = await reverse.get();
    final reverseStatus = reverseSnapshot.data()?['status'];
    if (reverseStatus == 'accepted') return 'accepted';
    if (reverseStatus == 'pending') {
      await reverse.update({
        'status': 'accepted',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return 'accepted';
    }

    final ref = _requests.doc('${senderUid}_$recipientUid');
    final existing = await ref.get();
    final status = existing.data()?['status'];
    if (status == 'pending' || status == 'accepted') return status as String;

    if (existing.exists) {
      await ref.update({
        'status': 'pending',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return 'pending';
    }

    await ref.set({
      'senderUid': senderUid,
      'senderName': senderName,
      'recipientUid': recipientUid,
      'recipientName': recipientName,
      'participants': [senderUid, recipientUid],
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return 'pending';
  }

  Future<void> setRequestStatus(String requestId, String status) async {
    if (!const {'accepted', 'declined', 'cancelled'}.contains(status)) {
      throw ArgumentError.value(status, 'status');
    }

    await _requests.doc(requestId).update({
      'status': status,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
