import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/komico_theme.dart';
import '../fetcher/extension_source.dart';
import '../fetcher/fetcher_providers.dart';
import '../manager/manager_providers.dart';
import '../manager/models.dart';
import 'shader_upscaler.dart';

/// Full-Screen Reader (Section 9):
/// - Strictly zero network calls inside Reader: renders only local/cached files prepared by Fetcher.
/// - Never writes directly to cloud or DB: passes reading progress strictly through Manager.
/// - Layouts: Vertical Scroll (seamless webtoon stitching), Right-to-Left, Left-to-Right, Double-Page Spread.
/// - Controls: 3x3 tap zones, volume-key navigation, smooth auto-scroll with speed slider,
///   brightness override, warm night filter, auto border cropping, GPU shader upscaling,
///   silent 3-chapter preloader, and minimal translucent HUD.
class KomicoReaderScreen extends ConsumerStatefulWidget {
  const KomicoReaderScreen({
    super.key,
    required this.source,
    required this.canonicalId,
    required this.seriesTitle,
    required this.seriesUrl,
    this.coverUrl,
    required this.chapters,
    required this.initialChapterIndex,
    this.initialPageIndex = 0,
  });

  final ExtensionSource source;
  final String canonicalId;
  final String seriesTitle;
  final String seriesUrl;
  final String? coverUrl;
  final List<ChapterItem> chapters;
  final int initialChapterIndex;
  final int initialPageIndex;

  @override
  ConsumerState<KomicoReaderScreen> createState() => _KomicoReaderScreenState();
}

class _KomicoReaderScreenState extends ConsumerState<KomicoReaderScreen> {
  static const EventChannel _volumeKeyChannel = EventChannel('ripe.komico/volume_keys');
  static const MethodChannel _deviceControlsChannel = MethodChannel('ripe.komico/device_controls');

  late int _chapterIndex = widget.chapters.isEmpty
      ? 0
      : widget.initialChapterIndex.clamp(0, widget.chapters.length - 1);
  late int _currentPage = widget.initialPageIndex < 0 ? 0 : widget.initialPageIndex;

  List<PageImage> _pages = const [];
  bool _loading = true;
  String? _error;
  bool _hudVisible = false;

  late ReadingLayout _layout;
  late UpscalerQuality _upscaler;
  late TapZonePreset _tapZones;
  late bool _autoCrop;
  late double _warmNight;
  double? _brightnessOverride;
  bool _autoScrollActive = false;
  late double _autoScrollSpeed;

  final ScrollController _verticalScroll = ScrollController();
  late PageController _pageController;
  Timer? _autoScrollTimer;
  Timer? _progressDebounce;
  StreamSubscription<dynamic>? _volumeKeySub;
  int _chapterLoadToken = 0;

  ChapterItem? get _chapter =>
      widget.chapters.isEmpty ? null : widget.chapters[_chapterIndex];

  bool get _isDescendingChapters =>
      widget.chapters.length >= 2 &&
      widget.chapters.first.chapterNumber > widget.chapters.last.chapterNumber;

  int? get _nextChapterIndex {
    if (widget.chapters.isEmpty) return null;
    final idx = _isDescendingChapters ? _chapterIndex - 1 : _chapterIndex + 1;
    return (idx >= 0 && idx < widget.chapters.length) ? idx : null;
  }

  int? get _previousChapterIndex {
    if (widget.chapters.isEmpty) return null;
    final idx = _isDescendingChapters ? _chapterIndex + 1 : _chapterIndex - 1;
    return (idx >= 0 && idx < widget.chapters.length) ? idx : null;
  }

  int _pageControllerIndexFor(int page) =>
      _layout == ReadingLayout.doublePageSpread ? page ~/ 2 : page;

