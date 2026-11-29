import 'dart:async';
import 'package:dio/dio.dart';

/// Rate-limit-aware Dio interceptor reading `X-RateLimit-Remaining` and `Retry-After`.
/// Automatically throttles for both standard (90 req/min) and degraded (30 req/min)
/// AniList GraphQL windows and backs off cleanly on HTTP 429.
class RateLimitInterceptor extends Interceptor {
  final int maxRetries;
  final Future<void> Function(Duration) sleep;
  final void Function(RateLimitSnapshot)? onStatusUpdate;

  int remaining = 90;
  int limit = 90;
  DateTime? nextAllowedAt;

  RateLimitInterceptor({
    this.maxRetries = 3,
    Future<void> Function(Duration)? sleep,
    this.onStatusUpdate,
  }) : sleep = sleep ?? Future<void>.delayed;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final now = DateTime.now();
    if (nextAllowedAt != null && now.isBefore(nextAllowedAt!)) {
      await sleep(nextAllowedAt!.difference(now));
    }
    if (remaining <= 2) {
      await sleep(const Duration(milliseconds: 1200));
    }
    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) {
    _updateFromHeaders(response.headers);
    handler.next(response);
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final statusCode = err.response?.statusCode;
    if (err.response != null) {
      _updateFromHeaders(err.response!.headers);
    }

    if (statusCode == 429) {
      final attempt = (err.requestOptions.extra['_rl_attempt'] as int? ?? 0) + 1;
      if (attempt <= maxRetries) {
        final retryAfterSec = _parseRetryAfterSeconds(err.response?.headers) ?? (2 * attempt);
        final wait = Duration(seconds: retryAfterSec.clamp(1, 60));
        nextAllowedAt = DateTime.now().add(wait);
        onStatusUpdate?.call(
          RateLimitSnapshot(
            remaining: 0,
            limit: limit,
            throttledUntil: nextAllowedAt,
          ),
        );
        await sleep(wait);

        final retryOptions = err.requestOptions;
        retryOptions.extra['_rl_attempt'] = attempt;
        try {
          final dio = Dio(BaseOptions(baseUrl: retryOptions.baseUrl));
          final response = await dio.fetch(retryOptions);
          handler.resolve(response);
          return;
        } catch (retryErr) {
          if (retryErr is DioException) {
            handler.next(retryErr);
            return;
          }
        }
      }
    }
    handler.next(err);
  }

  void _updateFromHeaders(Headers headers) {
    final remStr = headers.value('x-ratelimit-remaining');
    final limStr = headers.value('x-ratelimit-limit');
    if (remStr != null) {
      remaining = int.tryParse(remStr) ?? remaining;
    }
    if (limStr != null) {
      limit = int.tryParse(limStr) ?? limit;
    }
    onStatusUpdate?.call(
      RateLimitSnapshot(
        remaining: remaining,
        limit: limit,
        throttledUntil: nextAllowedAt,
      ),
    );
  }

  int? _parseRetryAfterSeconds(Headers? headers) {
    final val = headers?.value('retry-after');
    if (val == null) return null;
    return int.tryParse(val.trim());
  }
}

class RateLimitSnapshot {
  final int remaining;
  final int limit;
  final DateTime? throttledUntil;

  const RateLimitSnapshot({
    required this.remaining,
    required this.limit,
    this.throttledUntil,
  });

  bool get isDegraded => limit <= 35;
}
