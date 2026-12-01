import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/farm_expense.dart';
import '../models/farmer_profile.dart';
import '../models/plan_usage.dart';
import '../models/saved_fertilizer_plan.dart';

class LocalAppDataStore {
  LocalAppDataStore({required String userId, SharedPreferences? preferences})
    : _key = 'abonosakto_local_data_$userId',
      _providedPreferences = preferences;

  final String _key;
  final SharedPreferences? _providedPreferences;

  Future<SharedPreferences> get _preferences async =>
      _providedPreferences ?? await SharedPreferences.getInstance();

  Future<Map<String, dynamic>> _readData() async {
    final raw = (await _preferences).getString(_key);
    if (raw == null) return <String, dynamic>{};
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Saved local app data is invalid.');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<void> _writeData(Map<String, dynamic> data) async {
    final saved = await (await _preferences).setString(_key, jsonEncode(data));
    if (!saved) throw Exception('Could not save app data on this device.');
  }

  Future<FarmerProfile> fetchProfile({
    required String email,
    required String fallbackName,
  }) async {
    final profile = (await _readData())['profile'];
    if (profile == null) {
      return FarmerProfile(
        name: fallbackName,
        email: email,
        phoneNumber: '',
        location: '',
      );
    }
    final data = Map<String, dynamic>.from(profile as Map);
    final encodedImage = data['profile_image_base64'] as String?;
    return FarmerProfile(
      name: data['name'] as String? ?? fallbackName,
      email: email,
      phoneNumber: data['phone_number'] as String? ?? '',
      location: data['location'] as String? ?? '',
      profileImageBytes: encodedImage == null
          ? null
          : base64Decode(encodedImage),
    );
  }

  Future<FarmerProfile> saveProfile({
    required FarmerProfile profile,
    required String email,
  }) async {
    final data = await _readData();
    final previous = data['profile'] is Map
        ? Map<String, dynamic>.from(data['profile'] as Map)
        : <String, dynamic>{};
    final imageBytes = profile.profileImageBytes;
    data['profile'] = {
      'name': profile.name.trim(),
      'phone_number': profile.phoneNumber.trim(),
      'location': profile.location.trim(),
      'profile_image_base64': imageBytes == null
          ? previous['profile_image_base64']
          : base64Encode(imageBytes),
    };
    await _writeData(data);
    return fetchProfile(email: email, fallbackName: profile.name);
  }

  Future<List<FarmExpense>> fetchExpenses() async {
    final expenses = (await _readData())['expenses'];
    if (expenses == null) return [];
    return (expenses as List)
        .map((expense) => _expenseFromJson(Map<String, dynamic>.from(expense)))
        .toList()
      ..sort(_compareExpenses);
  }

  Future<void> addExpense(FarmExpense expense) async {
    final data = await _readData();
    final expenses = _expenseList(data);
    expenses.add(
      _expenseToJson(
        expense,
        historyGroupId:
            'individual-${DateTime.now().toUtc().microsecondsSinceEpoch}',
      ),
    );
    data['expenses'] = expenses;
    await _writeData(data);
  }

  Future<void> appendExpensePlan(List<FarmExpense> expenses) async {
    final data = await _readData();
    final savedAt = DateTime.now().toUtc();
    final groupId = 'plan-${savedAt.microsecondsSinceEpoch}';
    final savedExpenses = _expenseList(data)
      ..addAll(
        expenses.map(
          (expense) => _expenseToJson(
            expense,
            batchCreatedAt: savedAt,
            historyGroupId: groupId,
          ),
        ),
      );
    data['expenses'] = savedExpenses;
    await _writeData(data);
  }

  Future<PlanUsage> fetchExpensePlanUsage({required bool isPremium}) async {
    final data = await _readData();
    return _planUsage(data, isPremium: isPremium);
  }

  Future<PlanUsage> saveExpensePlan(
    List<FarmExpense> expenses, {
    required bool isPremium,
  }) async {
    final data = await _readData();
    final usage = _planUsage(data, isPremium: isPremium);
    if (usage.freeLimitReached) throw PlanLimitReachedException(usage);

    final savedAt = DateTime.now().toUtc();
    final groupId = 'plan-${savedAt.microsecondsSinceEpoch}';
    data['expenses'] = _expenseList(data)
      ..addAll(
        expenses.map(
          (expense) => _expenseToJson(
            expense,
            batchCreatedAt: savedAt,
            historyGroupId: groupId,
          ),
        ),
      );
    if (!isPremium) {
      final saves = _recentPlanSaves(data);
      saves.add(DateTime.now().toUtc().toIso8601String());
      data['expense_plan_saves'] = saves;
    }
    await _writeData(data);
    return _planUsage(data, isPremium: isPremium);
  }

