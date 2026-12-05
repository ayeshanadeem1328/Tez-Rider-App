import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/feature_flags.dart';
import '../../widgets/category_icon.dart';

// Same light scheme as the customer home page (emerald / mint / peach).
const _kGreen = Color(0xFF1E7A4C);
const _kGreenDark = Color(0xFF145C38);
const _kGreenLight = Color(0xFF2E9E66);
const _kPeach = Color(0xFFF2994A);
const _kText = Color(0xFF10231A);
const _kTextSub = Color(0xFF5F6F66);

class AboutTezRiderScreen extends StatelessWidget {
  const AboutTezRiderScreen({super.key});

  static const _categories = <(String, String)>[
    ('Food', '🍔'),
    ('Grocery', '🥦'),
    ('Pharmacy', '💊'),
    ('Shopping', '🛍️'),
    ('Electronics', '🎧'),
    ('Thrift', '👗'),
    ('Preloved', '♻️'),
    ('Ice Cream', '🍦'),
    ('Personal Errands', '🛵'),
  ];

  static const _steps = <(IconData, String, String)>[
    (Icons.storefront_rounded, 'Pick a store', 'Browse shops that deliver to your address and fill your cart.'),
    (Icons.two_wheeler_rounded, 'A rider is assigned', 'A verified rider picks up your order from the store.'),
    (Icons.location_on_rounded, 'Track it live', 'Follow your order on the map until it reaches your door.'),
  ];

  static const _features = <(IconData, String, String)>[
    (Icons.medication_rounded, 'Safe pharmacy',
        'Medicines need a prescription the pharmacy checks. Masks, bandages and other basics don\'t.'),
    (Icons.auto_awesome_rounded, 'Tez AI & voice',
        'Ask Tez AI or just speak to find products, stores and your orders.'),
    (Icons.route_rounded, 'Smart delivery',
        'Ordering from two stores? We show you when two riders cost less.'),
    (Icons.assignment_turned_in_rounded, 'Errands too',
        'Send a rider for pickups, documents, tailoring and more.'),
    (Icons.translate_rounded, 'Your language', 'Use the app in English, Urdu or German.'),
    (Icons.support_agent_rounded, 'Help when needed',
        'Open a dispute and chat with our team right from your inbox.'),
  ];

  Future<void> _launch(String url) async {
    final uri = Uri.parse(url);
    try {
      final opened = await launchUrl(
        uri,
        mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      );
      if (opened) return;
    } catch (_) {}
    await Clipboard.setData(ClipboardData(text: url));
    Get.snackbar(
      'TezRider Website'.tr,
      'Website link copied to clipboard: $url',
      backgroundColor: _kGreen,
      colorText: Colors.white,
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      borderRadius: 14,
    );
  }

