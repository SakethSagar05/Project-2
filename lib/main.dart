import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/config.dart';
import 'data/repo.dart';
import 'firebase_options.dart';
import 'screens/auth_screen.dart';
import 'screens/groups_screen.dart';
import 'screens/planner_screen.dart';
import 'screens/profile_screen.dart';
import 'screens/rooms_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // Offline cache: queued writes (chat T8) survive network loss.
  FirebaseFirestore.instance.settings = const Settings(persistenceEnabled: true);
  await initRemoteConfig();
  // Crashlytics: report Flutter and async errors.
  FlutterError.onError = FirebaseCrashlytics.instance.recordFlutterFatalError;
  PlatformDispatcher.instance.onError = (error, stack) {
    FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    return true;
  };
  runApp(const ProviderScope(child: FocusNFlowApp()));
}

final authProvider =
    StreamProvider<User?>((ref) => FirebaseAuth.instance.authStateChanges());

final meProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final user = ref.watch(authProvider).value;
  if (user == null) return Stream.value(null);
  return userRef(user.uid).snapshots().map((d) => d.data());
});

class FocusNFlowApp extends StatelessWidget {
  const FocusNFlowApp({super.key});

  @override
  Widget build(BuildContext context) {
    // Remote Config seasonal_theme: "winter" switches the seed colour live.
    return ValueListenableBuilder<int>(
      valueListenable: configVersion,
      builder: (context, _, _) => MaterialApp(
        title: 'FocusNFlow',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: seasonalTheme == 'winter'
              ? const Color(0xFF5BA4CF)
              : const Color(0xFF2F6FDE),
          useMaterial3: true,
        ),
        home: const AuthGate(),
      ),
    );
  }
}

/// Screen 1: splash / auth gate.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    return auth.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
      data: (user) {
        if (user == null) return const AuthScreen();
        final me = ref.watch(meProvider);
        return me.when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(body: Center(child: Text('Error: $e'))),
          data: (doc) => (doc == null || (doc['courses'] as List?)?.isEmpty != false)
              ? const ProfileScreen(firstRun: true)
              : const HomeShell(),
        );
      },
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  static const _pages = [
    RoomsScreen(),
    GroupsScreen(),
    PlannerScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _tab, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.meeting_room_outlined), label: 'Rooms'),
          NavigationDestination(icon: Icon(Icons.groups_outlined), label: 'Groups'),
          NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), label: 'Planner'),
          NavigationDestination(icon: Icon(Icons.person_outline), label: 'Profile'),
        ],
      ),
    );
  }
}

/// Small helpers shared by screens.
void showError(BuildContext context, Object e) {
  final msg = e is AppException
      ? e.message
      : e is FirebaseException
          ? (e.code == 'permission-denied'
              ? 'Not allowed (security rules denied this action)'
              : e.message ?? e.code)
          : e.toString();
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(msg), backgroundColor: Colors.red.shade700));
}

void showInfo(BuildContext context, String msg) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
