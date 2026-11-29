import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/komara_motion.dart';
import '../../core/theme/typography.dart';

/// Shared Editorial Cover artwork widget with Hero transition, crisp 16dp geometry,
/// tactile spring press-scale, RepaintBoundary isolation, and animated selection state.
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
    return RepaintBoundary(
      child: KomaraPressScale(
        onTap: onTap,
        onLongPress: onLongPress,
        haptic: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: aspectRatio,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  borderRadius: KomaraRadii.cardBorder,
                  border: Border.all(
                    color: selected
                        ? scheme.primary
                        : scheme.outlineVariant.withValues(alpha: 0.7),
                    width: selected ? 2.2 : 1,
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
                    // Subtle bottom scrim for visual grounding without clutter
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 36,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.34),
                            ],
                          ),
                        ),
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
                            borderRadius: BorderRadius.circular(8),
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
                            color: Colors.black.withValues(alpha: 0.68),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.download_done_rounded,
                            size: 13,
                            color: KomaraColors.onSurfaceSoft,
                          ),
                        ),
                      ),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: AnimatedScale(
                        scale: selected ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutBack,
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: scheme.primary,
                          child: const Icon(Icons.check_rounded, size: 15, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              work.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(height: 1.22),
            ),
          ],
        ),
      ),
    );
  }
}

/// Memory-optimized cover renderer (`memCacheWidth: 360`, smooth fade-in, shimmer placeholder).
class KomaraCoverImage extends StatelessWidget {
  final String coverUrl;
  final String title;
  final WorkMedium medium;
  final int memCacheWidth;

  const KomaraCoverImage({
    super.key,
    required this.coverUrl,
    required this.title,
    this.medium = WorkMedium.manga,
    this.memCacheWidth = 360,
  });

  @override
  Widget build(BuildContext context) {
    if (coverUrl.startsWith('http')) {
      return CachedNetworkImage(
        imageUrl: coverUrl,
        fit: BoxFit.cover,
        memCacheWidth: memCacheWidth,
        fadeInDuration: const Duration(milliseconds: 220),
        fadeOutDuration: const Duration(milliseconds: 120),
        placeholder: (_, __) => const KomaraShimmer(),
        errorWidget: (_, __, ___) => _EditorialMonogramPoster(title: title, medium: medium),
      );
    }
    if (coverUrl.isNotEmpty && File(coverUrl).existsSync()) {
      return Image.file(
        File(coverUrl),
        fit: BoxFit.cover,
        cacheWidth: memCacheWidth,
      );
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
    const palettes = [
      [Color(0xFF222634), Color(0xFF141720)],
      [Color(0xFF2B2127), Color(0xFF171317)],
      [Color(0xFF1E292A), Color(0xFF121819)],
      [Color(0xFF272434), Color(0xFF15131D)],
    ];
    final colors = palettes[hash % palettes.length];
    final initial = title.trim().isNotEmpty ? title.trim()[0].toUpperCase() : 'K';

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(11),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(5),
              ),
              child: Text(
                medium.label.toUpperCase(),
                style: const TextStyle(
                  color: KomaraColors.onSurfaceMuted,
                  fontSize: 8.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            const Spacer(),
            Text(
              initial,
              style: Theme.of(context).textTheme.displayLarge?.copyWith(
                    color: KomaraColors.onSurfaceSoft.withValues(alpha: 0.14),
                    fontSize: 42,
                    height: 1.0,
                  ),
            ),
            const SizedBox(height: 2),
            Text(
              title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: KomaraColors.onSurfaceSoft,
                    height: 1.2,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Smoothly animated Incognito-aware AppBar: crossfades background to `incognitoTint` (#2B2338)
/// and animates the `"Incognito"` pill in/out without jarring jumps.
PreferredSizeWidget buildKomaraAppBar({
  required BuildContext context,
  required Widget title,
  required bool incognito,
  List<Widget> actions = const [],
  PreferredSizeWidget? bottom,
}) {
  final baseBg = Theme.of(context).scaffoldBackgroundColor;
  final targetBg = incognito ? KomaraColors.incognitoTint : baseBg;

  return PreferredSize(
    preferredSize: Size.fromHeight(
      kToolbarHeight + (bottom?.preferredSize.height ?? 0),
    ),
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      color: targetBg,
      child: AppBar(
        backgroundColor: Colors.transparent,
        title: Row(
          children: [
            Flexible(child: title),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: incognito
                  ? Padding(
                      padding: const EdgeInsets.only(left: 10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: KomaraColors.tertiaryAmber.withValues(alpha: 0.18),
                          borderRadius: KomaraRadii.pillBorder,
                          border: Border.all(
                            color: KomaraColors.tertiaryAmber.withValues(alpha: 0.55),
                          ),
                        ),
                        child: const Text(
                          'Incognito',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.2,
                            color: KomaraColors.tertiaryAmber,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
        actions: actions,
        bottom: bottom,
      ),
    ),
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
