import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../app/theme/komico_theme.dart';
import '../fetcher/mihon_source.dart';

/// Cloudflare Bypass WebView (Section 8.3):
/// Opens when an extension returns HTTP 403/503, lets the user pass the challenge,
/// extracts cookies via `CookieManager.instance().getCookies(url)`, syncs them to
/// Kotlin OkHttp `SharedCookieJar` via `syncCookies`, and returns `true` to retry.
class CloudflareWebViewDialog extends StatefulWidget {
  const CloudflareWebViewDialog({
    super.key,
    required this.targetUrl,
    required this.mihonBridge,
  });

  final String targetUrl;
  final MihonBridgeClient mihonBridge;

  static Future<bool> solve(
    BuildContext context, {
    required String targetUrl,
    required MihonBridgeClient mihonBridge,
  }) async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CloudflareWebViewDialog(
          targetUrl: targetUrl,
          mihonBridge: mihonBridge,
        ),
      ),
    );
    return result ?? false;
  }

  @override
  State<CloudflareWebViewDialog> createState() => _CloudflareWebViewDialogState();
}

class _CloudflareWebViewDialogState extends State<CloudflareWebViewDialog> {
  double _progress = 0;
  bool _syncing = false;
  bool _closed = false;
  WebUri? _currentUrl;

  Future<void> _syncAndClose([WebUri? overrideUrl]) async {
    if (_syncing || _closed) return;
    setState(() => _syncing = true);
    try {
      final webUri = overrideUrl ?? _currentUrl ?? WebUri(widget.targetUrl);
      final cookies = await CookieManager.instance().getCookies(url: webUri);
      final payload = cookies
          .map(
            (c) => <String, dynamic>{
              'name': c.name,
              'value': c.value?.toString() ?? '',
              'domain': c.domain,
              'path': c.path ?? '/',
              'isSecure': c.isSecure ?? true,
              'isHttpOnly': c.isHttpOnly ?? false,
              'expiresDate': c.expiresDate,
            },
          )
          .toList();
      await widget.mihonBridge.syncCookies(webUri.toString(), payload);
      if (mounted && !_closed) {
        _closed = true;
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not sync cookies: $e')),
        );
      }
    } finally {
      if (mounted && !_closed) setState(() => _syncing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KomicoPalette.canvas,
      appBar: AppBar(
        backgroundColor: KomicoPalette.canvas,
        title: const Text('Verify Access'),
        actions: [
          TextButton(
            onPressed: _syncing ? null : () => _syncAndClose(),
            child: Text(
              _syncing ? 'Syncing…' : 'Done',
              style: const TextStyle(color: KomicoPalette.primaryAccent, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_progress < 1.0)
            LinearProgressIndicator(
              value: _progress,
              color: KomicoPalette.primaryAccent,
              backgroundColor: Colors.white12,
            ),
          Expanded(
            child: InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.targetUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                domStorageEnabled: true,
                thirdPartyCookiesEnabled: true,
              ),
              onProgressChanged: (_, progress) {
                if (mounted) {
                  setState(() => _progress = progress / 100.0);
                }
              },
              onLoadStop: (controller, url) async {
                if (url != null) _currentUrl = url;
                if (!mounted || _syncing || _closed) return;
                try {
                  final title = (await controller.getTitle())?.toLowerCase() ?? '';
                  if (!title.contains('just a moment') && !title.contains('attention required')) {
                    // Automatically sync clearance cookies when challenge completes.
                    final target = url ?? _currentUrl ?? WebUri(widget.targetUrl);
                    final cookies = await CookieManager.instance().getCookies(url: target);
                    if (cookies.any((c) => c.name == 'cf_clearance')) {
                      await _syncAndClose(target);
                    }
                  }
                } catch (_) {}
              },
            ),
          ),
        ],
      ),
    );
  }
}
