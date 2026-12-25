import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/errors/scraper_exceptions.dart';
import '../../data/models/audio_models.dart';
import '../../data/repositories/audiochan_repository.dart';
import '../../services/audio_player_service.dart';
import '../../services/library_service.dart';
import '../theme/audiochan_theme.dart';
import '../widgets/audio_feed_card.dart';
import '../widgets/audiochan_badges.dart';
import '../widgets/persistent_mini_player.dart';
import '../widgets/playlist_picker_sheet.dart';
import '../widgets/waveform_bar.dart';
import 'in_app_browser_screen.dart';

/// Thread / Audio & Script Detail Screen mirroring `https://audiochan.com/a/<id>`.
class AudioDetailScreen extends StatefulWidget {
  const AudioDetailScreen({
    super.key,
    required this.initialItem,
    required this.repository,
    required this.player,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onTapTag,
    this.library,
    this.onDownloadItem,
  });

  final AudioItem initialItem;
  final AudiochanRepository repository;
  final AudioPlayerService player;
  final bool isFavorite;
  final ValueChanged<String> onToggleFavorite;
  final ValueChanged<String> onTapTag;
  final LibraryService? library;
  final ValueChanged<AudioItem>? onDownloadItem;

  @override
  State<AudioDetailScreen> createState() => _AudioDetailScreenState();
}

class _AudioDetailScreenState extends State<AudioDetailScreen> {
  AudioDetail? _detail;
  String? _warningBanner;
  String? _errorMessage;
  bool _loading = true;
  late bool _isFavorite;

  @override
  void initState() {
    super.initState();
    _isFavorite = widget.isFavorite;
    _loadDetail(forceRefresh: false);
  }

