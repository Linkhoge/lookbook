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
    final visibility = profile.data()?['profileVisibility'] == 'private'
        ? 'private'
        : 'campus';
    await _firestore.collection('publicProfiles').doc(uid).set({
      'username': cleanName,
      'usernameLower': cleanName.toLowerCase(),
      'visibility': visibility,
    });
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> search(
    String value,
  ) async {
    final query = value.trim().toLowerCase();
    if (query.isEmpty) return [];

    final result = await _firestore
        .collection('publicProfiles')
        .where('visibility', isEqualTo: 'campus')
        .where('usernameLower', isGreaterThanOrEqualTo: query)
        .where('usernameLower', isLessThan: '$query\uf8ff')
        .limit(20)
        .get();

    return result.docs.where((doc) => doc.id != _uid).toList();
  }

  Future<void> setProfileVisibility(String visibility) async {
    if (!const {'campus', 'private'}.contains(visibility)) {
      throw ArgumentError.value(visibility, 'visibility');
    }

    final uid = _uid;
    final userRef = _firestore.collection('users').doc(uid);
    final publicRef = _firestore.collection('publicProfiles').doc(uid);
    final user = await userRef.get();
    final username = user.data()?['username'];
    if (username is! String || username.trim().isEmpty) {
      throw StateError('A username is required to update profile visibility.');
    }

    final batch = _firestore.batch()
      ..set(userRef, {'profileVisibility': visibility}, SetOptions(merge: true))
      ..set(publicRef, {
        'username': username.trim(),
        'usernameLower': username.trim().toLowerCase(),
        'visibility': visibility,
      });
    await batch.commit();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> incomingRequests() {
    return _requests
        .where('recipientUid', isEqualTo: _uid)
        .where('status', isEqualTo: 'pending')
        .limit(100)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> outgoingRequests() {
    return _requests
        .where('senderUid', isEqualTo: _uid)
        .where('status', isEqualTo: 'pending')
        .limit(100)
        .snapshots();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> friends() {
    return _requests
        .where('participants', arrayContains: _uid)
        .where('status', isEqualTo: 'accepted')
        .limit(100)
        .snapshots();
  }

  Future<String> sendRequest({
    required String recipientUid,
    required String recipientName,
    required String senderName,
  }) async {
    final senderUid = _uid;
    if (recipientUid == senderUid) return 'pending';

    final reverseRequests = await _requests
        .where('senderUid', isEqualTo: recipientUid)
        .where('recipientUid', isEqualTo: senderUid)
        .limit(1)
        .get();
    if (reverseRequests.docs.isNotEmpty) {
      final reverse = reverseRequests.docs.first;
      final reverseStatus = reverse.data()['status'];
      if (reverseStatus == 'accepted') return 'accepted';
      if (reverseStatus == 'pending') {
        await reverse.reference.update({
          'status': 'accepted',
          'updatedAt': FieldValue.serverTimestamp(),
        });
        return 'accepted';
      }
    }

    final existingRequests = await _requests
        .where('senderUid', isEqualTo: senderUid)
        .where('recipientUid', isEqualTo: recipientUid)
        .limit(1)
        .get();
    if (existingRequests.docs.isNotEmpty) {
      final existing = existingRequests.docs.first;
      final status = existing.data()['status'];
      if (status == 'pending' || status == 'accepted') return status as String;

      await existing.reference.update({
        'status': 'pending',
        'updatedAt': FieldValue.serverTimestamp(),
      });
      return 'pending';
    }

    await _requests.doc('${senderUid}_$recipientUid').set({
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