  Future<List<SavedFertilizerPlan>> fetchFertilizerPlans() async {
    final plans = (await _readData())['fertilizer_plans'];
    if (plans == null) return [];
    return (plans as List)
        .map((plan) => _planFromJson(Map<String, dynamic>.from(plan as Map)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  Future<void> saveFertilizerPlan(SavedFertilizerPlan plan) async {
    final data = await _readData();
    final plans = data['fertilizer_plans'] == null
        ? <dynamic>[]
        : List<dynamic>.from(data['fertilizer_plans'] as List);
    plans.add(_planToJson(plan));
    data['fertilizer_plans'] = plans;
    await _writeData(data);
  }

  List<dynamic> _expenseList(Map<String, dynamic> data) =>
      data['expenses'] == null
      ? <dynamic>[]
      : List<dynamic>.from(data['expenses'] as List);

  List<String> _recentPlanSaves(Map<String, dynamic> data) {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 7));
    final rawSaves = data['expense_plan_saves'];
    if (rawSaves == null) return [];
    return (rawSaves as List)
        .cast<String>()
        .where((value) => DateTime.parse(value).isAfter(cutoff))
        .toList();
  }

  PlanUsage _planUsage(Map<String, dynamic> data, {required bool isPremium}) {
    if (isPremium) return const PlanUsage(usedCount: 0, isPremium: true);
    final saves = _recentPlanSaves(data)
      ..sort((a, b) => DateTime.parse(a).compareTo(DateTime.parse(b)));
    return PlanUsage(
      usedCount: saves.length,
      isPremium: false,
      resetsAt: saves.isEmpty
          ? null
          : DateTime.parse(saves.first).add(const Duration(days: 7)).toLocal(),
    );
  }

  static Map<String, dynamic> _expenseToJson(
    FarmExpense expense, {
    DateTime? batchCreatedAt,
    String? historyGroupId,
  }) => {
    'category': expense.category,
    'item': expense.item,
    'amount': expense.amount,
    'date': expense.date.toIso8601String(),
    'history_group_id': historyGroupId ?? expense.historyGroupId,
    'created_at': (batchCreatedAt ?? expense.createdAt ?? DateTime.now())
        .toUtc()
        .toIso8601String(),
  };

  static FarmExpense _expenseFromJson(Map<String, dynamic> json) => FarmExpense(
    category: json['category'] as String,
    item: json['item'] as String,
    amount: (json['amount'] as num).round(),
    date: DateTime.parse(json['date'] as String),
    createdAt: DateTime.parse(json['created_at'] as String),
    historyGroupId: json['history_group_id'] as String?,
  );

  static int _compareExpenses(FarmExpense a, FarmExpense b) {
    final dateComparison = b.date.compareTo(a.date);
    if (dateComparison != 0) return dateComparison;
    return (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0));
  }

  static Map<String, dynamic> _planToJson(SavedFertilizerPlan plan) => {
    'date': plan.date.toIso8601String(),
    'crop': plan.crop,
    'soil': plan.soil,
    'area_hectares': plan.areaHectares,
    'target_yield': plan.targetYield,
    'seed_quantity_kg': plan.seedQuantityKg,
    'seed_price_per_kg': plan.seedPricePerKg,
    'fertilizer': plan.fertilizer,
    'fertilizer_quantity_kg': plan.fertilizerQuantityKg,
    'fertilizer_price_per_bag': plan.fertilizerPricePerBag,
    'laborers': plan.laborers,
    'labor_days': plan.laborDays,
    'daily_labor_cost': plan.dailyLaborCost,
    'machinery': plan.machinery,
    'fuel_liters': plan.fuelLiters,
    'fuel_price_per_liter': plan.fuelPricePerLiter,
    'application_rate_per_hectare': plan.applicationRatePerHectare,
    'calculator_fertilizer_cost': plan.calculatorFertilizerCost,
    'calculator_seed_cost': plan.calculatorSeedCost,
    'calculator_other_cost': plan.calculatorOtherCost,
    'calculator_budget': plan.calculatorBudget,
  };

  static SavedFertilizerPlan _planFromJson(Map<String, dynamic> json) =>
      SavedFertilizerPlan(
        date: DateTime.parse(json['date'] as String),
        crop: json['crop'] as String,
        soil: json['soil'] as String,
        areaHectares: _asDouble(json['area_hectares']),
        targetYield: _asDouble(json['target_yield']),
        seedQuantityKg: _asDouble(json['seed_quantity_kg']),
        seedPricePerKg: _asDouble(json['seed_price_per_kg']),
        fertilizer: json['fertilizer'] as String,
        fertilizerQuantityKg: _asDouble(json['fertilizer_quantity_kg']),
        fertilizerPricePerBag: _asDouble(json['fertilizer_price_per_bag']),
        laborers: (json['laborers'] as num).toInt(),
        laborDays: (json['labor_days'] as num).toInt(),
        dailyLaborCost: _asDouble(json['daily_labor_cost']),
        machinery: json['machinery'] as String,
        fuelLiters: _asDouble(json['fuel_liters']),
        fuelPricePerLiter: _asDouble(json['fuel_price_per_liter']),
        applicationRatePerHectare: _asNullableDouble(
          json['application_rate_per_hectare'],
        ),
        calculatorFertilizerCost: _asNullableDouble(
          json['calculator_fertilizer_cost'],
        ),
        calculatorSeedCost: _asNullableDouble(json['calculator_seed_cost']),
        calculatorOtherCost: _asNullableDouble(json['calculator_other_cost']),
        calculatorBudget: _asNullableDouble(json['calculator_budget']),
      );

  static double _asDouble(Object? value) =>
      value is num ? value.toDouble() : double.parse('$value');

  static double? _asNullableDouble(Object? value) =>
      value == null ? null : _asDouble(value);
}
