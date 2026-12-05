import '../services/delivery_pricing_service.dart';

typedef VendorGroups = Map<String, List<Map<String, dynamic>>>;

class OrderShare {
  final VendorGroups group;
  final double subtotal;
  final double deliveryFee;
  final double serviceFee;
  final double discount;
  final double amount;

  final double? routeKm;

  const OrderShare({
    required this.group,
    required this.subtotal,
    required this.deliveryFee,
    required this.serviceFee,
    required this.discount,
    required this.amount,
    required this.routeKm,
  });
}

class CheckoutMath {
  CheckoutMath._();

  static VendorGroups groupByVendor(Iterable<Map<String, dynamic>> items) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final item in items) {
      groups.putIfAbsent(item['vendor_id']?.toString() ?? '1', () => []).add(item);
    }
    return groups;
  }

  static double itemsSubtotal(List<Map<String, dynamic>> items) => items.fold(0.0, (sum, item) {
        final p = (item['price'] as num?)?.toDouble() ?? 0.0;
        final q = (item['qty'] as num?)?.toInt() ?? 1;
        final rawAddons = (item['selected_addons'] as List?) ?? [];
        final double addonsUnit = rawAddons.fold(
          0.0,
          (s, a) => s + (((a['price'] as num?)?.toDouble() ?? 0.0) * ((a['qty'] as num?)?.toInt() ?? 1)),
        );
        return sum + ((p + addonsUnit) * q);
      });

  static List<VendorGroups> riderGroups(VendorGroups vendorGroups, DeliveryPlan? plan, List<String> planVendorIds) {
    if (plan == null || plan.riders < 2) return [vendorGroups];
    final groups = <VendorGroups>[];
    for (final leg in plan.legs) {
      final g = <String, List<Map<String, dynamic>>>{};
      for (final i in leg.stores) {
        if (i >= planVendorIds.length) continue;
        final vid = planVendorIds[i];
        if (vendorGroups[vid] != null) g[vid] = vendorGroups[vid]!;
      }
      if (g.isNotEmpty) groups.add(g);
    }
    if (groups.isEmpty) return [vendorGroups];
    final planned = groups.expand((g) => g.keys).toSet();
    for (final e in vendorGroups.entries) {
      if (!planned.contains(e.key)) groups.first[e.key] = e.value;
    }
    return groups;
  }

  static List<OrderShare> allocate({
    required List<VendorGroups> groups,
    required DeliveryPlan? plan,
    required double selectedDeliveryFee,
    required double speedFee,
    required double serviceFee,
    required double couponDiscount,
    required double grandTotal,
    required double minimumFare,
  }) {
    final isSplit = groups.length > 1;
    var discountLeft = couponDiscount;
    final out = <OrderShare>[];
    for (var g = 0; g < groups.length; g++) {
      final group = groups[g];
      final leg = (isSplit && plan != null && plan.riders == groups.length) ? plan.legs[g] : null;
      final subtotal = group.values.fold(0.0, (s, items) => s + itemsSubtotal(items));
      final routeFee = isSplit ? (leg?.fee ?? minimumFare) : selectedDeliveryFee;
      final deliveryFee = routeFee + (g == 0 ? speedFee : 0);
      final fee = g == 0 ? serviceFee : 0.0;
      final gross = subtotal + deliveryFee + fee;
      final discount = isSplit ? discountLeft.clamp(0.0, gross).toDouble() : couponDiscount;
      discountLeft -= discount;
      out.add(OrderShare(
        group: group,
        subtotal: subtotal,
        deliveryFee: deliveryFee,
        serviceFee: fee,
        discount: discount,
        amount: isSplit ? gross - discount : grandTotal,
        routeKm: isSplit ? leg?.km : plan?.totalKm,
      ));
    }
    return out;
  }

  static bool isMedicineCategory(String category) {
    final c = category.toLowerCase();
    // "Pharmacy", "Medicines", "Medical store", "Pharma", "Health" (Urdu: dawa / dawai).
    return c.contains('medic') || c.contains('pharma') || c.contains('health') ||
        c.contains('drug') || c.contains('dawa') || c.contains('دوا');
  }
}
