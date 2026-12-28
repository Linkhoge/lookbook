/*
 * LookBook application entry point.
 */

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

import 'firebase_options.dart';
import 'screens/auth_guard.dart';
import 'screens/home_screen.dart';
import 'screens/signup_screen.dart';
import 'screens/welcome_screen.dart';
import 'widgets/in_app_notification_host.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LookBookApp());
}

class LookBookApp extends StatelessWidget {
  const LookBookApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'LookBook',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFFFAFAF8),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1B2432),
          primary: const Color(0xFF1B2432),
          surface: const Color(0xFFFAFAF8),
        ),
      ),
      builder: (context, child) {
        return SizedBox.expand(
          child: InAppNotificationHost(child: child ?? const SizedBox.shrink()),
        );
      },
      home: const _AppEntry(),
    );
  }
}

class _AppEntry extends StatefulWidget {
  const _AppEntry();

  @override
  State<_AppEntry> createState() => _AppEntryState();
}

class _AppEntryState extends State<_AppEntry> {
  late final Future<void> _firebaseReady = _initializeFirebase();
  int _profileAttempt = 0;

  Future<void> _initializeFirebase() async {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
  }

  Widget _loading() {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }

  Widget _profileError() {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('could not load your account'),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() => _profileAttempt++),
              child: const Text('try again'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _signedIn(User user) {
    if (!user.emailVerified) return const SignUpScreen();

    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      key: ValueKey('${user.uid}_$_profileAttempt'),
      future: FirebaseFirestore.instance
          .collection('users')
          .doc(user.uid)
          .get(),
      builder: (context, snapshot) {
        if (snapshot.hasError) return _profileError();
        if (!snapshot.hasData) return _loading();
        if (!snapshot.data!.exists) return const SignUpScreen();
        return const AuthGuard(child: HomeScreen());
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _firebaseReady,
      builder: (context, initialized) {
        if (initialized.hasError) return const WelcomeScreen();
        if (initialized.connectionState != ConnectionState.done) {
          return _loading();
        }

        return StreamBuilder<User?>(
          stream: FirebaseAuth.instance.authStateChanges(),
          builder: (context, auth) {
            if (auth.hasError) return _profileError();
            if (auth.connectionState == ConnectionState.waiting) {
              return _loading();
            }

            final user = auth.data;
            return user == null ? const WelcomeScreen() : _signedIn(user);
          },
        );
      },
    );
  }
}
