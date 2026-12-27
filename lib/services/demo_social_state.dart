/*
 * Shared demo interactions.
 * No Firestore writes or real user notifications.
 */

import 'package:flutter/foundation.dart';

class DemoSocialState extends ChangeNotifier {
  DemoSocialState._();

  static final instance = DemoSocialState._();

  bool liked = false;
  bool blocked = false;
  bool postsHidden = false;

  void like() {
    if (blocked || liked) return;
    liked = true;
    notifyListeners();
  }

  void toggleLike() {
    if (blocked) return;
    liked = !liked;
    notifyListeners();
  }

  void toggleBlock() {
    blocked = !blocked;
    notifyListeners();
  }

  void hidePosts() {
    postsHidden = true;
    notifyListeners();
  }

  void showPosts() {
    postsHidden = false;
    notifyListeners();
  }

  void reset() {
    liked = false;
    blocked = false;
    postsHidden = false;
    notifyListeners();
  }
}
