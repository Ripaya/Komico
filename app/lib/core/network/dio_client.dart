import 'package:dio/dio.dart';
import 'doh_resolver.dart';
import 'rate_limit_interceptor.dart';

/// Shared Komara HTTP client with rate-limit interceptor, DoH configuration,
/// and per-page header forwarding for hotlink-protected comic sources.
class KomaraHttpClient {
  final Dio dio;
  final RateLimitInterceptor rateLimitInterceptor;
  final DohResolver dohResolver;

  KomaraHttpClient._({
    required this.dio,
    required this.rateLimitInterceptor,
    required this.dohResolver,
  });

  factory KomaraHttpClient({
    void Function(RateLimitSnapshot)? onRateLimit,
    DohProvider dohProvider = DohProvider.disabled,
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        headers: const {
          'User-Agent': 'Komara/1.0 (Flutter; +https://github.com/komara-app)',
          'Accept': 'application/json',
        },
      ),
    );
    final rl = RateLimitInterceptor(onStatusUpdate: onRateLimit);
    dio.interceptors.add(rl);
    return KomaraHttpClient._(
      dio: dio,
      rateLimitInterceptor: rl,
      dohResolver: DohResolver(activeProvider: dohProvider),
    );
  }
}
