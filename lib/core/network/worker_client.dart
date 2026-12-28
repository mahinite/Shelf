import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Singleton client for communicating with the Cloudflare Worker that proxies
/// requests to Backblaze B2 and handles account management. It uses the
/// Supabase session access token for authentication.
class WorkerClient {
  // Private constructor
  WorkerClient._();

  static final WorkerClient instance = WorkerClient._();

  // Resolve the base URL once on first use, stripping any trailing slash.
  final String _baseUrl = (dotenv.env['WORKER_BASE_URL'] ??
          (throw Exception('WORKER_BASE_URL not set in .env')))
      .replaceFirst(RegExp(r'/+$'), '');

  /// Obtain the current Supabase session access token.
  String _accessToken() {
    final token = Supabase.instance.client.auth.currentSession?.accessToken;
    if (token == null) throw Exception('Not authenticated: no Supabase session');
    return token;
  }

  /// PUT bytes to the worker at `$baseUrl/files/<objectPath>`.
  /// Throws a descriptive exception on failure.
  Future<void> putBytes({
    required String objectPath,
    required Uint8List bytes,
    required String contentType,
  }) async {
    const maxAttempts = 3;
    const backoffs = [Duration(seconds: 1), Duration(seconds: 2)];

    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 15);

      try {
        final uri = Uri.parse('$_baseUrl/files/$objectPath');
        final request = await client.putUrl(uri);
        request.headers.set('Authorization', 'Bearer ${_accessToken()}');
        request.headers.set('Content-Type', contentType);
        request.contentLength = bytes.length;
        request.add(bytes);

        final response = await request.close().timeout(const Duration(seconds: 180));
        final body = await response.transform(utf8.decoder).join().timeout(const Duration(seconds: 180));

        if (response.statusCode < 200 || response.statusCode >= 300) {
          final shouldRetry = response.statusCode == 500 ||
                             response.statusCode == 502 ||
                             response.statusCode == 503 ||
                             response.statusCode == 504 ||
                             response.statusCode == 429;

          if (!shouldRetry || attempt == maxAttempts) {
            throw Exception('Worker PUT failed ${response.statusCode}: $body');
          }

          await Future.delayed(backoffs[attempt - 1]);
          continue;
        }

        return;
      } on SocketException catch (e) {
        if (attempt == maxAttempts) throw Exception('Worker PUT failed: $e');
        await Future.delayed(backoffs[attempt - 1]);
      } on HttpException catch (e) {
        if (attempt == maxAttempts) throw Exception('Worker PUT failed: $e');
        await Future.delayed(backoffs[attempt - 1]);
      } on TimeoutException catch (e) {
        if (attempt == maxAttempts) throw Exception('Worker PUT failed: $e');
        await Future.delayed(backoffs[attempt - 1]);
      } finally {
        client.close(force: true);
      }
    }
  }

  /// GET bytes from the worker at `$baseUrl/files/<objectPath>`.
  /// Returns the response body as [Uint8List] or throws on error.
  Future<Uint8List> getBytes(String objectPath) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$_baseUrl/files/$objectPath');
      final request = await client.getUrl(uri);
      request.headers.set('Authorization', 'Bearer ${_accessToken()}');
      final response =
          await request.close().timeout(const Duration(seconds: 60));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 30));
        throw Exception('Worker GET failed ${response.statusCode}: $body');
      }
      final List<int> data = await response
          .expand((b) => b)
          .toList()
          .timeout(const Duration(seconds: 120));
      return Uint8List.fromList(data);
    } finally {
      client.close(force: true);
    }
  }

  /// Deletes the current user's account via the Worker.
  /// Calls DELETE /account with the current session's access token.
  /// The Worker resolves the user ID from the token and uses the service role key.
  Future<void> deleteAccount() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final uri = Uri.parse('$_baseUrl/account');
      final request = await client.deleteUrl(uri);
      request.headers.set('Authorization', 'Bearer ${_accessToken()}');
      final response =
          await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final body = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 30));
        throw Exception(
          'Worker DELETE account failed ${response.statusCode}: $body',
        );
      }
      await response.drain().timeout(const Duration(seconds: 30));
    } finally {
      client.close(force: true);
    }
  }
}
