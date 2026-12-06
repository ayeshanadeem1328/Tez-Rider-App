import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../controllers/tailoring_controller.dart';
import '../../controllers/vendor_controller.dart';
import '../../theme/app_theme.dart';
import '../engaging_ui.dart';

class VendorTailorBusyCard extends StatelessWidget {
  final String storeName;
  final VendorController vendorCtrl;

  const VendorTailorBusyCard({super.key, required this.storeName, required this.vendorCtrl});

  SupabaseClient get _supabase => Supabase.instance.client;
  String get _storeName => storeName;

  @override
  Widget build(BuildContext context) {
    return PortalSurfaceCard(
      padding: const EdgeInsets.all(14),
      radius: 18,
      child: Row(
        children: [
          const EngagingIconBadge(icon: Icons.event_busy_rounded, color: AppColors.warning, size: 40, iconSize: 20),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Eid / Holiday Busy Mode'.tr,
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: AppColors.textPrimary),
                ),
                SizedBox(height: 2),
                Text(
                  'Mark busy during Eid rush or holidays so customers see updated delivery dates.'.tr,
                  style: TextStyle(fontSize: 11, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: () => _openTailorBusySheet(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.catTailoring,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              // The app theme gives buttons full width; inside this Row that
              // left no room for the text, so keep this one compact.
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 0,
            ),
            child: Text('Configure'.tr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  Future<void> _openTailorBusySheet(BuildContext context) async {
    const store = FlutterSecureStorage();
    final vid = vendorCtrl.currentVendorId.value;
    final key = '${TailoringController.localTailorSettingsKeyPrefix}$vid';
    bool accepting = true;
    String busyReason = '';
    DateTime? busyUntil;
    int avgDays = 4;

    try {
      final raw = await store.read(key: key);
      if (raw != null && raw.isNotEmpty) {
        final decoded = Map<String, dynamic>.from(jsonDecode(raw) as Map);
        accepting = decoded['accepting_orders'] != false;
        busyReason = (decoded['busy_reason'] ?? '').toString();
        avgDays = (decoded['avg_days'] as num?)?.toInt() ?? 4;
        if (decoded['busy_until'] != null) {
          busyUntil = DateTime.tryParse(decoded['busy_until'].toString());
        }
      }
    } catch (_) {}

    // The server copy is what customers see, so it wins over the phone copy.
    if (vid != null) {
      try {
        final row = await _supabase
            .from('tailoring_vendor_profiles')
            .select('is_active, busy_until, busy_reason, avg_days')
            .eq('vendor_id', vid)
            .maybeSingle();
        if (row != null) {
          accepting = row['is_active'] != false;
          busyReason = (row['busy_reason'] ?? busyReason).toString();
          avgDays = (row['avg_days'] as num?)?.toInt() ?? avgDays;
          busyUntil = row['busy_until'] == null ? null : DateTime.tryParse(row['busy_until'].toString());
        }
      } catch (_) {}
    }

    if (!context.mounted) return;
    final reasonCtrl = TextEditingController(text: busyReason);

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 14, 22, 26),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2)),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Tailoring Shop Availability & Eid / Holiday Rush'.tr,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Accepting Stitching Orders'.tr,
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: Text(accepting ? 'Customers can place bookings' : 'Marked as Holiday Closed'),
                  value: accepting,
                  activeTrackColor: AppColors.primary,
                  onChanged: (v) => setS(() => accepting = v),
                ),
                const SizedBox(height: 8),
                Text('Quick Holiday / Rush Presets'.tr, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ActionChip(
                      label: Text('Eid-ul-Fitr Rush'.tr, style: TextStyle(fontSize: 11)),
                      onPressed: () => setS(() {
                        reasonCtrl.text = 'Eid-ul-Fitr / Festive Rush';
                        busyUntil ??= DateTime.now().add(const Duration(days: 7));
                        avgDays = 7;
                      }),
                    ),
                    ActionChip(
                      label: Text('Eid-ul-Adha Holidays'.tr, style: TextStyle(fontSize: 11)),
                      onPressed: () => setS(() {
                        reasonCtrl.text = 'Eid-ul-Adha Holidays';
                        busyUntil ??= DateTime.now().add(const Duration(days: 5));
                        avgDays = 6;
                      }),
                    ),
                    ActionChip(
                      label: Text('Clear Busy'.tr, style: TextStyle(fontSize: 11)),
                      onPressed: () => setS(() {
                        reasonCtrl.clear();
                        busyUntil = null;
                        avgDays = 4;
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reasonCtrl,
                  decoration: InputDecoration(
                    labelText: 'Busy / Holiday Reason (Optional)'.tr,
                    hintText: 'e.g. Eid-ul-Fitr Rush — extra 3 days'.tr,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final p = await showDatePicker(
                            context: ctx,
                            initialDate: busyUntil ?? DateTime.now().add(const Duration(days: 5)),
                            firstDate: DateTime.now(),
                            lastDate: DateTime.now().add(const Duration(days: 60)),
                          );
                          if (p != null) setS(() => busyUntil = p);
                        },
                        icon: const Icon(Icons.date_range_rounded, size: 16),
                        label: Text(
                          busyUntil == null
                              ? 'Set Busy Until Date'
                              : 'Busy until ${busyUntil!.day}/${busyUntil!.month}/${busyUntil!.year}',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    DropdownButton<int>(
                      value: avgDays,
                      items: const [
                        2,
                        3,
                        4,
                        5,
                        6,
                        7,
                        10,
                      ].map((d) => DropdownMenuItem(value: d, child: Text('$d days'))).toList(),
                      onChanged: (v) {
                        if (v != null) setS(() => avgDays = v);
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: () async {
                      final busyStr = busyUntil == null
                          ? null
                          : '${busyUntil!.year}-${busyUntil!.month.toString().padLeft(2, '0')}-${busyUntil!.day.toString().padLeft(2, '0')}';
                      await store.write(
                        key: key,
                        value: jsonEncode({
                          'accepting_orders': accepting,
                          'busy_reason': reasonCtrl.text.trim(),
                          'busy_until': busyStr,
                          'avg_days': avgDays,
                        }),
                      );
                      if (vid != null) {
                        final base = {
                          'vendor_id': vid,
                          'shop_name': _storeName,
                          'is_active': accepting,
                        };
                        try {
                          // Busy range is kept on the server so customers see it
                          // and bookings are refused until busy_until.
                          await _supabase.from('tailoring_vendor_profiles').upsert({
                            ...base,
                            'busy_until': busyStr,
                            'busy_reason': reasonCtrl.text.trim().isEmpty ? null : reasonCtrl.text.trim(),
                            'avg_days': avgDays,
                          }, onConflict: 'vendor_id');
                        } catch (_) {
                          // Busy columns not migrated yet: keep the old behaviour.
                          try {
                            await _supabase.from('tailoring_vendor_profiles').upsert({
                              ...base,
                              'holiday_dates': busyStr != null ? [busyStr] : [],
                            }, onConflict: 'vendor_id');
                          } catch (_) {}
                        }
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      Get.snackbar(
                        'Saved'.tr,
                        'Tailoring holiday / busy status updated.'.tr,
                        backgroundColor: AppColors.success,
                        colorText: Colors.white,
                        snackPosition: SnackPosition.BOTTOM,
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    child: Text('Save Availability'.tr, style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
