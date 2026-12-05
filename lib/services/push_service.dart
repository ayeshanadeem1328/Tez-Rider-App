import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Firebase for Android: push notifications and crash reporting.
///
/// Push: the phone's token is saved in Supabase (register_push_token). When a
/// row is added to public.notifications, the send-push Edge Function sends it
/// to that token, so order updates arrive even when the app is closed. While
/// the app is open the existing in-app banner shows them instead.
///
/// Only Android is set up (android/app/google-services.json). iOS needs a
/// GoogleService-Info.plist and web needs Firebase options, so on those
/// platforms everything here quietly does nothing.
class PushService {
  PushService._();

  static bool _ready = false;
  static String? _token;
  static StreamSubscription<String>? _refreshSub;

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts Firebase and crash reporting. Safe to call once at start-up;
  /// never throws, so a Firebase problem can't stop the app from opening.
  static Future<void> init() async {
    if (!supported || _ready) return;
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (e) {
      debugPrint('Firebase init failed: $e');
      return;
    }

    // Crash reporting: send uncaught Flutter and Dart errors to Crashlytics.
    // Debug builds stay off so development errors don't fill the dashboard.
    try {
      final crashlytics = FirebaseCrashlytics.instance;
      await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
      final previous = FlutterError.onError;
      FlutterError.onError = (details) {
        previous?.call(details);
        crashlytics.recordFlutterFatalError(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        crashlytics.recordError(error, stack, fatal: true);
        return true;
      };
    } catch (e) {
      debugPrint('Crashlytics setup failed: $e');
    }
  }

  /// Asks for notification permission and saves this phone's token for the
  /// signed-in account. Call after every sign-in.
  static Future<void> registerForSignedInUser() async {
    if (!_ready) return;
    if (Supabase.instance.client.auth.currentSession == null) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;
      // getToken / onTokenRefresh give the registration token that the FCM v1
      // send API (supabase/functions/send-push) targets.
      // ignore: deprecated_member_use
      final token = await messaging.getToken();
      if (token == null) return;
      _token = token;
      await _save(token);
      // ignore: deprecated_member_use
      _refreshSub ??= messaging.onTokenRefresh.listen((t) {
        _token = t;
        _save(t);
      });
      final email = Supabase.instance.client.auth.currentUser?.email;
      if (email != null) {
        unawaited(FirebaseCrashlytics.instance.setUserIdentifier(email.hashCode.toRadixString(16)));
      }
    } catch (e) {
      debugPrint('Push registration failed: $e');
    }
  }

  /// Stops pushes for the account that is signing out. Call BEFORE signOut,
  /// while the session can still prove who the user is.
  static Future<void> unregister() async {
    if (!_ready) return;
    final token = _token ?? await _tryToken();
    if (token == null) return;
    try {
      await Supabase.instance.client
          .rpc('unregister_push_token', params: {'p_token': token})
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('Push unregister failed: $e');
    }
  }

  static Future<String?> _tryToken() async {
    try {
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  static Future<void> _save(String token) async {
    try {
      await Supabase.instance.client.rpc(
        'register_push_token',
        params: {'p_token': token, 'p_platform': 'android'},
      );
    } catch (e) {
      // Usually means the migration hasn't been run yet; the app works without it.
      debugPrint('Saving push token failed: $e');
    }
  }
}
