import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

import 'config.dart';
import 'core/auth_service.dart';
import 'core/firebase_messaging_service.dart';
import 'core/session.dart';
import 'screens/admin_notice_screen.dart';
import 'screens/landing_screen.dart';
import 'screens/reset_password_screen.dart';
import 'screens/shell.dart';
import 'theme.dart';
import 'widgets/common.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!AppConfig.isConfigured) {
    runApp(const _MissingConfigApp());
    return;
  }

  var startupStage = 'Supabase initialization';
  try {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabasePublishableKey,
      authOptions: const FlutterAuthClientOptions(
        autoRefreshToken: true,
      ),
    ).timeout(const Duration(seconds: 20));

    startupStage = 'Session startup';
    final session = Session();
    runApp(DivinePassportApp(session: session));
    unawaited(FirebaseMessagingService.initialize());
    await session.start();
  } catch (error) {
    runApp(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: _StartupErrorScreen(
          stage: startupStage,
          errorType: error.runtimeType.toString(),
          message: _sanitizeStartupError(error),
        ),
      ),
    );
  }
}

String _sanitizeStartupError(Object error) {
  var message = error.toString().replaceAll(RegExp(r'[\r\n]+'), ' ');
  message = message.replaceAll(
    RegExp(r'\bBearer\s+[A-Za-z0-9._~+/-]+=*', caseSensitive: false),
    '[REDACTED]',
  );
  message = message.replaceAll(
    RegExp(r'\b(?:sb_publishable|sb_secret)_[A-Za-z0-9_-]+\b'),
    '[REDACTED_KEY]',
  );
  message = message.replaceAll(
    RegExp(r'\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b'),
    '[REDACTED_TOKEN]',
  );
  message = message.replaceAll(
    RegExp(
      r'\b(?:access[_ -]?token|refresh[_ -]?token|token|api[_ -]?key|apikey|authorization|password|secret)\s*[:=]\s*[^,\s}\]]+',
      caseSensitive: false,
    ),
    '[REDACTED]',
  );
  message = message.replaceAll(
    RegExp(r'\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b', caseSensitive: false),
    '[REDACTED_EMAIL]',
  );
  message = message.replaceAll(
    RegExp(r'\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b',
        caseSensitive: false),
    '[REDACTED_ID]',
  );
  message = message.replaceAll(
    RegExp(r'\+?\d[\d ().-]{6,}\d'),
    '[REDACTED_NUMBER]',
  );

  final sanitized = message.trim();
  if (sanitized.isEmpty) return 'No additional error details available.';
  return sanitized.length <= 300
      ? sanitized
      : '${sanitized.substring(0, 300)}...';
}

class _StartupErrorScreen extends StatelessWidget {
  final String stage;
  final String errorType;
  final String message;

  const _StartupErrorScreen({
    required this.stage,
    required this.errorType,
    required this.message,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Divine Passport could not start',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 20),
                    Text('Startup stage: $stage'),
                    const SizedBox(height: 8),
                    Text('Exception: $errorType'),
                    const SizedBox(height: 8),
                    const Text('Details:'),
                    const SizedBox(height: 4),
                    SelectableText(message),
                    const SizedBox(height: 20),
                    const Text(
                      'Please check your internet connection and restart '
                      'the application. If the problem continues, share '
                      'these diagnostic details with support.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class DivinePassportApp extends StatelessWidget {
  final Session session;
  const DivinePassportApp({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return SessionScope(
      session: session,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        title: 'Divine Passport',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: ThemeMode.light,
        home: const _Root(),
      ),
    );
  }
}

/// Decides what to show from the session. Replaces the web's per-page `requireAuth()` redirects.
class _Root extends StatefulWidget {
  const _Root();

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  /// The splash stays up for at least this long every time the app opens.
  static const _minSplash = Duration(milliseconds: 2500);
  bool _splashDone = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(_minSplash, () {
      if (mounted) setState(() => _splashDone = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = SessionScope.of(context);
    if (s.recovering) return const ResetPasswordScreen();
    if (!_splashDone || s.loading) return const _Splash();
    if (s.loadError != null) {
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                EmptyCard(toAppError(s.loadError!).message, onRetry: s.refresh),
                LinkButton('Sign out', onPressed: s.signOut),
              ]),
            ),
          ),
        ),
      );
    }
    final p = s.profile;
    if (p == null) return const LandingScreen();
    if (p.isAdmin) return const AdminNoticeScreen();
    return const MemberShell();
  }
}

/// White launch splash showing the Divine Passport '27 wordmark.
class _Splash extends StatefulWidget {
  const _Splash();

  @override
  State<_Splash> createState() => _SplashState();
}

class _SplashState extends State<_Splash> with SingleTickerProviderStateMixin {
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..forward();

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Center(
            child: FadeTransition(
              opacity: CurvedAnimation(parent: _fade, curve: Curves.easeOut),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Image.asset(
                        'assets/images/splash_logo.png',
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                        errorBuilder: (context, error, stackTrace) {
                          return const Text(
                            'Divine Passport',
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 30),
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      const Text('Starting Divine Passport...'),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

class _MissingConfigApp extends StatelessWidget {
  const _MissingConfigApp();

  @override
  Widget build(BuildContext context) => const MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY with --dart-define to run Divine Passport.\n\nSee SETUP.md.',
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
        ),
      );
}
