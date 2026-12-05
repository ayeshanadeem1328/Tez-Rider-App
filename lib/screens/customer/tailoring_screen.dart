import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../theme/theme_colors.dart';
import 'package:image_picker/image_picker.dart';
import '../../controllers/tailoring_controller.dart';
import '../../models/tailor_model.dart';

class TailoringScreen extends StatefulWidget {
  const TailoringScreen({super.key});

  @override
  State<TailoringScreen> createState() => _TailoringScreenState();
}

class _TailoringScreenState extends State<TailoringScreen> {
  final TailoringController _tailorCtrl = Get.put(TailoringController());
  final ImagePicker _picker = ImagePicker();

  final _instructionsCtrl = TextEditingController();
  final _customStyleCtrl = TextEditingController();
  final _lengthCtrl = TextEditingController();
  final _shoulderCtrl = TextEditingController();
  final _chestCtrl = TextEditingController();
  final _waistCtrl = TextEditingController();
  final _trouserCtrl = TextEditingController();

  Uint8List? _imageBytes;
  String? _imageName;
  String? _imageExt;
  bool _uploadingImage = false;

  int _selectedShopIndex = 0;
  String _selectedAudience = 'Men';
  int _selectedServiceIndex = 0;
  String _fulfillmentType = 'pickup';
  DateTime _preferredDate = DateTime.now().add(const Duration(days: 1));
  String _preferredSlot = '11:00:00';

  static const _green = Color(0xFF1B5E20);
  static const _amber = Color(0xFFD97706);

  @override
  void initState() {
    super.initState();
    _tailorCtrl.loadNearbyShops();
    _tailorCtrl.loadMyRequests();
  }

