import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/work_proof.dart';
import '../../domain/repositories/work_proof_repository.dart';

final class SupabaseWorkProofRepository implements WorkProofRepository {
  const SupabaseWorkProofRepository(this._client);

  final SupabaseClient _client;

  static const _table = 'work_proofs';
  static const _bucket = 'work-proofs';
  static const _columns =
      'id, booking_id, staff_id, type, storage_path, created_at';

  @override
  Future<List<WorkProof>> getForBooking(String bookingId) async {
    final rows = await _client
        .from(_table)
        .select(_columns)
        .eq('booking_id', bookingId)
        .order('created_at');
    return Future.wait(rows.map(_mapProof));
  }

  @override
  Future<WorkProof> upload({
    required String bookingId,
    required WorkProofType type,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    final user = _client.auth.currentUser;
    if (user == null) throw const AuthException('Sesi telah berakhir.');
    final extension = fileExtension.toLowerCase().replaceFirst(
      RegExp(r'^\.'),
      '',
    );
    final contentType = switch (extension) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => throw ArgumentError.value(fileExtension, 'fileExtension'),
    };
    final suffix =
        '${DateTime.now().microsecondsSinceEpoch}_${Random().nextInt(1 << 32)}';
    final path = '${user.id}/$bookingId/${type.value}_$suffix.$extension';
    final bucket = _client.storage.from(_bucket);
    await bucket.uploadBinary(
      path,
      bytes,
      fileOptions: FileOptions(contentType: contentType, upsert: false),
    );

    late final Map<String, dynamic> row;
    try {
      row = await _client
          .from(_table)
          .insert({
            'booking_id': bookingId,
            'staff_id': user.id,
            'type': type.value,
            'storage_path': path,
          })
          .select(_columns)
          .single();
    } catch (_) {
      try {
        await bucket.remove([path]);
      } catch (_) {
        // Preserve the original database error.
      }
      rethrow;
    }
    return _mapProof(row);
  }

  @override
  Future<void> delete(WorkProof proof) async {
    await _client.from(_table).delete().eq('id', proof.id);
    await _client.storage.from(_bucket).remove([proof.storagePath]);
  }

  Future<WorkProof> _mapProof(Map<String, dynamic> row) async {
    final path = row['storage_path'] as String;
    final url = await _client.storage.from(_bucket).createSignedUrl(path, 3600);
    return WorkProof(
      id: row['id'] as String,
      bookingId: row['booking_id'] as String,
      staffId: row['staff_id'] as String,
      type: WorkProofType.fromValue(row['type'] as String),
      storagePath: path,
      imageUrl: url,
      createdAt: DateTime.parse(row['created_at'] as String),
    );
  }
}
