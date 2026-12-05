import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/dynamic_translator.dart';

import '../../models/product_model.dart';

/// [twoRiderSaving]: PKR saved by switching from one rider to two (null when
/// two riders are not cheaper or cannot be booked). When given, the dialog
/// offers "Use 2 riders", which calls [onUseTwoRiders] and continues.
Future<bool> confirmMultipleVendors({
  required int vendorCount,
  required double deliveryFee,
  required List<ProductModel> nearbyProducts,
  double? twoRiderSaving,
  VoidCallback? onUseTwoRiders,
}) async {
  final canSave = twoRiderSaving != null && twoRiderSaving > 0 && onUseTwoRiders != null;
  final proceed = await Get.dialog<String>(
    AlertDialog(
      title: Text('Multiple Vendors'.tr),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Your cart contains products from $vendorCount different vendors.'),
        const SizedBox(height: 15),
        Text('Selected delivery charge: PKR ${deliveryFee.toStringAsFixed(0)}',
            style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
        const SizedBox(height: 16),
        if (canSave)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFF7E6),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFF5B841)),
            ),
            child: Text(
              'One rider has to visit every store, which costs more. Choose 2 riders and pay '
              'PKR ${(deliveryFee - twoRiderSaving).toStringAsFixed(0)} instead '
              '(save PKR ${twoRiderSaving.toStringAsFixed(0)}).',
              style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF7A4B00), height: 1.35),
            ),
          )
        else
          Text('You can continue with multiple vendors or buy from nearby vendors to reduce delivery charges.'.tr),
      ]),
      actions: [
        TextButton(onPressed: () => Get.back(result: 'nearby'), child: Text('Check Nearby Vendors'.tr)),
        if (canSave)
          ElevatedButton(
            onPressed: () => Get.back(result: 'two'),
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
            child: Text('Use 2 riders'.tr),
          ),
        canSave
            ? TextButton(onPressed: () => Get.back(result: 'continue'), child: Text('Keep 1 rider'.tr))
            : ElevatedButton(
                onPressed: () => Get.back(result: 'continue'),
                style: ElevatedButton.styleFrom(minimumSize: const Size(0, 40)),
                child: Text('Continue'.tr),
              ),
      ],
    ),
  );
  if (proceed == 'two') {
    onUseTwoRiders!();
    return true;
  }
  if (proceed == 'continue') return true;
  // Dismissed (tapped outside / back): stay on checkout, nothing else opens.
  if (proceed == null) return false;

  Get.bottomSheet(
    Container(
      height: 400,
      padding: const EdgeInsets.all(20),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(25)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Nearby Vendor Suggestions'.tr, style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
        const SizedBox(height: 15),
        Expanded(
          child: nearbyProducts.isEmpty
              ? Center(child: Text('No nearby vendors found'.tr, style: TextStyle(fontSize: 16)))
              : ListView.builder(
                  itemCount: nearbyProducts.length,
                  itemBuilder: (context, index) {
                    final product = nearbyProducts[index];
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.store),
                        title: Text(product.name.trd),
                        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(product.category.trd),
                          Text('Vendor ID: ${product.vendorId}'),
                          Text('PKR ${product.price}'),
                        ]),
                        trailing: ElevatedButton(
                          onPressed: () => Get.snackbar('Selected'.tr, '${product.name} selected'),
                          style: ElevatedButton.styleFrom(
                            minimumSize: const Size(72, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: Text('Select'.tr),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]),
    ),
  );
  return false;
}