  @override
  void dispose() {
    _instructionsCtrl.dispose();
    _customStyleCtrl.dispose();
    _lengthCtrl.dispose();
    _shoulderCtrl.dispose();
    _chestCtrl.dispose();
    _waistCtrl.dispose();
    _trouserCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickReferenceImage(ImageSource source) async {
    try {
      final XFile? file = await _picker.pickImage(
        source: source,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;

      final rawName = file.name;
      final ext = rawName.contains('.')
          ? rawName.split('.').last.toLowerCase()
          : 'jpg';

      setState(() {
        _imageBytes = bytes;
        _imageName = rawName;
        _imageExt = ext;
      });

      Get.snackbar(
        'Reference Photo Attached'.tr,
        source == ImageSource.camera
            ? 'Photo captured from camera.'
            : 'Photo chosen from gallery.',
        backgroundColor: const Color(0xFF10B981),
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        borderRadius: 14,
      );
    } catch (e) {
      Get.snackbar(
        'Photo Picker'.tr,
        source == ImageSource.camera
            ? 'Camera unavailable on this device/browser — try Choose from Gallery instead.'
            : 'Could not open image picker: $e',
        backgroundColor: _amber,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  void _showImageSourcePicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 28),
        decoration: BoxDecoration(
          color: ThemeColors.card,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Add Reference Photo'.tr,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'Take a live picture of your cloth/design or pick one from gallery.'.tr,
              style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.camera_alt_rounded, color: _green),
              ),
              title: Text('Take Photo (Camera)'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Capture cloth or design reference now'.tr),
              onTap: () {
                Navigator.pop(ctx);
                _pickReferenceImage(ImageSource.camera);
              },
            ),
            const Divider(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.photo_library_rounded, color: Color(0xFF2563EB)),
              ),
              title: Text('Choose from Gallery'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text('Select design photo from your device'.tr),
              onTap: () {
                Navigator.pop(ctx);
                _pickReferenceImage(ImageSource.gallery);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final servicesForAudience = TailoringController.categorizedServices[_selectedAudience] ?? [];
    final chosenSvc = servicesForAudience.isNotEmpty && _selectedServiceIndex < servicesForAudience.length
        ? servicesForAudience[_selectedServiceIndex]
        : {'name': 'Customized'};
    final serviceName = (chosenSvc['name'] ?? 'Customized').toString();

    if (_instructionsCtrl.text.trim().isEmpty &&
        !(serviceName.toLowerCase().contains('custom') && _customStyleCtrl.text.trim().isNotEmpty)) {
      Get.snackbar(
        'Required'.tr,
        'Please provide stitching instructions.'.tr,
        backgroundColor: Colors.redAccent,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    final shops = _tailorCtrl.shops;
    final Map<String, dynamic>? shop =
        shops.isNotEmpty && _selectedShopIndex < shops.length
            ? shops[_selectedShopIndex]
            : null;

    if (shop != null && shop['accepting_orders'] == false) {
      Get.snackbar(
        'Shop Closed'.tr,
        'This tailor is currently on holiday / closed. Please choose another shop.'.tr,
        backgroundColor: _amber,
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }

    String? uploadedUrl;
    if (_imageBytes != null) {
      setState(() => _uploadingImage = true);
      uploadedUrl = await _tailorCtrl.uploadReferenceImageBytes(
        bytes: _imageBytes!,
        ext: _imageExt ?? 'jpg',
      );
      if (mounted) setState(() => _uploadingImage = false);
    }

    final measurements = {
      'length': _lengthCtrl.text.trim(),
      'shoulder': _shoulderCtrl.text.trim(),
      'chest': _chestCtrl.text.trim(),
      'waist': _waistCtrl.text.trim(),
      'trouser_length': _trouserCtrl.text.trim(),
    };

    final success = await _tailorCtrl.submitRequest(
      instructions: _instructionsCtrl.text.trim(),
      measurements: measurements,
      audienceCategory: _selectedAudience,
      serviceName: serviceName,
      customStyleNote: _customStyleCtrl.text.trim(),
      selectedShop: shop,
      bookingDate: _preferredDate,
      bookingTime: _preferredSlot,
      referenceImageUrl: uploadedUrl,
      localImageName: _imageName,
      fulfillmentType: _fulfillmentType,
    );

    if (success) {
      _instructionsCtrl.clear();
      _customStyleCtrl.clear();
      setState(() {
        _imageBytes = null;
        _imageName = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final audienceCategories = TailoringController.categorizedServices.keys.toList();
    final servicesForAudience =
        TailoringController.categorizedServices[_selectedAudience] ?? [];
    if (_selectedServiceIndex >= servicesForAudience.length) {
      _selectedServiceIndex = 0;
    }
    final activeService = servicesForAudience.isNotEmpty
        ? servicesForAudience[_selectedServiceIndex]
        : null;
    final isCustomizedSelected = _selectedAudience == 'Customized' ||
        ((activeService?['name'] ?? '').toString().toLowerCase().contains('custom'));

    return Scaffold(
      backgroundColor: ThemeColors.bg,
      appBar: AppBar(
        backgroundColor: _green,
        title: Text(
          'Home Tailoring'.tr,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
          onPressed: () => Get.back(),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh shops'.tr,
            icon: const Icon(Icons.refresh_rounded, color: Colors.white),
            onPressed: _tailorCtrl.loadNearbyShops,
          ),
        ],
        elevation: 0,
      ),
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
              decoration: const BoxDecoration(
                color: _green,
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
              ),
              child: Column(
                children: [
                  const Icon(Icons.checkroom_rounded, size: 52, color: Colors.white),
                  const SizedBox(height: 10),
                  Text(
                    'We Pick Up, Stitch, and Deliver!'.tr,
                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Pick a registered tailoring shop, choose Men / Women / Children / Customized stitching, attach a camera or gallery photo, and book pickup.'.tr,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12.5, height: 1.4),
                  ),
                ],
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: ThemeColors.note,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: _amber.withValues(alpha: 0.35)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('🌙', style: TextStyle(fontSize: 22)),
                        SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Eid & Public Holiday Availability Notice'.tr,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 13,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                              SizedBox(height: 3),
                              Text(
                                'During Eid and public holidays, tailors experience high stitching demand. Shops in Busy mode display updated delivery timelines before booking.'.tr,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF78350F),
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  Obx(() {
                    final shops = _tailorCtrl.shops;
                    if (_tailorCtrl.isLoadingShops.value && shops.isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: CircularProgressIndicator(color: _green),
                        ),
                      );
                    }
                    if (_selectedShopIndex >= shops.length) _selectedShopIndex = 0;

                    if (shops.isEmpty) {
                      return Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: ThemeColors.card,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: ThemeColors.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: _green.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.storefront_rounded, color: _green),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'No tailoring shops listed yet'.tr,
                                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    'Shops appear here once a vendor sets their store category to Tailoring in Store Settings. You can still submit a request for the nearest available tailor.'.tr,
                                    style: TextStyle(color: Colors.grey.shade600, fontSize: 11.5, height: 1.35),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    final selectedShop = shops[_selectedShopIndex];
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              'Tailoring Shops (${shops.length})',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                            ),
                            const Spacer(),
                            Text(
                              'Registered tailors'.tr,
                              style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          height: 136,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: shops.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 12),
                            itemBuilder: (_, idx) {
                              final shop = shops[idx];
                              final sel = idx == _selectedShopIndex;
                              final busy = _tailorCtrl.isShopBusy(shop);
                              final statusTxt = _tailorCtrl.shopStatusLabel(shop);
                              final badgeColor = shop['accepting_orders'] == false
                                  ? Colors.redAccent
                                  : busy
                                      ? _amber
                                      : const Color(0xFF10B981);

                              return GestureDetector(
                                onTap: () => setState(() => _selectedShopIndex = idx),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 200),
                                  width: 245,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: ThemeColors.card,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: sel ? _green : ThemeColors.border,
                                      width: sel ? 2 : 1,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: (sel ? _green : Colors.black).withValues(alpha: 0.06),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              (shop['shop_name'] ?? 'Tailor Shop').toString(),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14,
                                              ),
                                            ),
                                          ),
                                          if (sel)
                                            const Icon(Icons.check_circle_rounded, color: _green, size: 18),
                                        ],
                                      ),
                                      Text(
                                        '📍 ${shop['city'] ?? 'Lahore'}  •  ⭐ ${shop['rating'] ?? '4.8'}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                                      ),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: badgeColor.withValues(alpha: 0.12),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          statusTxt,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: badgeColor,
                                            fontWeight: FontWeight.w700,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '⏱ Avg ${shop['avg_days'] ?? 4} days',
                                        style: TextStyle(color: Colors.grey.shade700, fontSize: 11),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        if (_tailorCtrl.isShopBusy(selectedShop)) ...[
                          const SizedBox(height: 12),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _amber.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: _amber.withValues(alpha: 0.35)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.event_busy_rounded, color: _amber, size: 20),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    '${selectedShop['shop_name']}: ${_tailorCtrl.shopStatusLabel(selectedShop)}. Expect extended delivery dates.',
                                    style: const TextStyle(
                                      color: Color(0xFF92400E),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    );
                  }),

                  const SizedBox(height: 22),

                  Text(
                    'Stitching Category'.tr,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: audienceCategories.map((cat) {
                      final sel = cat == _selectedAudience;
                      final icon = cat == 'Men'
                          ? '👔'
                          : cat == 'Women'
                              ? '👗'
                              : cat == 'Children'
                                  ? '🧒'
                                  : '✨';
                      return ChoiceChip(
                        label: Text('$icon $cat'),
                        selected: sel,
                        selectedColor: _green,
                        labelStyle: TextStyle(
                          color: sel ? Colors.white : ThemeColors.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                        onSelected: (_) => setState(() {
                          _selectedAudience = cat;
                          _selectedServiceIndex = 0;
                        }),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 16),

                  Text(
                    'Select Stitching Service ($_selectedAudience)',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: List.generate(servicesForAudience.length, (i) {
                      final svc = servicesForAudience[i];
                      final sel = i == _selectedServiceIndex;
                      final name = (svc['name'] ?? '').toString();
                      final price = (svc['base_price'] as num?)?.toInt() ?? 0;
                      final label = price > 0 ? '$name • PKR $price' : name;
                      return ChoiceChip(
                        label: Text(label),
                        selected: sel,
                        selectedColor: _green,
                        labelStyle: TextStyle(
                          color: sel ? Colors.white : ThemeColors.text,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                        onSelected: (_) => setState(() => _selectedServiceIndex = i),
                      );
                    }),
                  ),

                  if (isCustomizedSelected) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _customStyleCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: 'Custom Style / Outfit Details'.tr,
                        hintText: 'E.g. Bridal lehenga alteration, waistcoat with custom buttons, special embroidery...'.tr,
                        filled: true,
                        fillColor: ThemeColors.card,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],

                  const SizedBox(height: 20),

                  Text(
                    'Pickup & Schedule'.tr,
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text('🛵 Rider Pickup & Delivery'.tr)),
                          selected: _fulfillmentType == 'pickup',
                          selectedColor: _green,
                          labelStyle: TextStyle(
                            color: _fulfillmentType == 'pickup' ? Colors.white : ThemeColors.text,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                          onSelected: (_) => setState(() => _fulfillmentType = 'pickup'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ChoiceChip(
                          label: Center(child: Text('🏬 Self Drop-off'.tr)),
                          selected: _fulfillmentType == 'dropoff',
                          selectedColor: _green,
                          labelStyle: TextStyle(
                            color: _fulfillmentType == 'dropoff' ? Colors.white : ThemeColors.text,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                          onSelected: (_) => setState(() => _fulfillmentType = 'dropoff'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _preferredDate,
                              firstDate: DateTime.now(),
                              lastDate: DateTime.now().add(const Duration(days: 60)),
                            );
                            if (picked != null) setState(() => _preferredDate = picked);
                          },
                          icon: const Icon(Icons.calendar_today_rounded, size: 16, color: _green),
                          label: Text(
                            'Date: ${_preferredDate.day}/${_preferredDate.month}/${_preferredDate.year}',
                            style: const TextStyle(color: _green, fontWeight: FontWeight.w700, fontSize: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _preferredSlot,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: ThemeColors.card,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            border: const OutlineInputBorder(borderSide: BorderSide.none),
                          ),
                          items: [
                            DropdownMenuItem(value: '11:00:00', child: Text('11:00 AM'.tr, style: TextStyle(fontSize: 12))),
                            DropdownMenuItem(value: '15:00:00', child: Text('03:00 PM'.tr, style: TextStyle(fontSize: 12))),
                            DropdownMenuItem(value: '19:00:00', child: Text('07:00 PM'.tr, style: TextStyle(fontSize: 12))),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _preferredSlot = v);
                          },
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 20),

                  Text(
                    'Stitching Instructions'.tr,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _instructionsCtrl,
                    maxLines: 3,
                    decoration: InputDecoration(
                      hintText: 'E.g. Neckline style, sleeve length, lace/piping details...'.tr,
                      filled: true,
                      fillColor: ThemeColors.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  Row(
                    children: [
                      Text(
                        'Reference Image (Camera or Gallery)'.tr,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                      ),
                      const Spacer(),
                      if (_imageBytes != null)
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _imageBytes = null;
                            _imageName = null;
                          }),
                          icon: const Icon(Icons.delete_outline, size: 16, color: Colors.redAccent),
                          label: Text('Remove'.tr, style: TextStyle(color: Colors.redAccent, fontSize: 12)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _showImageSourcePicker,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: ThemeColors.card,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: _imageBytes != null
                              ? const Color(0xFF10B981)
                              : Colors.grey.shade300,
                        ),
                      ),
                      child: _imageBytes != null
                          ? Column(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: Image.memory(
                                    _imageBytes!,
                                    height: 170,
                                    width: double.infinity,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    const Icon(Icons.check_circle_rounded, color: Color(0xFF10B981), size: 18),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        _imageName ?? 'Reference photo ready',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFF10B981),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: _showImageSourcePicker,
                                      child: Text('Change Photo'.tr),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                const Icon(Icons.add_a_photo_rounded, size: 36, color: _green),
                                const SizedBox(height: 8),
                                Text(
                                  'Tap to Take Photo or Choose from Gallery'.tr,
                                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Show your unstitched fabric or sample dress design'.tr,
                                  style: TextStyle(color: Colors.grey.shade600, fontSize: 11),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () => _pickReferenceImage(ImageSource.camera),
                                        icon: const Icon(Icons.camera_alt_rounded, size: 17, color: _green),
                                        label: Text('Camera'.tr, style: TextStyle(color: _green, fontWeight: FontWeight.w700)),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: OutlinedButton.icon(
                                        onPressed: () => _pickReferenceImage(ImageSource.gallery),
                                        icon: const Icon(Icons.photo_library_rounded, size: 17, color: Color(0xFF2563EB)),
                                        label: Text('Gallery'.tr, style: TextStyle(color: Color(0xFF2563EB), fontWeight: FontWeight.w700)),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  Text(
                    'Measurements (Optional)'.tr,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Leave blank if you are sending a sample stitched suit with the rider.'.tr,
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _measurementField('Length (in)', _lengthCtrl)),
                      const SizedBox(width: 10),
                      Expanded(child: _measurementField('Shoulder (in)', _shoulderCtrl)),
                      const SizedBox(width: 10),
                      Expanded(child: _measurementField('Chest (in)', _chestCtrl)),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(child: _measurementField('Waist (in)', _waistCtrl)),
                      const SizedBox(width: 10),
                      Expanded(child: _measurementField('Trouser Length (in)', _trouserCtrl)),
                    ],
                  ),

                  const SizedBox(height: 26),

                  Obx(
                    () => SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: ElevatedButton(
                        onPressed: (_tailorCtrl.isSubmitting.value || _uploadingImage)
                            ? null
                            : _submit,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _green,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        ),
                        child: (_tailorCtrl.isSubmitting.value || _uploadingImage)
                            ? const CircularProgressIndicator(color: Colors.white)
                            : Text(
                                _fulfillmentType == 'pickup'
                                    ? 'Book Tailor & Request Cloth Pickup'
                                    : 'Confirm Tailor Booking',
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                              ),
                      ),
                    ),
                  ),

                  Obx(() {
                    if (_tailorCtrl.myRequests.isEmpty) return const SizedBox.shrink();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 26),
                        Text(
                          'My Tailoring Bookings'.tr,
                          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        const SizedBox(height: 10),
                        ..._tailorCtrl.myRequests.take(5).map((r) {
                          final rawStatus = (r['status'] ?? 'awaiting_tailor').toString().toLowerCase();
                          final pretty = kTailorStatusText[rawStatus]?.first ?? rawStatus.replaceAll('_', ' ');
                          return Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: ThemeColors.card,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: ThemeColors.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      'Request #${r['id'] ?? ''}',
                                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                                    ),
                                    const Spacer(),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: _green.withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Text(
                                        pretty,
                                        style: const TextStyle(
                                          color: _green,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if ((r['instructions'] ?? '').toString().isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    r['instructions'].toString(),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                                  ),
                                ],
                              ],
                            ),
                          );
                        }),
                      ],
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _measurementField(String label, TextEditingController controller) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 11.5),
        filled: true,
        fillColor: ThemeColors.card,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
