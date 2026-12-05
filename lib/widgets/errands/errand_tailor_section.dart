import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../models/errand_tailor.dart';
import '../../models/personal_errand_model.dart';
import '../../services/errand_tailor_service.dart';
import '../errand_location_picker_sheet.dart';
import 'errand_form_widgets.dart';

class TailorChoiceSection extends StatefulWidget {
  final ErrandTailorChoice choice;
  final ValueChanged<ErrandTailorChoice> onChanged;

  final DateTime bookingDate;

  const TailorChoiceSection({
    super.key,
    required this.choice,
    required this.onChanged,
    required this.bookingDate,
  });

  @override
  State<TailorChoiceSection> createState() => _TailorChoiceSectionState();
}

class _TailorChoiceSectionState extends State<TailorChoiceSection> {
  late final _nameCtrl = TextEditingController(text: widget.choice.isOwn ? widget.choice.name : '');
  late final _phoneCtrl = TextEditingController(text: widget.choice.isOwn ? widget.choice.phone : '');
  late final _addressCtrl = TextEditingController(text: widget.choice.isOwn ? widget.choice.address : '');
  late final _notesCtrl = TextEditingController(text: widget.choice.instructions);

  List<AvailableTailor>? _tailors;
  String? _loadError;
  bool _loading = false;

  ErrandTailorChoice get c => widget.choice;

  @override
  void initState() {
    super.initState();
    if (c.isRegistered) _load();
  }

  @override
  void didUpdateWidget(TailorChoiceSection old) {
    super.didUpdateWidget(old);
    final day = DateUtils.dateOnly(widget.bookingDate);
    if (c.isRegistered && day != DateUtils.dateOnly(old.bookingDate)) _load();
  }

  @override
  void dispose() {
    for (final t in [_nameCtrl, _phoneCtrl, _addressCtrl, _notesCtrl]) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final list = await ErrandTailorService.fetchAvailable(widget.bookingDate);
      if (!mounted) return;
      setState(() => _tailors = list);
      if (c.isRegistered && c.vendorId != null && !list.any((t) => t.vendorId == c.vendorId)) {
        widget.onChanged(ErrandTailorChoice(source: ErrandTailorChoice.registered, leg: c.leg, instructions: c.instructions));
      }
    } catch (e) {
      if (mounted) setState(() => _loadError = 'Could not load tailors. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setSource(String source) {
    if (source == c.source) return;
    if (source == ErrandTailorChoice.own) {
      widget.onChanged(ErrandTailorChoice(
        source: source,
        leg: c.leg,
        name: _nameCtrl.text,
        phone: _phoneCtrl.text,
        address: _addressCtrl.text,
        instructions: _notesCtrl.text,
      ));
    } else {
      widget.onChanged(ErrandTailorChoice(source: source, leg: c.leg, instructions: _notesCtrl.text));
      _load();
    }
  }

  Future<void> _pinOwnShop() async {
    final picked = await ErrandLocationPickerSheet.pick(
      context,
      title: "Pin your tailor's shop",
      initial: c.hasLocation ? PickedErrandLocation(address: c.address, lat: c.lat!, lng: c.lng!) : null,
      accentColor: kErrandGreen,
    );
    if (picked == null) return;
    if (_addressCtrl.text.trim().isEmpty) _addressCtrl.text = picked.address;
    widget.onChanged(c.copyWith(address: _addressCtrl.text, lat: picked.lat, lng: picked.lng));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kErrandGreen.withValues(alpha: 0.18)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Which tailor?'.tr, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kErrandText)),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: [
            ButtonSegment(value: ErrandTailorChoice.legDropoff, label: Text('Take clothes to tailor'.tr), icon: Icon(Icons.north_east_rounded)),
            ButtonSegment(value: ErrandTailorChoice.legPickup, label: Text('Collect from tailor'.tr), icon: Icon(Icons.south_west_rounded)),
          ],
          selected: {c.leg},
          showSelectedIcon: false,
          onSelectionChanged: (s) => widget.onChanged(c.copyWith(leg: s.first)),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: _OptionCard(
              selected: c.isOwn,
              icon: Icons.edit_location_alt_rounded,
              title: 'My Own Tailor'.tr,
              subtitle: "Enter your tailor's shop address",
              onTap: () => _setSource(ErrandTailorChoice.own),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _OptionCard(
              selected: c.isRegistered,
              icon: Icons.storefront_rounded,
              title: 'Available Tailors'.tr,
              subtitle: 'Choose a Tez Rider tailor'.tr,
              onTap: () => _setSource(ErrandTailorChoice.registered),
            ),
          ),
        ]),
        if (c.isOwn) ...[const SizedBox(height: 14), _ownForm()],
        if (c.isRegistered) ...[const SizedBox(height: 14), _registeredList()],
        if (c.source != null) ...[
          const SizedBox(height: 10),
          TextField(
            controller: _notesCtrl,
            maxLines: 2,
            maxLength: 300,
            onChanged: (v) => widget.onChanged(c.copyWith(instructions: v)),
            decoration: _dec('Instructions for the rider (optional)', 'e.g. Ask for Ali, suit is in a blue bag',
                Icons.sticky_note_2_outlined),
          ),
        ],
      ]),
    );
  }

  InputDecoration _dec(String label, String hint, IconData icon) => InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 20),
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      );

  Widget _ownForm() => Column(children: [
        TextField(
          controller: _nameCtrl,
          onChanged: (v) => widget.onChanged(c.copyWith(name: v)),
          decoration: _dec('Tailor / shop name (optional)', 'e.g. Ali Tailors', Icons.store_mall_directory_outlined),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _addressCtrl,
          maxLines: 2,
          onChanged: (v) => widget.onChanged(c.copyWith(address: v)),
          decoration: _dec('Complete shop address *', 'Shop no., market, street, area', Icons.place_outlined),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _phoneCtrl,
          keyboardType: TextInputType.phone,
          onChanged: (v) => widget.onChanged(c.copyWith(phone: v)),
          decoration: _dec('Contact number (optional)', '03xx xxxxxxx', Icons.call_outlined),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _pinOwnShop,
            icon: Icon(c.hasLocation ? Icons.check_circle_rounded : Icons.map_outlined,
                color: c.hasLocation ? Colors.green : kErrandGreen),
            label: Text(c.hasLocation ? 'Shop pinned on map · change' : 'Pin the shop on the map *',
                style: const TextStyle(fontWeight: FontWeight.w700, color: kErrandGreen)),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 12),
              side: const BorderSide(color: kErrandGreen),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ),
      ]);

  Widget _registeredList() {
    if (_loading && _tailors == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 18),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
      );
    }
    if (_loadError != null) {
      return _message(Icons.wifi_off_rounded, _loadError!, actionLabel: 'Try again', onAction: _load);
    }
    final list = _tailors ?? const <AvailableTailor>[];
    if (list.isEmpty) {
      return _message(Icons.event_busy_rounded,
          'No registered tailors are available on this day. You can still use "My Own Tailor".',
          actionLabel: 'Use My Own Tailor', onAction: () => _setSource(ErrandTailorChoice.own));
    }
    return Column(children: [
      Row(children: [
        Expanded(
          child: Text('${list.length} available · ${DateUtils.dateOnly(widget.bookingDate) == DateUtils.dateOnly(DateTime.now()) ? 'today' : 'on your scheduled day'}',
              style: const TextStyle(color: kErrandSub, fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        IconButton(tooltip: 'Refresh'.tr, onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded, size: 20)),
      ]),
      for (final t in list) _tailorTile(t),
    ]);
  }

  Widget _tailorTile(AvailableTailor t) {
    final selected = c.vendorId == t.vendorId;
    return InkWell(
      onTap: () => widget.onChanged(c.selectRegistered(t)),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? kErrandGreen.withValues(alpha: 0.06) : Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: selected ? kErrandGreen : Colors.grey.shade300, width: selected ? 2 : 1),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
              color: selected ? kErrandGreen : Colors.grey, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(t.shopName,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kErrandText)),
                ),
                if (t.rating != null)
                  Text('★ ${t.rating!.toStringAsFixed(1)}',
                      style: const TextStyle(color: Color(0xFFD97706), fontWeight: FontWeight.w800, fontSize: 12)),
              ]),
              const SizedBox(height: 2),
              Text(t.address, style: const TextStyle(color: kErrandSub, fontSize: 12)),
              if (t.phone != null) Text(t.phone!, style: const TextStyle(color: kErrandSub, fontSize: 12)),
              if (t.services.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(t.services.take(4).join(' · '),
                      style: const TextStyle(color: kErrandGreen, fontSize: 11.5, fontWeight: FontWeight.w600)),
                ),
              Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Available'.tr, style: TextStyle(color: Colors.green, fontSize: 11.5, fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _message(IconData icon, String text, {required String actionLabel, required VoidCallback onAction}) =>
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: kErrandBg, borderRadius: BorderRadius.circular(14)),
        child: Column(children: [
          Icon(icon, color: kErrandSub),
          const SizedBox(height: 6),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: kErrandText, fontSize: 13)),
          TextButton(onPressed: onAction, child: Text(actionLabel)),
        ]),
      );
}

