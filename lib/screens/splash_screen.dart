import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lottie/lottie.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/auth_gate.dart';
import '../services/biometric_service.dart';
import '../theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  final bool showCyclist;
  final bool testMode;
  const SplashScreen({
    super.key,
    this.showCyclist = true,
    this.testMode = false,
  });

  /// True while the splash is on screen. The app-wide voice mic stays hidden
  /// while this is set, however the splash was opened (start-up or sign-out).
  static final RxBool isShowing = true.obs;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _logoCtrl;
  late AnimationController _textCtrl;
  late AnimationController _pulseCtrl;
  late AnimationController _dotsCtrl;
  late AnimationController _cyclistCtrl;

  late Animation<double> _logoScale;
  late Animation<double> _logoFade;
  late Animation<Offset> _textSlide;
  late Animation<double> _textFade;
  late Animation<double> _pulse;
  late Animation<double> _dotsFade;

  @override
  void initState() {
    super.initState();
    if (!SplashScreen.isShowing.value) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) SplashScreen.isShowing.value = true;
      });
    }

    _logoCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _textCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _dotsCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    // 2.8 s per crossing; repeat keeps the cyclist looping for the full splash duration.
    _cyclistCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    );

    _logoScale = Tween<double>(
      begin: 0.5,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _logoCtrl, curve: Curves.easeOutBack));
    _logoFade = CurvedAnimation(parent: _logoCtrl, curve: Curves.easeIn);

    _textSlide = Tween<Offset>(
      begin: const Offset(0, 0.4),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _textCtrl, curve: Curves.easeOutCubic));
    _textFade = CurvedAnimation(parent: _textCtrl, curve: Curves.easeIn);

    _pulse = Tween<double>(
      begin: 1.0,
      end: 1.12,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));

    _dotsFade = CurvedAnimation(parent: _dotsCtrl, curve: Curves.easeIn);

    if (!widget.testMode) {
      _runSequence();
    } else {
      _logoCtrl.forward();
      _textCtrl.forward();
      _dotsCtrl.forward();
    }
  }

  Future<void> _runSequence() async {
    // Work out where to go while the intro animation plays, instead of
    // waiting for the animation first and then doing the lookups.
    final destination = _resolveDestination();
    await Future.delayed(const Duration(milliseconds: 80));
    _logoCtrl.forward();
    if (widget.showCyclist) _cyclistCtrl.repeat(reverse: false);
    await Future.delayed(const Duration(milliseconds: 300));
    _textCtrl.forward();
    await Future.delayed(const Duration(milliseconds: 250));
    _dotsCtrl.forward();
    // Short minimum so the brand is visible, but never a multi-second wait.
    await Future.delayed(const Duration(milliseconds: 500));
    final user = await destination;
    if (!mounted) return;
    SplashScreen.isShowing.value = false;
    if (user != null) {
      await AuthGate.enter(user, force: true);
    } else {
      Get.offAllNamed('/login');
    }
  }

  /// Returns the signed-in user when their session can be resumed directly.
  /// Users who turned on biometric unlock still go through the login screen,
  /// which prompts for the fingerprint automatically.
  Future<User?> _resolveDestination() async {
    try {
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) return null;
      const storage = FlutterSecureStorage();
      final results = await Future.wait([
        storage.read(key: 'user_logged_in'),
        storage.read(key: 'tr_role'),
        BiometricService.isEnabled().then((v) => v.toString()),
      ]);
      if (results[0] != 'true' || results[1] == null) return null;
      if (results[2] == 'true') return null;
      return session.user;
    } catch (_) {
      return null;
    }
  }

  @override
  void dispose() {
    if (SplashScreen.isShowing.value) {
      Future.microtask(() => SplashScreen.isShowing.value = false);
    }
    _logoCtrl.dispose();
    _textCtrl.dispose();
    _pulseCtrl.dispose();
    _dotsCtrl.dispose();
    _cyclistCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: AppColors.gradientDark,
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
          ),
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            PositionedDirectional(
              top: -80,
              end: -80,
              child: _decorCircle(240, Colors.white.withValues(alpha: 0.04)),
            ),
            PositionedDirectional(
              bottom: -120,
              start: -80,
              child: _decorCircle(300, Colors.white.withValues(alpha: 0.03)),
            ),
            PositionedDirectional(
              top: 160,
              start: -40,
              child: _decorCircle(
                120,
                AppColors.primaryLight.withValues(alpha: 0.12),
              ),
            ),

            if (widget.showCyclist)
              AnimatedBuilder(
                animation: _cyclistCtrl,
                builder: (ctx, child) {
                  final sw = MediaQuery.of(ctx).size.width;
                  final t = Curves.linear.transform(_cyclistCtrl.value);
                  final dx = -220.0 + t * (sw + 240.0);
                  return Positioned(bottom: 90, left: dx, child: child!);
                },
                child: Lottie.asset(
                  'assets/lottie/delivery_cyclist.json',
                  width: 220,
                  height: 180,
                  fit: BoxFit.contain,
                  repeat: true,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),

            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                FadeTransition(
                  opacity: _logoFade,
                  child: ScaleTransition(
                    scale: _logoScale,
                    child: ScaleTransition(
                      scale: _pulse,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Container(
                            width: 160,
                            height: 160,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: AppColors.primaryLight.withValues(
                                  alpha: 0.3,
                                ),
                                width: 1.5,
                              ),
                            ),
                          ),
                          Container(
                            width: 136,
                            height: 136,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white.withValues(alpha: 0.06),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.15),
                                width: 1,
                              ),
                            ),
                          ),
                          Container(
                            width: 108,
                            height: 108,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [
                                  Color(0xFF388E3C),
                                  AppColors.primaryLight,
                                ],
                                begin: AlignmentDirectional.topStart,
                                end: AlignmentDirectional.bottomEnd,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primaryLight.withValues(
                                    alpha: 0.45,
                                  ),
                                  blurRadius: 40,
                                  spreadRadius: 4,
                                ),
                              ],
                            ),
                            child: const Center(
                              child: Icon(
                                Icons.two_wheeler_rounded,
                                size: 58,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 40),

                SlideTransition(
                  position: _textSlide,
                  child: FadeTransition(
                    opacity: _textFade,
                    child: Column(
                      children: [
                        Text(
                          'TEZRIDER'.tr,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 38,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 6,
                            shadows: [
                              Shadow(
                                color: AppColors.primaryLight.withValues(
                                  alpha: 0.6,
                                ),
                                blurRadius: 20,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                            ),
                            color: Colors.white.withValues(alpha: 0.07),
                          ),
                          child: Text(
                            'Delivering Excellence, Every Time'.tr,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.8),
                              fontSize: 13,
                              letterSpacing: 1.2,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 80),

                FadeTransition(opacity: _dotsFade, child: const _LoadingDots()),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _decorCircle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: color),
    );
  }
}

class _LoadingDots extends StatefulWidget {
  const _LoadingDots();
  @override
  State<_LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<_LoadingDots>
    with TickerProviderStateMixin {
  late List<AnimationController> _controllers;
  late List<Animation<double>> _animations;

  @override
  void initState() {
    super.initState();
    _controllers = List.generate(
      3,
      (i) => AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 500),
      )..repeat(reverse: true, period: Duration(milliseconds: 900 + i * 150)),
    );
    _animations = _controllers
        .map(
          (c) => Tween<double>(
            begin: 0.3,
            end: 1.0,
          ).animate(CurvedAnimation(parent: c, curve: Curves.easeInOut)),
        )
        .toList();

    for (int i = 0; i < _controllers.length; i++) {
      Future.delayed(Duration(milliseconds: i * 160), () {
        if (mounted) _controllers[i].repeat(reverse: true);
      });
    }
  }

  @override
  void dispose() {
    for (var c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(
        3,
        (i) => AnimatedBuilder(
          animation: _animations[i],
          builder: (_, __) => Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: _animations[i].value),
            ),
          ),
        ),
      ),
    );
  }
}
