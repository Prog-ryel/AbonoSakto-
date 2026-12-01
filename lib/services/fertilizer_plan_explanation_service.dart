import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

typedef FertilizerExplanationInvoker = Future<Object?> Function(
  Map<String, Object?> request,
);

class FertilizerPlanExplanationService {
  static const _cacheLimit = 32;
  static final _answerCache = <String, String>{};

  FertilizerPlanExplanationService({FertilizerExplanationInvoker? invoke})
    : _invoke = invoke ?? _invokeSupabaseFunction;

  final FertilizerExplanationInvoker _invoke;

  Future<String> explain(Map<String, Object?> plan) {
    return _request(plan, responseKey: 'explanation');
  }

  Future<String> ask({
    required Map<String, Object?> plan,
    required String question,
    required List<Map<String, Object?>> history,
  }) {
    return _request({
      'plan': plan,
      'question': question,
      'history': history,
    }, responseKey: 'answer');
  }

  Future<String> _request(
    Map<String, Object?> request, {
    required String responseKey,
  }) async {
    final cacheKey = jsonEncode({
      'responseKey': responseKey,
      'request': request,
    });
    final cachedAnswer = _answerCache[cacheKey];
    if (cachedAnswer != null) return cachedAnswer;

    late final Object? result;
    try {
      result = await _invoke(request);
    } on FunctionException catch (error) {
      final details = error.details;
      if (details is Map<String, dynamic> &&
          details['error'] is String &&
          (details['error'] as String).trim().isNotEmpty) {
        throw FertilizerPlanExplanationException(
          (details['error'] as String).trim(),
        );
      }
      if (error.status == 401) {
        throw const FertilizerPlanExplanationException(
          'Sign in again to use the AI assistant.',
        );
      }
      if (error.status == 503) {
        throw const FertilizerPlanExplanationException(
          'AI is not configured yet. Please contact the app administrator.',
        );
      }
      throw const FertilizerPlanExplanationException(
        'Could not reach the AI service. Check your connection and try again.',
      );
    }
    if (result is! Map<String, dynamic>) {
      throw const FertilizerPlanExplanationException(
        'The AI service returned an invalid response. Please try again.',
      );
    }

    final response =
        result[responseKey] ??
        (responseKey == 'answer' ? result['explanation'] : null);
    if (response is! String || response.trim().isEmpty) {
      final error = result['error'];
      if (error is String && error.trim().isNotEmpty) {
        throw FertilizerPlanExplanationException(error.trim());
      }
      throw const FertilizerPlanExplanationException(
        'The AI did not return an answer. Please try again.',
      );
    }
    final plainAnswer = _removeMarkdown(response);
    _answerCache[cacheKey] = plainAnswer;
    if (_answerCache.length > _cacheLimit) {
      _answerCache.remove(_answerCache.keys.first);
    }
    return plainAnswer;
  }

  static Future<Object?> _invokeSupabaseFunction(
    Map<String, Object?> plan,
  ) async {
    final response = await Supabase.instance.client.functions.invoke(
      'explain-fertilizer-plan',
      body: plan.containsKey('plan') ? plan : {'plan': plan},
    );
    return response.data;
  }
}

String _removeMarkdown(String text) {
  return text
      .replaceAll('*', '')
      .replaceAll('#', '')
      .replaceAll('`', '')
      .trim();
}

class FertilizerPlanExplanationException implements Exception {
  const FertilizerPlanExplanationException(this.message);

  final String message;

  @override
  String toString() => message;
}
