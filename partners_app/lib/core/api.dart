import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config.dart';
import 'l10n.dart';
import 'prefs.dart';

/// An error the user can read (server message in their language).
class ApiError implements Exception {
  ApiError(this.message, {this.status = 0, this.code});
  final String message;
  final int status;
  final String? code;
  bool get offline => status == 0;
  @override
  String toString() => message;
}

/// The marketer's API (users' server, /partners). Access token in memory,
/// refresh token in secure storage; a 401 refreshes once and retries.
class Api {
  Api(this._lang) {
    _dio = Dio(BaseOptions(
      baseUrl: AppConfig.api,
      connectTimeout: const Duration(seconds: 12),
      receiveTimeout: const Duration(seconds: 30),
      headers: {'Accept': 'application/json'},
    ));
  }

  final String Function() _lang;
  late final Dio _dio;
  String? _access;
  Completer<bool>? _refreshing;

  /// Called when the session cannot be renewed (signed out elsewhere, suspended).
  void Function(ApiError e)? onSessionLost;

  Future<void> setTokens(Map<String, dynamic> t) async {
    _access = t['access_token'] as String?;
    await Prefs.write('refresh', t['refresh_token'] as String?);
  }

  Future<void> clear() async {
    _access = null;
    await Prefs.write('refresh', null);
  }

  Future<bool> get hasSession async => (await Prefs.read('refresh')) != null;

  Future<bool> refresh() async {
    if (_refreshing != null) return _refreshing!.future;
    final c = _refreshing = Completer<bool>();
    try {
      final rt = await Prefs.read('refresh');
      if (rt == null) {
        c.complete(false);
        return false;
      }
      final r = await _dio.post('/partners/auth/refresh', data: {'refresh_token': rt});
      await setTokens(Map<String, dynamic>.from(r.data['data'] as Map));
      c.complete(true);
      return true;
    } on DioException catch (e) {
      final err = _error(e);
      if (err.status == 401 || err.status == 403) {
        await clear();
        onSessionLost?.call(err);
        c.complete(false);
        return false;
      }
      c.completeError(err);
      rethrow;
    } finally {
      _refreshing = null;
    }
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) => _call('GET', path, query: query);
  Future<dynamic> post(String path, [Object? body]) => _call('POST', path, body: body ?? const {});
  Future<dynamic> put(String path, [Object? body]) => _call('PUT', path, body: body ?? const {});
  Future<dynamic> delete(String path) => _call('DELETE', path);

  /// Multipart upload of one file (agreement pictures).
  Future<dynamic> upload(String path, Map<String, String> fields, List<int> bytes, String fileName) =>
      _call('POST', path, body: FormData.fromMap({...fields, 'file': MultipartFile.fromBytes(bytes, filename: fileName)}));

  /// Saves a public file of the server (the app's own update).
  Future<void> download(String path, String savePath, {void Function(double)? onProgress}) async {
    try {
      await _dio.download(path, savePath,
          options: Options(receiveTimeout: const Duration(minutes: 15)),
          onReceiveProgress: (a, b) => onProgress?.call(b <= 0 ? 0 : (a / b).clamp(0, 1).toDouble()));
    } on DioException catch (e) {
      throw _error(e);
    }
  }

  Future<List<int>> bytes(String path) async {
    final r = await _send('GET', path, bytes: true);
    return (r.data as List).cast<int>();
  }

  Future<dynamic> _call(String method, String path, {Map<String, dynamic>? query, Object? body}) async {
    final r = await _send(method, path, query: query, body: body);
    final d = r.data;
    if (d is Map && d.containsKey('data') && d.containsKey('success')) return d['data'];
    return d;
  }

  Future<Response<dynamic>> _send(String method, String path,
      {Map<String, dynamic>? query, Object? body, bool bytes = false, bool retried = false}) async {
    try {
      return await _dio.request<dynamic>(path,
          data: method == 'GET' ? null : body,
          queryParameters: query,
          options: Options(
            method: method,
            responseType: bytes ? ResponseType.bytes : ResponseType.json,
            headers: {
              if (_access != null) 'Authorization': 'Bearer $_access',
              'Accept-Language': _lang(),
              // The phone's clock: Sara's «وقت التسويق» reminders go by it.
              'X-Tz-Offset': '${DateTime.now().timeZoneOffset.inMinutes}',
            },
          ));
    } on DioException catch (e) {
      final auth = path.startsWith('/partners/auth/');
      if (e.response?.statusCode == 401 && !retried && !auth) {
        if (await refresh()) return _send(method, path, query: query, body: body is FormData ? body.clone() : body, bytes: bytes, retried: true);
      }
      throw _error(e);
    }
  }

  ApiError _error(DioException e) {
    final lang = _lang();
    final res = e.response;
    if (res == null) return ApiError(trIn(lang, 'netError'));
    final d = res.data;
    String? msg;
    String? code;
    dynamic detail = d is Map ? (d['detail'] ?? d) : null;
    if (detail is Map) {
      code = detail['code']?.toString();
      msg = (lang == 'en' ? detail['message_en'] : detail['message_ar'])?.toString() ?? detail['message']?.toString();
    } else if (detail is String) {
      msg = detail;
    } else if (detail is List && detail.isNotEmpty) {
      msg = trIn(lang, 'fillAll');
    }
    if ((msg == null || msg.isEmpty) && d is Map) msg = d['message']?.toString();
    return ApiError(msg == null || msg.isEmpty ? trIn(lang, 'error') : msg, status: res.statusCode ?? 0, code: code);
  }
}

final apiProvider = Provider<Api>((ref) => Api(() => ref.read(localeProvider)));
