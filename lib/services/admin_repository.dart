import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

class AdminRepository {
  AdminRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  Future<bool> isCurrentUserAdmin() async {
    final result = await _client.rpc('is_admin');
    if (result is! bool) {
      throw StateError('Supabase returned an invalid admin access response.');
    }
    return result;
  }

  Future<Map<String, dynamic>> fetchOverview() async {
    final result = await _client.rpc('admin_get_overview');
    if (result is! Map) {
      throw StateError('Supabase returned invalid admin overview data.');
    }
    return Map<String, dynamic>.from(result);
  }

  Future<List<Map<String, dynamic>>> fetchUsers({String search = ''}) async {
    final users = await _fetchRows(
      'admin_list_users_with_profile',
      params: {'p_search': search.trim(), 'p_limit': 100},
    );
    return Future.wait(
      users.map((user) async {
        final avatarPath = user['avatar_path'];
        if (avatarPath is! String || avatarPath.isEmpty) return user;

        final photoUrl = await _client.storage
            .from('profile-photos')
            .createSignedUrl(avatarPath, 60 * 60);
        return {...user, 'profile_photo_url': photoUrl};
      }),
    );
  }

  Future<void> updateUserProfile({
    required String userId,
    required String fullName,
    required String phoneNumber,
    required String location,
  }) async {
    await _client.rpc(
      'admin_update_user_profile',
      params: {
        'p_user_id': userId,
        'p_full_name': fullName.trim(),
        'p_phone_number': phoneNumber.trim(),
        'p_location': location.trim(),
      },
    );
  }

  Future<void> inviteUser({
    required String email,
    required String fullName,
    required String phoneNumber,
    required String location,
  }) async {
    await _client.functions.invoke(
      'admin-users',
      body: {
        'action': 'invite_user',
        'email': email.trim(),
        'full_name': fullName.trim(),
        'phone_number': phoneNumber.trim(),
        'location': location.trim(),
      },
    );
  }

  Future<void> deleteUser(String userId) async {
    await _client.functions.invoke(
      'admin-users',
      body: {'action': 'delete_user', 'user_id': userId},
    );
  }

  Future<List<Map<String, dynamic>>> fetchPayments() async {
    final payments = await _fetchRows(
      'admin_list_payments',
      params: const {'p_limit': 100},
    );
    return Future.wait(
      payments.map((payment) async {
        final proofPath = payment['proof_path'];
        if (proofPath is! String || proofPath.isEmpty) return payment;
        final proofUrl = await _client.storage
            .from('manual-payment-proofs')
            .createSignedUrl(proofPath, 60 * 60);
        return {...payment, 'proof_url': proofUrl};
      }),
    );
  }

  Future<Map<String, String?>> fetchPaymentQrSettings() async {
    final row = await _client
        .from('payment_qr_settings')
        .select('gcash_qr_path, maya_qr_path')
        .eq('id', 1)
        .maybeSingle();
    if (row == null) {
      return {'gcash': null, 'maya': null};
    }

    final paths = {
      'gcash': row['gcash_qr_path'] as String?,
      'maya': row['maya_qr_path'] as String?,
    };
    final urls = <String, String?>{};
    for (final entry in paths.entries) {
      final path = entry.value;
      urls[entry.key] = path == null
          ? null
          : await _client.storage
                .from('payment-qrs')
                .createSignedUrl(path, 60 * 60);
    }
    return urls;
  }

  Future<void> uploadPaymentQr({
    required String method,
    required Uint8List bytes,
    required String fileExtension,
  }) async {
    if (method != 'gcash' && method != 'maya') {
      throw ArgumentError.value(method, 'method');
    }
    final extension = fileExtension.toLowerCase();
    final contentType = switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'jpg' || 'jpeg' => 'image/jpeg',
      _ => throw ArgumentError.value(fileExtension, 'fileExtension'),
    };
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Choose an image smaller than 5 MB.');
    }

    final path = '$method/${DateTime.now().microsecondsSinceEpoch}.$extension';
    await _client.storage
        .from('payment-qrs')
        .uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(
            contentType: contentType,
            cacheControl: '3600',
            upsert: false,
          ),
        );
    final userId = _client.auth.currentUser?.id;
    if (userId == null) {
      await _client.storage.from('payment-qrs').remove([path]);
      throw StateError('A signed-in admin is required to update payment QR.');
    }
    try {
      await _client.from('payment_qr_settings').upsert({
        'id': 1,
        '${method}_qr_path': path,
        'updated_by': userId,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } on Exception {
      try {
        await _client.storage.from('payment-qrs').remove([path]);
      } on Exception catch (cleanupError) {
        throw StateError(
          'QR settings save failed and the uploaded image could not be cleaned up: $cleanupError',
        );
      }
      rethrow;
    }
  }

  Future<void> reviewManualPayment({
    required String submissionId,
    required bool approve,
    required String note,
  }) async {
    await _client.rpc(
      'admin_review_manual_payment',
      params: {
        'p_submission_id': submissionId,
        'p_approve': approve,
        'p_note': note.trim(),
      },
    );
  }

  Future<List<Map<String, dynamic>>> fetchActivity() async {
    return _fetchRows('admin_list_activity', params: const {'p_limit': 100});
  }

  Future<List<Map<String, dynamic>>> _fetchRows(
    String function, {
    required Map<String, dynamic> params,
  }) async {
    final result = await _client.rpc(function, params: params);
    if (result is! List) {
      throw StateError('Supabase returned invalid data for $function.');
    }
    return result.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }
}
