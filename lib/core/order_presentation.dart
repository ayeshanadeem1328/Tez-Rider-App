import 'package:intl/intl.dart';

import 'order_status.dart';

class OrderBill {
  final double subtotal;
  final double delivery;
  final double discount;
  final double serviceFee;
  final double total;

  const OrderBill({
    required this.subtotal,
    required this.delivery,
    required this.discount,
    required this.serviceFee,
    required this.total,
  });

  static double _n(dynamic v) => v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '') ?? 0;

  static double lineTotal(Map item) {
    final qty = (item['quantity'] is num) ? (item['quantity'] as num).toDouble() : _n(item['quantity']);
    return (_n(item['price']) + _n(item['addons_total'])) * (qty <= 0 ? 1 : qty);
  }

  factory OrderBill.fromTracking(Map<String, dynamic> order, List<Map<String, dynamic>> vendors) {
    double items = 0;
    for (final v in vendors) {
      for (final it in ((v['items'] as List?) ?? const [])) {
        if (it is Map) items += lineTotal(it);
      }
    }
    final storedSubtotal = order['subtotal_amount'];
    return OrderBill(
      subtotal: storedSubtotal != null ? _n(storedSubtotal) : items,
      delivery: order['delivery_fee'] != null ? _n(order['delivery_fee']) : _n(order['fare']),
      discount: _n(order['coupon_discount']),
      serviceFee: _n(order['submission_fee']),
      total: _n(order['amount']),
    );
  }
}

class OrderPresentation {
  OrderPresentation._();

  static String pkr(num v) => 'PKR ${NumberFormat('#,##0').format(v.round())}';

  static String paymentLabel(dynamic raw) {
    final s = (raw ?? '').toString().trim().toLowerCase();
    if (s.isEmpty || s == 'cod' || s == 'cash' || s == 'cash_on_delivery' || s == 'cash on delivery') {
      return 'Cash on Delivery';
    }
    final t = s.replaceAll('_', ' ');
    return t[0].toUpperCase() + t.substring(1);
  }

  static (DateTime, DateTime) arrivalWindow(DateTime now, double etaMinutes) {
    final start = now.add(Duration(minutes: etaMinutes.ceil()));
    final spread = (etaMinutes * 0.15).round().clamp(5, 20);
    return (start, start.add(Duration(minutes: spread)));
  }

  static String formatWindow((DateTime, DateTime) w) {
    final f = DateFormat('h:mm a');
    return '${f.format(w.$1)} – ${f.format(w.$2)}';
  }

  static String riderStage(dynamic status) {
    switch (OrderStatus.normalize(status)) {
      case OrderStatus.riderAssigned:
        return 'Heading to the store';
      case OrderStatus.riderAtVendor:
        return 'At the store, collecting your order';
      case OrderStatus.pickedUp:
        return 'Order picked up';
      case OrderStatus.onTheWay:
        return 'On the way to you';
      case OrderStatus.delivered:
        return 'Delivered your order';
      case OrderStatus.deliveryException:
        return 'Delivery issue reported';
      default:
        return 'Assigned to your order';
    }
  }

  static String _field(Map<String, dynamic>? rider, String key) => (rider?[key] ?? '').toString().trim();

  static String plateOf(Map<String, dynamic>? rider) {
    final reg = _field(rider, 'vehicle_registration');
    return (reg.isNotEmpty ? reg : _field(rider, 'plate_number')).toUpperCase();
  }

  static bool hasVehicle(Map<String, dynamic>? rider) =>
      _field(rider, 'vehicle_type').isNotEmpty ||
      _field(rider, 'vehicle_model').isNotEmpty ||
      _field(rider, 'vehicle_color').isNotEmpty ||
      plateOf(rider).isNotEmpty;

  static String vehicleText(Map<String, dynamic>? rider) {
    if (rider == null) return '';
    final parts = <String>[
      for (final k in ['vehicle_type', 'vehicle_model', 'vehicle_color'])
        if (_field(rider, k).isNotEmpty) _field(rider, k),
    ];
    final plate = plateOf(rider);
    if (plate.isNotEmpty) parts.add(plate);
    return parts.join(' · ');
  }

  static const ratingLabels = ['Poor', 'Fair', 'Good', 'Very Good', 'Excellent'];

  static String ratingLabel(int stars) {
    if (stars < 1 || stars > 5) return '';
    return '$stars Star${stars == 1 ? '' : 's'} – ${ratingLabels[stars - 1]}';
  }
}
