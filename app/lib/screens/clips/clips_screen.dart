import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../app/theme/komico_theme.dart';
import '../../modules/fetcher/clips_fetcher.dart';
import '../../modules/fetcher/fetcher_providers.dart';
import '../../modules/manager/manager_providers.dart';
import '../../modules/manager/models.dart';

/// Tab 2: Clips [Alpha] (Section 7)
/// Full-screen vertical PageView.builder with preloading of the next 2 videos via
/// Atom RSS + youtube_explode_dart + media_kit, minimal overlay, subtle top-left ALPHA badge,
/// mute/unmute button, and royal blue "Read Now" pill button bridging straight into Browse Global Search.
class ClipsScreen extends ConsumerStatefulWidget {
  const ClipsScreen({
    super.key,
    required this.onReadNow,
  });

  final ValueChanged<String> onReadNow;

  @override
  ConsumerState<ClipsScreen> createState() => _ClipsScreenState();
}

class _ClipsScreenState extends ConsumerState<ClipsScreen> {
  final PageController _pageController = PageController();
  List<ClipItem> _clips = const [];
  bool _loading = true;
  bool _muted = false;
  int _activeIndex = 0;

  final Map<int, Player> _players = {};
  final Map<int, VideoController> _controllers = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadFeed);
  }

  Future<void> _loadFeed() async {
    setState(() => _loading = true);
    try {
      final prefs = ref.read(komicoManagerProvider).preferences.formats;
      final feed = await ref.read(clipsFetcherProvider).fetchClipsFeed(prefs);
      if (!mounted) return;
      setState(() {
        _clips = feed;
        _loading = false;
      });
      if (_clips.isNotEmpty) {
        await _prepareIndexAndPreload(0);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Prepares the active clip and preloads the next 2 videos smoothly (Section 7).
  Future<void> _prepareIndexAndPreload(int index) async {
    _activeIndex = index;

    // Dispose players far from the active window to stay lean on memory.
    final staleKeys = _players.keys.where((k) => (k - index).abs() > 2).toList();
    for (final k in staleKeys) {
      await _players.remove(k)?.dispose();
      _controllers.remove(k);
    }

    // Pause non-active players.
    for (final entry in _players.entries) {
      if (entry.key != index) {
        await entry.value.pause();
      }
    }

    // Load active + next 2 videos.
    for (var offset = 0; offset <= 2; offset++) {
      final target = index + offset;
      if (target >= _clips.length) break;
      unawaited(_ensurePlayerForIndex(target, autoPlay: offset == 0));
    }
  }

  Future<void> _ensurePlayerForIndex(int index, {required bool autoPlay}) async {
    if (_players.containsKey(index)) {
      final p = _players[index]!;
      await p.setVolume(_muted ? 0 : 100);
      if (autoPlay && _activeIndex == index) {
        await p.play();
      }
      return;
    }

    final clip = _clips[index];
    final streamUrl = await ref.read(clipsFetcherProvider).resolvePlayableStreamUrl(clip.videoId);
    if (streamUrl == null || !mounted) return;

    final player = Player();
    final controller = VideoController(player);
    _players[index] = player;
    _controllers[index] = controller;

    await player.setPlaylistMode(PlaylistMode.single);
    await player.setVolume(_muted ? 0 : 100);
    await player.open(Media(streamUrl), play: autoPlay && _activeIndex == index);

    if (mounted) setState(() {});
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    for (final player in _players.values) {
      player.setVolume(_muted ? 0 : 100);
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    for (final player in _players.values) {
      player.dispose();
    }
    _players.clear();
    _controllers.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(ref.watch(komicoManagerProvider.select((s) => s.preferences.accentColorValue)));

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_clips.isEmpty) {
      return SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: GlassPanel(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.play_circle_outline_rounded, size: 48, color: KomicoPalette.primaryAccent),
                  const SizedBox(height: 14),
                  Text('No Clips Ready Right Now', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(
                    'Official publisher trailers matching your liked formats will appear here automatically.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  ElevatedButton(onPressed: _loadFeed, child: const Text('Refresh Feed')),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _pageController,
          scrollDirection: Axis.vertical,
          itemCount: _clips.length,
          onPageChanged: _prepareIndexAndPreload,
          itemBuilder: (context, index) {
            final clip = _clips[index];
            final videoController = _controllers[index];

            return Stack(
              fit: StackFit.expand,
              children: [
                if (videoController != null)
                  Video(
                    controller: videoController,
                    fit: BoxFit.cover,
                    controls: NoVideoControls,
                  )
                else
                  CachedNetworkImage(
                    imageUrl: clip.thumbnailUrl,
                    fit: BoxFit.cover,
                    errorWidget: (_, __, ___) => Container(color: KomicoPalette.canvas),
                  ),

                // Subtle bottom readability gradient
                const IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x55000000),
                          Colors.transparent,
                          Color(0xCC141414),
                        ],
                        stops: [0.0, 0.45, 1.0],
                      ),
                    ),
                  ),
                ),

                // Minimal bottom overlay above the floating nav capsule
                Positioned(
                  left: 20,
                  right: 20,
                  bottom: 108,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '${clip.format.displayName} • ${clip.channelName}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: KomicoPalette.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              clip.seriesTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.headlineMedium,
                            ),
                            const SizedBox(height: 14),
                            // Prominent royal blue (#3869F4) "Read Now" pill button
                            ElevatedButton.icon(
                              onPressed: () => widget.onReadNow(clip.seriesTitle),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: KomicoPalette.primaryAccent,
                                foregroundColor: KomicoPalette.textPrimary,
                                minimumSize: const Size(156, 50),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(28),
                                ),
                              ),
                              icon: const Icon(Icons.menu_book_rounded, size: 20),
                              label: const Text(
                                'Read Now',
                                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      GlassPanel(
                        padding: EdgeInsets.zero,
                        borderRadius: 28,
                        child: IconButton(
                          tooltip: _muted ? 'Unmute' : 'Mute',
                          constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
                          icon: Icon(
                            _muted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                            color: accent == KomicoPalette.primaryAccent
                                ? KomicoPalette.textPrimary
                                : accent,
                          ),
                          onPressed: _toggleMute,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),

        // Subtle ALPHA tag in top-left overlay (Section 7)
        Positioned(
          top: MediaQuery.of(context).padding.top + 16,
          left: 20,
          child: GlassPanel(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            borderRadius: 12,
            opacity: 0.14,
            child: const Text(
              'ALPHA',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: KomicoPalette.textPrimary,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
