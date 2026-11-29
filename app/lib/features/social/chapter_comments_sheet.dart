import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/models.dart';
import '../../core/state/komara_providers.dart';
import '../../core/theme/color_tokens.dart';
import '../../core/theme/typography.dart';

/// Spoiler-Locked Chapter & Series Discussion Sheet (Section 9 & Phase 3.3).
/// - Tap-to-reveal spoiler blur
/// - Optimistic likes
/// - Nested reply targeting
/// - Verified progress badge (`Ch. X`)
/// - Strict Incognito write suspension & client Mute List filtering
class ChapterCommentsSheet extends ConsumerStatefulWidget {
  final String workKey;
  final double? unitNum;
  final String workTitle;
  final bool embedded;

  const ChapterCommentsSheet({
    super.key,
    required this.workKey,
    required this.unitNum,
    required this.workTitle,
    this.embedded = false,
  });

  @override
  ConsumerState<ChapterCommentsSheet> createState() => _ChapterCommentsSheetState();
}

class _ChapterCommentsSheetState extends ConsumerState<ChapterCommentsSheet> {
  final TextEditingController _bodyCtrl = TextEditingController();
  bool _hasSpoiler = false;
  String? _replyToId;
  final Set<String> _revealedSpoilers = {};

  String get _threadKey => '${widget.workKey}:${widget.unitNum ?? 'series'}';

  @override
  void dispose() {
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitComment() async {
    final settings = ref.read(settingsProvider);
    if (settings.incognitoMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Social writes are suspended while Incognito Mode is active.')),
      );
      return;
    }

    final text = _bodyCtrl.text.trim();
    if (text.isEmpty) return;

    final handle = settings.sovereignHandle ?? 'guest_local';
    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final comment = SocialComment(
      id: 'c_$nowSec',
      workKey: widget.workKey,
      unitNum: widget.unitNum,
      authorHandle: handle,
      replyTo: _replyToId,
      body: text,
      hasSpoiler: _hasSpoiler,
      authorProgress: widget.unitNum,
      likeCount: 0,
      createdAt: nowSec,
    );

    final currentMap = Map<String, List<SocialComment>>.from(ref.read(socialCommentsProvider));
    currentMap[_threadKey] = [comment, ...(currentMap[_threadKey] ?? const [])];
    ref.read(socialCommentsProvider.notifier).state = currentMap;

    _bodyCtrl.clear();
    setState(() {
      _hasSpoiler = false;
      _replyToId = null;
    });
    HapticFeedback.lightImpact();

    // Attempt signed push to Cloudflare Python Edge Worker if Tier 2 handle is registered
    if (settings.sovereignHandle != null) {
      try {
        await ref.read(gistVaultServiceProvider).postSignedComment(
              workKey: widget.workKey,
              unitNum: widget.unitNum,
              body: text,
              hasSpoiler: comment.hasSpoiler,
              authorProgress: comment.authorProgress,
              replyTo: comment.replyTo,
              incognito: settings.incognitoMode,
            );
      } catch (_) {
        // Offline-first: remains queued locally
      }
    }
  }

