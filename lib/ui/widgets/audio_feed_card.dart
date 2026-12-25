import 'package:material_ui/material_ui.dart';

import '../../data/models/audio_models.dart';
import '../../services/audio_player_service.dart';
import '../theme/audiochan_theme.dart';
import 'audiochan_badges.dart';
import 'waveform_bar.dart';

/// Feed card mirroring audiochan.com's mobile `<article>` audio & script cards.
class AudioFeedCard extends StatefulWidget {
  const AudioFeedCard({
    super.key,
    required this.item,
    required this.player,
    required this.isFavorite,
    required this.onTapCard,
    required this.onToggleFavorite,
    required this.onTapTag,
    required this.onAddToQueue,
    this.isDownloaded = false,
    this.downloadProgress,
    this.onAddToPlaylist,
    this.onDownloadOffline,
  });

  final AudioItem item;
  final AudioPlayerService player;
  final bool isFavorite;
  final VoidCallback onTapCard;
  final VoidCallback onToggleFavorite;
  final ValueChanged<String> onTapTag;
  final VoidCallback onAddToQueue;
  final bool isDownloaded;
  final double? downloadProgress;
  final VoidCallback? onAddToPlaylist;
  final VoidCallback? onDownloadOffline;

  @override
  State<AudioFeedCard> createState() => _AudioFeedCardState();
}

