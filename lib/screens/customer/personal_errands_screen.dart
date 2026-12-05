import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import '../../controllers/personal_errand_controller.dart';
import '../../models/errand_tailor.dart';
import '../../models/personal_errand_model.dart';
import '../../services/errand_workflow_service.dart';
import '../../services/personal_errand_service.dart';
import '../../theme/theme_colors.dart';
import '../../widgets/errand_location_picker_sheet.dart';
import '../../widgets/errands/errand_form_widgets.dart';
import '../../widgets/errands/errand_tailor_section.dart';
import 'errand_rider_selection_screen.dart';
import '../../core/dynamic_translator.dart';
import '../../widgets/category_icon.dart';

class PersonalErrandsScreen extends StatefulWidget {
  final String? initialCategory;

  /// Opens the wizard on the Details step with this service chosen
  /// (from the Personal Services grid or "Repeat").
  final String? initialServiceId;
  final String? initialTitle;
  final String? initialDescription;

  const PersonalErrandsScreen({
    super.key,
    this.initialCategory,
    this.initialServiceId,
    this.initialTitle,
    this.initialDescription,
  });

  @override
  State<PersonalErrandsScreen> createState() => _PersonalErrandsScreenState();
}

class _PersonalErrandsScreenState extends State<PersonalErrandsScreen> {
  final PersonalErrandController _errandCtrl =
      Get.isRegistered<PersonalErrandController>()
          ? Get.find<PersonalErrandController>()
          : Get.put(PersonalErrandController());

  static const _steps = ['Service', 'Details', 'Location', 'Schedule', 'Review'];
  static const _stepDetails = 1;
  static const _stepLocation = 2;
  static const _stepSchedule = 3;
  int _step = 0;

  bool _urgent = false;

  /// Medicine errands: the customer must accept responsibility for the order.
  bool _medicineDeclaration = false;

  final _titleCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();
  final _pickupNameCtrl = TextEditingController();
  final _pickupPhoneCtrl = TextEditingController();
  final _dropoffNameCtrl = TextEditingController();
  final _dropoffPhoneCtrl = TextEditingController();
  final _locationNotesCtrl = TextEditingController();
  final _itemNameCtrl = TextEditingController();
  final _picker = ImagePicker();

  String _serviceId = 'pick_drop';
  String _suggestedDesc = '';
  final List<ErrandItem> _items = [];
  int _itemQty = 1;
  final List<PendingErrandPhoto> _photos = [];

  PickedErrandLocation? _pickup;
  bool _hasExtraStop = false;
  PickedErrandLocation? _stop;
  PickedErrandLocation? _dropoff;

  bool _isScheduled = false;
  DateTime _scheduledDateTime = DateTime.now().add(const Duration(hours: 2));

  ErrandTailorChoice _tailor = const ErrandTailorChoice();
  int _tailorListKey = 0;
  bool get _isTailor => _category == 'Tailor';
  DateTime get _bookingDate => _isScheduled ? _scheduledDateTime : DateTime.now();

  void _applyTailor(ErrandTailorChoice t) {
    final previousLeg = _tailor.leg;
    setState(() {
      _tailor = t;
      if (previousLeg != t.leg) {
        if (previousLeg == ErrandTailorChoice.legPickup) {
          _pickup = null;
        } else {
          _dropoff = null;
        }
      }
      final loc = t.hasLocation
          ? PickedErrandLocation(address: t.address.trim().isEmpty ? 'Tailor shop' : t.address.trim(), lat: t.lat!, lng: t.lng!)
          : null;
      if (t.leg == ErrandTailorChoice.legPickup) {
        _pickup = loc;
        _pickupNameCtrl.text = t.name;
        _pickupPhoneCtrl.text = t.phone;
      } else {
        _dropoff = loc;
        _dropoffNameCtrl.text = t.name;
        _dropoffPhoneCtrl.text = t.phone;
      }
    });
    _recalculateQuote();
  }

  bool _isTailorLeg(String leg) => _isTailor && _tailor.source != null && _tailor.leg == leg;

  void _tailorLegLocked() => _err('This stop is your tailor. Change it in "Which tailor?" above.');

  ErrandFareQuote? get _quote => _errandCtrl.currentQuote.value;
  bool get _quoting => _errandCtrl.isQuoting.value;
  bool get _submitting => _errandCtrl.isSubmitting.value;

  ErrandServiceType get _service => ErrandServiceType.byId(_serviceId);
  String get _category => _service.category;
  bool get _isShoppingLike => _service.isShoppingLike;

  bool get _descCustomized => ErrandServiceType.isCustomized(_descCtrl.text, _suggestedDesc);

  static const List<Map<String, String>> _quickTemplates = [
    {
      'chip': '✂️ Tailor Pick & Return',
      'service': 'tailor',
      'title': 'Send clothes to tailor & bring back',
      'desc': 'Please pick up my suit from the pickup point, drop it at the tailor (or collect it when ready), and deliver it back to me.',
    },
    {
      'chip': '🛍️ Bazaar Errand',
      'service': 'market_shopping',
      'title': 'Buy items from the bazaar',
      'desc': 'Please visit the bazaar, buy the listed items within my budget, keep the receipt, and deliver everything to my doorstep.',
    },
    {
      'chip': '📄 Urgent Documents',
      'service': 'documents',
      'title': 'Pick & drop important documents',
      'desc': 'Please collect the sealed envelope from the sender and hand it over directly to the recipient.',
    },
    {
      'chip': '📦 Personal Parcel',
      'service': 'parcel',
      'title': 'Deliver personal parcel / gift',
      'desc': 'Please pick up the package from the shop or home and deliver it carefully to the destination.',
    },
  ];

  @override
  void initState() {
    super.initState();
    if ((widget.initialServiceId ?? '').trim().isNotEmpty) {
      _serviceId = ErrandServiceType.byId(widget.initialServiceId!).id;
      _step = _stepDetails;
    } else if ((widget.initialCategory ?? '').trim().isNotEmpty) {
      _serviceId = ErrandServiceType.forCategory(widget.initialCategory).id;
    }
    _applySuggestion(_service.defaultDescription);
    if ((widget.initialTitle ?? '').trim().isNotEmpty) _titleCtrl.text = widget.initialTitle!.trim();
    if ((widget.initialDescription ?? '').trim().isNotEmpty) {
      _descCtrl.text = widget.initialDescription!.trim();
    }
    _prefillMyGpsAsDropoff();
  }

