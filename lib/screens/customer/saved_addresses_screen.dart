import '../../controllers/vendor_info_controller.dart';
import '../../widgets/errand_location_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:get/get.dart';
import '../../core/dynamic_translator.dart';

const _kPurple  = Color(0xFF1B5E20);
const _kBg      = Color(0xFFF8F7FF);
const _kCard    = Color(0xFFFFFFFF);
const _kText    = Color(0xFF1A1340);
const _kTextSub = Color(0xFF6B6B8A);
const _kPink    = Color(0xFFEC4899);

class SavedAddressesScreen extends StatefulWidget {
  const SavedAddressesScreen({super.key});

  @override
  State<SavedAddressesScreen> createState() => _SavedAddressesScreenState();
}

class _SavedAddressesScreenState extends State<SavedAddressesScreen> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _addresses = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadAddresses();
  }

  Future<void> _loadAddresses() async {
    setState(() => _loading = true);
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) return;
      final userRecord = await _supabase.from('users').select('id').eq('email', user.email!).maybeSingle();
      if (userRecord == null) return;
      _userId = userRecord['id'];
      final data = await _supabase
          .from('addresses')
          .select()
          .eq('user_id', userRecord['id'])
          .order('created_at', ascending: false) as List;
      final list = data.cast<Map<String, dynamic>>();
      list.sort((a, b) => (b['is_default'] == true ? 1 : 0).compareTo(a['is_default'] == true ? 1 : 0));
      setState(() => _addresses = list);
    } catch (_) {}
    finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  dynamic _userId;

  Future<void> _setDefault(Map<String, dynamic> addr) async {
    if (_userId == null) return;
    try {
      await _supabase.from('addresses').update({'is_default': false}).eq('user_id', _userId).eq('is_default', true);
      await _supabase.from('addresses').update({'is_default': true}).eq('id', addr['id']);
      await _loadAddresses();
      if (Get.isRegistered<VendorInfoController>()) Get.find<VendorInfoController>().loadDeliveryPoint();
      Get.snackbar('Default address'.tr, '"${addr['label'] ?? 'Address'}" is now your default delivery address.',
          backgroundColor: _kPurple, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
    } catch (_) {
      Get.snackbar('Not updated'.tr, 'Could not set the default address. Please try again.'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
    }
  }

  Future<void> _deleteAddress(String id) async {
    try {
      await _supabase.from('addresses').delete().eq('id', id);
      _loadAddresses();
      if (Get.isRegistered<VendorInfoController>()) Get.find<VendorInfoController>().loadDeliveryPoint();
      Get.snackbar('Deleted'.tr, 'Address removed.'.tr,
          backgroundColor: _kPurple,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          borderRadius: 14);
    } catch (_) {
      Get.snackbar('Error'.tr, 'Could not delete address.'.tr,
          backgroundColor: _kPink,
          colorText: Colors.white,
          snackPosition: SnackPosition.BOTTOM,
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          borderRadius: 14);
    }
  }

  void _showAddEditSheet({Map<String, dynamic>? existing}) {
    final labelCtrl   = TextEditingController(text: existing?['label'] ?? '');
    final addressCtrl = TextEditingController(text: existing?['address'] ?? '');
    final formKey     = GlobalKey<FormState>();
    double? pickedLat = double.tryParse('${existing?['latitude'] ?? ''}');
    double? pickedLng = double.tryParse('${existing?['longitude'] ?? ''}');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(builder: (sheetCtx, setSheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Form(
            key: formKey,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 40, height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),
              Text(existing == null ? 'Add New Address' : 'Edit Address',
                  style: const TextStyle(
                      color: _kText, fontSize: 18, fontWeight: FontWeight.w900)),
              const SizedBox(height: 24),
              TextFormField(
                controller: labelCtrl,
                decoration: _inputDecoration('Label', 'e.g. Home, Work', Icons.label_outline),
                validator: (v) => (v == null || v.isEmpty) ? 'Enter a label' : null,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: addressCtrl,
                maxLines: 2,
                decoration: _inputDecoration('Full Address', 'Street, City', Icons.location_on_outlined),
                validator: (v) => (v == null || v.isEmpty) ? 'Enter an address'.trd : null,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await ErrandLocationPickerSheet.pick(
                      sheetCtx,
                      title: 'Pin this address on the map'.tr,
                      initial: (pickedLat != null && pickedLng != null)
                          ? PickedErrandLocation(address: addressCtrl.text.trim(), lat: pickedLat!, lng: pickedLng!)
                          : null,
                    );
                    if (picked == null) return;
                    setSheet(() {
                      pickedLat = picked.lat;
                      pickedLng = picked.lng;
                      if (addressCtrl.text.trim().isEmpty) addressCtrl.text = picked.address;
                    });
                  },
                  icon: Icon(pickedLat != null ? Icons.check_circle_rounded : Icons.map_outlined,
                      color: pickedLat != null ? Colors.green : _kPurple),
                  label: Text(
                    pickedLat != null ? 'Location pinned on map · change' : 'Pick on map (shows stores that deliver here)',
                    style: const TextStyle(color: _kPurple, fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    side: const BorderSide(color: _kPurple),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: () async {
                    if (!formKey.currentState!.validate()) return;
                    Navigator.pop(context);
                    try {
                      final user = _supabase.auth.currentUser!;
                      final userRecord = await _supabase.from('users').select('id').eq('email', user.email!).maybeSingle();
                      if (userRecord == null) return;
                      final base = <String, dynamic>{
                        'label':   labelCtrl.text.trim(),
                        'address': addressCtrl.text.trim(),
                      };
                      final coords = <String, dynamic>{
                        if (pickedLat != null && pickedLng != null) 'latitude': pickedLat,
                        if (pickedLat != null && pickedLng != null) 'longitude': pickedLng,
                      };
                      final isFirst = existing == null && _addresses.isEmpty;
                      Future<void> write(Map<String, dynamic> fields) async {
                        if (existing == null) {
                          await _supabase.from('addresses').insert({
                            'user_id': userRecord['id'],
                            ...fields,
                            if (isFirst) 'is_default': true,
                          });
                        } else {
                          await _supabase.from('addresses').update(fields).eq('id', existing['id']);
                        }
                      }
                      try {
                        await write({...base, ...coords});
                      } on PostgrestException catch (_) {
                        await write(base);
                      }
                      await _loadAddresses();
                      if (Get.isRegistered<VendorInfoController>()) {
                        Get.find<VendorInfoController>().loadDeliveryPoint();
                      }
                    } catch (_) {}
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _kPurple,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    elevation: 0,
                  ),
                  child: Text(existing == null ? 'Add Address' : 'Save Changes',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
                ),
              ),
            ]),
          ),
        ),
      )),
    );
  }

  InputDecoration _inputDecoration(String label, String hint, IconData icon) {
    return InputDecoration(
      labelText: label.trd,
      hintText: hint.trd,
      prefixIcon: Icon(icon, color: _kPurple, size: 20),
      filled: true,
      fillColor: const Color(0xFFF8F7FF),
      labelStyle: const TextStyle(color: _kTextSub),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: _kPurple.withValues(alpha: 0.15)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _kPurple, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kPurple,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('Saved Addresses'.tr,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_rounded, color: Colors.white, size: 26),
            onPressed: () => _showAddEditSheet(),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _kPurple, strokeWidth: 2))
          : _addresses.isEmpty
              ? _buildEmpty()
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  itemCount: _addresses.length,
                  itemBuilder: (_, i) => _buildAddressCard(_addresses[i]),
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddEditSheet(),
        backgroundColor: _kPurple,
        icon: const Icon(Icons.add_location_alt_rounded, color: Colors.white),
        label: Text('Add Address'.tr,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
      ),
    );
  }

  Widget _buildEmpty() {
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Text('📍', style: TextStyle(fontSize: 60)),
        const SizedBox(height: 20),
        Text('No saved addresses'.tr,
            style: TextStyle(color: _kText, fontSize: 20, fontWeight: FontWeight.w900)),
        const SizedBox(height: 8),
        Text('Add an address for faster checkout.'.tr,
            style: TextStyle(color: _kTextSub, fontSize: 14)),
        const SizedBox(height: 32),
        ElevatedButton.icon(
          onPressed: () => _showAddEditSheet(),
          icon: const Icon(Icons.add_location_alt_rounded),
          label: Text('Add Address'.tr),
          style: ElevatedButton.styleFrom(
            backgroundColor: _kPurple,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
        ),
      ]),
    );
  }

  Widget _buildAddressCard(Map<String, dynamic> addr) {
    final label   = addr['label'] ?? 'Address';
    final address = addr['address'] ?? '';
    final isHome  = label.toLowerCase() == 'home';
    final isWork  = label.toLowerCase() == 'work';
    final icon    = isHome ? '🏠' : isWork ? '🏢' : '📍';

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: _kCard,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(color: _kPurple.withValues(alpha: 0.08), blurRadius: 14, offset: const Offset(0, 4)),
        ],
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        leading: Container(
          width: 48, height: 48,
          decoration: BoxDecoration(
            color: _kPurple.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Center(child: Text(icon, style: const TextStyle(fontSize: 22))),
        ),
        title: Row(children: [
          Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: _kText, fontWeight: FontWeight.w800, fontSize: 15)),
          ),
          if (addr['is_default'] == true) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: _kPurple.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('Default'.tr,
                  style: TextStyle(color: _kPurple, fontSize: 11, fontWeight: FontWeight.w800)),
            ),
          ],
        ]),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(address,
              style: TextStyle(color: _kTextSub, fontSize: 12),
              maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (addr['is_default'] != true)
            IconButton(
              tooltip: 'Set as default'.tr,
              icon: Icon(Icons.star_border_rounded, color: _kPurple, size: 22),
              onPressed: () => _setDefault(addr),
            ),
          IconButton(
            tooltip: 'Edit address'.tr,
            icon: Icon(Icons.edit_outlined, color: _kPurple, size: 20),
            onPressed: () => _showAddEditSheet(existing: addr),
          ),
          IconButton(
            icon: Icon(Icons.delete_outline_rounded, color: _kPink, size: 20),
            onPressed: () {
              HapticFeedback.mediumImpact();
              showDialog(context: context, builder: (_) => AlertDialog(
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                title: Text('Delete Address?'.tr,
                    style: TextStyle(color: _kText, fontWeight: FontWeight.w800)),
                content: Text('Remove "$label" from your saved addresses?',
                    style: TextStyle(color: _kTextSub)),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context),
                      child: Text('Cancel'.tr, style: TextStyle(color: _kTextSub))),
                  TextButton(
                    onPressed: () { Navigator.pop(context); _deleteAddress(addr['id']); },
                    child: Text('Delete'.tr, style: TextStyle(color: _kPink, fontWeight: FontWeight.w800)),
                  ),
                ],
              ));
            },
          ),
        ]),
      ),
    );
  }
}