import 'dart:math';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/farm_expense.dart';
import '../models/farmer_profile.dart';
import '../models/saved_fertilizer_plan.dart';
import '../models/fertilizer_calculation.dart';
import '../models/plan_usage.dart';
import 'legal_policy_versions.dart';
import 'address_location_service.dart';
import 'local_app_data_store.dart';

typedef RestoredPremiumPayment = ({
  String referenceNumber,
  DateTime renewalDate,
});

class SupabaseRepository {
  SupabaseRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  static const _manualPaymentProofBucket = 'manual-payment-proofs';
  final SupabaseClient _client;
  LocalAppDataStore get _localStore =>
      LocalAppDataStore(userId: currentUser.id);

  User get currentUser {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('A signed-in user is required.');
    return user;
  }

  Future<void> signOut() => _client.auth.signOut();

  Future<void> recordPremiumTermsAcceptance() async {
    await _client.auth.updateUser(
      UserAttributes(
        data: {
          'premium_payment_terms_accepted_version': LegalPolicyVersions.payment,
          'premium_cancellation_policy_accepted_version':
              LegalPolicyVersions.cancellation,
          'premium_refund_policy_accepted_version': LegalPolicyVersions.refund,
          'premium_terms_accepted_at': DateTime.now().toUtc().toIso8601String(),
        },
      ),
    );
  }

