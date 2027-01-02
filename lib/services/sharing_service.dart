import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class SharingService {
  SharingService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  String get _uid {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('sign in to share a post');
    return uid;
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> campusPosts() {
    return _firestore
        .collection('sharedPosts')
        .where('audience', isEqualTo: 'campus')
        .orderBy('createdAt', descending: true)
        .limit(50)
        .snapshots();
  }

  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  friendPosts() async* {
    final uid = _uid;
    final accepted = await _firestore
        .collection('friendRequests')
        .where('participants', arrayContains: uid)
        .where('status', isEqualTo: 'accepted')
        .limit(30)
        .get();
    final friendIds = accepted.docs
        .map((doc) {
          final data = doc.data();
          return data['senderUid'] == uid
              ? data['recipientUid'] as String?
              : data['senderUid'] as String?;
        })
        .whereType<String>()
        .toList();
    if (friendIds.isEmpty) {
      yield [];
      return;
    }
    final controller =
        StreamController<List<QueryDocumentSnapshot<Map<String, dynamic>>>>();
    final posts = <String, QueryDocumentSnapshot<Map<String, dynamic>>>{};
    final subscriptions =
        <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
    for (final friendId in friendIds) {
      subscriptions.add(
        _firestore
            .collection('sharedPosts')
            .where('audience', isEqualTo: 'friends')
            .where('authorUid', isEqualTo: friendId)
            .orderBy('createdAt', descending: true)
            .limit(20)
            .snapshots()
            .listen((snapshot) {
              posts.removeWhere(
                (_, post) => post.data()['authorUid'] == friendId,
              );
              for (final post in snapshot.docs) {
                posts[post.id] = post;
              }
              final sorted = posts.values.toList()
                ..sort((a, b) {
                  final aTime = a.data()['createdAt'];
                  final bTime = b.data()['createdAt'];
                  if (aTime is! Timestamp || bTime is! Timestamp) return 0;
                  return bTime.compareTo(aTime);
                });
              controller.add(sorted);
            }, onError: controller.addError),
      );
    }
    try {
      yield* controller.stream;
    } finally {
      for (final subscription in subscriptions) {
        await subscription.cancel();
      }
      await controller.close();
    }
  }

  Future<void> share({
    required String caption,
    required String audience,
  }) async {
    if (!const {'campus', 'friends'}.contains(audience)) {
      throw ArgumentError.value(audience, 'audience');
    }
    final cleanCaption = caption.trim();
    if (cleanCaption.isEmpty || cleanCaption.length > 500) {
      throw const FormatException(
        'caption must be between 1 and 500 characters',
      );
    }
    final uid = _uid;
    final profile = await _firestore
        .collection('publicProfiles')
        .doc(uid)
        .get();
    final name = profile.data()?['username'];
    if (name is! String || name.isEmpty) {
      throw StateError('set a username before sharing');
    }

    await _firestore.collection('sharedPosts').add({
      'authorUid': uid,
      'authorName': name,
      'caption': cleanCaption,
      'audience': audience,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }
}