  Future<void> _loadDetail({required bool forceRefresh}) async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });

    try {
      final result = await widget.repository.getDetail(
        widget.initialItem,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _detail = result.data;
        _warningBanner = result.warningMessage;
        _loading = false;
      });
    } on ScraperException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.userMessage;
        _detail ??= AudioDetail(
          item: widget.initialItem,
          requiresWebVerification: widget.initialItem.directAudioUrl == null,
        );
        _loading = false;
      });
    }
  }

  void _openInBrowser(AudioItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InAppBrowserScreen(
          url: item.pageUrl,
          title: item.title,
          onResolvedAudioStream: (streamUrl) {
            widget.player.playItem(item, overrideUrl: streamUrl);
          },
        ),
      ),
    );
  }

  Future<void> _shareLink(AudioItem item) async {
    await Clipboard.setData(ClipboardData(text: item.pageUrl));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Link in die Zwischenablage kopiert'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final detail = _detail ??
        AudioDetail(
          item: widget.initialItem,
          requiresWebVerification: widget.initialItem.directAudioUrl == null,
        );
    final item = detail.item;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Zurück',
          icon: const Icon(Icons.chevron_left_rounded, size: 28),
          onPressed: () => Navigator.of(context).pop(),
        ),
        titleSpacing: 0,
        title: Text(
          item.kind == ContentKind.script ? 'Script' : 'Audio',
          style: TextStyle(
            color: tokens.contentSecondary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          if (widget.library != null && item.kind == ContentKind.audio)
            ListenableBuilder(
              listenable: widget.library!,
              builder: (_, _) {
                final downloaded = widget.library!.isDownloaded(item.id);
                final progress = widget.library!.downloadProgress(item.id);
                if (progress != null) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 2,
                        color: tokens.primary,
                      ),
                    ),
                  );
                }
                return IconButton(
                  tooltip: downloaded
                      ? 'Offline gespeichert'
                      : 'Offline speichern',
                  onPressed: () => widget.onDownloadItem?.call(item),
                  icon: Icon(
                    downloaded
                        ? Icons.download_done_rounded
                        : Icons.download_outlined,
                    size: 21,
                    color: downloaded ? tokens.primaryLight : null,
                  ),
                );
              },
            ),
          if (widget.library != null)
            IconButton(
              tooltip: 'In Playlist speichern',
              onPressed: () => showAddToPlaylistSheet(
                context: context,
                item: item,
                library: widget.library!,
              ),
              icon: const Icon(Icons.library_add_outlined, size: 21),
            ),
          IconButton(
            tooltip: 'Link kopieren',
            onPressed: () => _shareLink(item),
            icon: const Icon(Icons.share_outlined, size: 21),
          ),
          IconButton(
            tooltip: _isFavorite ? 'Aus Favoriten entfernen' : 'Merken',
            onPressed: () {
              setState(() => _isFavorite = !_isFavorite);
              widget.onToggleFavorite(item.id);
            },
            icon: Icon(
              _isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _isFavorite ? const Color(0xFFEC4899) : null,
            ),
          ),
          IconButton(
            tooltip: 'Auf audiochan.com öffnen',
            onPressed: () => _openInBrowser(item),
            icon: const Icon(Icons.public_rounded, size: 21),
          ),
        ],
      ),
      body: Column(
        children: [
          if (_loading)
            LinearProgressIndicator(
              minHeight: 2,
              color: tokens.primary,
              backgroundColor: tokens.border,
            ),
          Expanded(
            child: RefreshIndicator(
              color: tokens.primary,
              onRefresh: () => _loadDetail(forceRefresh: true),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                children: [
                  if (_errorMessage != null || _warningBanner != null)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.surfaceOverlay,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: _errorMessage != null
                              ? tokens.danger.withValues(alpha: 0.45)
                              : tokens.primary.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            _errorMessage != null
                                ? Icons.error_outline_rounded
                                : Icons.info_outline_rounded,
                            size: 18,
                            color: _errorMessage != null
                                ? tokens.dangerLight
                                : tokens.primaryLight,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _errorMessage ?? _warningBanner!,
                              style: TextStyle(
                                color: tokens.contentSecondary,
                                fontSize: 12.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Status badges
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final badge in item.audienceBadges)
                        AudienceBadge(label: badge),
                      SafetyBadge(isSfw: item.isSfw),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // H1 Title
                  Text(
                    item.title,
                    style: TextStyle(
                      color: tokens.contentPrimary,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),

                  // Tags
                  if (item.tags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in item.tags)
                          AudiochanTagPill(
                            tag: tag,
                            onTap: () {
                              Navigator.of(context).pop();
                              widget.onTapTag(tag);
                            },
                          ),
                      ],
                    ),
                  ],

                  // Full Audio Player Card (for audio items)
                  if (item.kind == ContentKind.audio) ...[
                    const SizedBox(height: 18),
                    _DetailPlayerCard(
                      item: item,
                      detail: detail,
                      player: widget.player,
                      onOpenInBrowser: () => _openInBrowser(item),
                    ),
                  ],

                  // Creator Card (`VOICE` / `WRITER`)
                  const SizedBox(height: 16),
                  _CreatorDetailCard(
                    item: item,
                    onOpenExternalLink: (url) async {
                      final uri = Uri.tryParse(url);
                      if (uri != null) {
                        await launchUrl(
                          uri,
                          mode: LaunchMode.externalApplication,
                        );
                      }
                    },
                  ),

                  // Description & Credits
                  if (detail.description.isNotEmpty ||
                      detail.credits.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: tokens.surfaceRaised,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: tokens.border,
                          width: tokens.borderWidth,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BESCHREIBUNG',
                            style: TextStyle(
                              color: tokens.contentTertiary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.9,
                            ),
                          ),
                          if (detail.description.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              detail.description,
                              style: TextStyle(
                                color: tokens.contentSecondary,
                                fontSize: 14,
                                height: 1.5,
                              ),
                            ),
                          ],
                          if (detail.credits.isNotEmpty) ...[
                            const SizedBox(height: 14),
                            Divider(color: tokens.border),
                            const SizedBox(height: 10),
                            for (final entry in detail.credits.entries)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 110,
                                      child: Text(
                                        entry.key,
                                        style: TextStyle(
                                          color: tokens.contentTertiary,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Expanded(
                                      child: Text(
                                        entry.value,
                                        style: TextStyle(
                                          color: tokens.contentPrimary,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],

                  // Public Comments Section
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: tokens.surfaceRaised,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: tokens.border,
                        width: tokens.borderWidth,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'KOMMENTARE (${detail.comments.length})',
                              style: TextStyle(
                                color: tokens.contentTertiary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.9,
                              ),
                            ),
                            TextButton(
                              onPressed: () => _openInBrowser(item),
                              child: const Text('Auf Website antworten'),
                            ),
                          ],
                        ),
                        if (detail.comments.isEmpty)
                          Text(
                            'Noch keine öffentlichen Kommentare ausgelesen. Öffne den Thread auf audiochan.com, um alle Kommentare anzuzeigen.',
                            style: TextStyle(
                              color: tokens.contentTertiary,
                              fontSize: 13,
                            ),
                          )
                        else
                          for (final comment in detail.comments)
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'u/${comment.author}',
                                    style: TextStyle(
                                      color: tokens.primaryLight,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    comment.body,
                                    style: TextStyle(
                                      color: tokens.contentSecondary,
                                      fontSize: 13.5,
                                      height: 1.4,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Divider(color: tokens.border, height: 1),
                                ],
                              ),
                            ),
                      ],
                    ),
                  ),

                  // Related items
                  if (detail.relatedItems.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    Text(
                      'Listeners Also Enjoyed',
                      style: TextStyle(
                        color: tokens.contentPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final rel in detail.relatedItems.take(5))
                      AudioFeedCard(
                        item: rel,
                        player: widget.player,
                        isFavorite: false,
                        onTapCard: () {
                          Navigator.of(context).pushReplacement(
                            MaterialPageRoute<void>(
                              builder: (_) => AudioDetailScreen(
                                initialItem: rel,
                                repository: widget.repository,
                                player: widget.player,
                                isFavorite: false,
                                onToggleFavorite: widget.onToggleFavorite,
                                onTapTag: widget.onTapTag,
                              ),
                            ),
                          );
                        },
                        onToggleFavorite: () => widget.onToggleFavorite(rel.id),
                        onTapTag: (t) {
                          Navigator.of(context).pop();
                          widget.onTapTag(t);
                        },
                        onAddToQueue: () => widget.player.addToQueue(rel),
                      ),
                  ],
                ],
              ),
            ),
          ),
          PersistentMiniPlayer(
            player: widget.player,
            onOpenDetail: (_) {},
            onOpenInBrowser: _openInBrowser,
          ),
        ],
      ),
    );
  }
}