  @override
  void initState() {
    super.initState();
    final defaults = ref.read(komicoManagerProvider).preferences.readerDefaults;
    _layout = defaults.layout;
    _upscaler = defaults.upscaler;
    _tapZones = defaults.tapZones;
    _autoCrop = defaults.autoCropBorders;
    _warmNight = defaults.warmNightFilter;
    _brightnessOverride = defaults.brightnessOverride;
    _autoScrollSpeed = defaults.autoScrollSpeed;
    _pageController = PageController(initialPage: _pageControllerIndexFor(_currentPage));

    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _bindVolumeKeys(defaults.volumeKeysEnabled);

    if (widget.chapters.isEmpty) {
      _loading = false;
      _error = 'No chapters available for this series.';
    } else {
      _loadChapter(_chapterIndex, targetPage: _currentPage);
    }
  }

  void _bindVolumeKeys(bool enabled) {
    if (!enabled) return;
    try {
      _deviceControlsChannel.invokeMethod<bool>('setVolumeKeyIntercept', {'enabled': true});
      _volumeKeySub = _volumeKeyChannel.receiveBroadcastStream().listen(
        (event) {
          if (!mounted) return;
          if (event == 'down') {
            _advancePage();
          } else if (event == 'up') {
            _rewindPage();
          }
        },
        onError: (_) {},
      );
    } catch (_) {}
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    if (_autoScrollActive && mounted) {
      setState(() => _autoScrollActive = false);
    } else {
      _autoScrollActive = false;
    }
  }

