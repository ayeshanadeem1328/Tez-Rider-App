import 'package:flutter/foundation.dart' show kIsWeb, Uint8List;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../services/user_lookup.dart';
import '../../theme/app_theme.dart';
import '../../utils/image_compress.dart';
import '../../widgets/addon_image.dart';

class VendorAddonsScreen extends StatefulWidget {
  const VendorAddonsScreen({super.key});
  @override
  State<VendorAddonsScreen> createState() => _VendorAddonsScreenState();
}

class _VendorAddonsScreenState extends State<VendorAddonsScreen> with SingleTickerProviderStateMixin {
  final _db = Supabase.instance.client;
  late final TabController _tabs = TabController(length: 2, vsync: this);

  bool _loading = true;
  String? _error;
  dynamic _vendorId;
  List<Map<String, dynamic>> _groups = [];
  List<Map<String, dynamic>> _products = [];
  final Map<String, Set<String>> _groupProducts = {};
  final Map<String, Set<String>> _suggested = {};

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() => setState(() {}));
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  String _k(dynamic v) => '${v ?? ''}';
  dynamic _idOf(String k) => int.tryParse(k) ?? k;
  String _productName(String id) =>
      (_products.firstWhereOrNull((p) => _k(p['id']) == id)?['name'] ?? 'Item $id').toString();

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final email = _db.auth.currentUser?.email;
      if (email == null) throw 'You are not signed in.';
      final u = await UserLookup.byEmail(email, columns: 'id');
      if (u == null) throw 'Your account record was not found.';
      _vendorId = u['id'];

      final g = await _db
          .from('addon_groups')
          .select('*, addon_options(*)')
          .eq('vendor_id', _vendorId)
          .order('created_at');
      _groups = List<Map<String, dynamic>>.from(g);

      List p;
      try {
        p = await _db
            .from('products')
            .select('id, name, price')
            .eq('vendor_id', _vendorId)
            .or('is_deleted.is.null,is_deleted.eq.false')
            .order('name');
      } catch (_) {
        p = await _db.from('products').select('id, name, price').eq('vendor_id', _vendorId).order('name');
      }
      _products = List<Map<String, dynamic>>.from(p);

      _groupProducts.clear();
      _suggested.clear();
      final gIds = _groups.map<Object>((e) => e['id'] as Object).toList();
      if (gIds.isNotEmpty) {
        final links = await _db.from('product_addon_groups').select('product_id, group_id').inFilter('group_id', gIds);
        for (final l in links) {
          _groupProducts.putIfAbsent(_k(l['group_id']), () => {}).add(_k(l['product_id']));
        }
      }
      final pIds = _products.map<Object>((e) => e['id'] as Object).toList();
      if (pIds.isNotEmpty) {
        final sug = await _db
            .from('product_suggested_items')
            .select('product_id, suggested_product_id')
            .inFilter('product_id', pIds);
        for (final s in sug) {
          _suggested.putIfAbsent(_k(s['product_id']), () => {}).add(_k(s['suggested_product_id']));
        }
      }
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  void _toast(String m, {bool error = false}) => Get.snackbar(error ? 'Error' : 'Done', m,
      backgroundColor: error ? AppColors.error : AppColors.success,
      colorText: Colors.white,
      snackPosition: SnackPosition.BOTTOM,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 20));

  Future<bool> _confirm(String title, String msg) async {
    final r = await Get.dialog<bool>(AlertDialog(
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: Text('Cancel'.tr)),
        TextButton(
            onPressed: () => Get.back(result: true),
            child: Text('Delete'.tr, style: TextStyle(color: AppColors.error))),
      ],
    ));
    return r == true;
  }

  Future<void> _run(Future<void> Function() job, String ok) async {
    try {
      await job();
      _toast(ok);
    } catch (e) {
      _toast(e is PostgrestException ? e.message : e.toString(), error: true);
    }
    await _load();
  }

  Future<void> _editGroup({Map<String, dynamic>? g}) async {
    final name = TextEditingController(text: g?['name']?.toString() ?? '');
    final desc = TextEditingController(text: g?['description']?.toString() ?? '');
    final min = TextEditingController(text: '${g?['min_selections'] ?? 0}');
    final max = TextEditingController(text: '${g?['max_selections'] ?? 1}');
    bool required = g?['is_required'] == true;
    bool active = g?['is_active'] != false;
    String? err;

    final result = await Get.dialog<Map<String, dynamic>>(StatefulBuilder(builder: (ctx, set) {
      return AlertDialog(
        title: Text(g == null ? 'New add-on group' : 'Edit group', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, decoration: InputDecoration(labelText: 'Group name (e.g. Drinks, Raita)'.tr)),
            TextField(controller: desc, decoration: InputDecoration(labelText: 'Description (optional)'.tr)),
            Row(children: [
              Expanded(child: TextField(controller: min, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Min choices'.tr))),
              const SizedBox(width: 12),
              Expanded(child: TextField(controller: max, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: 'Max choices'.tr))),
            ]),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Required'.tr), value: required, onChanged: (v) => set(() => required = v)),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('Active'.tr), value: active, onChanged: (v) => set(() => active = v)),
            if (err != null) Text(err!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: Text('Cancel'.tr)),
          ElevatedButton(
            onPressed: () {
              final n = name.text.trim();
              var mn = int.tryParse(min.text.trim()) ?? -1;
              final mx = int.tryParse(max.text.trim()) ?? -1;
              if (n.isEmpty) return set(() => err = 'Enter a group name.');
              if (mn < 0 || mx < 1) return set(() => err = 'Min must be 0 or more and max at least 1.');
              if (required && mn < 1) mn = 1;
              if (mn > mx) return set(() => err = 'Min cannot be more than max.');
              Get.back(result: {
                'name': n,
                'description': desc.text.trim().isEmpty ? null : desc.text.trim(),
                'is_required': required,
                'min_selections': mn,
                'max_selections': mx,
                'is_active': active,
              });
            },
            child: Text('Save'.tr),
          ),
        ],
      );
    }));
    if (result == null) return;
    await _run(() async {
      if (g == null) {
        await _db.from('addon_groups').insert({...result, 'vendor_id': _vendorId});
      } else {
        await _db.from('addon_groups').update(result).eq('id', g['id']);
      }
    }, g == null ? 'Group created' : 'Group updated');
  }

  Future<void> _deleteGroup(Map<String, dynamic> g) async {
    if (!await _confirm('Delete group?', '"${g['name']}" and its options will be removed. Past orders are not affected.')) return;
    await _run(() async => _db.from('addon_groups').delete().eq('id', g['id']), 'Group deleted');
  }

  /// Upload an add-on photo (compressed like product photos) and return its URL.
  Future<String> _uploadPhoto(XFile file) async {
    final original = await file.readAsBytes();
    var ext = file.name.contains('.') ? file.name.split('.').last.toLowerCase() : 'jpg';
    var mime = file.mimeType ??
        (ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg');
    final packed = await compressProductImage(original, ext, mime);
    if (packed.changed) {
      ext = packed.ext;
      mime = packed.mime;
    }
    final path = 'addons/${_vendorId}_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _db.storage.from('product-images').uploadBinary(
          path,
          packed.bytes,
          fileOptions: FileOptions(contentType: mime, cacheControl: '31536000'),
        );
    return _db.storage.from('product-images').getPublicUrl(path);
  }

  Future<void> _addDrinksPack() async {
    final ok = await Get.dialog<bool>(AlertDialog(
      title: Text('Add drinks menu?'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
      content: Text(
          'This adds ready-made add-on groups to your store:\n\n'
                  '• Soft Drinks — Regular, 500ml, 1 Litre, 1.5 Litre\n'
                  '  (Coca-Cola, Pepsi, Sprite, 7Up, Fanta, Mirinda, Mountain Dew)\n'
                  '• Mineral Water — Small (500ml), Large (1.5L)\n'
                  '• Fresh Drinks — Fresh Lime, Fresh Lemonade, Mint Margarita\n\n'
                  'They are attached to your food items. You can change any price, add photos, '
                  'switch items off or delete a group afterwards.'
              .tr),
      actions: [
        TextButton(onPressed: () => Get.back(result: false), child: Text('Cancel'.tr)),
        ElevatedButton(
          style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: () => Get.back(result: true),
          child: Text('Add'.tr),
        ),
      ],
    ));
    if (ok != true) return;
    await _run(() async {
      final n = await _db.rpc('add_drinks_pack');
      if (n is num && n == 0) throw 'Your drinks menu is already added.';
    }, 'Drinks menu added');
  }

  Future<void> _editOption(Map<String, dynamic> g, {Map<String, dynamic>? o}) async {
    final name = TextEditingController(text: o?['name']?.toString() ?? '');
    final price = TextEditingController(text: o == null ? '' : '${o['price']}');
    bool available = o?['is_available'] != false;
    String imageUrl = (o?['image_url'] ?? '').toString();
    XFile? photo;
    Uint8List? photoBytes;
    String? err;
    final result = await Get.dialog<Map<String, dynamic>>(StatefulBuilder(builder: (ctx, set) {
      return AlertDialog(
        title: Text(o == null ? 'Add option to ${g['name']}' : 'Edit option', style: const TextStyle(fontWeight: FontWeight.w800)),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          // Photo customers see on the add-on card.
          GestureDetector(
            onTap: () async {
              XFile? f;
              Uint8List b;
              try {
                f = await ImagePicker().pickImage(
                  source: ImageSource.gallery,
                  maxWidth: kIsWeb ? null : 800,
                  maxHeight: kIsWeb ? null : 800,
                  imageQuality: kIsWeb ? null : 80,
                );
                if (f == null) return;
                b = await f.readAsBytes();
              } catch (e) {
                debugPrint('Add-on photo pick failed: $e');
                Get.snackbar('Could not open the gallery'.tr,
                    'Allow photo access for Tez Rider in your phone settings and try again.'.tr);
                return;
              }
              set(() {
                photo = f;
                photoBytes = b;
              });
            },
            child: Stack(children: [
              photoBytes != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(photoBytes!, width: 220, height: 120, fit: BoxFit.cover))
                  : AddonImage(
                      name: name.text.isEmpty ? '${g['name']}' : name.text,
                      groupName: '${g['name']}',
                      imageUrl: imageUrl,
                      width: 220,
                      height: 120,
                      radius: 12),
              Positioned(
                right: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.photo_camera_rounded, size: 14, color: Colors.white),
                    const SizedBox(width: 4),
                    Text(photoBytes != null || imageUrl.isNotEmpty ? 'Change photo'.tr : 'Add photo'.tr,
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700)),
                  ]),
                ),
              ),
            ]),
          ),
          if (photoBytes != null || imageUrl.isNotEmpty)
            TextButton(
              onPressed: () => set(() {
                photo = null;
                photoBytes = null;
                imageUrl = '';
              }),
              child: Text('Remove photo'.tr, style: const TextStyle(fontSize: 12)),
            ),
          TextField(
              controller: name,
              onChanged: (_) => set(() {}),
              decoration: InputDecoration(labelText: 'Option name (e.g. Coca-Cola 1.5 Litre)'.tr)),
          TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Price (PKR)'.tr)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text('In stock'.tr), value: available, onChanged: (v) => set(() => available = v)),
          if (err != null) Text(err!, style: const TextStyle(color: AppColors.error, fontSize: 12)),
        ])),
        actions: [
          TextButton(onPressed: () => Get.back(), child: Text('Cancel'.tr)),
          ElevatedButton(
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
            onPressed: () {
              final n = name.text.trim();
              final p = double.tryParse(price.text.trim());
              if (n.isEmpty) return set(() => err = 'Enter a name.');
              if (p == null || p < 0) return set(() => err = 'Enter a valid price (0 or more).');
              Get.back(result: {
                'name': n,
                'price': p,
                'is_available': available,
                'image_url': imageUrl.isEmpty ? null : imageUrl,
              });
            },
            child: Text('Save'.tr),
          ),
        ],
      );
    }));
    if (result == null) return;
    await _run(() async {
      if (photo != null) result['image_url'] = await _uploadPhoto(photo!);
      if (o == null) {
        await _db.from('addon_options').insert({...result, 'group_id': g['id']});
      } else {
        await _db.from('addon_options').update(result).eq('id', o['id']);
      }
    }, o == null ? 'Option added' : 'Option updated');
  }

  Future<void> _toggleOption(Map<String, dynamic> o) =>
      _run(() async => _db.from('addon_options').update({'is_available': !(o['is_available'] != false)}).eq('id', o['id']), 'Updated');

  Future<void> _deleteOption(Map<String, dynamic> o) async {
    if (!await _confirm('Delete option?', '"${o['name']}" will be removed.')) return;
    await _run(() async => _db.from('addon_options').delete().eq('id', o['id']), 'Option deleted');
  }

  Future<Set<String>?> _pickItems(String title, List<Map<String, dynamic>> items, Set<String> selected) {
    final picked = {...selected};
    return Get.dialog<Set<String>>(StatefulBuilder(builder: (ctx, set) {
      return AlertDialog(
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        content: SizedBox(
          width: 360,
          height: 360,
          child: items.isEmpty
              ? Center(child: Text('No items yet. Add menu items first.'.tr))
              : ListView(
                  children: items
                      .map((p) => CheckboxListTile(
                            dense: true,
                            value: picked.contains(_k(p['id'])),
                            title: Text('${p['name']}'),
                            subtitle: Text('PKR ${p['price']}'),
                            onChanged: (v) => set(() => v == true ? picked.add(_k(p['id'])) : picked.remove(_k(p['id']))),
                          ))
                      .toList()),
        ),
        actions: [
          TextButton(onPressed: () => Get.back(), child: Text('Cancel'.tr)),
          ElevatedButton(onPressed: () => Get.back(result: picked), child: Text('Save'.tr)),
        ],
      );
    }));
  }

  Future<void> _attach(Map<String, dynamic> g) async {
    final gid = _k(g['id']);
    final current = {...(_groupProducts[gid] ?? <String>{})};
    final picked = await _pickItems('Show "${g['name']}" on these items', _products, current);
    if (picked == null) return;
    await _run(() async {
      for (final pid in current.difference(picked)) {
        await _db.from('product_addon_groups').delete().eq('group_id', g['id']).eq('product_id', _idOf(pid));
      }
      for (final pid in picked.difference(current)) {
        await _db.from('product_addon_groups').insert({'group_id': g['id'], 'product_id': _idOf(pid)});
      }
    }, 'Items updated');
  }

  Future<void> _pickSuggested(Map<String, dynamic> p) async {
    final pid = _k(p['id']);
    final current = {...(_suggested[pid] ?? <String>{})};
    final others = _products.where((e) => _k(e['id']) != pid).toList();
    final picked = await _pickItems('Suggest with "${p['name']}"', others, current);
    if (picked == null) return;
    await _run(() async {
      for (final sid in current.difference(picked)) {
        await _db.from('product_suggested_items').delete().eq('product_id', p['id']).eq('suggested_product_id', _idOf(sid));
      }
      for (final sid in picked.difference(current)) {
        await _db.from('product_suggested_items').insert({'product_id': p['id'], 'suggested_product_id': _idOf(sid)});
      }
    }, 'Suggestions updated');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgLight,
      appBar: AppBar(
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        title: Text('Add-ons & Suggestions'.tr, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded), onPressed: _load)],
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [Tab(text: 'Add-on groups'), Tab(text: 'Suggested items')],
        ),
      ),
      floatingActionButton: _tabs.index == 0
          ? FloatingActionButton.extended(
              backgroundColor: AppColors.primary,
              onPressed: () => _editGroup(),
              icon: const Icon(Icons.add_rounded, color: Colors.white),
              label: Text('New group'.tr, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2))
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not load: $_error', textAlign: TextAlign.center)))
              : TabBarView(controller: _tabs, children: [_groupsTab(), _suggestedTab()]),
    );
  }

  bool get _hasDrinksPack =>
      _groups.any((g) => '${g['name']}'.toLowerCase().startsWith('soft drinks'));

  Widget _drinksPackCard() => Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFFD32F2F), Color(0xFFF57C00)]),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(children: [
          const Icon(Icons.local_drink_rounded, color: Colors.white, size: 34),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Drinks menu in one tap'.tr,
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 2),
              Text('Soft drinks in every flavour & size, mineral water and fresh drinks.'.tr,
                  style: const TextStyle(color: Colors.white, fontSize: 11.5)),
            ]),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            onPressed: _addDrinksPack,
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFFD32F2F),
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text('Add'.tr, style: const TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      );

  Widget _groupsTab() {
    if (_groups.isEmpty) {
      return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), children: [
        _drinksPackCard(),
        Padding(
            padding: const EdgeInsets.all(24),
            child: Text('No add-on groups yet.\nCreate a group (e.g. "Drinks"), add options with prices, then attach it to your menu items.'.tr,
                textAlign: TextAlign.center, style: TextStyle(color: AppColors.textSecondary))),
      ]);
    }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 100), children: [
      if (!_hasDrinksPack) _drinksPackCard(),
      ..._groups.map(_groupCard),
    ]);
  }

  Widget _groupCard(Map<String, dynamic> g) {
    final opts = List<Map<String, dynamic>>.from(g['addon_options'] ?? const []);
    final linked = (_groupProducts[_k(g['id'])] ?? <String>{}).toList();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('${g['name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
          _chip(g['is_required'] == true ? 'Required' : 'Optional', g['is_required'] == true ? AppColors.warning : AppColors.textHint),
          const SizedBox(width: 6),
          _chip('${g['min_selections'] ?? 0}-${g['max_selections'] ?? 1}', AppColors.info),
          if (g['is_active'] == false) ...[const SizedBox(width: 6), _chip('Inactive', AppColors.error)],
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'edit') _editGroup(g: g);
              if (v == 'attach') _attach(g);
              if (v == 'delete') _deleteGroup(g);
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text('Edit group'.tr)),
              PopupMenuItem(value: 'attach', child: Text('Attach to items'.tr)),
              PopupMenuItem(value: 'delete', child: Text('Delete group'.tr)),
            ],
          ),
        ]),
        if ((g['description'] ?? '').toString().isNotEmpty)
          Text('${g['description']}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
        const SizedBox(height: 8),
        if (opts.isEmpty)
          Text('No options yet.'.tr, style: TextStyle(fontSize: 12, color: AppColors.textHint))
        else
          ...(opts..sort((a, b) => (int.tryParse(_k(a['id'])) ?? 0).compareTo(int.tryParse(_k(b['id'])) ?? 0)))
              .map((o) => Row(children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: GestureDetector(
                    onTap: () => _editOption(g, o: o),
                    child: AddonImage(
                        name: '${o['name']}',
                        groupName: '${g['name']}',
                        imageUrl: o['image_url']?.toString(),
                        width: 40,
                        height: 40,
                        radius: 8),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('${o['name']}', style: const TextStyle(fontSize: 13))),
                Text('PKR ${o['price']}', style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                Switch(value: o['is_available'] != false, onChanged: (_) => _toggleOption(o)),
                IconButton(icon: const Icon(Icons.edit_outlined, size: 18), onPressed: () => _editOption(g, o: o)),
                IconButton(icon: const Icon(Icons.delete_outline_rounded, size: 18, color: AppColors.error), onPressed: () => _deleteOption(o)),
              ])),
        const SizedBox(height: 4),
        Row(children: [
          TextButton.icon(onPressed: () => _editOption(g), icon: const Icon(Icons.add_rounded, size: 18), label: Text('Add option'.tr)),
          const Spacer(),
          TextButton.icon(
            onPressed: () => _attach(g),
            icon: const Icon(Icons.link_rounded, size: 18),
            label: Text(linked.isEmpty ? 'Attach to items' : 'On ${linked.length} item(s)'),
          ),
        ]),
        if (linked.isNotEmpty)
          Text(linked.take(4).map(_productName).join(', ') + (linked.length > 4 ? ' +${linked.length - 4} more' : ''),
              style: const TextStyle(fontSize: 11, color: AppColors.textHint)),
      ]),
    );
  }

  Widget _suggestedTab() {
    if (_products.isEmpty) {
      return Center(child: Text('Add menu items first.'.tr, style: TextStyle(color: AppColors.textSecondary)));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
      children: _products.map((p) {
        final s = (_suggested[_k(p['id'])] ?? <String>{}).toList();
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            title: Text('${p['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(s.isEmpty ? 'No suggestions' : s.take(3).map(_productName).join(', ') + (s.length > 3 ? ' +${s.length - 3}' : ''),
                style: const TextStyle(fontSize: 12)),
            trailing: const Icon(Icons.edit_outlined, size: 18),
            onTap: () => _pickSuggested(p),
          ),
        );
      }).toList(),
    );
  }

  Widget _chip(String t, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
        child: Text(t, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: c)),
      );
}
