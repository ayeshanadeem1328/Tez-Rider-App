import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../controllers/vendor_controller.dart';
import '../../services/user_lookup.dart';
import '../../theme/app_theme.dart';
import '../../widgets/engaging_ui.dart';
import '../../widgets/portal_charts.dart';

class VendorEarningsScreen extends StatefulWidget {
  const VendorEarningsScreen({super.key});
  @override
  State<VendorEarningsScreen> createState() => _VendorEarningsScreenState();
}

class _Sale {
  final String id;
  final double amount;
  final String status;
  final DateTime? at;
  _Sale(this.id, this.amount, this.status, this.at);
}

class _VendorEarningsScreenState extends State<VendorEarningsScreen> {
  final _db = Supabase.instance.client;
  bool _loading = true;
  bool _areaMode = true;
  String? _error;
  List<_Sale> _all = [];
  String _period = '7d';

  @override
  void initState() {
    super.initState();
    _load();
  }

  double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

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
      List rows;
      try {
        rows = await _db
            .from('vendor_orders')
            .select('id, sub_total, status, created_at, orders!vendor_orders_order_id_fkey(order_status)')
            .eq('vendor_id', u['id'])
            .order('created_at', ascending: false)
            .limit(1000);
      } catch (_) {
        rows = await _db
            .from('vendor_orders')
            .select('id, sub_total, status, created_at')
            .eq('vendor_id', u['id'])
            .order('created_at', ascending: false)
            .limit(1000);
      }
      _all = rows
          .map<_Sale>((r) {
            final map = Map<String, dynamic>.from(r as Map);
            return _Sale(
              '${map['id']}',
              _num(map['sub_total']),
              VendorController.resolveEffectiveStatus(map),
              DateTime.tryParse('${map['created_at']}')?.toLocal(),
            );
          })
          .toList();
    } catch (e) {
      _error = e.toString();
    }
    if (mounted) setState(() => _loading = false);
  }

  DateTime get _startOfToday {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  bool _inPeriod(_Sale s) {
    if (_period == 'all') return true;
    final d = s.at;
    if (d == null) return false;
    switch (_period) {
      case 'today':
        return !d.isBefore(_startOfToday);
      case '30d':
        return !d.isBefore(_startOfToday.subtract(const Duration(days: 29)));
      default:
        return !d.isBefore(_startOfToday.subtract(const Duration(days: 6)));
    }
  }

  String _money(double v) {
    final s = v.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return 'PKR $b';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgLight,
      appBar: AppBar(
        backgroundColor: AppColors.primaryDark,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text('Payment & Earnings'.tr, style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 18)),
        actions: [IconButton(icon: const Icon(Icons.refresh_rounded, color: Colors.white), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2))
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Could not load earnings: $_error', textAlign: TextAlign.center),
                  ),
                )
              : _body(),
    );
  }

  (String, String, List<ChartPoint>) _chartForPeriod(List<_Sale> delivered) {
    if (_period == 'today') {
      final pts = <ChartPoint>[];
      const labels = ['12am', '4am', '8am', '12pm', '4pm', '8pm'];
      for (var b = 0; b < 6; b++) {
        final start = _startOfToday.add(Duration(hours: b * 4));
        final end = start.add(const Duration(hours: 4));
        final sum = delivered
            .where((s) => s.at != null && !s.at!.isBefore(start) && s.at!.isBefore(end))
            .fold<double>(0, (a, s) => a + s.amount);
        pts.add(ChartPoint(labels[b], sum, tooltip: '${labels[b]}: ${_money(sum)}'));
      }
      return ("Today's Earnings", 'Time-of-day delivered revenue (PKR)', pts);
    }

    if (_period == '30d') {
      final pts = <ChartPoint>[];
      final baseStart = _startOfToday.subtract(const Duration(days: 29));
      for (var w = 0; w < 6; w++) {
        final start = baseStart.add(Duration(days: w * 5));
        final end = w == 5 ? _startOfToday.add(const Duration(days: 1)) : start.add(const Duration(days: 5));
        final sum = delivered
            .where((s) => s.at != null && !s.at!.isBefore(start) && s.at!.isBefore(end))
            .fold<double>(0, (a, s) => a + s.amount);
        final lbl = '${start.day}/${start.month}';
        pts.add(ChartPoint(lbl, sum, tooltip: '$lbl+: ${_money(sum)}'));
      }
      return ('Last 30 Days Earnings', '5-day delivered revenue (PKR)', pts);
    }

    if (_period == 'all') {
      const mNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
      final Map<DateTime, double> byMonth = {};
      for (final s in delivered) {
        final d = s.at;
        if (d == null) continue;
        final key = DateTime(d.year, d.month);
        byMonth[key] = (byMonth[key] ?? 0) + s.amount;
      }
      if (byMonth.isEmpty) {
        final now = DateTime.now();
        final pts = List.generate(6, (i) {
          final m = DateTime(now.year, now.month - (5 - i));
          final lbl = '${mNames[m.month - 1]} ${m.year % 100}';
          return ChartPoint(lbl, 0, tooltip: '$lbl: PKR 0');
        });
        return ('All-Time Earnings', 'Monthly delivered revenue (PKR)', pts);
      }
      final keys = byMonth.keys.toList()..sort();
      final pts = keys.map((k) {
        final lbl = '${mNames[k.month - 1]} ${k.year % 100}';
        final v = byMonth[k] ?? 0;
        return ChartPoint(lbl, v, tooltip: '$lbl: ${_money(v)}');
      }).toList();
      if (pts.length == 1) {
        final first = keys.first;
        final prev = DateTime(first.year, first.month - 1);
        final prevLbl = '${mNames[prev.month - 1]} ${prev.year % 100}';
        pts.insert(0, ChartPoint(prevLbl, 0, tooltip: '$prevLbl: PKR 0'));
      }
      return ('All-Time Earnings', 'Monthly delivered revenue (PKR)', pts);
    }

    final days = List.generate(7, (i) => _startOfToday.subtract(Duration(days: 6 - i)));
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final pts = <ChartPoint>[];
    for (final d in days) {
      final sum = delivered
          .where((s) => s.at != null && s.at!.year == d.year && s.at!.month == d.month && s.at!.day == d.day)
          .fold<double>(0, (a, s) => a + s.amount);
      final lbl = names[d.weekday - 1];
      pts.add(ChartPoint(lbl, sum, tooltip: '$lbl: ${_money(sum)}'));
    }
    return ('Last 7 Days Earnings', 'Daily delivered revenue (PKR)', pts);
  }

  Widget _body() {
    final delivered = _all.where((s) => s.status == 'delivered').toList();
    final inP = delivered.where(_inPeriod).toList();
    final periodTotal = inP.fold<double>(0, (a, s) => a + s.amount);
    final lifetime = delivered.fold<double>(0, (a, s) => a + s.amount);
    final pending = _all
        .where((s) => s.status != 'delivered' && s.status != 'cancelled')
        .fold<double>(0, (a, s) => a + s.amount);
    final cancelled = _all.where((s) => s.status == 'cancelled').length;
    final avg = inP.isEmpty ? 0.0 : periodTotal / inP.length;

    final (chartTitle, chartSub, chartPts) = _chartForPeriod(delivered);

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1020),
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in const [
                  ['today', 'Today'],
                  ['7d', '7 days'],
                  ['30d', '30 days'],
                  ['all', 'All time'],
                ])
                  ChoiceChip(
                    label: Text(
                      p[1],
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: _period == p[0] ? Colors.white : AppColors.textSecondary,
                      ),
                    ),
                    selected: _period == p[0],
                    selectedColor: AppColors.primaryDark,
                    onSelected: (_) => setState(() => _period = p[0]),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF144819), Color(0xFF1B5E20), Color(0xFF2E7D32)],
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                ),
                borderRadius: BorderRadius.circular(24),
                boxShadow: AppShadow.card,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sales (delivered orders)'.tr,
                          style: TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _money(periodTotal),
                          style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${inP.length} order(s) · average ${_money(avg)}',
                          style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: const Icon(Icons.account_balance_wallet_rounded, color: Colors.white, size: 28),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _tile('All-time sales', _money(lifetime), Icons.account_balance_wallet_rounded, AppColors.success),
                const SizedBox(width: 10),
                _tile('In progress', _money(pending), Icons.timelapse_rounded, AppColors.warning),
                const SizedBox(width: 10),
                _tile('Cancelled', '$cancelled', Icons.cancel_rounded, AppColors.error),
              ],
            ),
            const SizedBox(height: 18),
            PortalSurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: PortalSectionHeader(
                          title: chartTitle,
                          subtitle: chartSub,
                          icon: Icons.bar_chart_rounded,
                          color: AppColors.primary,
                        ),
                      ),
                      ChoiceChip(
                        label: Text(
                          _areaMode ? 'Curve' : 'Bars',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                        ),
                        selected: false,
                        onSelected: (_) => setState(() => _areaMode = !_areaMode),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_areaMode)
                    SmoothAreaChart(points: chartPts, color: AppColors.primary, height: 190)
                  else
                    RoundedBarChart(points: chartPts, color: AppColors.primary, height: 175),
                ],
              ),
            ),
            const SizedBox(height: 18),
            PortalSectionHeader(
              title: 'Recent Delivered Orders'.tr,
              subtitle: 'Latest completed sales'.tr,
              icon: Icons.receipt_long_rounded,
              color: AppColors.success,
            ),
            const SizedBox(height: 10),
            if (delivered.isEmpty)
              PortalSurfaceCard(
                child: Center(
                  child: Text('No Data Available — No delivered orders yet.'.tr,
                      style: TextStyle(color: AppColors.textSecondary)),
                ),
              )
            else
              ...delivered.take(25).map((s) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: PortalSurfaceCard(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                      radius: 16,
                      child: Row(
                        children: [
                          const EngagingIconBadge(
                            icon: Icons.receipt_long_rounded,
                            color: AppColors.primary,
                            size: 38,
                            iconSize: 18,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Order #${s.id}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5)),
                                Text(
                                  s.at == null ? '' : '${s.at!.day}/${s.at!.month}/${s.at!.year}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textHint),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            _money(s.amount),
                            style: const TextStyle(fontWeight: FontWeight.w800, color: AppColors.success),
                          ),
                        ],
                      ),
                    ),
                  )),
            const SizedBox(height: 14),
            Text(
              'Note: these figures are your item sales for delivered orders. Delivery fees, platform charges and bank payouts are not tracked in this portal yet.'.tr,
              style: TextStyle(fontSize: 11, color: AppColors.textHint),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(String label, String value, IconData icon, Color color) => Expanded(
        child: PortalSurfaceCard(
          padding: const EdgeInsets.all(14),
          radius: 18,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              EngagingIconBadge(icon: icon, color: color, size: 36, iconSize: 17),
              const SizedBox(height: 10),
              Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textSecondary)),
            ],
          ),
        ),
      );
}
