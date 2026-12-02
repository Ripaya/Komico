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

  Future<void> _syncAndClose() async {
    setState(() => _syncing = true);
    try {
      final webUri = WebUri(widget.targetUrl);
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
      await widget.mihonBridge.syncCookies(widget.targetUrl, payload);
      if (mounted) Navigator.of(context).pop(true);
    } finally {
      if (mounted) setState(() => _syncing = false);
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
            onPressed: _syncing ? null : _syncAndClose,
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
                setState(() => _progress = progress / 100.0);
              },
              onLoadStop: (controller, url) async {
                final title = (await controller.getTitle())?.toLowerCase() ?? '';
                if (!title.contains('just a moment') && !title.contains('attention required')) {
                  // Automatically sync clearance cookies when challenge completes.
                  final cookies = await CookieManager.instance().getCookies(
                    url: url ?? WebUri(widget.targetUrl),
                  );
                  if (cookies.any((c) => c.name == 'cf_clearance')) {
                    await _syncAndClose();
                  }
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}
