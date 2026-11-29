import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';

/// Shared Editorial Cover artwork widget with Hero transition and crisp 16dp radius.
class KomaraCoverCard extends StatelessWidget {
  final WorkRecord work;
  final double aspectRatio;
  final int? unreadCount;
  final bool hasDownloads;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const KomaraCoverCard({
    super.key,
    required this.work,
    this.aspectRatio = 0.68,
    this.unreadCount,
    this.hasDownloads = false,
    this.selected = false,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: KomaraRadii.cardBorder,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: aspectRatio,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: KomaraRadii.cardBorder,
                  border: Border.all(
                    color: selected ? scheme.primary : scheme.outlineVariant,
                    width: selected ? 2.5 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Hero(
                      tag: 'cover_${work.workKey}',
                      child: KomaraCoverImage(
                        coverUrl: work.coverUrl,
                        title: work.displayTitle,
                        medium: work.medium,
                      ),
                    ),
                    if (unreadCount != null && unreadCount! > 0)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            borderRadius: KomaraRadii.chipBorder,
                          ),
                          child: Text(
                            '$unreadCount',
                            style: KomaraTypography.numericStyle(
                              const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (hasDownloads)
                      Positioned(
                        right: 8,
                        bottom: 8,
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.download_done_rounded,
                            size: 14,
                            color: KomaraColors.onSurfaceSoft,
                          ),
                        ),
                      ),
                    if (selected)
                      Positioned(
                        top: 8,
                        right: 8,
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: scheme.primary,
                          child: const Icon(Icons.check_rounded, size: 15, color: Colors.white),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              work.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ],
        ),
      ),
    );
  }
}

class KomaraCoverImage extends StatelessWidget {
  final String coverUrl;
  final String title;
  final WorkMedium medium;

  const KomaraCoverImage({
    super.key,
    required this.coverUrl,
    required this.title,
    this.medium = WorkMedium.manga,
  });

  @override
  Widget build(BuildContext context) {
    if (coverUrl.startsWith('http')) {
      return CachedNetworkImage(
        imageUrl: coverUrl,
        fit: BoxFit.cover,
        errorWidget: (_, __, ___) => _EditorialMonogramPoster(title: title, medium: medium),
      );
    }
    if (coverUrl.isNotEmpty && File(coverUrl).existsSync()) {
      return Image.file(File(coverUrl), fit: BoxFit.cover);
    }
    return _EditorialMonogramPoster(title: title, medium: medium);
  }
}

class _EditorialMonogramPoster extends StatelessWidget {
  final String title;
  final WorkMedium medium;

  const _EditorialMonogramPoster({required this.title, required this.medium});

  @override
  Widget build(BuildContext context) {
    final hash = title.codeUnits.fold<int>(0, (acc, c) => acc + c * 31);
    final palettes = [
      [const Color(0xFF232735), const Color(0xFF151822)],
      [const Color(0xFF2D2228), const Color(0xFF171318)],
      [const Color(0xFF1E2B2A), const Color(0xFF121819)],
      [const Color(0xFF2A2636), const Color(0xFF15131E)],
    ];
    final colors = palettes[hash % palettes.length];
    final initial = title.trim().isNotEmpty ? title.trim()[0].toUpperCase() : 'K';

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: KomaraColors.primaryVermilion.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              medium.label.toUpperCase(),
              style: const TextStyle(
                color: KomaraColors.onSurfaceSoft,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          const Spacer(),
          Text(
            initial,
            style: Theme.of(context).textTheme.displayLarge?.copyWith(
                  color: KomaraColors.onSurfaceSoft.withValues(alpha: 0.18),
                  fontSize: 44,
                ),
          ),
          Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: KomaraColors.onSurfaceSoft,
                ),
          ),
        ],
      ),
    );
  }
}

/// Incognito-aware AppBar: tints background to `incognitoTint` (#2B2338) with a
/// compact `"Incognito"` pill whenever Incognito Mode is active.
PreferredSizeWidget buildKomaraAppBar({
  required BuildContext context,
  required Widget title,
  required bool incognito,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
}) {
  return AppBar(
    backgroundColor: incognito ? KomaraColors.incognitoTint : null,
    title: Row(
      children: [
        Flexible(child: title),
        if (incognito) ...[
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: KomaraColors.tertiaryAmber.withValues(alpha: 0.2),
              borderRadius: KomaraRadii.pillBorder,
              border: Border.all(color: KomaraColors.tertiaryAmber.withValues(alpha: 0.6)),
            ),
            child: const Text(
              'Incognito',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: KomaraColors.tertiaryAmber,
              ),
            ),
          ),
        ],
      ],
    ),
    actions: actions,
    bottom: bottom,
  );
}

/// Sandboxed In-App WebView (`/webview`) for Cloudflare clearance and Legal Account logins.
/// Saves authenticated session cookies into Keystore/Keychain via [SecureCookieVault].
class KomaraWebViewScreen extends ConsumerStatefulWidget {
  final String initialUrl;
  final String? sourceId;
  final String title;

  const KomaraWebViewScreen({
    super.key,
    required this.initialUrl,
    this.sourceId,
    this.title = 'In-App WebView',
  });

  @override
  ConsumerState<KomaraWebViewScreen> createState() => _KomaraWebViewScreenState();
}

class _KomaraWebViewScreenState extends ConsumerState<KomaraWebViewScreen> {
  double _progress = 0.0;
  String _currentUrl = '';

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.initialUrl;
  }

  bool _isAllowedScheme(Uri? uri) {
    if (uri == null) return false;
    return uri.scheme == 'https' || uri.scheme == 'http';
  }

  Future<void> _captureSessionCookies() async {
    if (widget.sourceId == null) return;
    final uri = Uri.tryParse(_currentUrl);
    if (!_isAllowedScheme(uri)) return;
    final cookies = await CookieManager.instance().getCookies(url: WebUri(_currentUrl));
    final map = <String, String>{
      for (final c in cookies) c.name: c.value.toString(),
    };
    await ref.read(secureCookieVaultProvider).saveCookies(widget.sourceId!, map);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Encrypted ${map.length} session cookies on-device.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final safeUri = Uri.tryParse(widget.initialUrl);
    final valid = _isAllowedScheme(safeUri);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            Text(
              _currentUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ],
        ),
        actions: [
          if (widget.sourceId != null)
            TextButton.icon(
              onPressed: _captureSessionCookies,
              icon: const Icon(Icons.lock_outline_rounded, size: 18),
              label: const Text('Save Session'),
            ),
        ],
        bottom: _progress < 1.0
            ? PreferredSize(
                preferredSize: const Size.fromHeight(2),
                child: LinearProgressIndicator(value: _progress),
              )
            : null,
      ),
      body: !valid
          ? const Center(child: Text('Blocked unsupported URL scheme (only http/https allowed).'))
          : InAppWebView(
              initialUrlRequest: URLRequest(url: WebUri(widget.initialUrl)),
              initialSettings: InAppWebViewSettings(
                javaScriptEnabled: true,
                useShouldOverrideUrlLoading: true,
                allowFileAccess: false,
                allowContentAccess: false,
              ),
              shouldOverrideUrlLoading: (controller, action) async {
                final uri = action.request.url?.uriValue;
                if (!_isAllowedScheme(uri)) {
                  return NavigationActionPolicy.CANCEL;
                }
                return NavigationActionPolicy.ALLOW;
              },
              onProgressChanged: (_, p) => setState(() => _progress = p / 100.0),
              onLoadStop: (_, url) {
                if (url != null) setState(() => _currentUrl = url.toString());
              },
            ),
    );
  }
}