class _OptionCard extends StatelessWidget {
  final bool selected;
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _OptionCard({
    required this.selected,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: selected ? kErrandGreen : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? kErrandGreen : Colors.grey.shade300),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: selected ? Colors.white : kErrandGreen),
            const SizedBox(height: 6),
            Text(title,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: selected ? Colors.white : kErrandText)),
            Text(subtitle,
                style: TextStyle(fontSize: 11.5, color: selected ? Colors.white70 : kErrandSub)),
          ]),
        ),
      );
}

class ErrandTailorInfoCard extends StatelessWidget {
  final PersonalErrand errand;
  const ErrandTailorInfoCard({super.key, required this.errand});

  @override
  Widget build(BuildContext context) {
    final e = errand;
    if (e.tailorSource == null) return const SizedBox.shrink();
    final registered = e.tailorSource == ErrandTailorChoice.registered;
    final color = registered ? kErrandGreen : const Color(0xFF7C3AED);
    Widget row(IconData i, String t) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, size: 15, color: kErrandSub),
            const SizedBox(width: 6),
            Expanded(child: Text(t, style: const TextStyle(fontSize: 12.5, color: kErrandText))),
          ]),
        );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.content_cut_rounded, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(registered ? 'Registered Tez Rider tailor' : "Customer's own tailor",
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: color)),
          ),
          Text(e.tailorLeg == ErrandTailorChoice.legPickup ? 'Pickup point' : 'Drop-off point',
              style: const TextStyle(fontSize: 11.5, color: kErrandSub, fontWeight: FontWeight.w600)),
        ]),
        if ((e.tailorName ?? '').isNotEmpty) row(Icons.storefront_rounded, e.tailorName!),
        if ((e.tailorAddress ?? '').isNotEmpty) row(Icons.place_outlined, e.tailorAddress!),
        if ((e.tailorPhone ?? '').isNotEmpty) row(Icons.call_outlined, e.tailorPhone!),
        if ((e.tailorInstructions ?? '').isNotEmpty) row(Icons.sticky_note_2_outlined, e.tailorInstructions!),
      ]),
    );
  }
}