class _AudioFeedCardState extends State<AudioFeedCard> {
  bool _showAllTags = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final item = widget.item;
    final visibleTags =
        _showAllTags ? item.tags : item.tags.take(4).toList();
    final hiddenCount = item.tags.length - visibleTags.length;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.border,
          width: tokens.borderWidth,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.onTapCard,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Top row: Audience + Safety badges & Queue/Playlist/Download/Favorite icons
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final badge in item.audienceBadges.take(3))
                            AudienceBadge(label: badge),
                          SafetyBadge(isSfw: item.isSfw),
                          if (item.kind == ContentKind.script)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.surfaceOverlay,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: tokens.borderStrong),
                              ),
                              child: Text(
                                'Script',
                                style: TextStyle(
                                  color: tokens.contentSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (widget.isDownloaded)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.primary.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.offline_pin_rounded,
                                    size: 12,
                                    color: tokens.primaryLight,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    'Offline',
                                    style: TextStyle(
                                      color: tokens.primaryLight,
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (item.kind == ContentKind.audio &&
                        widget.onDownloadOffline != null)
                      widget.downloadProgress != null
                          ? SizedBox(
                              width: 32,
                              height: 32,
                              child: Padding(
                                padding: const EdgeInsets.all(7),
                                child: CircularProgressIndicator(
                                  value: widget.downloadProgress,
                                  strokeWidth: 2,
                                  color: tokens.primary,
                                ),
                              ),
                            )
                          : IconButton(
                              tooltip: widget.isDownloaded
                                  ? 'Offline gespeichert'
                                  : 'Offline speichern',
                              visualDensity: VisualDensity.compact,
                              onPressed: widget.onDownloadOffline,
                              icon: Icon(
                                widget.isDownloaded
                                    ? Icons.download_done_rounded
                                    : Icons.download_outlined,
                                size: 20,
                                color: widget.isDownloaded
                                    ? tokens.primaryLight
                                    : tokens.contentTertiary,
                              ),
                            ),
                    if (widget.onAddToPlaylist != null)
                      IconButton(
                        tooltip: 'In Playlist speichern',
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onAddToPlaylist,
                        icon: Icon(
                          Icons.library_add_outlined,
                          size: 19,
                          color: tokens.contentTertiary,
                        ),
                      ),
                    if (item.kind == ContentKind.audio)
                      IconButton(
                        tooltip: 'Zur Warteschlange hinzufügen',
                        visualDensity: VisualDensity.compact,
                        onPressed: widget.onAddToQueue,
                        icon: Icon(
                          Icons.playlist_add_rounded,
                          size: 20,
                          color: tokens.contentTertiary,
                        ),
                      ),
                    IconButton(
                      tooltip: widget.isFavorite
                          ? 'Aus Favoriten entfernen'
                          : 'Merken',
                      visualDensity: VisualDensity.compact,
                      onPressed: widget.onToggleFavorite,
                      icon: Icon(
                        widget.isFavorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        size: 20,
                        color: widget.isFavorite
                            ? const Color(0xFFEC4899)
                            : tokens.contentTertiary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // 2. Title
                Text(
                  item.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tokens.contentPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),

                // 3. Tags Row
                if (item.tags.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final tag in visibleTags)
                        AudiochanTagPill(
                          tag: tag,
                          onTap: () => widget.onTapTag(tag),
                        ),
                      if (hiddenCount > 0)
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => setState(() => _showAllTags = true),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: tokens.surfaceOverlay,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '+$hiddenCount mehr',
                              style: TextStyle(
                                color: tokens.contentTertiary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ],

                const SizedBox(height: 12),

                // 4. Creator Row
                Row(
                  children: [
                    _CreatorAvatar(creator: item.creator),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.creator.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: tokens.contentSecondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (item.publishedDate != null)
                      Text(
                        item.publishedDate!,
                        style: TextStyle(
                          color: tokens.contentTertiary,
                          fontSize: 11.5,
                        ),
                      ),
                  ],
                ),

                // 5. Inline Waveform Player (Audios) or Excerpt (Scripts)
                if (item.kind == ContentKind.audio) ...[
                  const SizedBox(height: 12),
                  ListenableBuilder(
                    listenable: widget.player,
                    builder: (context, _) {
                      final isActive =
                          widget.player.currentItem?.id == item.id;
                      final isPlaying = isActive && widget.player.isPlaying;
                      final progress =
                          isActive ? widget.player.progress : 0.0;
                      final posText = isActive
                          ? _formatDur(widget.player.position)
                          : '0:00';
                      final durText = isActive &&
                              widget.player.duration.inSeconds > 0
                          ? _formatDur(widget.player.duration)
                          : item.formattedDuration;

                      return Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: AudiochanWaveformBar(
                                  amplitudes: item.resolvedWaveform,
                                  progress: progress,
                                  playedColor: tokens.waveformProgress,
                                  unplayedColor: tokens.waveformUnplayed,
                                  height: 44,
                                  onSeek: (fraction) {
                                    if (isActive &&
                                        !widget.player.requiresWebVerification) {
                                      widget.player.seekToFraction(fraction);
                                    } else {
                                      widget.player.playItem(item);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 12),
                              // 56dp circular outlined Play/Pause button
                              Material(
                                color: isPlaying
                                    ? tokens.primaryButton
                                    : tokens.surfaceOverlay,
                                shape: CircleBorder(
                                  side: BorderSide(
                                    color: isActive
                                        ? tokens.primary
                                        : tokens.borderStrong,
                                    width: 1.5,
                                  ),
                                ),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: () {
                                    if (isActive &&
                                        !widget.player.requiresWebVerification) {
                                      widget.player.togglePlayPause();
                                    } else {
                                      widget.player.playItem(item);
                                    }
                                  },
                                  child: SizedBox(
                                    width: 52,
                                    height: 52,
                                    child: Icon(
                                      isPlaying
                                          ? Icons.pause_rounded
                                          : Icons.play_arrow_rounded,
                                      size: 28,
                                      color: isPlaying
                                          ? Colors.white
                                          : tokens.contentPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                posText,
                                style: TextStyle(
                                  color: tokens.contentTertiary,
                                  fontSize: 11.5,
                                ),
                              ),
                              Text(
                                durText,
                                style: TextStyle(
                                  color: tokens.contentTertiary,
                                  fontSize: 11.5,
                                ),
                              ),
                            ],
                          ),
                        ],
                      );
                    },
                  ),
                ] else if (item.excerpt != null &&
                    item.excerpt!.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: tokens.surfaceOverlay,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: tokens.border),
                    ),
                    child: Text(
                      item.excerpt!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: tokens.contentSecondary,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _formatDur(Duration d) {
    final secs = d.inSeconds;
    final m = secs ~/ 60;
    final s = secs % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _CreatorAvatar extends StatelessWidget {
  const _CreatorAvatar({required this.creator});

  final CreatorInfo creator;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final initial = creator.label.isNotEmpty
        ? creator.label.substring(0, 1).toUpperCase()
        : 'A';

    if (creator.avatarUrl != null && creator.avatarUrl!.startsWith('http')) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(7),
        child: Image.network(
          creator.avatarUrl!,
          width: 24,
          height: 24,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => _fallback(tokens, initial),
        ),
      );
    }
    return _fallback(tokens, initial);
  }

  Widget _fallback(AudiochanThemeTokens tokens, String initial) {
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tokens.primary.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        initial,
        style: TextStyle(
          color: tokens.primaryLight,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
