/*
 * Home-screen demo with shared social interactions
 * and a delayed test message notification.
 * Author: Ariel Fajimiyo
 */

import 'dart:async';

import 'package:camera/camera.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../models/in_app_notification.dart';
import '../services/demo_social_state.dart';
import '../services/in_app_notification_service.dart';
import '../services/moderation_service.dart';
import '../services/sharing_service.dart';

import 'camera_screen.dart';
import 'friend_circles_screen.dart';
import 'profile_screen.dart';
import 'radar_challenge.dart';
import 'welcome_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.showLoginNotification = false,
  });

  final bool showLoginNotification;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HeartBurst {
  const _HeartBurst(this.id, this.position);

  final int id;
  final Offset position;
}

class _HomeScreenState extends State<HomeScreen> {
  static const _background = Color(0xFFFAFAF8);
  static const _ink = Color(0xFF1B2432);
  static const _muted = Color(0xFF7D818B);
  static const _line = Color(0xFFE2E3E7);
  static const _gold = Color(0xFFCCA251);

  final _social = DemoSocialState.instance;
  final _sharing = SharingService();
  final _moderation = ModerationService();
  late final _campusPosts = _sharing.campusPosts();
  late final _friendPosts = _sharing.friendPosts();
  late final _blockedUsers = _moderation.blockedUsers();
  final List<_HeartBurst> _hearts = [];
  XFile? _cameraDraft;

  Timer? _loginNotificationTimer;

  int _tab = 0;
  int _feedTab = 0;
  int _heartId = 0;

  bool _signingOut = false;

  Offset _doubleTapPosition = const Offset(120, 120);

