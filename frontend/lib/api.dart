import 'dart:convert';
import 'dart:math';
import 'package:http/browser_client.dart';

/// A safe API failure carries an HTTP status and readable message so pages can
/// redirect guests without exposing SQL or server exception details.
class ApiError implements Exception {
  final int status;
  final String message;
  const ApiError(this.status, this.message);

  /// Returns the safe API error message without internal exception details.
  /// No inputs or state changes; makes form and network failures understandable
  /// while preserving the requirement for secure public error handling.
  @override
  String toString() => message;
}

/// Central one-origin client owns the safe profile and CSRF token. Authentication
/// cookies stay HttpOnly; no credentials are stored in browser local storage.
class Api {
  static final client = BrowserClient()..withCredentials = true;
  static String token = '';
  static Map<String, dynamic>? user;

  /// Sends method/path and optional JSON data; returns decoded JSON or ApiError.
  /// Unsafe methods include the synchronizer token; writes are never retried blindly.
  static Future<dynamic> call(String method, String path, [Map<String, dynamic>? data]) async {
    final uri = Uri.base.resolve(
      '/api$path',
    ); // Relative paths keep frontend and API on one origin.
    final headers = {
      'Content-Type': 'application/json',
      if (method != 'GET') 'X-CSRF-Token': token,
    };
    final response = switch (method) {
      'GET' => await client.get(uri),
      'POST' => await client.post(uri, headers: headers, body: jsonEncode(data ?? {})),
      'PUT' => await client.put(uri, headers: headers, body: jsonEncode(data ?? {})),
      'PATCH' => await client.patch(uri, headers: headers, body: jsonEncode(data ?? {})),
      'DELETE' => await client.delete(uri, headers: headers),
      _ => throw ArgumentError('Unsupported method'),
    };
    final result = jsonDecode(response.body);
    if (response.statusCode >= 400)
      throw ApiError(response.statusCode, result['error'] ?? 'Request failed.');
    if (result is Map && result['csrfToken'] != null) token = result['csrfToken'];
    return result;
  }

  /// Restores token/profile on startup; no inputs, updates shared session state.
  /// Only a 401 means guest: database and network failures remain visible.
  static Future<void> restore() async {
    await call('GET', '/session');
    try {
      user = Map<String, dynamic>.from((await call('GET', '/auth/me'))['user']);
    } on ApiError catch (error) {
      if (error.status != 401) rethrow;
      user = null;
    }
  }

  /// Returns a secure random version-4 UUID, with no inputs, for checkout retry
  /// deduplication. One form retains this key until its order succeeds.
  static String orderKey() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes.map((value) => value.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
