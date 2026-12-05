import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/errand_tailor.dart';

class ErrandTailorService {
  ErrandTailorService._();

  static Future<List<AvailableTailor>> fetchAvailable(DateTime date) async {
    final d = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final res = await Supabase.instance.client.rpc('get_available_tailors', params: {'p_date': d});
    final list = res is List ? res : const [];
    return list
        .whereType<Map>()
        .map((e) => AvailableTailor.fromJson(Map<String, dynamic>.from(e)))
        .whereType<AvailableTailor>()
        .toList();
  }
}