  Future<void> _sharePost() async {
    final controller = TextEditingController();
    var audience = 'campus';
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: const Text('share a fit'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                maxLength: 500,
                maxLines: 4,
                decoration: const InputDecoration(
                  hintText: 'what are you wearing?',
                  border: OutlineInputBorder(),
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: audience,
                decoration: const InputDecoration(labelText: 'share with'),
                items: const [
                  DropdownMenuItem(value: 'campus', child: Text('campus')),
                  DropdownMenuItem(value: 'friends', child: Text('friend circle')),
                ],
                onChanged: saving
                    ? null
                    : (value) => updateDialog(() => audience = value ?? 'campus'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: const Text('cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      updateDialog(() => saving = true);
                      try {
                        await _sharing.share(
                          caption: controller.text,
                          audience: audience,
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                        if (mounted) _message('post shared');
                      } catch (_) {
                        updateDialog(() => saving = false);
                        if (mounted) _message('could not share this post');
                      }
                    },
              child: Text(saving ? 'sharing' : 'share'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
  }

  Future<void> _blockUser(String uid) async {
    final shouldBlock = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('block this student?'),
        content: const Text('their shared posts will be hidden from your feeds.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('block')),
        ],
      ),
    );
    if (shouldBlock != true) return;
    try {
      await _moderation.block(uid);
      if (mounted) _message('student blocked');
    } catch (_) {
      if (mounted) _message('could not block this student');
    }
  }

  Future<void> _reportPost(String postId, String uid) async {
    var reason = 'spam';
    final details = TextEditingController();
    final submit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, updateDialog) => AlertDialog(
          title: const Text('report post'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: reason,
                items: const [
                  DropdownMenuItem(value: 'spam', child: Text('spam')),
                  DropdownMenuItem(value: 'harassment', child: Text('harassment')),
                  DropdownMenuItem(value: 'inappropriate', child: Text('inappropriate content')),
                  DropdownMenuItem(value: 'other', child: Text('other')),
                ],
                onChanged: (value) => updateDialog(() => reason = value ?? 'spam'),
              ),
              TextField(controller: details, maxLength: 500, maxLines: 3, decoration: const InputDecoration(hintText: 'details (optional)')),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('cancel')),
            FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('send report')),
          ],
        ),
      ),
    );
    if (submit == true) {
      try {
        await _moderation.report(
          targetUid: uid,
          targetType: 'post',
          targetId: postId,
          reason: reason,
          details: details.text,
        );
        if (mounted) _message('report sent to the moderation team');
      } catch (_) {
        if (mounted) _message('could not send the report');
      }
    }
    details.dispose();
  }

  Widget _postOptions(String postId, String uid) {
    return PopupMenuButton<String>(
      onSelected: (action) {
        if (action == 'report') _reportPost(postId, uid);
        if (action == 'block') _blockUser(uid);
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'report', child: Text('report post')),
        PopupMenuItem(value: 'block', child: Text('block student')),
      ],
    );
  }

  void _log(String text) {
    debugPrint('[TEST MESSAGE] $text');
  }

  @override
  void initState() {
    super.initState();

    _social.addListener(_refresh);

    _log(
      'Home opened. '
      'showLoginNotification=${widget.showLoginNotification}',
    );

    if (!widget.showLoginNotification) {
      _log('Not scheduled: login notification flag is false.');
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _log('Not scheduled: Home is no longer mounted.');
        return;
      }

      final uid = FirebaseAuth.instance.currentUser?.uid;

      if (uid == null) {
        _log('Not scheduled: no signed-in Firebase user.');
        return;
      }

      _log('Timer scheduled for 4 seconds.');

      _loginNotificationTimer = Timer(
        const Duration(seconds: 4),
        () {
          _loginNotificationTimer = null;
          _log('Timer fired.');

          if (!mounted) {
            _log('Skipped: Home is no longer mounted.');
            return;
          }

          if (_signingOut) {
            _log('Skipped: signing out.');
            return;
          }

          if (FirebaseAuth.instance.currentUser?.uid != uid) {
            _log('Skipped: signed-in user changed.');
            return;
          }

          final lifecycle =
              WidgetsBinding.instance.lifecycleState;

          _log('App lifecycle: $lifecycle');

          if (lifecycle != null &&
              lifecycle != AppLifecycleState.resumed) {
            _log(
              'Skipped: app is not active. '
              'Return to Home and tap the test message icon. '
              'The automatic timer does not retry.',
            );
            return;
          }

          _showTestMessage(source: 'automatic timer');
        },
      );
    });
  }

  void _showTestMessage({required String source}) {
    _log('Test requested by $source.');

    if (!mounted) {
      _log('Skipped: Home is no longer mounted.');
      return;
    }

    if (_signingOut) {
      _log('Skipped: signing out.');
      return;
    }

    if (FirebaseAuth.instance.currentUser == null) {
      _log('Skipped: no signed-in Firebase user.');
      _message('Sign in before testing the message.');
      return;
    }

    try {
      _log(
        'Calling notification service: '
        'Student — this is a test message',
      );

      InAppNotificationService.instance.show(
        const InAppNotification(
          title: 'Student',
          message: 'this is a test message',
          type: InAppNotificationType.message,
          duration: Duration(seconds: 10),
        ),
      );

      _log(
        'Service.show() returned. '
        'This confirms the call completed, '
        'not that the banner rendered.',
      );
    } catch (error, stackTrace) {
      _log('Notification call failed: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (mounted) {
        _message(
          'Could not show the test message. Check the console.',
        );
      }
    }
  }

  void _refresh() {
    if (mounted) {
      setState(() {});
    }
  }

  void _message(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(text)),
      );
  }

  void _openStudent() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const ProfileScreen(
          data: ProfileData.demoStudent,
        ),
      ),
    );
  }

  Future<void> _openCamera() async {
    final photo = await Navigator.of(context).push<XFile>(
      MaterialPageRoute(builder: (_) => const CameraScreen()),
    );

    if (!mounted || photo == null) return;
    setState(() => _cameraDraft = photo);
    _message('photo added to your drafts');
  }

  void _doubleLike() {
    if (_social.blocked) return;

    _social.like();

    if (MediaQuery.of(context).disableAnimations) return;

    final burst = _HeartBurst(
      _heartId++,
      _doubleTapPosition,
    );

    setState(() {
      // Limit simultaneous heart animations.
      if (_hearts.length >= 12) {
        _hearts.removeAt(0);
      }

      _hearts.add(burst);
    });

    Future<void>.delayed(
      const Duration(milliseconds: 800),
      () {
        if (!mounted) return;

        setState(() {
          _hearts.removeWhere(
            (heart) => heart.id == burst.id,
          );
        });
      },
    );
  }

  void _postAction(String action) {
    switch (action) {
      case 'hide':
        _social.hidePosts();
        _message('Student’s posts hidden for this session.');
        break;

      case 'block':
        _social.toggleBlock();
        _message('Student blocked for this session.');
        break;
    }
  }

  void _openUpload() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Upload',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                ListTile(
                  leading: const Icon(
                    Icons.checkroom_outlined,
                  ),
                  title: const Text('Clothing item'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();

                    setState(() {
                      _tab = 1;
                    });

                    _message('Upload is not connected yet.');
                  },
                ),
                ListTile(
                  leading: const Icon(
                    Icons.photo_camera_outlined,
                  ),
                  title: const Text('Outfit post'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    _sharePost();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _signOut() async {
    if (_signingOut) return;

    setState(() {
      _signingOut = true;
    });

    _log('Signing out. Cancelling any pending test timer.');

    _loginNotificationTimer?.cancel();
    _loginNotificationTimer = null;

    try {
      InAppNotificationService.instance.dismiss();
      await FirebaseAuth.instance.signOut();

      if (!mounted) return;

      _social.reset();

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(
          builder: (_) => const WelcomeScreen(),
        ),
        (_) => false,
      );
    } catch (error, stackTrace) {
      _log('Sign-out failed: $error');
      debugPrintStack(stackTrace: stackTrace);

      if (!mounted) return;

      setState(() {
        _signingOut = false;
      });

      _message('Could not sign out. Try again.');
    }
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'LOOKBOOK',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _ink,
                fontSize: 25,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Test Student message',
            onPressed: _signingOut
                ? null
                : () {
                    _showTestMessage(
                      source: 'manual message button',
                    );
                  },
            icon: const Icon(
              Icons.chat_bubble_outline_rounded,
              color: _ink,
            ),
          ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: _openUpload,
            style: FilledButton.styleFrom(
              backgroundColor: _ink,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            child: const Text('+ Upload'),
          ),
        ],
      ),
    );
  }

  Widget _tabs() {
    const labels = [
      'Campus',
      'Friends',
      'Challenges',
    ];

    return Row(
      children: [
        for (var i = 0; i < labels.length; i++)
          Expanded(
            child: TextButton(
              onPressed: () {
                setState(() {
                  _feedTab = i;
                });
              },
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    labels[i],
                    style: TextStyle(
                      color: _feedTab == i ? _ink : _muted,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 7),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 2,
                    width: _feedTab == i ? 32 : 0,
                    color: _gold,
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _photo() {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onDoubleTapDown: (details) {
        _doubleTapPosition = details.localPosition;
      },
      onDoubleTap: _doubleLike,
      child: Container(
        height: 260,
        width: double.infinity,
        clipBehavior: Clip.hardEdge,
        decoration: BoxDecoration(
          color: const Color(0xFFEAEBED),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.image_outlined,
                    color: _muted,
                    size: 32,
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Outfit photo',
                    style: TextStyle(
                      color: _muted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            for (final heart in _hearts)
              Positioned(
                key: ValueKey(heart.id),
                left: heart.position.dx - 36,
                top: heart.position.dy - 36,
                child: IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(
                      begin: 0.0,
                      end: 1.0,
                    ),
                    duration: const Duration(milliseconds: 750),
                    builder: (context, progress, child) {
                      final opacity = progress < 0.6
                          ? 1.0
                          : ((1 - progress) / 0.4)
                              .clamp(0.0, 1.0)
                              .toDouble();

                      final scale = progress < 0.2
                          ? 0.5 + progress * 3
                          : 1.1;

                      return Opacity(
                        opacity: opacity,
                        child: Transform.translate(
                          offset: Offset(0, -progress * 45),
                          child: Transform.rotate(
                            angle: heart.id.isEven ? -0.15 : 0.15,
                            child: Transform.scale(
                              scale: scale,
                              child: child,
                            ),
                          ),
                        ),
                      );
                    },
                    child: const Icon(
                      Icons.favorite_rounded,
                      color: Colors.white,
                      size: 72,
                      shadows: [
                        Shadow(
                          color: Colors.black26,
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _post() {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: _line),
          bottom: BorderSide(color: _line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _openStudent,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: Color(0xFFEFF1F7),
                          child: Text(
                            'S',
                            style: TextStyle(
                              color: _ink,
                              fontSize: 14,
                            ),
                          ),
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                                CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Student',
                                style: TextStyle(
                                  color: _ink,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                '@student · Demo post',
                                style: TextStyle(
                                  color: _muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Post options',
                onSelected: _postAction,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'hide',
                    child: Text('Hide posts'),
                  ),
                  PopupMenuItem(
                    value: 'block',
                    child: Text('Block Student'),
                  ),
                ],
                icon: const Icon(
                  Icons.more_horiz,
                  color: _muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Lecture fit. Keeping it simple today.',
            style: TextStyle(
              color: _ink,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 12),
          _photo(),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Lectures · Campus casual',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 11,
                  ),
                ),
              ),
              IconButton(
                tooltip: _social.liked ? 'Unlike' : 'Like',
                onPressed: _social.toggleLike,
                icon: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  transitionBuilder: (child, animation) {
                    return ScaleTransition(
                      scale: animation,
                      child: child,
                    );
                  },
                  child: Icon(
                    _social.liked
                        ? Icons.favorite_rounded
                        : Icons.favorite_border_rounded,
                    key: ValueKey(_social.liked),
                    color: _social.liked
                        ? const Color(0xFFB95262)
                        : _muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _challengeBanner() {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 20,
        vertical: 6,
      ),
      title: const Text(
        'Campus discovery',
        style: TextStyle(
          color: _ink,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: const Text(
        'Photo spots · work in progress',
        style: TextStyle(
          color: _muted,
          fontSize: 12,
        ),
      ),
      trailing: const Icon(
        Icons.north_east,
        size: 18,
        color: _muted,
      ),
      onTap: () {
        setState(() {
          _feedTab = 2;
        });
      },
    );
  }

  Widget _sharedCampusPosts() {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _campusPosts,
      builder: (context, snapshot) {
        if (snapshot.hasError || !snapshot.hasData) return const SizedBox.shrink();
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _blockedUsers,
          builder: (context, blocks) {
            final blocked = blocks.data?.docs.map((doc) => doc.id).toSet() ?? {};
            final posts = snapshot.data!.docs.where(
              (doc) => !blocked.contains(doc.data()['authorUid']),
            );
            return Column(
              children: [
                for (final doc in posts)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      border: Border.all(color: _line),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text('@${doc.data()['authorName'] ?? 'student'}', style: const TextStyle(color: _ink, fontWeight: FontWeight.w600))),
                            _postOptions(doc.id, doc.data()['authorUid'] as String? ?? ''),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(doc.data()['caption'] as String? ?? '', style: const TextStyle(color: _ink)),
                        const SizedBox(height: 8),
                        const Text('shared with campus', style: TextStyle(color: _muted, fontSize: 11)),
                      ],
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _friends() {
    return FriendCirclesScreen(topContent: _sharedFriendPosts());
  }

  Widget _sharedFriendPosts() {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _friendPosts,
      builder: (context, snapshot) {
        if (snapshot.hasError || !snapshot.hasData || snapshot.data!.isEmpty) {
          return const SizedBox.shrink();
        }
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _blockedUsers,
          builder: (context, blocks) {
            final blocked = blocks.data?.docs.map((doc) => doc.id).toSet() ?? {};
            final posts = snapshot.data!
                .where((doc) => !blocked.contains(doc.data()['authorUid']))
                .toList();
            if (posts.isEmpty) return const SizedBox.shrink();
            return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('fits from your circle', style: TextStyle(color: _ink, fontWeight: FontWeight.w600)),
              for (final doc in posts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('@${doc.data()['authorName'] ?? 'student'}'),
                  subtitle: Text(doc.data()['caption'] as String? ?? ''),
                  trailing: _postOptions(doc.id, doc.data()['authorUid'] as String? ?? ''),
                ),
            ],
          ),
            );
          },
        );
      },
    );
  }

  Widget _cameraDraftCard() {
    final photo = _cameraDraft;
    if (photo == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: _line),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 58,
              height: 58,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: FutureBuilder(
                  future: photo.readAsBytes(),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const ColoredBox(
                        color: Color(0xFFEFF1F7),
                        child: Icon(Icons.image_outlined, color: _muted),
                      );
                    }
                    return Image.memory(snapshot.data!, fit: BoxFit.cover);
                  },
                ),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Photo draft',
                    style: TextStyle(
                      color: _ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Ready for your lookbook',
                    style: TextStyle(color: _muted, fontSize: 11),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Remove draft',
              onPressed: () => setState(() => _cameraDraft = null),
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  Widget _feed() {
    if (_feedTab == 1) {
      return _friends();
    }

    if (_feedTab == 2) {
      return const RadarChallenge();
    }

    return ListView(
      children: [
        _sharedCampusPosts(),
        _cameraDraftCard(),
        _challengeBanner(),
        if (_social.blocked || _social.postsHidden)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(
                  _social.blocked
                      ? 'Student is blocked.'
                      : 'Student’s posts are hidden.',
                  style: const TextStyle(
                    color: _muted,
                    fontSize: 13,
                  ),
                ),
                TextButton(
                  onPressed: _social.blocked
                      ? _social.toggleBlock
                      : _social.showPosts,
                  child: Text(
                    _social.blocked
                        ? 'Unblock Student'
                        : 'Show posts',
                  ),
                ),
              ],
            ),
          )
        else
          _post(),
      ],
    );
  }

  Widget _placeholder(String title) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _ink,
              fontSize: 21,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Work in progress',
            style: TextStyle(
              color: _muted,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    switch (_tab) {
      case 0:
        return Column(
          children: [
            _header(),
            _tabs(),
            Expanded(child: _feed()),
          ],
        );

      case 1:
        return _placeholder('Your wardrobe');

      case 2:
        return _placeholder('Your lookbook');

      default:
        return MyProfileTab(
          onSignOut: _signOut,
          signingOut: _signingOut,
        );
    }
  }

  @override
  void dispose() {
    _log('Home disposed. Cancelling any pending test timer.');

    _loginNotificationTimer?.cancel();
    _social.removeListener(_refresh);

    super.dispose();
  }

  Widget _navItem(int index, IconData icon, String label) {
    final selected = _tab == index;
    final color = selected ? _ink : _muted;

    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _tab = index),
        child: SizedBox(
          height: 68,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 21, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cameraNavItem() {
    return Expanded(
      child: Center(
        child: InkWell(
          onTap: _openCamera,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 48,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x220E1622),
                        blurRadius: 8,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'snap',
                  style: TextStyle(
                    color: _ink,
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Column(
              children: [
                Expanded(child: _body()),
                SizedBox(
                  height: 68,
                  child: ColoredBox(
                    color: Colors.white,
                    child: Row(
                      children: [
                        _navItem(0, Icons.home_outlined, 'home'),
                        _navItem(1, Icons.checkroom_outlined, 'wardrobe'),
                        _cameraNavItem(),
                        _navItem(2, Icons.menu_book_outlined, 'lookbook'),
                        _navItem(3, Icons.person_outline, 'profile'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