  void _setLayout(ReadingLayout next) {
    if (_layout == next) return;
    if (next != ReadingLayout.verticalScroll) {
      _stopAutoScroll();
    }
    setState(() => _layout = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pages.isEmpty) return;
      if (_layout == ReadingLayout.verticalScroll) {
        if (_verticalScroll.hasClients && _pages.length > 1) {
          final ratio = _currentPage / (_pages.length - 1);
          _verticalScroll.jumpTo(
            (ratio * _verticalScroll.position.maxScrollExtent)
                .clamp(0.0, _verticalScroll.position.maxScrollExtent),
          );
        }
      } else if (_pageController.hasClients) {
        _pageController.jumpToPage(_pageControllerIndexFor(_currentPage));
      }
    });
  }

  Future<void> _loadChapter(int chapterIdx, {int targetPage = 0}) async {
    if (widget.chapters.isEmpty || chapterIdx < 0 || chapterIdx >= widget.chapters.length) {
      return;
    }
    _stopAutoScroll();
    final loadToken = ++_chapterLoadToken;

    setState(() {
      _chapterIndex = chapterIdx;
      _loading = true;
      _error = null;
      _currentPage = targetPage < 0 ? 0 : targetPage;
    });

    try {
      final chapter = widget.chapters[chapterIdx];
      final downloads = ref.read(komicoManagerProvider).downloads;
      final offlineTask = downloads
          .where((d) =>
              d.canonicalId == widget.canonicalId &&
              d.chapterUrl == chapter.chapterUrl &&
              d.status == DownloadStatus.completed)
          .firstOrNull;

      final fetcher = ref.read(fetcherEngineProvider);
      final cachedPages = await fetcher.resolveAndCacheChapterPages(
        source: widget.source,
        chapterUrl: chapter.chapterUrl,
        downloadedDirPath: offlineTask?.localDir,
      );

      if (!mounted || loadToken != _chapterLoadToken) return;
      final clampedPage = cachedPages.isEmpty
          ? 0
          : targetPage.clamp(0, cachedPages.length - 1);
      setState(() {
        _pages = cachedPages;
        _currentPage = clampedPage;
        _loading = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || loadToken != _chapterLoadToken || _pages.isEmpty) return;
        if (_layout == ReadingLayout.verticalScroll) {
          if (_verticalScroll.hasClients) {
            final ratio = _pages.length > 1 ? clampedPage / (_pages.length - 1) : 0.0;
            _verticalScroll.jumpTo(
              (ratio * _verticalScroll.position.maxScrollExtent)
                  .clamp(0.0, _verticalScroll.position.maxScrollExtent),
            );
          }
        } else if (_pageController.hasClients) {
          _pageController.jumpToPage(_pageControllerIndexFor(clampedPage));
        }
      });

      _persistProgress();

      // Silent background preloading of the next 3 chapters via Fetcher.
      final preloadCount = ref.read(komicoManagerProvider).preferences.readerDefaults.preloadChapters;
      unawaited(
        fetcher.preloadUpcomingChapters(
          source: widget.source,
          allChapters: widget.chapters,
          currentChapterIndex: chapterIdx,
          preloadCount: preloadCount,
        ),
      );
    } catch (e) {
      if (mounted && loadToken == _chapterLoadToken) {
        setState(() {
          _loading = false;
          _error = 'Failed to prepare chapter pages: $e';
        });
      }
    }
  }

  void _persistProgress() {
    final chapter = _chapter;
    if (chapter == null) return;
    ref.read(komicoManagerProvider.notifier).recordReadingProgress(
          HistoryItem(
            canonicalId: widget.canonicalId,
            sourceId: widget.source.id,
            chapterUrl: chapter.chapterUrl,
            chapterNumber: chapter.chapterNumber,
            pageIndex: _currentPage,
            totalPages: _pages.isEmpty ? 1 : _pages.length,
            seriesTitle: widget.seriesTitle,
            seriesUrl: widget.seriesUrl,
            chapterTitle: chapter.name,
            coverUrl: widget.coverUrl,
            updatedAt: DateTime.now().toUtc(),
          ),
        );
  }

  void _scheduleProgressPersist() {
    _progressDebounce?.cancel();
    _progressDebounce = Timer(const Duration(milliseconds: 500), () {
      if (mounted) _persistProgress();
    });
  }

  void _toggleAutoScroll() {
    if (_layout != ReadingLayout.verticalScroll) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Auto-scroll is available in Vertical Scroll layout.')),
      );
      return;
    }
    setState(() => _autoScrollActive = !_autoScrollActive);
    _autoScrollTimer?.cancel();
    if (!_autoScrollActive) return;

    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 32), (_) {
      if (!mounted || !_autoScrollActive) return;
      if (_layout == ReadingLayout.verticalScroll && _verticalScroll.hasClients) {
        final nextOffset = _verticalScroll.offset + (2.6 * _autoScrollSpeed);
        if (nextOffset < _verticalScroll.position.maxScrollExtent) {
          _verticalScroll.jumpTo(nextOffset);
        } else {
          _stopAutoScroll();
        }
      } else {
        _stopAutoScroll();
      }
    });
  }

  void _handleTap(TapUpDetails details, Size viewport) {
    final dx = details.localPosition.dx / viewport.width;
    final dy = details.localPosition.dy / viewport.height;

    if (_tapZones == TapZonePreset.disabled) {
      setState(() => _hudVisible = !_hudVisible);
      return;
    }

    // Center zone (middle cell of 3x3 grid) always toggles translucent HUD.
    if (dx > 0.33 && dx < 0.67 && dy > 0.33 && dy < 0.67) {
      setState(() => _hudVisible = !_hudVisible);
      return;
    }

    final isRtl = _layout == ReadingLayout.rightToLeft;
    if (_tapZones == TapZonePreset.kindle) {
      if (dx < 0.28) {
        isRtl ? _advancePage() : _rewindPage();
      } else {
        isRtl ? _rewindPage() : _advancePage();
      }
      return;
    }

    if (dx <= 0.33 || dy <= 0.25) {
      isRtl ? _advancePage() : _rewindPage();
    } else if (dx >= 0.67 || dy >= 0.75) {
      isRtl ? _rewindPage() : _advancePage();
    } else {
      setState(() => _hudVisible = !_hudVisible);
    }
  }

  void _advancePage() {
    if (_layout == ReadingLayout.verticalScroll) {
      if (_verticalScroll.hasClients) {
        _verticalScroll.animateTo(
          (_verticalScroll.offset + 480).clamp(0.0, _verticalScroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    final step = _layout == ReadingLayout.doublePageSpread ? 2 : 1;
    final next = _currentPage + step;
    if (next < _pages.length) {
      _jumpToPage(next);
    } else if (_nextChapterIndex != null) {
      _loadChapter(_nextChapterIndex!);
    }
  }

  void _rewindPage() {
    if (_layout == ReadingLayout.verticalScroll) {
      if (_verticalScroll.hasClients) {
        _verticalScroll.animateTo(
          (_verticalScroll.offset - 480).clamp(0.0, _verticalScroll.position.maxScrollExtent),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    final step = _layout == ReadingLayout.doublePageSpread ? 2 : 1;
    final prev = _currentPage - step;
    if (prev >= 0) {
      _jumpToPage(prev);
    } else if (_previousChapterIndex != null) {
      _loadChapter(_previousChapterIndex!);
    }
  }

  void _jumpToPage(int page) {
    if (_pages.isEmpty) return;
    final clamped = page.clamp(0, _pages.length - 1);
    setState(() => _currentPage = clamped);
    if (_layout == ReadingLayout.verticalScroll) {
      if (_verticalScroll.hasClients && _pages.length > 1) {
        final ratio = clamped / (_pages.length - 1);
        _verticalScroll.jumpTo(
          (ratio * _verticalScroll.position.maxScrollExtent)
              .clamp(0.0, _verticalScroll.position.maxScrollExtent),
        );
      }
    } else if (_pageController.hasClients) {
      _pageController.animateToPage(
        _pageControllerIndexFor(clamped),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
    _persistProgress();
  }

  void _openQuickSettingsSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Reader Controls', style: Theme.of(ctx).textTheme.headlineMedium),
                const SizedBox(height: 16),
                Text('Reading Layout', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: ReadingLayout.values.map((l) {
                    return ChoiceChip(
                      label: Text(l.label),
                      selected: _layout == l,
                      onSelected: (_) {
                        _setLayout(l);
                        setSheetState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Text('GPU Upscaler', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: UpscalerQuality.values.map((q) {
                    return ChoiceChip(
                      label: Text(q.label),
                      selected: _upscaler == q,
                      onSelected: (_) {
                        setState(() => _upscaler = q);
                        setSheetState(() {});
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Text('Warm Night Filter (${(_warmNight * 100).round()}%)',
                    style: Theme.of(ctx).textTheme.titleMedium),
                Slider(
                  value: _warmNight,
                  min: 0.0,
                  max: 1.0,
                  onChanged: (v) {
                    setState(() => _warmNight = v);
                    setSheetState(() {});
                  },
                ),
                Text(
                  'Brightness Dimming (${((1.0 - (_brightnessOverride ?? 1.0)) * 100).round()}%)',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                Slider(
                  value: _brightnessOverride ?? 1.0,
                  min: 0.25,
                  max: 1.0,
                  onChanged: (v) {
                    setState(() => _brightnessOverride = v);
                    setSheetState(() {});
                  },
                ),
                Text('Auto-Scroll Speed (${_autoScrollSpeed.toStringAsFixed(1)}x)',
                    style: Theme.of(ctx).textTheme.titleMedium),
                Slider(
                  value: _autoScrollSpeed,
                  min: 0.25,
                  max: 3.0,
                  onChanged: (v) {
                    setState(() => _autoScrollSpeed = v);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Auto-Crop White/Black Borders'),
                  value: _autoCrop,
                  onChanged: (v) {
                    setState(() => _autoCrop = v);
                    setSheetState(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _autoScrollTimer?.cancel();
    _progressDebounce?.cancel();
    _volumeKeySub?.cancel();
    try {
      _deviceControlsChannel.invokeMethod<bool>('setVolumeKeyIntercept', {'enabled': false});
    } catch (_) {}
    _verticalScroll.dispose();
    _pageController.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = Color(ref.watch(komicoManagerProvider.select((s) => s.preferences.accentColorValue)));
    final viewport = MediaQuery.of(context).size;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => _handleTap(details, viewport),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_error!, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 12,
                                children: [
                                  if (widget.chapters.isNotEmpty)
                                    ElevatedButton(
                                      onPressed: () => _loadChapter(_chapterIndex, targetPage: _currentPage),
                                      child: const Text('Retry'),
                                    ),
                                  OutlinedButton(
                                    onPressed: () => Navigator.of(context).pop(),
                                    child: const Text('Go Back'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                    : _buildReaderCanvas(),
          ),

          // Brightness override dimming overlay
          if (_brightnessOverride != null && _brightnessOverride! < 0.99)
            IgnorePointer(
              child: Container(
                color: Colors.black.withValues(alpha: (1.0 - _brightnessOverride!).clamp(0.0, 0.75)),
              ),
            ),

          // Minimal Translucent Top HUD
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_hudVisible,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 200),
                offset: _hudVisible ? Offset.zero : const Offset(0, -1),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _hudVisible ? 1.0 : 0.0,
                  child: ClipRRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        color: KomicoPalette.canvas.withValues(alpha: 0.72),
                        padding: EdgeInsets.fromLTRB(
                          12,
                          MediaQuery.of(context).padding.top + 8,
                          16,
                          12,
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_back_rounded),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.seriesTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context).textTheme.titleMedium,
                                  ),
                                  Text(
                                    '${_chapter?.name ?? 'No Chapter'} • ${_pages.isEmpty ? 0 : _currentPage + 1}/${_pages.length}',
                                    style: Theme.of(context).textTheme.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: _autoScrollActive ? 'Pause auto-scroll' : 'Start auto-scroll',
                              icon: Icon(_autoScrollActive ? Icons.pause_circle_rounded : Icons.slow_motion_video_rounded),
                              onPressed: _toggleAutoScroll,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Minimal Translucent Bottom HUD
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_hudVisible,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 200),
                offset: _hudVisible ? Offset.zero : const Offset(0, 1),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: _hudVisible ? 1.0 : 0.0,
                  child: ClipRRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        color: KomicoPalette.canvas.withValues(alpha: 0.78),
                        padding: EdgeInsets.fromLTRB(
                          16,
                          12,
                          16,
                          MediaQuery.of(context).padding.bottom + 14,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_pages.length > 1)
                              Row(
                                children: [
                                  Text('${_currentPage + 1}', style: Theme.of(context).textTheme.bodyMedium),
                                  Expanded(
                                    child: Slider(
                                      value: _currentPage.toDouble().clamp(0, (_pages.length - 1).toDouble()),
                                      min: 0,
                                      max: (_pages.length - 1).toDouble(),
                                      activeColor: accent,
                                      onChanged: (v) => _jumpToPage(v.round()),
                                    ),
                                  ),
                                  Text('${_pages.length}', style: Theme.of(context).textTheme.bodyMedium),
                                ],
                              ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                IconButton(
                                  tooltip: 'Previous chapter',
                                  onPressed: _previousChapterIndex != null
                                      ? () => _loadChapter(_previousChapterIndex!)
                                      : null,
                                  icon: const Icon(Icons.skip_previous_rounded),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    final layouts = ReadingLayout.values;
                                    final next = layouts[(layouts.indexOf(_layout) + 1) % layouts.length];
                                    _setLayout(next);
                                  },
                                  icon: const Icon(Icons.view_carousel_rounded, size: 20),
                                  label: Text(_layout.label),
                                ),
                                TextButton.icon(
                                  onPressed: () {
                                    final vals = UpscalerQuality.values;
                                    final next = vals[(vals.indexOf(_upscaler) + 1) % vals.length];
                                    setState(() => _upscaler = next);
                                  },
                                  icon: const Icon(Icons.auto_fix_high_rounded, size: 20),
                                  label: Text(_upscaler.label),
                                ),
                                IconButton(
                                  tooltip: 'Quick reader settings',
                                  onPressed: _openQuickSettingsSheet,
                                  icon: const Icon(Icons.tune_rounded),
                                ),
                                IconButton(
                                  tooltip: 'Next chapter',
                                  onPressed: _nextChapterIndex != null
                                      ? () => _loadChapter(_nextChapterIndex!)
                                      : null,
                                  icon: const Icon(Icons.skip_next_rounded),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReaderCanvas() {
    if (_pages.isEmpty) {
      return const Center(child: Text('No cached pages available for this chapter.'));
    }

    // 1. Vertical Scroll (Seamless Webtoon Stitching)
    if (_layout == ReadingLayout.verticalScroll) {
      return NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (_verticalScroll.hasClients && _verticalScroll.position.maxScrollExtent > 0) {
            final ratio = _verticalScroll.offset / _verticalScroll.position.maxScrollExtent;
            final estimatedPage = (ratio * (_pages.length - 1)).round().clamp(0, _pages.length - 1);
            if (estimatedPage != _currentPage) {
              setState(() => _currentPage = estimatedPage);
              _scheduleProgressPersist();
            }
          }
          return false;
        },
        child: ListView.builder(
          controller: _verticalScroll,
          padding: EdgeInsets.zero,
          cacheExtent: 1800,
          itemCount: _pages.length,
          itemBuilder: (context, index) {
            final localPath = _pages[index].localFilePath;
            if (localPath == null) return const SizedBox.shrink();
            return ShaderUpscaledPageImage(
              localFilePath: localPath,
              upscalerQuality: _upscaler,
              warmNightFilter: _warmNight,
              autoCropBorders: _autoCrop,
              fit: BoxFit.fitWidth,
            );
          },
        ),
      );
    }

    // 2. Double-Page Spread (Landscape / Tablets)
    if (_layout == ReadingLayout.doublePageSpread) {
      final spreadCount = (_pages.length / 2).ceil();
      return PageView.builder(
        controller: _pageController,
        itemCount: spreadCount,
        onPageChanged: (spreadIdx) {
          setState(() => _currentPage = (spreadIdx * 2).clamp(0, _pages.length - 1));
          _persistProgress();
        },
        itemBuilder: (context, spreadIdx) {
          final first = spreadIdx * 2;
          final second = first + 1;
          return InteractiveViewer(
            minScale: 1.0,
            maxScale: 4.0,
            child: Row(
              children: [
                Expanded(
                  child: _pages[first].localFilePath != null
                      ? ShaderUpscaledPageImage(
                          localFilePath: _pages[first].localFilePath!,
                          upscalerQuality: _upscaler,
                          warmNightFilter: _warmNight,
                          autoCropBorders: _autoCrop,
                        )
                      : const SizedBox.shrink(),
                ),
                if (second < _pages.length && _pages[second].localFilePath != null)
                  Expanded(
                    child: ShaderUpscaledPageImage(
                      localFilePath: _pages[second].localFilePath!,
                      upscalerQuality: _upscaler,
                      warmNightFilter: _warmNight,
                      autoCropBorders: _autoCrop,
                    ),
                  ),
              ],
            ),
          );
        },
      );
    }

    // 3. Right-to-Left (Manga) & 4. Left-to-Right (Comics)
    return PageView.builder(
      controller: _pageController,
      reverse: _layout == ReadingLayout.rightToLeft,
      itemCount: _pages.length,
      onPageChanged: (idx) {
        setState(() => _currentPage = idx);
        _persistProgress();
      },
      itemBuilder: (context, index) {
        final localPath = _pages[index].localFilePath;
        if (localPath == null) return const SizedBox.shrink();
        return InteractiveViewer(
          minScale: 1.0,
          maxScale: 4.0,
          child: Center(
            child: ShaderUpscaledPageImage(
              localFilePath: localPath,
              upscalerQuality: _upscaler,
              warmNightFilter: _warmNight,
              autoCropBorders: _autoCrop,
            ),
          ),
        );
      },
    );
  }
}
