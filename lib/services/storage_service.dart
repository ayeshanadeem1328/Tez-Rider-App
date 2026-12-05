import 'dart:math';
import 'dart:typed_data';
import 'package:supabase_flutter/supabase_flutter.dart';

class StorageService {
  final _supabase = Supabase.instance.client;

  Future<String> uploadDeliveryProofBytes({
    required Uint8List bytes,
    required String orderId,
    required String riderId,
  }) async {
    if (bytes.isEmpty) throw Exception('Captured photo is empty.');
    final rnd = Random.secure();
    final token = List.generate(16, (_) => rnd.nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final filePath = '$orderId/$token.jpg';
    await _supabase.storage.from('delivery_proofs').uploadBinary(
      filePath,
      bytes,
      fileOptions: const FileOptions(
          contentType: 'image/jpeg', cacheControl: '3600', upsert: false),
    );
    return _supabase.storage.from('delivery_proofs').getPublicUrl(filePath);
  }
}