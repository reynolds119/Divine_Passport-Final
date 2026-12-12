import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart' hide Session;

class FirebaseMessagingService {
  static Future<void>? _initialization;
  static FirebaseMessaging? _messaging;
  static StreamSubscription<String>? _tokenRefreshSubscription;
  static StreamSubscription<RemoteMessage>? _foregroundSubscription;
  static StreamSubscription<RemoteMessage>? _openedSubscription;
  static String? _token;
  static Future<void> _deviceOperationQueue = Future<void>.value();
  static final Set<String> _signingOutUsers = {};
  static final ValueNotifier<int> _scriptureRefreshEvents = ValueNotifier(0);
  static final ValueNotifier<int> _scriptureOpenEvents = ValueNotifier(0);
  static final StreamController<RemoteMessage> _foregroundMessages =
      StreamController<RemoteMessage>.broadcast();

  static String? get token => _token;
  static ValueListenable<int> get scriptureRefreshEvents =>
      _scriptureRefreshEvents;
  static ValueListenable<int> get scriptureOpenEvents => _scriptureOpenEvents;
  static Stream<RemoteMessage> get foregroundMessages =>
      _foregroundMessages.stream;

  static Future<void> initialize() => _initialization ??= _initialize();

  static void activateUser(String userId) {
    _signingOutUsers.remove(userId);
  }

  static Future<void> _queueDeviceOperation(
    Future<void> Function() operation,
  ) {
    final next = _deviceOperationQueue.then((_) => operation());
    _deviceOperationQueue = next.catchError((Object _) {});
    return next;
  }

  static Future<void> _initialize() async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android)) {
      return;
    }

    try {
      await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      _messaging = messaging;
      await _listenForMessages(messaging);

      try {
        await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      } catch (error) {
        debugPrint(
          'Notification permission request failed (${error.runtimeType}).',
        );
      }

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        try {
          await messaging.setForegroundNotificationPresentationOptions(
            alert: true,
            badge: true,
            sound: true,
          );
        } catch (error) {
          debugPrint(
            'Foreground notification presentation setup failed (${error.runtimeType}).',
          );
        }
        if (!await _waitForApnsToken(messaging)) {
          debugPrint(
            'APNs token was not available; FCM token retrieval was skipped.',
          );
          return;
        }
      }

      await _refreshToken(messaging);
    } catch (error) {
      debugPrint(
        'Firebase messaging initialization failed (${error.runtimeType}); '
        'continuing without push notifications.',
      );
    }
  }

  static Future<void> _listenForMessages(
    FirebaseMessaging messaging,
  ) async {
    await _tokenRefreshSubscription?.cancel();
    await _foregroundSubscription?.cancel();
    await _openedSubscription?.cancel();

    // This API is required because the app stores FCM registration tokens.
    // ignore: deprecated_member_use
    _tokenRefreshSubscription = messaging.onTokenRefresh.listen(
      (token) {
        final previousToken = _token;
        _token = token;
        final userId = Supabase.instance.client.auth.currentUser?.id;
        if (userId != null) {
          unawaited(
              _registerToken(userId, token, previousToken: previousToken));
        }
      },
      onError: (Object error) {
        debugPrint('FCM token refresh failed (${error.runtimeType}).');
      },
    );

    _foregroundSubscription = FirebaseMessaging.onMessage.listen(
      (message) {
        if (!_isScriptureBroadcast(message)) return;
        _scriptureRefreshEvents.value++;
        _foregroundMessages.add(message);
      },
      onError: (Object error) {
        debugPrint(
            'Foreground FCM message handling failed (${error.runtimeType}).');
      },
    );

    _openedSubscription = FirebaseMessaging.onMessageOpenedApp.listen(
      _handleOpenedMessage,
      onError: (Object error) {
        debugPrint(
            'FCM notification tap handling failed (${error.runtimeType}).');
      },
    );

    try {
      final initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) _handleOpenedMessage(initialMessage);
    } catch (error) {
      debugPrint(
        'Initial FCM notification lookup failed (${error.runtimeType}).',
      );
    }
  }

  static bool _isScriptureBroadcast(RemoteMessage message) =>
      message.data['type'] == 'scripture_broadcast' &&
      message.data['batch_id'] is String &&
      (message.data['batch_id'] as String).isNotEmpty;

  static void _handleOpenedMessage(RemoteMessage message) {
    if (!_isScriptureBroadcast(message)) return;
    _scriptureRefreshEvents.value++;
    _scriptureOpenEvents.value++;
  }

  static Future<void> _refreshToken(FirebaseMessaging messaging) async {
    // This API is required because the app stores FCM registration tokens.
    // ignore: deprecated_member_use
    _token = await messaging.getToken();
    if (_token == null) {
      debugPrint('Firebase did not provide an FCM registration token.');
    }
  }

  static Future<bool> _waitForApnsToken(
    FirebaseMessaging messaging,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      final token = await messaging.getAPNSToken();
      if (token != null && token.isNotEmpty) return true;
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    return false;
  }

  static Future<void> registerForUser(String userId) async {
    await initialize();
    final messaging = _messaging;
    final client = Supabase.instance.client;
    if (messaging == null ||
        _signingOutUsers.contains(userId) ||
        client.auth.currentUser?.id != userId) {
      return;
    }

    try {
      final token = _token ?? await _getCurrentToken(messaging);
      if (token == null || client.auth.currentUser?.id != userId) return;
      await _registerToken(userId, token);
    } catch (error) {
      debugPrint(
        'FCM device registration failed (${error.runtimeType}).',
      );
    }
  }

  static Future<String?> _getCurrentToken(
    FirebaseMessaging messaging,
  ) async {
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        !await _waitForApnsToken(messaging)) {
      return null;
    }
    // This API is required because the app stores FCM registration tokens.
    // ignore: deprecated_member_use
    final token = await messaging.getToken();
    _token = token;
    return token;
  }

  static Future<void> _registerToken(
    String userId,
    String token, {
    String? previousToken,
  }) =>
      _queueDeviceOperation(() async {
        final client = Supabase.instance.client;
        if (_signingOutUsers.contains(userId) ||
            client.auth.currentUser?.id != userId) {
          return;
        }

        final platform =
            defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
        if (previousToken != null && previousToken != token) {
          try {
            await client.rpc(
              'unregister_my_fcm_device',
              params: {'p_token': previousToken},
            );
          } catch (error) {
            debugPrint(
              'Old FCM device token cleanup failed (${error.runtimeType}).',
            );
          }
        }
        if (_signingOutUsers.contains(userId) ||
            client.auth.currentUser?.id != userId) {
          return;
        }

        try {
          await client.rpc(
            'register_my_fcm_device',
            params: {'p_token': token, 'p_platform': platform},
          );
        } catch (error) {
          debugPrint(
            'FCM device registration failed (${error.runtimeType}).',
          );
        }
      });

  static Future<void> unregisterForUser(String userId) async {
    _signingOutUsers.add(userId);
    await _queueDeviceOperation(() async {
      await _unregisterForUser(userId);
    });
  }

  static Future<void> _unregisterForUser(String userId) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser?.id != userId) return;

    try {
      final initialization = _initialization;
      if (initialization != null) {
        await initialization.timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
      }
      if (client.auth.currentUser?.id != userId) return;
      final token = _token;
      if (token == null) return;
      await client.rpc(
        'unregister_my_fcm_device',
        params: {'p_token': token},
      );
    } catch (error) {
      debugPrint(
        'FCM device unregistration failed (${error.runtimeType}).',
      );
    }
  }
}
