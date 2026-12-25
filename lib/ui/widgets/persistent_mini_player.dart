import 'package:material_ui/material_ui.dart';

import '../../data/models/audio_models.dart';
import '../../services/audio_player_service.dart';
import '../theme/audiochan_theme.dart';
import 'waveform_bar.dart';

/// Persistent bottom mini-player docked above the mobile bottom nav bar.
///
/// Mirrors audiochan.com's 80px (`--miniplayer-height: 5rem`) elevated bar so
/// audio playback stays active and controllable while browsing all screens.
class PersistentMiniPlayer extends StatelessWidget {
  const PersistentMiniPlayer({
    super.key,
    required this.player,
    required this.onOpenDetail,
    required this.onOpenInBrowser,
  });

  final AudioPlayerService player;
  final ValueChanged<AudioItem> onOpenDetail;
  final ValueChanged<AudioItem> onOpenInBrowser;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: player,
      builder: (context, _) {
        final item = player.currentItem;
        if (item == null) return const SizedBox.shrink();

        final tokens = context.acTokens;

        return Container(
          decoration: BoxDecoration(
            color: tokens.surfaceOverlay,
            border: Border(
              top: BorderSide(color: tokens.borderStrong, width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: tokens.isDark ? 0.45 : 0.14),
                blurRadius: 24,
                offset: const Offset(0, -6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Interactive top progress ribbon
              LinearProgressIndicator(
                value: player.isLoading ? null : player.progress,
                minHeight: 3,
                backgroundColor: tokens.waveformUnplayed,
                valueColor: AlwaysStoppedAnimation<Color>(tokens.primary),
              ),
              InkWell(
                onTap: () => _openExpandedSheet(context, item),
                child: SizedBox(
                  height: 76,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(
                      children: [
                        // Waveform / Play Status Badge
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(10),
                            gradient: LinearGradient(
                              colors: [tokens.primary, tokens.accent],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                          child: Icon(
                            player.requiresWebVerification
                                ? Icons.verified_user_outlined
                                : Icons.graphic_eq_rounded,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        // Title + Creator + Time / Status
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tokens.contentPrimary,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      player.requiresWebVerification
                                          ? 'Stream geschützt • Tippen für Optionen'
                                          : (player.isPlayingOfflineFile
                                              ? 'Offline • ${item.creator.label}'
                                              : (player.isLocalPreview
                                                  ? 'Vorschau • ${item.creator.label}'
                                                  : item.creator.label)),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: player.requiresWebVerification
                                            ? tokens.dangerLight
                                            : tokens.contentTertiary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  if (!player.requiresWebVerification) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      '${_formatDuration(player.position)} / ${_formatDuration(player.duration)}',
                                      style: TextStyle(
                                        color: tokens.primaryLight,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        // Controls
                        if (player.requiresWebVerification)
                          FilledButton.tonal(
                            onPressed: () => onOpenInBrowser(item),
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  tokens.primary.withValues(alpha: 0.18),
                              foregroundColor: tokens.primaryLight,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: const Size(0, 34),
                            ),
                            child: const Text(
                              'Öffnen',
                              style: TextStyle(fontSize: 12),
                            ),
                          )
                        else ...[
                          IconButton(
                            tooltip: '15 Sekunden zurück',
                            visualDensity: VisualDensity.compact,
                            onPressed: () =>
                                player.seekRelative(const Duration(seconds: -15)),
                            icon: Icon(
                              Icons.replay_10_rounded,
                              color: tokens.contentSecondary,
                            ),
                          ),
                          Material(
                            color: tokens.primaryButton,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: player.togglePlayPause,
                              child: SizedBox(
                                width: 42,
                                height: 42,
                                child: player.isLoading
                                    ? const Padding(
                                        padding: EdgeInsets.all(10),
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : Icon(
                                        player.isPlaying
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 26,
                                      ),
                              ),
                            ),
                          ),
                        ],
                        IconButton(
                          tooltip: 'Player schließen',
                          visualDensity: VisualDensity.compact,
                          onPressed: player.stopAndDismiss,
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: tokens.contentTertiary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openExpandedSheet(BuildContext context, AudioItem item) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.acTokens.surfaceRaised,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return ListenableBuilder(
          listenable: player,
          builder: (ctx, _) {
            final tokens = ctx.acTokens;
            final active = player.currentItem ?? item;

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: tokens.borderStrong,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                active.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tokens.contentPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                active.creator.handle,
                                style: TextStyle(
                                  color: tokens.primaryLight,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Detailseite öffnen',
                          onPressed: () {
                            Navigator.of(sheetCtx).pop();
                            onOpenDetail(active);
                          },
                          icon: Icon(
                            Icons.open_in_new_rounded,
                            color: tokens.contentSecondary,
                          ),
                        ),
                      ],
                    ),
                    if (player.statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: tokens.surfaceOverlay,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: player.requiresWebVerification
                                ? tokens.danger.withValues(alpha: 0.4)
                                : tokens.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          player.statusMessage!,
                          style: TextStyle(
                            color: tokens.contentSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    AudiochanWaveformBar(
                      amplitudes: active.resolvedWaveform,
                      progress: player.progress,
                      playedColor: tokens.waveformProgress,
                      unplayedColor: tokens.waveformUnplayed,
                      height: 60,
                      onSeek: player.requiresWebVerification
                          ? null
                          : player.seekToFraction,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDuration(player.position),
                          style: TextStyle(
                            color: tokens.contentTertiary,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          _formatDuration(player.duration),
                          style: TextStyle(
                            color: tokens.contentTertiary,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (player.requiresWebVerification)
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.of(sheetCtx).pop();
                                onOpenInBrowser(active);
                              },
                              icon: const Icon(Icons.public_rounded),
                              label: const Text('Auf audiochan.com öffnen'),
                              style: FilledButton.styleFrom(
                                backgroundColor: tokens.primaryButton,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          OutlinedButton.icon(
                            onPressed: () =>
                                player.playLocalAmbientPreview(active),
                            icon: const Icon(Icons.hearing_rounded, size: 18),
                            label: const Text('Testton'),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: tokens.contentPrimary,
                              side: BorderSide(color: tokens.borderStrong),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                            ),
                          ),
                        ],
                      )
                    else
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          IconButton(
                            tooltip: player.isMuted ? 'Ton an' : 'Stumm',
                            onPressed: player.toggleMute,
                            icon: Icon(
                              player.isMuted
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              color: player.isMuted
                                  ? tokens.dangerLight
                                  : tokens.contentSecondary,
                            ),
                          ),
                          IconButton(
                            tooltip: '-15s',
                            onPressed: () => player
                                .seekRelative(const Duration(seconds: -15)),
                            icon: Icon(
                              Icons.replay_10_rounded,
                              color: tokens.contentPrimary,
                              size: 28,
                            ),
                          ),
                          Material(
                            color: tokens.primaryButton,
                            shape: const CircleBorder(),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: player.togglePlayPause,
                              child: SizedBox(
                                width: 58,
                                height: 58,
                                child: Icon(
                                  player.isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 34,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '+15s',
                            onPressed: () => player
                                .seekRelative(const Duration(seconds: 15)),
                            icon: Icon(
                              Icons.forward_10_rounded,
                              color: tokens.contentPrimary,
                              size: 28,
                            ),
                          ),
                          TextButton(
                            onPressed: player.cycleSpeed,
                            child: Text(
                              '${player.playbackSpeed.toStringAsFixed(player.playbackSpeed % 1 == 0 ? 0 : 2)}×',
                              style: TextStyle(
                                color: tokens.primaryLight,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Wiederholen',
                            onPressed: player.toggleLoop,
                            icon: Icon(
                              Icons.repeat_one_rounded,
                              color: player.isLooping
                                  ? tokens.primaryLight
                                  : tokens.contentTertiary,
                            ),
                          ),
                        ],
                      ),
                    if (player.queue.isNotEmpty) ...[
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Warteschlange (${player.queue.length})',
                            style: TextStyle(
                              color: tokens.contentSecondary,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          TextButton(
                            onPressed: player.clearQueue,
                            child: const Text('Leeren'),
                          ),
                        ],
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 150),
                        child: ListView.builder(
                          shrinkWrap: true,
                          itemCount: player.queue.length,
                          itemBuilder: (_, idx) {
                            final q = player.queue[idx];
                            return ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                q.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: tokens.contentPrimary,
                                  fontSize: 13,
                                ),
                              ),
                              subtitle: Text(
                                q.creator.handle,
                                style: TextStyle(
                                  color: tokens.contentTertiary,
                                  fontSize: 11,
                                ),
                              ),
                              trailing: IconButton(
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: () => player.removeFromQueue(q.id),
                              ),
                              onTap: () => player.playItem(q),
                            );
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  static String _formatDuration(Duration d) {
    final totalSecs = d.inSeconds;
    if (totalSecs < 0) return '0:00';
    final h = totalSecs ~/ 3600;
    final m = (totalSecs % 3600) ~/ 60;
    final s = totalSecs % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
