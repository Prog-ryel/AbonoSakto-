import 'package:supabase_flutter/supabase_flutter.dart';

typedef FertilizerChatInvoker = Future<Object?> Function(
  Map<String, Object?> request,
);

class FertilizerChatService {
  FertilizerChatService({FertilizerChatInvoker? invoke})
    : _invoke = invoke ?? _invokeSupabaseFunction;

  final FertilizerChatInvoker _invoke;

  Future<String> ask({
    required String question,
    required List<Map<String, Object?>> history,
    required String language,
  }) async {
    late final Object? result;
    try {
      result = await _invoke({
        'question': question,
        'history': history,
        'language': language,
      });
    } on FunctionException catch (error) {
      if (error.status == 404) {
        throw const FertilizerChatException(
          'The AI chatbot service is not available yet. Please try again later.',
        );
      }
      final details = error.details;
      if (details is Map<String, dynamic> &&
          details['error'] is String &&
          (details['error'] as String).trim().isNotEmpty) {
        throw FertilizerChatException((details['error'] as String).trim());
      }
      if (error.status == 401) {
        throw const FertilizerChatException(
          'Sign in again to use the AI chatbot.',
        );
      }
      if (error.status == 403) {
        throw const FertilizerChatException(
          'The AI chatbot is available to Premium users only.',
        );
      }
      if (error.status == 503) {
        throw const FertilizerChatException(
          'AI is not configured yet. Please contact the app administrator.',
        );
      }
      throw const FertilizerChatException(
        'Could not reach the AI chatbot. Check your connection and try again.',
      );
    }

    if (result is! Map<String, dynamic>) {
      throw const FertilizerChatException(
        'The AI chatbot returned an invalid response. Please try again.',
      );
    }
    final answer = result['answer'];
    if (answer is! String || answer.trim().isEmpty) {
      final error = result['error'];
      if (error is String && error.trim().isNotEmpty) {
        throw FertilizerChatException(error.trim());
      }
      throw const FertilizerChatException(
        'The AI chatbot did not return an answer. Please try again.',
      );
    }
    return answer.trim();
  }

  static Future<Object?> _invokeSupabaseFunction(
    Map<String, Object?> request,
  ) async {
    final response = await Supabase.instance.client.functions.invoke(
      'fertilizer-chat',
      body: request,
    );
    return response.data;
  }
}

class FertilizerChatException implements Exception {
  const FertilizerChatException(this.message);

  final String message;

  @override
  String toString() => message;
}
