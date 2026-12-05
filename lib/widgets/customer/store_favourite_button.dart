import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../controllers/current_user_controller.dart';

/// ❤️ on a store page: saves / removes the store in the customer's
/// favourites (shown on the Favourites screen).
class StoreFavouriteButton extends StatefulWidget {
  final String vendorId;
  final String storeName;
  final Color color;

  const StoreFavouriteButton({
    super.key,
    required this.vendorId,
    required this.storeName,
    this.color = const Color(0xFF1A1340),
  });

  @override
  State<StoreFavouriteButton> createState() => _StoreFavouriteButtonState();
}

class _StoreFavouriteButtonState extends State<StoreFavouriteButton> {
  static const _pink = Color(0xFFEC4899);
  final _db = Supabase.instance.client;

  Object? _userId;
  bool _saved = false;
  bool _busy = true;

  int? get _vid => int.tryParse(widget.vendorId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      if (_db.auth.currentUser == null || _vid == null) return;
      final cu = CurrentUserController.to;
      await cu.ensureLoaded();
      _userId = cu.appUserId.value;
      if (_userId == null) return;
      final rows = await _db
          .from('favourite')
          .select('id')
          .eq('user_id', _userId!)
          .eq('vendor_id', _vid!)
          .limit(1) as List;
      if (mounted) setState(() => _saved = rows.isNotEmpty);
    } catch (e) {
      debugPrint('StoreFavourite load failed — $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle() async {
    if (_userId == null || _vid == null) {
      Get.snackbar('', 'Please sign in to save stores.'.tr,
          backgroundColor: _pink, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
      return;
    }
    final save = !_saved;
    HapticFeedback.selectionClick();
    setState(() {
      _saved = save;
      _busy = true;
    });
    try {
      if (save) {
        // Plain insert (the unique index is partial, so no upsert).
        final exists = await _db
            .from('favourite')
            .select('id')
            .eq('user_id', _userId!)
            .eq('vendor_id', _vid!)
            .limit(1) as List;
        if (exists.isEmpty) {
          await _db.from('favourite').insert({'user_id': _userId, 'vendor_id': _vid});
        }
      } else {
        await _db.from('favourite').delete().eq('user_id', _userId!).eq('vendor_id', _vid!);
      }
      Get.snackbar(
        '',
        save
            ? '"${widget.storeName}" ${'added to your favourite stores ❤️'.tr}'
            : '"${widget.storeName}" ${'removed from favourite stores'.tr}',
        titleText: const SizedBox.shrink(),
        backgroundColor: save ? _pink : const Color(0xFF1B5E20),
        colorText: Colors.white,
        snackPosition: SnackPosition.BOTTOM,
        margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        borderRadius: 14,
        duration: const Duration(seconds: 2),
      );
    } catch (e) {
      debugPrint('StoreFavourite toggle failed — $e');
      if (mounted) setState(() => _saved = !save);
      Get.snackbar('Could not update'.tr, 'Please check your connection and try again.'.tr,
          backgroundColor: Colors.redAccent, colorText: Colors.white, snackPosition: SnackPosition.BOTTOM);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_vid == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: _saved ? 'Remove from favourite stores'.tr : 'Save store'.tr,
      onPressed: _busy ? null : _toggle,
      icon: Icon(
        _saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: _saved ? _pink : widget.color,
      ),
    );
  }
}