  @override
  void dispose() {
    for (final c in [
      _titleCtrl, _descCtrl, _budgetCtrl, _instructionsCtrl, _pickupNameCtrl,
      _pickupPhoneCtrl, _dropoffNameCtrl, _dropoffPhoneCtrl, _locationNotesCtrl, _itemNameCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _applySuggestion(String text) {
    _suggestedDesc = text;
    _descCtrl.text = text;
  }

  Future<void> _selectService(ErrandServiceType service, {String? suggestion}) async {
    final next = suggestion ?? service.defaultDescription;
    if (service.id == _serviceId && suggestion == null) return;

    var replace = !_descCustomized;
    if (!replace) {
      replace = await Get.dialog<bool>(
            AlertDialog(
              title: Text('Update your description?'.tr),
              content: Text(
                'You have written your own description. Replace it with the suggested text for '
                '${service.title}, or keep what you wrote?',
              ),
              actions: [
                TextButton(onPressed: () => Get.back(result: false), child: Text('Keep mine'.tr)),
                ElevatedButton(
                  onPressed: () => Get.back(result: true),
                  style: ElevatedButton.styleFrom(backgroundColor: kErrandGreen, foregroundColor: Colors.white),
                  child: Text('Use suggested'.tr),
                ),
              ],
            ),
          ) ??
          false;
    }
    if (!mounted) return;
    setState(() {
      _serviceId = service.id;
      if (replace) _applySuggestion(next);
    });
  }

  Future<void> _prefillMyGpsAsDropoff() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return;
      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.medium);
      if (!mounted || pos.isMocked) return;
      _dropoff ??= PickedErrandLocation(
        address: 'My Current Location (${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)})',
        lat: pos.latitude,
        lng: pos.longitude,
      );
      _recalculateQuote();
    } catch (_) {}
  }

  Future<void> _recalculateQuote() async {
    await _errandCtrl.updateRouteQuote(
      pickup: _pickup,
      stop: _hasExtraStop ? _stop : null,
      dropoff: _dropoff,
      purchasingBudget: _isShoppingLike ? (double.tryParse(_budgetCtrl.text.trim()) ?? 0.0) : 0.0,
    );
    if (mounted) setState(() {});
  }

  Future<PendingErrandPhoto?> _readPhoto(XFile f) async {
    final bytes = await f.readAsBytes();
    final invalid = ErrandWorkflowService.validateImage(bytes, f.name);
    if (invalid != null) {
      _err(invalid);
      return null;
    }
    return PendingErrandPhoto(bytes, f.name);
  }

  Future<void> _addPhotos(ImageSource src) async {
    final room = ErrandWorkflowService.maxReferenceImages - _photos.length;
    if (room <= 0) {
      _err('You can add up to ${ErrandWorkflowService.maxReferenceImages} pictures.');
      return;
    }
    try {
      final files = src == ImageSource.camera
          ? [await _picker.pickImage(source: src, maxWidth: 1600, imageQuality: 85)].whereType<XFile>().toList()
          : await _picker.pickMultiImage(maxWidth: 1600, imageQuality: 85);
      for (final f in files.take(room)) {
        final p = await _readPhoto(f);
        if (p != null) _photos.add(p);
      }
      if (files.length > room) _err('Only the first $room picture(s) were added.');
      if (mounted) setState(() {});
    } catch (e) {
      _err('Could not open pictures: $e');
    }
  }