class _DetailPlayerCard extends StatelessWidget {
  const _DetailPlayerCard({
    required this.item,
    required this.detail,
    required this.player,
    required this.onOpenInBrowser,
  });

  final AudioItem item;
  final AudioDetail detail;
  final AudioPlayerService player;
  final VoidCallback onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;

    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final isActive = player.currentItem?.id == item.id;
        final isPlaying = isActive && player.isPlaying;
        final progress = isActive ? player.progress : 0.0;
        final needsVerify = isActive
            ? player.requiresWebVerification
            : detail.requiresWebVerification;

        return Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: tokens.surfaceRaised,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: tokens.borderStrong,
              width: tokens.borderWidth,
            ),
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: AudiochanWaveformBar(
                      amplitudes: item.resolvedWaveform,
                      progress: progress,
                      playedColor: tokens.waveformProgress,
                      unplayedColor: tokens.waveformUnplayed,
                      height: 54,
                      onSeek: (fraction) {
                        if (isActive && !player.requiresWebVerification) {
                          player.seekToFraction(fraction);
                        } else {
                          player.playItem(item);
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 14),
                  Material(
                    color: tokens.primaryButton,
                    shape: const CircleBorder(),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        if (isActive && !player.requiresWebVerification) {
                          player.togglePlayPause();
                        } else {
                          player.playItem(item);
                        }
                      },
                      child: SizedBox(
                        width: 56,
                        height: 56,
                        child: Icon(
                          isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 32,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isActive ? _fmt(player.position) : '0:00',
                    style: TextStyle(color: tokens.contentTertiary, fontSize: 12),
                  ),
                  Text(
                    isActive && player.duration.inSeconds > 0
                        ? _fmt(player.duration)
                        : item.formattedDuration,
                    style: TextStyle(color: tokens.contentTertiary, fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Divider(color: tokens.border, height: 1),
              const SizedBox(height: 6),
              // Secondary control row mirroring audiochan.com detail player
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    tooltip: player.isMuted ? 'Ton an' : 'Stumm',
                    onPressed: player.toggleMute,
                    icon: Icon(
                      player.isMuted
                          ? Icons.volume_off_rounded
                          : Icons.volume_up_rounded,
                      size: 20,
                      color: player.isMuted
                          ? tokens.dangerLight
                          : tokens.contentTertiary,
                    ),
                  ),
                  TextButton(
                    onPressed: player.cycleSpeed,
                    child: Text(
                      '${player.playbackSpeed.toStringAsFixed(player.playbackSpeed % 1 == 0 ? 0 : 2)}×',
                      style: TextStyle(
                        color: tokens.contentSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Wiederholen',
                    onPressed: player.toggleLoop,
                    icon: Icon(
                      Icons.repeat_rounded,
                      size: 20,
                      color: player.isLooping
                          ? tokens.primaryLight
                          : tokens.contentTertiary,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Zur Warteschlange',
                    onPressed: () {
                      player.addToQueue(item);
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Zur Warteschlange hinzugefügt'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                    icon: Icon(
                      Icons.queue_music_rounded,
                      size: 20,
                      color: tokens.contentTertiary,
                    ),
                  ),
                ],
              ),
              if (needsVerify) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: tokens.surfaceOverlay,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: tokens.borderStrong),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hinweis zur Audio-Wiedergabe',
                        style: TextStyle(
                          color: tokens.contentPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'audiochan.com schützt Audio-Streams über eine Verifizierung (Cloudflare Turnstile). Öffne die Originalseite im In-App-Browser oder teste den nativen Mini-Player mit dem lokalen Ambient-Testton.',
                        style: TextStyle(
                          color: tokens.contentTertiary,
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: onOpenInBrowser,
                              icon: const Icon(Icons.public_rounded, size: 17),
                              label: const Text('Im Browser öffnen'),
                              style: FilledButton.styleFrom(
                                backgroundColor: tokens.primaryButton,
                                foregroundColor: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () =>
                                player.playLocalAmbientPreview(item),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: tokens.contentPrimary,
                              side: BorderSide(color: tokens.borderStrong),
                            ),
                            child: const Text('Testton'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  static String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }
}

class _CreatorDetailCard extends StatelessWidget {
  const _CreatorDetailCard({
    required this.item,
    required this.onOpenExternalLink,
  });

  final AudioItem item;
  final ValueChanged<String> onOpenExternalLink;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final creator = item.creator;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceRaised,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.border,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.kind == ContentKind.script ? 'WRITER' : 'VOICE',
            style: TextStyle(
              color: tokens.contentTertiary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.9,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.primary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: creator.avatarUrl != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          creator.avatarUrl!,
                          width: 44,
                          height: 44,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Text(
                            creator.label.substring(0, 1).toUpperCase(),
                            style: TextStyle(
                              color: tokens.primaryLight,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      )
                    : Text(
                        creator.label.substring(0, 1).toUpperCase(),
                        style: TextStyle(
                          color: tokens.primaryLight,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      creator.label,
                      style: TextStyle(
                        color: tokens.contentPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      creator.handle,
                      style: TextStyle(
                        color: tokens.contentTertiary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (creator.externalLinks.isNotEmpty) ...[
            const SizedBox(height: 12),
            Divider(color: tokens.border, height: 1),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in creator.externalLinks.entries)
                  ActionChip(
                    avatar: Icon(
                      Icons.link_rounded,
                      size: 16,
                      color: tokens.primaryLight,
                    ),
                    label: Text(entry.key),
                    onPressed: () => onOpenExternalLink(entry.value),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