  void _toggleLike(SocialComment comment) {
    final map = Map<String, List<SocialComment>>.from(ref.read(socialCommentsProvider));
    final list = [...(map[_threadKey] ?? const <SocialComment>[])];
    final idx = list.indexWhere((c) => c.id == comment.id);
    if (idx < 0) return;
    final nextLiked = !comment.likedByMe;
    list[idx] = comment.copyWith(
      likedByMe: nextLiked,
      likeCount: (comment.likeCount + (nextLiked ? 1 : -1)).clamp(0, 999999),
    );
    map[_threadKey] = list;
    ref.read(socialCommentsProvider.notifier).state = map;
    HapticFeedback.selectionClick();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final rawComments = ref.watch(socialCommentsProvider)[_threadKey] ?? const <SocialComment>[];
    final visibleComments =
        rawComments.where((c) => !settings.mutedHandles.contains(c.authorHandle)).toList();

    final content = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.unitNum == null
                      ? 'Series Discussion'
                      : 'Ch. ${widget.unitNum == widget.unitNum!.truncateToDouble() ? widget.unitNum!.toInt() : widget.unitNum} Discussion',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              Text(
                '${visibleComments.length}',
                style: KomaraTypography.numericStyle(Theme.of(context).textTheme.labelMedium),
              ),
            ],
          ),
        ),
        const Divider(),
        Expanded(
          child: visibleComments.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No comments on this chapter yet. Start a spoiler-safe thread!'),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visibleComments.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, idx) {
                    final c = visibleComments[idx];
                    final isHiddenSpoiler =
                        c.hasSpoiler && settings.defaultBlurSpoilers && !_revealedSpoilers.contains(c.id);

                    return Card(
                      margin: EdgeInsets.only(left: c.replyTo != null ? 20 : 0),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                InkWell(
                                  onTap: () => context.push('/profile/${Uri.encodeComponent(c.authorHandle)}'),
                                  child: Text(
                                    '@${c.authorHandle}',
                                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                          color: KomaraColors.primaryVermilion,
                                        ),
                                  ),
                                ),
                                if (c.authorProgress != null) ...[
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: KomaraColors.secondarySlate.withValues(alpha: 0.24),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'Ch. ${c.authorProgress!.toInt()}',
                                      style: KomaraTypography.numericStyle(
                                        Theme.of(context).textTheme.labelSmall,
                                      ),
                                    ),
                                  ),
                                ],
                                const Spacer(),
                                PopupMenuButton<String>(
                                  iconSize: 18,
                                  onSelected: (v) {
                                    if (v == 'mute') {
                                      ref.read(settingsProvider.notifier).update(
                                            (s) => s.copyWith(
                                              mutedHandles: {...s.mutedHandles, c.authorHandle}.toList(),
                                            ),
                                          );
                                    }
                                  },
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(value: 'mute', child: Text('Mute user locally')),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (isHiddenSpoiler)
                              InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: () => setState(() => _revealedSpoilers.add(c.id)),
                                child: Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: KomaraColors.incognitoTint.withValues(alpha: 0.6),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: const Row(
                                    children: [
                                      Icon(Icons.visibility_outlined, size: 16),
                                      SizedBox(width: 8),
                                      Text('Spoiler tagged — tap to reveal'),
                                    ],
                                  ),
                                ),
                              )
                            else
                              Text(c.body, style: Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                TextButton.icon(
                                  onPressed: () => _toggleLike(c),
                                  icon: Icon(
                                    c.likedByMe ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                    size: 16,
                                    color: c.likedByMe ? KomaraColors.primaryVermilion : null,
                                  ),
                                  label: Text(
                                    '${c.likeCount}',
                                    style: KomaraTypography.numericStyle(null),
                                  ),
                                ),
                                TextButton(
                                  onPressed: () => setState(() => _replyToId = c.id),
                                  child: const Text('Reply'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        const Divider(),
        Padding(
          padding: EdgeInsets.fromLTRB(
            12,
            8,
            12,
            widget.embedded ? 12 : MediaQuery.of(context).viewInsets.bottom + 14,
          ),
          child: settings.incognitoMode
              ? const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Incognito Mode active — social posting is paused.'),
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_replyToId != null)
                      Row(
                        children: [
                          Text('Replying to comment', style: Theme.of(context).textTheme.labelSmall),
                          const Spacer(),
                          TextButton(
                            onPressed: () => setState(() => _replyToId = null),
                            child: const Text('Cancel'),
                          ),
                        ],
                      ),
                    Row(
                      children: [
                        FilterChip(
                          label: const Text('Spoiler'),
                          selected: _hasSpoiler,
                          onSelected: (v) => setState(() => _hasSpoiler = v),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _bodyCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Add a chapter note...',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filled(
                          tooltip: 'Post Comment',
                          icon: const Icon(Icons.send_rounded),
                          onPressed: _submitComment,
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );

    if (widget.embedded) return content;
    return SizedBox(height: MediaQuery.of(context).size.height * 0.72, child: content);
  }
}