  Future<void> _replacePhoto(int index) async {
    final src = await Get.bottomSheet<ImageSource>(
      Container(
        decoration: BoxDecoration(
          color: _card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: Text('Replace with camera photo'.tr),
              onTap: () => Get.back(result: ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text('Replace from gallery'.tr),
              onTap: () => Get.back(result: ImageSource.gallery),
            ),
          ]),
        ),
      ),
    );
    if (src == null) return;
    try {
      final f = await _picker.pickImage(source: src, maxWidth: 1600, imageQuality: 85);
      if (f == null) return;
      final p = await _readPhoto(f);
      if (p != null && mounted) setState(() => _photos[index] = p);
    } catch (e) {
      _err('Could not open picture: $e');
    }
  }

  Future<void> _pickScheduleDateTime() async {
    final now = DateTime.now();
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _scheduledDateTime.isAfter(now) ? _scheduledDateTime : now,
      firstDate: now,
      lastDate: now.add(const Duration(days: 14)),
    );
    if (pickedDate == null || !mounted) return;
    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledDateTime),
    );
    if (pickedTime == null || !mounted) return;
    setState(() {
      _scheduledDateTime =
          DateTime(pickedDate.year, pickedDate.month, pickedDate.day, pickedTime.hour, pickedTime.minute);
    });
  }

  bool _validPhone(String v) => v.trim().isEmpty || RegExp(r'^[0-9+\-\s]{7,16}$').hasMatch(v.trim());

  String? _validateStep(int step) {
    switch (step) {
      case 1:
        if (_titleCtrl.text.trim().length < 3) return 'Please give your request a short title.';
        if (_descCtrl.text.trim().length < 10) {
          return 'Please describe the task for the rider (at least a sentence).';
        }
        final budget = double.tryParse(_budgetCtrl.text.trim().isEmpty ? '0' : _budgetCtrl.text.trim());
        if (budget == null || budget < 0) return 'Enter a valid shopping budget (or leave it empty).';
        if (_service.isPharmacy && !_medicineDeclaration) {
          return 'Please tick the medicine responsibility declaration.';
        }
        return null;
      case _stepSchedule:
        if (_isScheduled && _scheduledDateTime.isBefore(DateTime.now())) {
          return 'The scheduled time must be in the future.';
        }
        return null;
      case _stepLocation:
        if (_isTailor) {
          final tailorError = _tailor.validate();
          if (tailorError != null) return tailorError;
        }
        if (_pickup == null) return 'Please choose the pickup location.';
        if (_hasExtraStop && _stop == null) return 'Please choose the extra stop or turn it off.';
        if (_dropoff == null) return 'Please choose the delivery location.';
        if (!_validPhone(_pickupPhoneCtrl.text) || !_validPhone(_dropoffPhoneCtrl.text)) {
          return 'Please enter valid contact phone numbers.';
        }
        return null;
      default:
        return null;
    }
  }

  Future<void> _next() async {
    final error = _validateStep(_step);
    if (error != null) {
      _err(error);
      return;
    }
    if (_step == _stepLocation) await _recalculateQuote();
    if (_step < _steps.length - 1) setState(() => _step++);
  }

  void _back() {
    if (_step == 0) {
      Get.back();
    } else {
      setState(() => _step--);
    }
  }

  Future<void> _submit() async {
    for (final s in [_stepDetails, _stepLocation, _stepSchedule]) {
      final error = _validateStep(s);
      if (error != null) {
        setState(() => _step = s);
        _err(error);
        return;
      }
    }
    if (_quote == null) await _recalculateQuote();
    final quote = _quote;
    if (quote == null) {
      _err('Could not estimate the route. Please pick the locations again.');
      return;
    }

    final itemsText = _items.map((i) => i.toString()).join(', ');
    try {
      final res = await _errandCtrl.submitErrand(
        title: _titleCtrl.text,
        description: _descCtrl.text,
        category: _category,
        itemDetails: itemsText.isEmpty ? null : itemsText,
        photos: List.of(_photos),
        specialInstructions: [
          if (_urgent) 'Priority: URGENT, please start right away.',
          if (_service.isPharmacy && _photos.isNotEmpty)
            'Prescription photo attached: show it to the pharmacist.',
          if (_service.isPharmacy)
            'Customer declared they are ordering these medicines on their own responsibility.',
          _instructionsCtrl.text.trim(),
        ].where((s) => s.isNotEmpty).join('\n'),
        pickup: _pickup!,
        stop: _hasExtraStop ? _stop : null,
        dropoff: _dropoff!,
        scheduledFor: _isScheduled ? _scheduledDateTime : null,
        quote: quote,
        pickupContactName: _pickupNameCtrl.text,
        pickupContactPhone: _pickupPhoneCtrl.text,
        dropoffContactName: _dropoffNameCtrl.text,
        dropoffContactPhone: _dropoffPhoneCtrl.text,
        locationNotes: _locationNotesCtrl.text,
        shoppingItems: List.of(_items),
        extraFields: _isTailor ? _tailor.toPayload() : null,
      );
      if (!mounted || res == null) return;
      if (res.failedUploads > 0) {
        Get.snackbar('Some pictures were not uploaded'.tr,
            '${res.failedUploads} picture(s) failed. Your request was still submitted.',
            backgroundColor: Colors.orange, colorText: Colors.white);
      }
      Get.off(() => ErrandRiderSelectionScreen(errandId: res.errand.id));
    } catch (e) {
      final msg = e.toString().replaceFirst('Exception: ', '');
      if (_isTailor && TailorErrors.isUnavailable(msg)) {
        setState(() {
          _step = _stepLocation;
          _tailorListKey++;
        });
        _applyTailor(ErrandTailorChoice(
            source: ErrandTailorChoice.registered, leg: _tailor.leg, instructions: _tailor.instructions));
        await Get.dialog(AlertDialog(
          title: Text('Tailor no longer available'.tr),
          content: Text('${TailorErrors.clean(msg)}\n\nPlease choose another tailor, or use "My Own Tailor".'),
          actions: [TextButton(onPressed: () => Get.back(), child: Text('OK'.tr))],
        ));
        return;
      }
      _err(TailorErrors.clean(msg));
    }
  }

  void _err(String msg) {
    Get.snackbar(
      'Check Details'.tr,
      msg.trd,
      backgroundColor: Colors.red.shade600,
      colorText: Colors.white,
      snackPosition: SnackPosition.TOP,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      borderRadius: 14,
    );
  }

  // ── Colours (light mockup palette, dark-mode aware) ─────────────────────
  Color get _bg => ThemeColors.dark ? ThemeColors.bg : kErrandBg;
  Color get _card => ThemeColors.card;
  Color get _text => ThemeColors.dark ? ThemeColors.text : kErrandText;
  Color get _sub => ThemeColors.dark ? ThemeColors.textSub : kErrandSub;
  Color get _field => ThemeColors.dark ? ThemeColors.cardSub : const Color(0xFFEFF6F1);
  Color get _line => ThemeColors.dark ? ThemeColors.border : const Color(0xFFDCEBE1);
  static const _cream = Color(0xFFFFE6D6);
  static const _amber = Color(0xFFD97706);
  static const _pink = Color(0xFFE11D74);
  static const _itemColors = [
    Color(0xFFF2994A),
    Color(0xFFE5876F),
    Color(0xFF1E7A4C),
    Color(0xFF2E9E66),
    Color(0xFFEFA25C),
  ];

  ErrandServiceStyle get _style => ErrandServiceStyle.of(_serviceId);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: Column(
        children: [
          _header(),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(_step), child: _stepBody()),
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: _bottomBar(),
    );
  }

  // ── Header: back, title, "Step x/5" pill and labelled progress ───────────
  Widget _header() {
    // Light mint header (home-page scheme); dark mode keeps a deep green.
    final dark = ThemeColors.dark;
    final onHeader = dark ? Colors.white : kErrandText;
    final onHeaderSub = dark ? Colors.white.withValues(alpha: 0.7) : kErrandSub;
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(26)),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: dark
                ? const [Color(0xFF0D3B12), Color(0xFF145C38)]
                : const [Color(0xFFD3EEDC), Color(0xFFE3F3E8), Color(0xFFFCE7DE)],
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
          ),
        ),
        child: Stack(children: [
          PositionedDirectional(end: -40, top: -50, child: _bubble(160, 0.07)),
          PositionedDirectional(end: 70, bottom: -60, child: _bubble(110, 0.05)),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
              child: Column(children: [
                Row(children: [
                  Material(
                    color: dark ? Colors.white.withValues(alpha: 0.14) : Colors.white.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: _back,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(Icons.arrow_back_ios_new_rounded, color: onHeader, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const CategoryIcon(
                    category: 'Personal Errands',
                    size: 40,
                    radius: 12,
                    fallback: SizedBox.shrink(),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Personal Services'.tr,
                          style: TextStyle(color: onHeaderSub, fontSize: 11.5, fontWeight: FontWeight.w600)),
                      Text('Personal Errands'.tr,
                          style: TextStyle(color: onHeader, fontSize: 19, fontWeight: FontWeight.w900)),
                    ]),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: dark ? _cream : Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('${'Step'.tr} ${_step + 1}/${_steps.length}',
                        style: const TextStyle(color: kErrandGreen, fontWeight: FontWeight.w900, fontSize: 12)),
                  ),
                ]),
                const SizedBox(height: 16),
                Row(children: [
                  for (var i = 0; i < _steps.length; i++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(end: i == _steps.length - 1 ? 0 : 6),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            height: 4,
                            decoration: BoxDecoration(
                              color: dark
                                  ? (i < _step
                                      ? Colors.white
                                      : (i == _step ? _cream : Colors.white.withValues(alpha: 0.25)))
                                  : (i < _step
                                      ? kErrandGreen
                                      : (i == _step ? const Color(0xFFF2994A) : kErrandGreen.withValues(alpha: 0.15))),
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _steps[i].trd,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: i == _step ? onHeader : onHeaderSub,
                              fontSize: 10.5,
                              fontWeight: i == _step ? FontWeight.w800 : FontWeight.w600,
                            ),
                          ),
                        ]),
                      ),
                    ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _bubble(double size, double alpha) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: ThemeColors.dark
              ? Colors.white.withValues(alpha: alpha)
              : Colors.white.withValues(alpha: alpha * 5),
        ),
      );

  Widget _stepBody() {
    switch (_step) {
      case 0:
        return _serviceStep();
      case _stepDetails:
        return _detailsStep();
      case _stepLocation:
        return _locationsStep();
      case _stepSchedule:
        return _scheduleStep();
      default:
        return _reviewStep();
    }
  }

  Widget _bottomBar() {
    final last = _step == _steps.length - 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: _card,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.07), blurRadius: 14, offset: const Offset(0, -4))],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            if (_step > 0) ...[
              Expanded(
                child: FilledButton(
                  onPressed: _submitting ? null : _back,
                  style: FilledButton.styleFrom(
                    backgroundColor: errandTint(kErrandGreen, light: 0.85),
                    foregroundColor: ThemeColors.dark ? Colors.white : kErrandGreen,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text('Back'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              flex: 2,
              child: Obx(() {
                final busy = _errandCtrl.isSubmitting.value;
                final label = last
                    ? 'Confirm Request'.tr
                    : (_step == 0 ? '${'Next'.tr} · ${_style.shortTitle.trd}' : 'Next'.tr);
                return FilledButton(
                  onPressed: busy ? null : (last ? _submit : _next),
                  style: FilledButton.styleFrom(
                    backgroundColor: kErrandGreen,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                      : Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Flexible(
                            child: Text(label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                          ),
                          const SizedBox(width: 8),
                          Icon(last ? Icons.check_rounded : Icons.arrow_forward_rounded, size: 18),
                        ]),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  // ── Step 1: Service ───────────────────────────────────────────────────────
  Widget _serviceStep() {
    final s = _service;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('What do you need help with?'),
        const SizedBox(height: 4),
        Text('Choose a service, or pick Custom Request for anything else.'.tr,
            style: TextStyle(color: _sub, fontSize: 12.5)),
        const SizedBox(height: 14),
        LayoutBuilder(builder: (context, c) {
          final w = (c.maxWidth - 10) / 2;
          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final t in ErrandServiceType.all) SizedBox(width: w, child: _serviceCard(t)),
            ],
          );
        }),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: kErrandGreen.withValues(alpha: 0.25)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${'Selected'.tr.toUpperCase()} · ${_style.shortTitle.trd}',
                style: const TextStyle(
                    color: kErrandGreen, fontSize: 11, fontWeight: FontWeight.w900, letterSpacing: 0.3)),
            const SizedBox(height: 4),
            Text(s.summary, style: TextStyle(color: _text, fontSize: 12.5, height: 1.4)),
          ]),
        ),
        if (_isTailor) ...[
          const SizedBox(height: 12),
          const ErrandTailorHelperBanner(),
        ],
        const SizedBox(height: 18),
        _sectionTitle('Quick examples'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _quickTemplates.map(_templateChip).toList(),
        ),
        const SizedBox(height: 16),
        _note(Icons.gpp_maybe_outlined,
            'Illegal, dangerous or restricted items (weapons, drugs, alcohol, cash collection) cannot be requested.'),
      ],
    );
  }

  Widget _serviceCard(ErrandServiceType s) {
    final sel = _serviceId == s.id;
    final st = ErrandServiceStyle.of(s.id);
    return Semantics(
      button: true,
      selected: sel,
      label: st.shortTitle,
      child: GestureDetector(
        onTap: () => _selectService(s),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          constraints: const BoxConstraints(minHeight: 124),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: sel ? errandTint(kErrandGreen, light: 0.9) : _card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: sel ? kErrandGreen : _line, width: sel ? 1.8 : 1),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: sel ? 0.06 : 0.03),
                  blurRadius: 10,
                  offset: const Offset(0, 4)),
            ],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: st.color, borderRadius: BorderRadius.circular(13)),
                child: Icon(s.icon, color: Colors.white, size: 22),
              ),
              const Spacer(),
              sel
                  ? const Icon(Icons.check_circle_rounded, color: kErrandGreen, size: 22)
                  : Icon(Icons.circle_outlined, color: _line, size: 22),
            ]),
            const SizedBox(height: 10),
            Text(st.shortTitle.trd,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: _text)),
            const SizedBox(height: 2),
            Text(st.blurb.trd,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: _sub, height: 1.3)),
          ]),
        ),
      ),
    );
  }

  Widget _templateChip(Map<String, String> t) {
    final st = ErrandServiceStyle.of(t['service']!);
    final label = t['chip']!.replaceFirst(RegExp(r'^\S+\s'), '');
    return Material(
      color: errandTint(st.color),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () async {
          await _selectService(ErrandServiceType.byId(t['service']!), suggestion: t['desc']);
          if (!mounted) return;
          setState(() {
            if (_titleCtrl.text.trim().isEmpty) _titleCtrl.text = t['title']!;
            _step = _stepDetails;
          });
        },
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(6, 6, 12, 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            CircleAvatar(
              radius: 11,
              backgroundColor: st.color,
              child: Icon(ErrandServiceType.byId(t['service']!).icon, size: 12, color: Colors.white),
            ),
            const SizedBox(width: 6),
            Text(label.trd, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _text)),
          ]),
        ),
      ),
    );
  }

  // ── Step 2: Details (description, items, budget, priority, photos) ───────
  Widget _detailsStep() {
    final st = _style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: errandTint(st.color, light: 0.88),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: st.color, borderRadius: BorderRadius.circular(12)),
              child: Icon(_service.icon, color: Colors.white, size: 21),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Service'.tr, style: TextStyle(fontSize: 11, color: _sub, fontWeight: FontWeight.w600)),
                Text(st.shortTitle.trd,
                    style: TextStyle(fontSize: 14.5, color: _text, fontWeight: FontWeight.w800)),
              ]),
            ),
            OutlinedButton(
              onPressed: () => setState(() => _step = 0),
              style: OutlinedButton.styleFrom(
                foregroundColor: kErrandGreen,
                backgroundColor: _card,
                side: BorderSide(color: kErrandGreen.withValues(alpha: 0.3)),
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              child: Text('Change'.tr, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
            ),
          ]),
        ),
        const SizedBox(height: 18),
        _sectionTitle('Describe your request'),
        const SizedBox(height: 10),
        _cardWrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldLabel('Request title *'),
          TextField(
            controller: _titleCtrl,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            style: TextStyle(color: _text),
            decoration: _fieldDec(_service.titleHint, Icons.check_circle_outline_rounded),
          ),
          const SizedBox(height: 4),
          _fieldLabel('What should the rider do? *'),
          TextField(
            controller: _descCtrl,
            minLines: 4,
            maxLines: 8,
            maxLength: 600,
            keyboardType: TextInputType.multiline,
            textCapitalization: TextCapitalization.sentences,
            style: TextStyle(color: _text, fontSize: 13.5, height: 1.4),
            onChanged: (_) => setState(() {}),
            decoration: _fieldDec('Explain what the rider should do', null).copyWith(
              helperMaxLines: 2,
              helperText: _descCustomized
                  ? 'Your own description will be sent to the rider.'.tr
                  : '${'Suggested for'.tr} ${st.shortTitle.trd} · ${'edit freely'.tr}',
              helperStyle: const TextStyle(color: kErrandGreen, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
          if (_descCustomized)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                onPressed: () => setState(() => _applySuggestion(_service.defaultDescription)),
                icon: const Icon(Icons.restart_alt_rounded, size: 16),
                label: Text('Use suggested text'.tr),
              ),
            ),
        ])),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: _sectionTitle(_isShoppingLike ? 'Items to buy' : 'Items (optional)')),
          if (_items.isNotEmpty)
            Text('${_items.length} ${_items.length == 1 ? 'item'.tr : 'items'.tr}',
                style: const TextStyle(color: kErrandGreen, fontWeight: FontWeight.w800, fontSize: 12)),
        ]),
        const SizedBox(height: 10),
        _cardWrap(
          Column(children: [
            for (var i = 0; i < _items.length; i++) ...[
              _itemRow(i),
              Divider(height: 1, color: _line),
            ],
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _openAddItemSheet,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text('Add item'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: kErrandGreen,
                  backgroundColor: errandTint(kErrandGreen, light: 0.93),
                  side: BorderSide(color: kErrandGreen.withValues(alpha: 0.30)),
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
            ),
          ]),
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
        ),
        const SizedBox(height: 14),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_isShoppingLike) ...[
            Expanded(child: _budgetCard()),
            const SizedBox(width: 10),
          ],
          Expanded(child: _priorityCard()),
        ]),
        const SizedBox(height: 14),
        _cardWrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _fieldLabel('Special instructions'),
          TextField(
            controller: _instructionsCtrl,
            maxLines: 2,
            maxLength: 300,
            style: TextStyle(color: _text),
            decoration: _fieldDec('Fragile, call before arrival, ask for receipt…', Icons.note_alt_outlined),
          ),
        ])),
        const SizedBox(height: 18),
        Row(children: [
          _sectionTitle(_service.isPharmacy ? 'Prescription photo' : 'Reference photos'),
          const SizedBox(width: 6),
          Text('(optional)'.tr, style: TextStyle(color: _sub, fontSize: 12)),
        ]),
        if (_service.isPharmacy) ...[
          const SizedBox(height: 4),
          Text(
            'If you have a prescription, add a photo of it. The rider will show it at the pharmacy.'.tr,
            style: TextStyle(fontSize: 12, color: _sub, height: 1.35),
          ),
        ],
        const SizedBox(height: 10),
        SizedBox(
          height: 82,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (var i = 0; i < _photos.length; i++)
                Padding(padding: const EdgeInsetsDirectional.only(end: 10), child: _photoTile(i)),
              if (_photos.length < ErrandWorkflowService.maxReferenceImages) _addPhotoTile(),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Up to ${ErrandWorkflowService.maxReferenceImages} pictures · JPG, PNG or WEBP · max 5 MB each. '
          'Tap a picture to replace it.',
          style: TextStyle(fontSize: 11, color: _sub),
        ),
        if (_service.isPharmacy) ...[
          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _medicineDeclaration ? kErrandGreen.withValues(alpha: 0.4) : Colors.orange.shade400,
                width: _medicineDeclaration ? 1 : 1.5,
              ),
            ),
            child: CheckboxListTile(
              value: _medicineDeclaration,
              onChanged: (v) => setState(() => _medicineDeclaration = v ?? false),
              activeColor: kErrandGreen,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('I am ordering this medicine on my own responsibility.'.tr,
                  style: TextStyle(color: _text, fontWeight: FontWeight.w600, fontSize: 14)),
              subtitle: Text('Required to send this request.'.tr, style: TextStyle(color: _sub, fontSize: 12)),
            ),
          ),
        ],
      ],
    );
  }

  Widget _itemRow(int i) {
    final item = _items[i];
    final c = _itemColors[i % _itemColors.length];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: errandTint(c, light: 0.8), borderRadius: BorderRadius.circular(10)),
          child: Text('${i + 1}', style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 13)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: _text)),
            if ((item.note ?? '').trim().isNotEmpty)
              Text(item.note!,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: _sub)),
          ]),
        ),
        _stepperButton(
          item.quantity <= 1 ? Icons.delete_outline_rounded : Icons.remove_rounded,
          filled: false,
          tooltip: item.quantity <= 1 ? 'Remove item' : 'Less',
          onTap: () => setState(() {
            if (item.quantity <= 1) {
              _items.removeAt(i);
            } else {
              _items[i] = ErrandItem(name: item.name, quantity: item.quantity - 1, note: item.note);
            }
          }),
        ),
        SizedBox(
          width: 30,
          child: Text('${item.quantity}',
              textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: _text)),
        ),
        _stepperButton(
          Icons.add_rounded,
          filled: true,
          tooltip: 'More'.trd,
          onTap: () => setState(() {
            _items[i] = ErrandItem(name: item.name, quantity: (item.quantity + 1).clamp(1, 99), note: item.note);
          }),
        ),
      ]),
    );
  }

  Widget _stepperButton(IconData icon,
      {required bool filled, required String tooltip, required VoidCallback onTap}) {
    return Tooltip(
      message: tooltip.trd,
      child: Material(
        color: filled ? kErrandGreen : _field,
        borderRadius: BorderRadius.circular(9),
        child: InkWell(
          borderRadius: BorderRadius.circular(9),
          onTap: onTap,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Icon(icon, size: 16, color: filled ? Colors.white : _text),
          ),
        ),
      ),
    );
  }

  Future<void> _openAddItemSheet() async {
    if (_items.length >= 30) {
      _err('Up to 30 items can be listed.');
      return;
    }
    _itemNameCtrl.clear();
    _itemQty = 1;
    final noteCtrl = TextEditingController();
    await Get.bottomSheet(
      StatefulBuilder(builder: (ctx, setSheet) {
        void add() {
          final name = _itemNameCtrl.text.trim();
          if (name.isEmpty) return;
          setState(() => _items.add(ErrandItem(name: name, quantity: _itemQty, note: noteCtrl.text.trim())));
          Get.back();
        }

        return Container(
          padding: EdgeInsets.fromLTRB(18, 14, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom),
          decoration: BoxDecoration(
            color: _card,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: _line, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 14),
              _sectionTitle('Add item'),
              const SizedBox(height: 12),
              TextField(
                controller: _itemNameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: _text),
                decoration: _fieldDec('Item name, e.g. Tomatoes', Icons.list_alt_rounded),
                onSubmitted: (_) => add(),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: _text),
                decoration: _fieldDec('Size, brand or weight (optional)', Icons.sell_outlined),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Text('Quantity'.tr, style: TextStyle(fontWeight: FontWeight.w700, color: _text)),
                const Spacer(),
                _stepperButton(Icons.remove_rounded,
                    filled: false,
                    tooltip: 'Less'.trd,
                    onTap: () => setSheet(() => _itemQty = (_itemQty - 1).clamp(1, 99))),
                SizedBox(
                  width: 36,
                  child: Text('$_itemQty',
                      textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w900, color: _text)),
                ),
                _stepperButton(Icons.add_rounded,
                    filled: true,
                    tooltip: 'More'.trd,
                    onTap: () => setSheet(() => _itemQty = (_itemQty + 1).clamp(1, 99))),
              ]),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: add,
                style: FilledButton.styleFrom(
                  backgroundColor: kErrandGreen,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text('Add item'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        );
      }),
      isScrollControlled: true,
    );
    noteCtrl.dispose();
  }

  Widget _budgetCard() {
    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: errandTint(const Color(0xFFF59E0B), light: 0.82), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Budget (approx.)'.tr, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: _text)),
        const SizedBox(height: 4),
        Row(children: [
          const Text('PKR', style: TextStyle(color: _amber, fontWeight: FontWeight.w900, fontSize: 12)),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: _budgetCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20, color: _text),
              decoration: const InputDecoration(
                isDense: true,
                hintText: '0',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(vertical: 6),
              ),
            ),
          ),
        ]),
        Text('Rider stays within this'.tr, style: TextStyle(fontSize: 10.5, color: _sub)),
      ]),
    );
  }

  Widget _priorityCard() {
    Widget option(String label, bool urgent) {
      final sel = _urgent == urgent;
      return Expanded(
        child: Semantics(
          button: true,
          selected: sel,
          child: GestureDetector(
            onTap: () => setState(() => _urgent = urgent),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: sel ? (urgent ? _pink : kErrandGreen) : _card,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(label.trd,
                  style: TextStyle(
                    color: sel ? Colors.white : _text,
                    fontWeight: FontWeight.w800,
                    fontSize: 12,
                  )),
            ),
          ),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: errandTint(_pink, light: 0.88), borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Priority'.tr, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: _text)),
        const SizedBox(height: 8),
        Row(children: [option('Normal', false), const SizedBox(width: 6), option('Urgent', true)]),
        const SizedBox(height: 8),
        Text((_urgent ? 'Rider starts right away' : 'Standard timing').tr,
            style: TextStyle(fontSize: 10.5, color: _sub)),
      ]),
    );
  }

  Widget _addPhotoTile() => Semantics(
        button: true,
        label: 'Add reference photo',
        child: GestureDetector(
          onTap: _choosePhotoSource,
          child: Container(
            width: 82,
            height: 82,
            decoration: BoxDecoration(
              color: errandTint(_pink, light: 0.9),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _pink.withValues(alpha: 0.45), width: 1.4),
            ),
            child: const Icon(Icons.add_rounded, color: _pink, size: 28),
          ),
        ),
      );

  Future<void> _choosePhotoSource() async {
    final src = await Get.bottomSheet<ImageSource>(
      Container(
        decoration: BoxDecoration(
          color: _card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded, color: kErrandGreen),
              title: Text('Camera'.tr, style: TextStyle(color: _text)),
              onTap: () => Get.back(result: ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: kErrandGreen),
              title: Text('Gallery'.tr, style: TextStyle(color: _text)),
              onTap: () => Get.back(result: ImageSource.gallery),
            ),
          ]),
        ),
      ),
    );
    if (src != null) await _addPhotos(src);
  }

  Widget _photoTile(int i) => GestureDetector(
        onTap: () => _replacePhoto(i),
        child: SizedBox(
          width: 82,
          height: 82,
          child: Stack(children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.memory(_photos[i].bytes, fit: BoxFit.cover),
              ),
            ),
            PositionedDirectional(
              top: 4,
              end: 4,
              child: GestureDetector(
                onTap: () => setState(() => _photos.removeAt(i)),
                child: const CircleAvatar(
                  radius: 12,
                  backgroundColor: Colors.black54,
                  child: Icon(Icons.close, size: 14, color: Colors.white),
                ),
              ),
            ),
          ]),
        ),
      );

  // ── Step 3: Location ─────────────────────────────────────────────────────
  Widget _locationsStep() {
    final pickupLabel = _isShoppingLike
        ? 'Shop / market location *'
        : (_category == 'Tailor' ? 'Pickup (home or tailor) *' : 'Pickup location *');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isTailor) ...[
          TailorChoiceSection(
            key: ValueKey('tailor_$_tailorListKey'),
            choice: _tailor,
            bookingDate: _bookingDate,
            onChanged: _applyTailor,
          ),
          const SizedBox(height: 16),
        ],
        _sectionTitle('Where should the rider go?'),
        const SizedBox(height: 4),
        Text('Tap a box to pick the place on the map.'.tr, style: TextStyle(color: _sub, fontSize: 12.5)),
        const SizedBox(height: 12),
        _cardWrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _stopHeader(kErrandGreen, Icons.radio_button_checked_rounded,
              _isTailorLeg(ErrandTailorChoice.legPickup) ? 'Pickup · your tailor' : 'Pickup'),
          const SizedBox(height: 8),
          ErrandLocationTile(
            label: _isTailorLeg(ErrandTailorChoice.legPickup) ? 'Pickup · your tailor' : pickupLabel,
            hint: 'Tap to pick on the map',
            value: _pickup?.address,
            icon: Icons.radio_button_checked_rounded,
            color: kErrandGreen,
            onTap: () async {
              if (_isTailorLeg(ErrandTailorChoice.legPickup)) return _tailorLegLocked();
              final picked = await ErrandLocationPickerSheet.pick(context,
                  title: 'Select Pickup Location'.tr, initial: _pickup, accentColor: kErrandGreen);
              if (picked != null) {
                setState(() => _pickup = picked);
                _recalculateQuote();
              }
            },
          ),
          const SizedBox(height: 8),
          _contactRow(_pickupNameCtrl, _pickupPhoneCtrl, _isShoppingLike ? 'Shop contact' : 'Pickup contact'),
        ])),
        const SizedBox(height: 12),
        _cardWrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: _stopHeader(_amber, Icons.add_location_alt_rounded, 'Extra stop (+PKR 60)')),
            Switch.adaptive(
              value: _hasExtraStop,
              activeThumbColor: _amber,
              onChanged: (v) {
                setState(() {
                  _hasExtraStop = v;
                  if (!v) _stop = null;
                });
                _recalculateQuote();
              },
            ),
          ]),
          if (_hasExtraStop) ...[
            const SizedBox(height: 8),
            ErrandLocationTile(
              label: 'Extra stop *'.tr,
              hint: 'Tap to pick an intermediate stop',
              value: _stop?.address,
              icon: Icons.add_location_alt_rounded,
              color: _amber,
              onTap: () async {
                final picked = await ErrandLocationPickerSheet.pick(context,
                    title: 'Select Extra Stop'.tr, initial: _stop, accentColor: _amber);
                if (picked != null) {
                  setState(() => _stop = picked);
                  _recalculateQuote();
                }
              },
            ),
          ],
        ])),
        const SizedBox(height: 12),
        _cardWrap(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _stopHeader(const Color(0xFFDC2626), Icons.flag_rounded,
              _isTailorLeg(ErrandTailorChoice.legDropoff) ? 'Drop-off · your tailor' : 'Delivery'),
          const SizedBox(height: 8),
          ErrandLocationTile(
            label: _isTailorLeg(ErrandTailorChoice.legDropoff) ? 'Drop-off · your tailor' : 'Delivery location *',
            hint: 'Tap to pick on the map',
            value: _dropoff?.address,
            icon: Icons.flag_rounded,
            color: const Color(0xFFDC2626),
            onTap: () async {
              if (_isTailorLeg(ErrandTailorChoice.legDropoff)) return _tailorLegLocked();
              final picked = await ErrandLocationPickerSheet.pick(context,
                  title: 'Select Delivery Location'.tr, initial: _dropoff, accentColor: const Color(0xFFDC2626));
              if (picked != null) {
                setState(() => _dropoff = picked);
                _recalculateQuote();
              }
            },
          ),
          const SizedBox(height: 8),
          _contactRow(_dropoffNameCtrl, _dropoffPhoneCtrl, 'Receiver contact'),
          const SizedBox(height: 10),
          TextField(
            controller: _locationNotesCtrl,
            maxLines: 2,
            maxLength: 200,
            style: TextStyle(color: _text),
            decoration: _fieldDec('Gate number, floor, landmark…', Icons.signpost_outlined)
                .copyWith(labelText: 'Location instructions'.tr),
          ),
        ])),
        if (_pickup != null && _dropoff != null) ...[
          const SizedBox(height: 12),
          ErrandMiniRoutePreview(
            pickup: _pickup!,
            stop: _hasExtraStop ? _stop : null,
            dropoff: _dropoff!,
            routePoints: _quote?.routePoints ?? const [],
          ),
        ],
      ],
    );
  }

  Widget _stopHeader(Color c, IconData icon, String label) => Row(children: [
        Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(color: errandTint(c, light: 0.82), borderRadius: BorderRadius.circular(9)),
          child: Icon(icon, size: 16, color: c),
        ),
        const SizedBox(width: 10),
        Flexible(
            child: Text(label.trd, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: _text))),
      ]);

  Widget _contactRow(TextEditingController name, TextEditingController phone, String label) => Row(children: [
        Expanded(
          child: TextField(
            controller: name,
            textCapitalization: TextCapitalization.words,
            style: TextStyle(color: _text),
            decoration: _fieldDec('Optional', Icons.person_outline_rounded).copyWith(labelText: '$label name'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: TextField(
            controller: phone,
            keyboardType: TextInputType.phone,
            style: TextStyle(color: _text),
            decoration: _fieldDec('Optional', Icons.call_outlined).copyWith(labelText: 'Phone'.tr),
          ),
        ),
      ]);

  // ── Step 4: Schedule ─────────────────────────────────────────────────────
  Widget _scheduleStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('When should the rider go?'),
        const SizedBox(height: 4),
        Text('Choose now, or pick a time up to 14 days ahead.'.tr, style: TextStyle(color: _sub, fontSize: 12.5)),
        const SizedBox(height: 14),
        _timeOption(
          selected: !_isScheduled,
          color: _amber,
          icon: Icons.bolt_rounded,
          title: 'As soon as possible',
          subtitle: 'A rider is assigned right after you confirm.',
          onTap: () => setState(() => _isScheduled = false),
        ),
        const SizedBox(height: 10),
        _timeOption(
          selected: _isScheduled,
          color: const Color(0xFF2563EB),
          icon: Icons.event_rounded,
          title: 'Schedule for later',
          subtitle: 'Pick a date and time that suits you.',
          onTap: () async {
            setState(() => _isScheduled = true);
            await _pickScheduleDateTime();
          },
        ),
        if (_isScheduled) ...[
          const SizedBox(height: 12),
          Material(
            color: errandTint(kErrandGreen, light: 0.9),
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: _pickScheduleDateTime,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  const Icon(Icons.schedule_rounded, color: kErrandGreen),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Scheduled for'.tr, style: TextStyle(fontSize: 11, color: _sub)),
                      Text(DateFormat('EEE, dd MMM · hh:mm a').format(_scheduledDateTime),
                          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: kErrandGreen)),
                    ]),
                  ),
                  Text('Change'.tr, style: const TextStyle(color: kErrandGreen, fontWeight: FontWeight.w800)),
                ]),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: errandTint(_urgent ? _pink : kErrandGreen, light: 0.9),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(children: [
            Icon(_urgent ? Icons.local_fire_department_rounded : Icons.timer_outlined,
                color: _urgent ? _pink : kErrandGreen),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                (_urgent
                        ? 'Priority: Urgent. The rider is asked to start right away.'
                        : 'Priority: Normal. Change it on the Details step.')
                    .tr,
                style: TextStyle(fontSize: 12.5, color: _text, fontWeight: FontWeight.w600),
              ),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _timeOption({
    required bool selected,
    required Color color,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? errandTint(kErrandGreen, light: 0.9) : _card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? kErrandGreen : _line, width: selected ? 1.8 : 1),
          ),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(13)),
              child: Icon(icon, color: Colors.white),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title.trd, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: _text)),
                const SizedBox(height: 2),
                Text(subtitle.trd, style: TextStyle(fontSize: 11.5, color: _sub)),
              ]),
            ),
            selected
                ? const Icon(Icons.check_circle_rounded, color: kErrandGreen)
                : Icon(Icons.circle_outlined, color: _line),
          ]),
        ),
      ),
    );
  }

  // ── Step 5: Review ───────────────────────────────────────────────────────
  Widget _reviewStep() {
    final service = _service;
    final st = _style;
    final budget = double.tryParse(_budgetCtrl.text.trim()) ?? 0;
    return Obx(() => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: errandTint(st.color, light: 0.88),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(color: st.color, borderRadius: BorderRadius.circular(14)),
                  child: Icon(service.icon, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(st.shortTitle.trd,
                        style: TextStyle(fontSize: 11.5, color: _sub, fontWeight: FontWeight.w600)),
                    Text(_titleCtrl.text.trim(),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15.5, color: _text, fontWeight: FontWeight.w900)),
                  ]),
                ),
                if (_urgent)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: _pink, borderRadius: BorderRadius.circular(12)),
                    child: Text('Urgent'.tr,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                  ),
              ]),
            ),
            const SizedBox(height: 14),
            _reviewSection('Request', _stepDetails, [
              _reviewRow(Icons.description_outlined, 'What the rider will do', _descCtrl.text.trim()),
              if (_items.isNotEmpty)
                _reviewRow(Icons.list_alt_rounded, 'Items', _items.map((i) => '• $i').join('\n')),
              if (_isShoppingLike && budget > 0)
                _reviewRow(Icons.account_balance_wallet_outlined, 'Shopping budget',
                    'Up to PKR ${budget.toStringAsFixed(0)} for items (paid on receipt)'),
              if (_instructionsCtrl.text.trim().isNotEmpty)
                _reviewRow(Icons.note_alt_outlined, 'Instructions', _instructionsCtrl.text.trim()),
            ]),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 12),
              _reviewSection('${_photos.length} reference picture(s)', _stepDetails, [
                const SizedBox(height: 4),
                SizedBox(
                  height: 64,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _photos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, i) => ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(_photos[i].bytes, width: 64, height: 64, fit: BoxFit.cover),
                    ),
                  ),
                ),
              ]),
            ],
            const SizedBox(height: 12),
            _reviewSection('Route', _stepLocation, [
              _reviewRow(Icons.radio_button_checked_rounded, 'Pickup',
                  _withContact(_pickup?.address, _pickupNameCtrl, _pickupPhoneCtrl),
                  color: kErrandGreen),
              if (_hasExtraStop && _stop != null)
                _reviewRow(Icons.add_location_alt_rounded, 'Extra stop', _stop!.address, color: _amber),
              _reviewRow(Icons.flag_rounded, 'Delivery',
                  _withContact(_dropoff?.address, _dropoffNameCtrl, _dropoffPhoneCtrl),
                  color: const Color(0xFFDC2626)),
              if (_locationNotesCtrl.text.trim().isNotEmpty)
                _reviewRow(Icons.signpost_outlined, 'Location instructions', _locationNotesCtrl.text.trim()),
            ]),
            const SizedBox(height: 12),
            _reviewSection('Time', _stepSchedule, [
              _reviewRow(Icons.schedule_rounded, _isScheduled ? 'Scheduled' : 'As soon as possible',
                  _isScheduled ? DateFormat('EEE, dd MMM · hh:mm a').format(_scheduledDateTime) : ''),
            ]),
            const SizedBox(height: 12),
            ErrandFareSummaryCard(quoting: _quoting, quote: _quote),
            const SizedBox(height: 12),
            _note(Icons.info_outline_rounded,
                'After you confirm, you will see nearby available riders and can choose one, or let us pick the best rider for you.'),
          ],
        ));
  }

  Widget _reviewSection(String title, int editStep, List<Widget> rows) => _cardWrap(Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(
              child: Text(title.trd, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14, color: _text)),
            ),
            TextButton(
              onPressed: () => setState(() => _step = editStep),
              style: TextButton.styleFrom(
                foregroundColor: kErrandGreen,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text('Edit'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
          ...rows,
        ],
      ));

  String _withContact(String? address, TextEditingController name, TextEditingController phone) {
    final c = [name.text.trim(), phone.text.trim()].where((s) => s.isNotEmpty).join(' · ');
    return [address ?? '—', if (c.isNotEmpty) c].join('\n');
  }

  Widget _reviewRow(IconData icon, String title, String value, {Color color = kErrandGreen}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 30,
            height: 30,
            decoration:
                BoxDecoration(color: errandTint(color, light: 0.85), borderRadius: BorderRadius.circular(9)),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title.trd, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: _text)),
              if (value.isNotEmpty) Text(value, style: TextStyle(fontSize: 12.5, color: _sub, height: 1.35)),
            ]),
          ),
        ]),
      );

  // ── Shared bits ──────────────────────────────────────────────────────────
  Widget _note(IconData icon, String text) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ThemeColors.note,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _amber.withValues(alpha: 0.25)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 18, color: ThemeColors.dark ? const Color(0xFFFBBF24) : const Color(0xFF92400E)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text.trd,
                style: TextStyle(
                    fontSize: 12,
                    color: ThemeColors.dark ? const Color(0xFFFDE68A) : const Color(0xFF92400E))),
          ),
        ]),
      );

  Widget _cardWrap(Widget child, {EdgeInsetsGeometry padding = const EdgeInsets.all(14)}) => Container(
        width: double.infinity,
        padding: padding,
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 12, offset: const Offset(0, 4))
          ],
        ),
        child: child,
      );

  Widget _sectionTitle(String t) =>
      Text(t.trd, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: _text));

  Widget _fieldLabel(String t) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(t.trd, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: kErrandGreen)),
      );

  InputDecoration _fieldDec(String hint, IconData? icon) => InputDecoration(
        hintText: hint.trd,
        hintStyle: TextStyle(fontSize: 12.5, color: _sub.withValues(alpha: 0.8)),
        prefixIcon: icon == null ? null : Icon(icon, color: kErrandGreen, size: 20),
        filled: true,
        fillColor: _field,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: kErrandGreen, width: 1.5)),
      );
}