  static BoxDecoration _card({double radius = 20}) => BoxDecoration(
        color: Colors.white.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Colors.white),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 14, offset: const Offset(0, 5)),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F8F5),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFE3F3E8), Color(0xFFF8FBF8), Color(0xFFFCE7DE)],
            stops: [0.0, 0.5, 1.0],
          ),
        ),
        child: SafeArea(
          child: Column(children: [
            _header(context),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _hero(),
                  const SizedBox(height: 22),
                  _aboutCard(),
                  const SizedBox(height: 26),
                  _sectionTitle('Everything in one app'),
                  const SizedBox(height: 12),
                  _categoryGrid(),
                  const SizedBox(height: 26),
                  _sectionTitle('How it works'),
                  const SizedBox(height: 12),
                  _howItWorks(),
                  const SizedBox(height: 26),
                  _sectionTitle('Why TezRider'),
                  const SizedBox(height: 12),
                  _featureGrid(),
                  const SizedBox(height: 26),
                  _sectionTitle('Website'),
                  const SizedBox(height: 12),
                  _linkTile(
                    '🌐',
                    'TezRider Official Website & Portal',
                    FeatureFlags.webPortalUrl,
                    FeatureFlags.webPortalUrl,
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: SizedBox(
        height: 44,
        child: Stack(alignment: Alignment.center, children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Material(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.of(context).maybePop(),
                child: const SizedBox(
                  width: 40,
                  height: 40,
                  child: Icon(Icons.arrow_back_ios_new_rounded, size: 17, color: _kText),
                ),
              ),
            ),
          ),
          Text('About TezRider'.tr,
              style: const TextStyle(color: _kText, fontWeight: FontWeight.w800, fontSize: 19)),
        ]),
      ),
    );
  }

  Widget _hero() {
    return Column(children: [
      const SizedBox(height: 8),
      Container(
        width: 92,
        height: 92,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [_kGreenDark, _kGreenLight],
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
          ),
          borderRadius: BorderRadius.circular(26),
          boxShadow: [
            BoxShadow(color: _kGreen.withValues(alpha: 0.30), blurRadius: 22, offset: const Offset(0, 8)),
          ],
        ),
        child: const Center(child: Text('⚡', style: TextStyle(fontSize: 46))),
      ),
      const SizedBox(height: 16),
      Text('TezRider'.tr,
          style: const TextStyle(color: _kText, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
      const SizedBox(height: 6),
      // Same headline as the home page.
      RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: const TextStyle(
            color: _kText,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            fontStyle: FontStyle.italic,
          ),
          children: [
            TextSpan(text: 'One fleet. '.tr),
            TextSpan(text: 'Every errand.'.tr, style: const TextStyle(color: _kGreen)),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: _kGreen.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text('Version 1.0.0 (Build 1)'.tr,
            style: const TextStyle(color: _kGreen, fontWeight: FontWeight.w700, fontSize: 12)),
      ),
    ]);
  }

  Widget _aboutCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: _card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          'TezRider brings your whole neighbourhood to your phone.'.tr,
          style: const TextStyle(color: _kText, fontSize: 16, fontWeight: FontWeight.w800, height: 1.35),
        ),
        const SizedBox(height: 10),
        Text(
          'Order from nearby restaurants, grocery marts, pharmacies, fashion, thrift and '
                  'preloved stores, electronics shops and ice-cream parlours — all in one cart. '
                  'Our verified riders pick it up and bring it to your door, and you can follow '
                  'every step live.'
              .tr,
          style: const TextStyle(color: _kTextSub, fontSize: 14, height: 1.55),
        ),
        const SizedBox(height: 10),
        Text(
          'Need something that isn\'t in a shop? Book a personal errand and a rider will '
                  'handle pickups, documents or your tailor run for you.'
              .tr,
          style: const TextStyle(color: _kTextSub, fontSize: 14, height: 1.55),
        ),
      ]),
    );
  }

  Widget _sectionTitle(String title) {
    return Text(title.tr,
        style: const TextStyle(color: _kText, fontSize: 17, fontWeight: FontWeight.w800));
  }

  Widget _categoryGrid() {
    return LayoutBuilder(builder: (context, c) {
      const gap = 10.0;
      final w = (c.maxWidth - gap * 2) / 3;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < _categories.length; i++)
            Container(
              width: w,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              decoration: _card(radius: 18),
              child: Column(children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.black.withValues(alpha: 0.08)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: CategoryIcon(
                      category: _categories[i].$1,
                      size: 42,
                      radius: 21,
                      fallback: Center(
                        child: Text(_categories[i].$2, style: const TextStyle(fontSize: 24)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _categories[i].$1 == 'Personal Errands' ? 'Errands'.tr : _categories[i].$1.tr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: _kText, fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
              ]),
            ),
        ],
      );
    });
  }

  Widget _howItWorks() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
      decoration: _card(),
      child: Column(children: [
        for (var i = 0; i < _steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: i.isEven ? _kGreen.withValues(alpha: 0.10) : _kPeach.withValues(alpha: 0.16),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(_steps[i].$1, size: 19, color: i.isEven ? _kGreen : _kPeach),
                ),
                if (i < _steps.length - 1)
                  Container(width: 2, height: 22, margin: const EdgeInsets.only(top: 4), color: _kGreen.withValues(alpha: 0.15)),
              ]),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${i + 1}. ${_steps[i].$2.tr}',
                        style: const TextStyle(color: _kText, fontSize: 14.5, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(_steps[i].$3.tr,
                        style: const TextStyle(color: _kTextSub, fontSize: 12.5, height: 1.4)),
                  ]),
                ),
              ),
            ]),
          ),
      ]),
    );
  }

  Widget _featureGrid() {
    return LayoutBuilder(builder: (context, c) {
      const gap = 10.0;
      final w = (c.maxWidth - gap) / 2;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < _features.length; i++)
            Container(
              width: w,
              constraints: const BoxConstraints(minHeight: 150),
              padding: const EdgeInsets.all(14),
              decoration: _card(radius: 18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: (i % 3 == 1) ? _kPeach.withValues(alpha: 0.16) : _kGreen.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(_features[i].$1, size: 20, color: (i % 3 == 1) ? _kPeach : _kGreen),
                ),
                const SizedBox(height: 10),
                Text(_features[i].$2.tr,
                    style: const TextStyle(color: _kText, fontSize: 14, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(_features[i].$3.tr,
                    style: const TextStyle(color: _kTextSub, fontSize: 12, height: 1.4)),
              ]),
            ),
        ],
      );
    });
  }

  Widget _linkTile(String emoji, String title, String sub, String url) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _launch(url),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: _card(radius: 18),
          child: Row(children: [
            Text(emoji, style: const TextStyle(fontSize: 22)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title.tr,
                    style: const TextStyle(color: _kText, fontWeight: FontWeight.w700, fontSize: 14)),
                Text(sub, style: const TextStyle(color: _kTextSub, fontSize: 11)),
              ]),
            ),
            const Icon(Icons.open_in_new_rounded, color: _kGreen, size: 16),
          ]),
        ),
      ),
    );
  }
}
