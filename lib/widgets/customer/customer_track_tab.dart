import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import '../../controllers/personal_errand_controller.dart';
import '../../models/personal_errand_model.dart';
import '../../screens/customer/personal_errand_tracking_screen.dart';
import '../../screens/customer/personal_errands_screen.dart';
import '../errands/errand_form_widgets.dart';
import 'customer_errands_widgets.dart';
import 'errand_service_tile.dart';
import '../../core/dynamic_translator.dart';

/// The Personal Services tab: hero card, the live request, every errand
/// service, how it works and recent requests.
class CustomerTrackTab extends StatelessWidget {
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  final List<PersonalErrand> errands;

  const CustomerTrackTab({
    super.key,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
    this.errands = const [],
  });

  static const _green = kErrandGreen;
  static const _cream = Color(0xFFFFE9B8);

  void _openWizard({String? serviceId}) => Get.to(() => PersonalErrandsScreen(initialServiceId: serviceId));

  void _openHistory() => Get.to(() => _ErrandHistoryPage(
        fallback: errands,
        cardColor: cardColor,
        textColor: textColor,
        textSubColor: textSubColor,
      ));

  @override
  Widget build(BuildContext context) {
    final live = errands.where((e) => e.isLive).toList();
    final recent = errands.where((e) => !e.isLive).take(3).toList();

    return SafeArea(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 120),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Semantics(
                    header: true,
                    child: Text('Personal Services'.tr,
                        style: TextStyle(color: textColor, fontSize: 28, fontWeight: FontWeight.w900, height: 1.1)),
                  ),
                  const SizedBox(height: 4),
                  Text('Tasks and deliveries a rider does for you'.tr,
                      style: TextStyle(color: textSubColor, fontSize: 13.5)),
                ]),
              ),
              Material(
                color: cardColor,
                shape: const CircleBorder(),
                elevation: 1,
                child: IconButton(
                  tooltip: 'My requests'.tr,
                  onPressed: _openHistory,
                  icon: Icon(Icons.history_rounded, color: textColor),
                ),
              ),
            ]),
            const SizedBox(height: 18),
            _hero(),
            if (live.isNotEmpty) ...[
              const SizedBox(height: 16),
              _activeCard(live.first, live.length - 1),
            ],
            const SizedBox(height: 22),
            _sectionHeader('What do you need?', trailing: '${ErrandServiceType.all.length} ${'services'.tr}'),
            const SizedBox(height: 12),
            _servicesGrid(),
            const SizedBox(height: 22),
            _sectionHeader('How it works'),
            const SizedBox(height: 12),
            _howItWorks(),
            if (recent.isNotEmpty) ...[
              const SizedBox(height: 22),
              _sectionHeader('Recent requests', action: 'See all →', onAction: _openHistory),
              const SizedBox(height: 10),
              for (final e in recent) _recentRow(e),
            ],
            const SizedBox(height: 14),
            _restrictionNote(),
          ],
        ),
      ),
    );
  }

  // Green hero card with the main action.
  Widget _hero() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(24),
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0D3B12), _green, Color(0xFF2E7D32)],
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
          ),
        ),
        child: Stack(children: [
          PositionedDirectional(end: -30, top: -40, child: _bubble(150, 0.08)),
          PositionedDirectional(end: 40, bottom: -70, child: _bubble(130, 0.05)),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(color: _cream, borderRadius: BorderRadius.circular(16)),
                  child: const Icon(Icons.two_wheeler_rounded, color: _green, size: 28),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Personal Errands'.tr,
                        style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text('Shopping, documents, tailor and store pickups — a rider does it for you.'.tr,
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5, height: 1.35)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in const ['Live tracking', 'Verified riders', 'Photo proof'])
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                    ),
                    child: Text(c.trd,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                  ),
              ]),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _openWizard,
                  style: FilledButton.styleFrom(
                    backgroundColor: _cream,
                    foregroundColor: _green,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text('Request a Rider'.tr, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                    const SizedBox(width: 8),
                    const Icon(Icons.arrow_forward_rounded, size: 18),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _bubble(double size, double alpha) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: alpha)),
      );

  // The request in progress, with a 4-stage stepper.
  Widget _activeCard(PersonalErrand e, int extra) {
    const stages = ['Requested', 'Rider assigned', 'In progress', 'Done'];
    final stage = _stageOf(e.status);
    final st = ErrandServiceStyle.of(ErrandServiceType.forCategory(e.category).id);
    return Semantics(
      button: true,
      label: 'Active request ${e.title}, ${ErrandStatuses.label(e.status)}. Open tracking.',
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Get.to(() => PersonalErrandTrackingScreen(errandId: e.id)),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: _green.withValues(alpha: 0.15)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: errandTint(const Color(0xFFDC2626), light: 0.88),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text('ACTIVE REQUEST'.tr,
                      style: const TextStyle(
                          color: Color(0xFFDC2626), fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.4)),
                ),
                if (extra > 0) ...[
                  const SizedBox(width: 6),
                  Text('+$extra ${'more'.tr}', style: TextStyle(color: textSubColor, fontSize: 11)),
                ],
                const Spacer(),
                Text('Track →'.tr, style: const TextStyle(color: _green, fontWeight: FontWeight.w900, fontSize: 12.5)),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(color: errandTint(st.color, light: 0.82), borderRadius: BorderRadius.circular(13)),
                  child: Icon(ErrandServiceType.forCategory(e.category).icon, color: st.color),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(e.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textColor, fontWeight: FontWeight.w800, fontSize: 14.5)),
                    Text(ErrandStatuses.label(e.status),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: textSubColor, fontSize: 12)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              Row(children: [
                for (var i = 0; i < stages.length; i++) ...[
                  _dot(i <= stage, i == stage),
                  if (i < stages.length - 1)
                    Expanded(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 2),
                        decoration: BoxDecoration(
                          color: i < stage ? _green : _green.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                ],
              ]),
              const SizedBox(height: 6),
              Row(children: [
                for (var i = 0; i < stages.length; i++)
                  Expanded(
                    child: Text(
                      stages[i].trd,
                      textAlign: i == 0
                          ? TextAlign.start
                          : (i == stages.length - 1 ? TextAlign.end : TextAlign.center),
                      style: TextStyle(
                        fontSize: 10,
                        color: i <= stage ? textColor : textSubColor,
                        fontWeight: i == stage ? FontWeight.w800 : FontWeight.w500,
                      ),
                    ),
                  ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  static int _stageOf(String status) {
    final s = ErrandStatuses.normalize(status);
    if (s == ErrandStatuses.completed) return 3;
    if (s == ErrandStatuses.itemCollected ||
        s == ErrandStatuses.inProgress ||
        s == ErrandStatuses.onTheWayToDestination) {
      return 2;
    }
    if (s == ErrandStatuses.accepted || s == ErrandStatuses.onTheWayToPickup) return 1;
    return 0;
  }

  Widget _dot(bool done, bool current) => Container(
        width: current ? 14 : 10,
        height: current ? 14 : 10,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: done ? _green : cardColor,
          border: Border.all(color: done ? _green : _green.withValues(alpha: 0.3), width: 2),
          boxShadow: current ? [BoxShadow(color: _green.withValues(alpha: 0.35), blurRadius: 6)] : null,
        ),
      );

  Widget _sectionHeader(String title, {String? trailing, String? action, VoidCallback? onAction}) {
    return Row(children: [
      Expanded(
        child: Text(title.trd, style: TextStyle(color: textColor, fontSize: 17, fontWeight: FontWeight.w900)),
      ),
      if (trailing != null)
        Text(trailing, style: const TextStyle(color: _green, fontSize: 12, fontWeight: FontWeight.w700)),
      if (action != null)
        TextButton(
          onPressed: onAction,
          style: TextButton.styleFrom(foregroundColor: _green, minimumSize: const Size(0, 32)),
          child: Text(action.trd, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
        ),
    ]);
  }

  // 4-column grid of every errand service; a tap opens the wizard with it.
  Widget _servicesGrid() {
    return LayoutBuilder(builder: (context, c) {
      const cols = 4;
      const gap = 10.0;
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: 14,
        children: [
          for (final (i, s) in ErrandServiceType.all.indexed)
            SizedBox(
              width: w,
              child: ErrandServiceTile(
                serviceId: s.id,
                icon: s.icon,
                index: i,
                size: w,
                textColor: textColor,
                onTap: () => _openWizard(serviceId: s.id),
              ),
            ),
        ],
      );
    });
  }

  Widget _howItWorks() {
    const steps = [
      (Color(0xFFF59E0B), 'Tell us the task', 'List, photos, budget', '📝'),
      (Color(0xFFE11D74), 'Rider does it', 'Track live on map', '🏍️'),
      (Color(0xFF15803D), 'Get it delivered', 'Photo proof + OTP', '🏠'),
    ];
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (var i = 0; i < steps.length; i++) ...[
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 116),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: errandTint(steps[i].$1, light: 0.85),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: steps[i].$1,
                  child: Text('${i + 1}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
                ),
                const Spacer(),
                ExcludeSemantics(child: Text(steps[i].$4, style: const TextStyle(fontSize: 24, height: 1))),
              ]),
              const SizedBox(height: 10),
              Text(steps[i].$2.tr,
                  style: TextStyle(color: textColor, fontWeight: FontWeight.w900, fontSize: 12.5, height: 1.2)),
              const SizedBox(height: 4),
              Text(steps[i].$3.tr, style: TextStyle(color: textSubColor, fontSize: 10.5, height: 1.3)),
            ]),
          ),
        ),
        if (i < steps.length - 1) const SizedBox(width: 8),
      ],
    ]);
  }

  Widget _recentRow(PersonalErrand e) {
    final service = ErrandServiceType.forCategory(e.category);
    final st = ErrandServiceStyle.of(service.id);
    final done = ErrandStatuses.normalize(e.status) == ErrandStatuses.completed;
    final date = e.createdAt == null ? '' : DateFormat('dd MMM').format(e.createdAt!.toLocal());
    final items = e.shoppingItems.length;
    final meta = [
      if (date.isNotEmpty) date,
      if (items > 0) '$items ${items == 1 ? 'item'.tr : 'items'.tr}',
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => Get.to(() => PersonalErrandTrackingScreen(errandId: e.id)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: errandTint(st.color, light: 0.84), borderRadius: BorderRadius.circular(13)),
                child: Icon(service.icon, color: st.color, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(e.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: textColor, fontWeight: FontWeight.w800, fontSize: 13.5)),
                  if (meta.isNotEmpty)
                    Text(meta, style: TextStyle(color: textSubColor, fontSize: 11.5)),
                ]),
              ),
              const SizedBox(width: 8),
              if (done)
                FilledButton(
                  onPressed: () => Get.to(() => PersonalErrandsScreen(
                        initialServiceId: service.id,
                        initialTitle: e.title,
                        initialDescription: e.description,
                      )),
                  style: FilledButton.styleFrom(
                    backgroundColor: _green,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: Text('Repeat'.tr, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: ErrandStatuses.statusColor(e.status).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(ErrandStatuses.label(e.status),
                      style: TextStyle(
                          color: ErrandStatuses.statusColor(e.status), fontSize: 11, fontWeight: FontWeight.w800)),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _restrictionNote() {
    final dark = Get.isDarkMode;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2A2410) : const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.25)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.gpp_maybe_outlined, size: 18, color: dark ? const Color(0xFFFBBF24) : const Color(0xFF92400E)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Illegal, dangerous or restricted items (weapons, drugs, alcohol, cash collection) cannot be requested.'.tr,
            style: TextStyle(fontSize: 12, color: dark ? const Color(0xFFFDE68A) : const Color(0xFF92400E)),
          ),
        ),
      ]),
    );
  }
}

/// Every personal errand of the customer, newest first.
class _ErrandHistoryPage extends StatelessWidget {
  final List<PersonalErrand> fallback;
  final Color cardColor;
  final Color textColor;
  final Color textSubColor;

  const _ErrandHistoryPage({
    required this.fallback,
    required this.cardColor,
    required this.textColor,
    required this.textSubColor,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kErrandGreen,
        foregroundColor: Colors.white,
        title: Text('My requests'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Get.isRegistered<PersonalErrandController>()
            ? Obx(() => CustomerErrandsList(
                  errands: Get.find<PersonalErrandController>().myErrands.toList(),
                  cardColor: cardColor,
                  textColor: textColor,
                  textSubColor: textSubColor,
                ))
            : CustomerErrandsList(
                errands: fallback,
                cardColor: cardColor,
                textColor: textColor,
                textSubColor: textSubColor,
              ),
      ),
    );
  }
}
