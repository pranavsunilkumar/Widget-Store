import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// A failed call to the backend, with a message that is safe to show the user.
class ApiException implements Exception {
  const ApiException(this.message, {this.statusCode});

  final String message;

  /// Null when the server could not be reached at all.
  final int? statusCode;

  bool get isUnauthorized => statusCode == 401;

  /// Builds an exception from a non-success response. FastAPI puts its message
  /// in `detail`, either as a string or (for validation errors) a list.
  factory ApiException.fromResponse(http.Response r) {
    var message = 'Request failed (${r.statusCode})';
    try {
      final body = jsonDecode(r.body);
      final detail = body is Map ? body['detail'] : null;
      if (detail is String && detail.isNotEmpty) {
        message = detail;
      } else if (detail is List && detail.isNotEmpty && detail.first is Map) {
        message = (detail.first as Map)['msg']?.toString() ?? message;
      }
    } on FormatException {
      // Not JSON; keep the generic message.
    }
    return ApiException(message, statusCode: r.statusCode);
  }

  /// Wraps connection-level failures (offline, server down, timeout).
  factory ApiException.network(Object error) {
    if (error is ApiException) return error;
    if (error is TimeoutException || error is SocketException || error is http.ClientException) {
      return const ApiException("Can't reach the server. Is the backend running and the phone connected?");
    }
    return ApiException('Unexpected error: $error');
  }

  @override
  String toString() => message;
}
