import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme/app_theme.dart';
import 'controllers/current_user_controller.dart';
import 'controllers/product_controller.dart';
import 'controllers/auth_controller.dart';
import 'controllers/language_controller.dart';
import 'controllers/theme_controller.dart';
import 'routes/app_routes.dart';
import 'core/app_translations.dart';
import 'services/auth_gate.dart';
import 'services/block_guard.dart';
import 'services/push_service.dart';
import 'widgets/global_voice_fab.dart';
import 'controllers/voice_controller.dart';
import 'core/feature_flags.dart';
import 'screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
    ),
  );
  // Firebase (push + crash reporting) never blocks start-up: if it fails the
  // app still opens normally.
  await PushService.init();
  await Supabase.initialize(
    url: 'https://arrqsvejrfdbacfwtpcc.supabase.co',
    anonKey:
        'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImFycnFzdmVqcmZkYmFjZnd0cGNjIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzcxMTczODksImV4cCI6MjA5MjY5MzM4OX0.3_0AHeKg5pM8dA9HK6f3merIrfi7SknKRaQ8kByQe7U',
  );

  Supabase.instance.client.auth.onAuthStateChange.listen((data) {
    final event = data.event;
    if (event == AuthChangeEvent.tokenRefreshed) {
      debugPrint("🔥 Token refreshed successfully");
    }
    if (event == AuthChangeEvent.signedIn &&
        data.session != null &&
        AuthGate.isFreshVerification(data.session!.user)) {
      AuthGate.enter(data.session!.user);
    }
    if (data.session != null &&
        (event == AuthChangeEvent.signedIn ||
            event == AuthChangeEvent.initialSession ||
            event == AuthChangeEvent.tokenRefreshed)) {
      BlockGuard.watch();
    }
    if (data.session != null &&
        (event == AuthChangeEvent.signedIn ||
            event == AuthChangeEvent.initialSession)) {
      unawaited(PushService.registerForSignedInUser());
    }
    if (event == AuthChangeEvent.signedOut) {
      BlockGuard.stop();
      debugPrint("🔥 User signed out (session invalid)");
    }
  });

  Get.put(AuthController(), permanent: true);
  Get.put(CurrentUserController(), permanent: true);
  final languageController = Get.put(LanguageController(), permanent: true);
  final themeController = Get.put(ThemeController(), permanent: true);
  await Future.wait([
    languageController.loadSaved(),
    themeController.loadSaved(),
  ]);
  runApp(const MyApp());

  unawaited(_prefetchCustomerData());
}

Future<void> _prefetchCustomerData() async {
  try {
    if (Supabase.instance.client.auth.currentSession == null) return;
    final role = await const FlutterSecureStorage().read(key: 'tr_role');
    if (role != null && role != 'customer') return;
    if (!Get.isRegistered<ProductController>()) {
      Get.put(ProductController(), permanent: true);
    }
  } catch (_) {
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  static final RxString _currentRoute = AppRoutes.splash.obs;

  static VoiceController _voice() {
    if (!Get.isRegistered<VoiceController>()) {
      Get.put(VoiceController(), permanent: true);
    }
    return VoiceController.to;
  }

  /// The customer dashboard, opened by name or by class.
  static bool _isCustomerHomeRoute(String route) {
    final r = route.trim().toLowerCase();
    return r == AppRoutes.customerHome.toLowerCase() || r == '/customerdashboard';
  }

  /// The AI assistant chat, opened by class.
  static bool _isAssistantRoute(String route) =>
      route.trim().toLowerCase().replaceAll('_', '').contains('aiassistant');

  static bool _isVoiceHiddenRoute(String route) {
    final normalized = route.trim().toLowerCase();
    return normalized.isEmpty ||
        normalized == '/' ||
        normalized == AppRoutes.splash.toLowerCase() ||
        normalized == '/splash' ||
        normalized == '/splashscreen' ||
        normalized == AppRoutes.login.toLowerCase() ||
        normalized == '/loginscreen' ||
        normalized == AppRoutes.signup.toLowerCase() ||
        normalized == '/signupscreen' ||
        normalized == '/signup_screen' ||
        normalized.contains('signupscreen') ||
        normalized.contains('loginscreen');
  }

  @override
  Widget build(BuildContext context) {
    final themes = Get.find<ThemeController>();
    final language = Get.find<LanguageController>();
    return Obx(
      () => GetMaterialApp(
        title: 'TezRider'.tr,
        debugShowCheckedModeBanner: false,
        translations: AppTranslations(),
        locale: language.locale,
        fallbackLocale: const Locale('en', 'US'),
        supportedLocales: const [
          Locale('en', 'US'),
          Locale('ur', 'PK'),
          Locale('de', 'DE'),
        ],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: language.isUrdu ? AppTheme.lightUrdu : AppTheme.light,
        darkTheme: language.isUrdu ? AppTheme.darkUrdu : AppTheme.dark,
        themeMode: themes.themeMode.value,
        initialRoute: AppRoutes.splash,
        getPages: AppRoutes.pages,
        defaultTransition: WidgetsBinding.instance.platformDispatcher
                .accessibilityFeatures.disableAnimations
            ? Transition.noTransition
            : Transition.rightToLeftWithFade,
        transitionDuration: const Duration(milliseconds: 300),
        routingCallback: (routing) {
          _currentRoute.value = routing?.current ?? Get.currentRoute;
        },
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: MediaQuery.textScalerOf(
              context,
            ).clamp(minScaleFactor: 0.9, maxScaleFactor: 1.30),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child!,
              if (FeatureFlags.enableAppWideVoice)
                Obx(() {
                  final route = _currentRoute.value;
                  if (SplashScreen.isShowing.value || _isVoiceHiddenRoute(route)) {
                    return const SizedBox.shrink();
                  }
                  // The mic button lives only on the customer home tab (in the
                  // header, next to the bell) and on the AI assistant. Anywhere
                  // else there is no floating button; while a voice command is
                  // still running there (e.g. after it opened search results)
                  // only the small status bubble is shown.
                  final voice = _voice();
                  final onHomeTab = _isCustomerHomeRoute(route) && voice.micInHeader.value;
                  final onAssistant = _isAssistantRoute(route);
                  final voiceBusy = voice.status.value != VoiceStatus.idle;
                  if (!onHomeTab && !onAssistant && !voiceBusy) {
                    return const SizedBox.shrink();
                  }
                  final headerMode = !onAssistant;
                  return Positioned.fill(
                    child: IgnorePointer(
                      ignoring: false,
                      child: GlobalVoiceFab(headerMode: headerMode),
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