  Future<String> startPremiumCheckout(String paymentMethod) async {
    final normalizedMethod = switch (paymentMethod) {
      'GCash' => 'gcash',
      _ => throw ArgumentError.value(
        paymentMethod,
        'paymentMethod',
        'Expected GCash.',
      ),
    };
    final response = await _client.functions.invoke(
      'create-paymongo-checkout',
      body: {'payment_method': normalizedMethod},
    );
    final responseData = response.data;
    if (responseData is! Map<String, dynamic>) {
      throw StateError('The checkout function returned an invalid response.');
    }
    final data = responseData;
    final referenceNumber = data['reference_number'];
    final checkoutUrl = data['checkout_url'];
    if (referenceNumber is! String || checkoutUrl is! String) {
      throw StateError('The checkout function returned an invalid response.');
    }

    final uri = Uri.tryParse(checkoutUrl);
    if (uri == null ||
        uri.scheme != 'https' ||
        (uri.host != 'checkout.paymongo.com' &&
            !uri.host.endsWith('.paymongo.com'))) {
      throw StateError('PayMongo returned an unsafe checkout URL.');
    }
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the PayMongo checkout page.');
    }
    return referenceNumber;
  }

  Future<DateTime?> verifyPremiumPayment(String referenceNumber) async {
    final response = await _client.functions.invoke(
      'verify-paymongo-payment',
      body: {'reference_number': referenceNumber},
    );
    final responseData = response.data;
    if (responseData is! Map<String, dynamic>) {
      throw StateError('The payment function returned an invalid response.');
    }
    final data = responseData;
    if (data['paid'] != true) return null;
    final renewalDate = data['current_period_end'];
    if (renewalDate is! String) {
      throw StateError('Verified payment did not include a renewal date.');
    }
    return DateTime.parse(renewalDate).toLocal();
  }

  Future<RestoredPremiumPayment?> restoreLatestPremiumPayment() async {
    final userId = currentUser.id;
    final payment = await _client
        .from('paymongo_payments')
        .select('reference_number,status')
        .eq('user_id', userId)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    if (payment == null) return null;

    final referenceNumber = payment['reference_number'];
    final status = payment['status'];
    if (referenceNumber is! String ||
        !referenceNumber.startsWith('AS-') ||
        (status != 'pending' && status != 'paid')) {
      return null;
    }

    final preferences = await SharedPreferences.getInstance();
    if (preferences.getString(_premiumStatusShownKey(userId)) ==
        referenceNumber) {
      return null;
    }

    final renewalDate = await verifyPremiumPayment(referenceNumber);
    if (renewalDate == null || !renewalDate.isAfter(DateTime.now())) {
      return null;
    }
    return (referenceNumber: referenceNumber, renewalDate: renewalDate);
  }

  Future<void> acknowledgePremiumStatus(String referenceNumber) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _premiumStatusShownKey(currentUser.id),
      referenceNumber,
    );
    if (!saved) {
      throw Exception('Could not save the Premium status confirmation.');
    }
  }

  String _premiumStatusShownKey(String userId) =>
      'abonosakto_premium_status_shown_$userId';

  Future<String?> fetchPaymentQr(String method) async {
    if (method != 'gcash') {
      throw ArgumentError.value(method, 'method');
    }
    final row = await _client
        .from('payment_qr_settings')
        .select('${method}_qr_path')
        .eq('id', 1)
        .maybeSingle();
    final path = row?['${method}_qr_path'] as String?;
    if (path == null || path.isEmpty) return null;
    return _client.storage.from('payment-qrs').createSignedUrl(path, 60 * 60);
  }

  Future<void> submitManualQrPayment({
    required String method,
    required String referenceNumber,
    required Uint8List proofBytes,
    required String fileExtension,
  }) async {
    if (method != 'gcash') {
      throw ArgumentError.value(method, 'method');
    }
    if (referenceNumber.trim().length < 4 ||
        referenceNumber.trim().length > 80) {
      throw ArgumentError('Enter a valid payment transaction reference.');
    }
    final extension = fileExtension.toLowerCase();
    final contentType = switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'jpg' || 'jpeg' => 'image/jpeg',
      _ => throw ArgumentError.value(fileExtension, 'fileExtension'),
    };
    if (proofBytes.isEmpty || proofBytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Choose an image smaller than 5 MB.');
    }

    final userId = currentUser.id;
    final proofId =
        '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    final proofPath = '$userId/$proofId.$extension';
    await _client.storage
        .from(_manualPaymentProofBucket)
        .uploadBinary(
          proofPath,
          proofBytes,
          fileOptions: FileOptions(
            contentType: contentType,
            cacheControl: '3600',
            upsert: false,
          ),
        );
    try {
      await _client.from('manual_payment_submissions').insert({
        'user_id': userId,
        'payment_method': '${method}_qr',
        'reference_number': referenceNumber.trim(),
        'proof_path': proofPath,
      });
    } on Exception {
      try {
        await _client.storage.from(_manualPaymentProofBucket).remove([
          proofPath,
        ]);
      } on Exception catch (cleanupError) {
        throw StateError(
          'Payment submission failed and the uploaded proof could not be cleaned up: $cleanupError',
        );
      }
      rethrow;
    }
  }

  Future<FarmerProfile> fetchProfile() async {
    final user = currentUser;
    final metadata = user.userMetadata;
    final fallbackName =
        metadata?['full_name'] as String? ?? metadata?['name'] as String? ?? '';
    final profile = await _localStore.fetchProfile(
      email: user.email ?? '',
      fallbackName: fallbackName,
    );
    return profile.copyWith(
      location: AddressLocationService.cleanAddress(profile.location),
    );
  }

  Future<FarmerProfile> saveProfile(FarmerProfile profile) async {
    final user = currentUser;
    return _localStore.saveProfile(profile: profile, email: user.email ?? '');
  }

  Future<List<FarmExpense>> fetchExpenses() => _localStore.fetchExpenses();

  Future<void> addExpense(FarmExpense expense) =>
      _localStore.addExpense(expense);

  Future<void> appendExpensePlan(List<FarmExpense> expenses) =>
      _localStore.appendExpensePlan(expenses);

  Future<PlanUsage> fetchExpensePlanUsage() async {
    final response = await _client.rpc('get_expense_plan_usage');
    final remoteUsage = PlanUsage.fromJson(
      Map<String, dynamic>.from(response as Map),
    );
    return _localStore.fetchExpensePlanUsage(isPremium: remoteUsage.isPremium);
  }

  Future<PlanUsage> saveExpensePlan(List<FarmExpense> expenses) async {
    final usage = await fetchExpensePlanUsage();
    return _localStore.saveExpensePlan(expenses, isPremium: usage.isPremium);
  }

  Future<List<SavedFertilizerPlan>> fetchFertilizerPlans() =>
      _localStore.fetchFertilizerPlans();

  Future<void> saveFertilizerPlan(SavedFertilizerPlan plan) =>
      _localStore.saveFertilizerPlan(plan);

  Future<List<FertilizerOption>> fetchFertilizerCatalog() async {
    final rows = await _client
        .from('fertilizer_catalog')
        .select('name, rate_per_hectare, price_per_bag')
        .eq('active', true)
        .order('sort_order');
    return rows
        .map(
          (row) => FertilizerOption(
            name: row['name'] as String,
            ratePerHectare: _asDouble(row['rate_per_hectare']),
            pricePerBag: _asDouble(row['price_per_bag']),
          ),
        )
        .toList();
  }

  Future<List<String>> fetchReferenceOptions(String type) async {
    if (type != 'crop' && type != 'soil') {
      throw ArgumentError.value(type, 'type', 'Expected crop or soil.');
    }
    final rows = await _client
        .from('reference_options')
        .select('name')
        .eq('option_type', type)
        .eq('active', true)
        .order('sort_order');
    return rows.map((row) => row['name'] as String).toList();
  }

  static double _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    return double.parse('$value');
  }
}
