import 'package:material_ui/material_ui.dart';

import '../../data/models/audio_models.dart';
import '../../data/models/library_models.dart';
import '../../services/audio_player_service.dart';
import '../../services/library_service.dart';
import '../theme/audiochan_theme.dart';
import '../widgets/audio_feed_card.dart';

/// Unified Library screen with 3 sub-tabs:
/// 1. Gemerkt (Favorites)
/// 2. Playlists (Create, manage, play entire playlist)
/// 3. Offline (Downloaded audios ready for offline playback)
class LibraryView extends StatefulWidget {
  const LibraryView({
    super.key,
    required this.library,
    required this.player,
    required this.favoriteItems,
    required this.favoriteIds,
    required this.onOpenDetail,
    required this.onToggleFavorite,
    required this.onTapTag,
    required this.onDownloadItem,
    required this.onAddToPlaylist,
  });

  final LibraryService library;
  final AudioPlayerService player;
  final List<AudioItem> favoriteItems;
  final Set<String> favoriteIds;
  final ValueChanged<AudioItem> onOpenDetail;
  final ValueChanged<String> onToggleFavorite;
  final ValueChanged<String> onTapTag;
  final ValueChanged<AudioItem> onDownloadItem;
  final ValueChanged<AudioItem> onAddToPlaylist;

  @override
  State<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends State<LibraryView> {
  int _subTab = 0; // 0: Gemerkt, 1: Playlists, 2: Offline

  Future<void> _showCreatePlaylistDialog() async {
    final controller = TextEditingController();
    final created = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Neue Playlist'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'z. B. Einschlafen / Favoriten',
          ),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Erstellen'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (created != null && created.trim().isNotEmpty) {
      await widget.library.createPlaylist(created.trim());
    }
  }

  Future<void> _showRenameDialog(UserPlaylist playlist) async {
    final controller = TextEditingController(text: playlist.name);
    final renamed = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Playlist umbenennen'),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Speichern'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (renamed != null && renamed.trim().isNotEmpty) {
      await widget.library.renamePlaylist(playlist.id, renamed.trim());
    }
  }

  void _openPlaylistDetail(UserPlaylist playlist) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PlaylistDetailScreen(
          playlistId: playlist.id,
          library: widget.library,
          player: widget.player,
          onOpenDetail: widget.onOpenDetail,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;

    return ListenableBuilder(
      listenable: widget.library,
      builder: (context, _) {
        return Column(
          children: [
            // Sub-tab bar matching Audiochan underline tabs
            Container(
              height: 44,
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: tokens.border)),
              ),
              child: Row(
                children: [
                  _SubTab(
                    label: 'Gemerkt (${widget.favoriteItems.length})',
                    active: _subTab == 0,
                    onTap: () => setState(() => _subTab = 0),
                  ),
                  _SubTab(
                    label: 'Playlists (${widget.library.playlists.length})',
                    active: _subTab == 1,
                    onTap: () => setState(() => _subTab = 1),
                  ),
                  _SubTab(
                    label: 'Offline (${widget.library.downloads.length})',
                    active: _subTab == 2,
                    onTap: () => setState(() => _subTab = 2),
                  ),
                ],
              ),
            ),
            Expanded(
              child: switch (_subTab) {
                0 => _buildFavorites(tokens),
                1 => _buildPlaylists(tokens),
                _ => _buildOfflineDownloads(tokens),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildFavorites(AudiochanThemeTokens tokens) {
    if (widget.favoriteItems.isEmpty) {
      return _EmptyLibraryState(
        icon: Icons.favorite_border_rounded,
        title: 'Noch keine gemerkten Einträge',
        subtitle:
            'Tippe auf das Herz-Symbol einer Karte, um Audios oder Scripts lokal zu merken.',
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: widget.favoriteItems.length,
      itemBuilder: (_, idx) {
        final item = widget.favoriteItems[idx];
        return AudioFeedCard(
          item: item,
          player: widget.player,
          isFavorite: true,
          isDownloaded: widget.library.isDownloaded(item.id),
          downloadProgress: widget.library.downloadProgress(item.id),
          onTapCard: () => widget.onOpenDetail(item),
          onToggleFavorite: () => widget.onToggleFavorite(item.id),
          onTapTag: widget.onTapTag,
          onAddToQueue: () => widget.player.addToQueue(item),
          onAddToPlaylist: () => widget.onAddToPlaylist(item),
          onDownloadOffline: () => widget.onDownloadItem(item),
        );
      },
    );
  }

  Widget _buildPlaylists(AudiochanThemeTokens tokens) {
    final playlists = widget.library.playlists;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Eigene Playlists',
                style: TextStyle(
                  color: tokens.contentPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              FilledButton.icon(
                onPressed: _showCreatePlaylistDialog,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Neue Playlist'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.primaryButton,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: playlists.isEmpty
              ? const _EmptyLibraryState(
                  icon: Icons.queue_music_rounded,
                  title: 'Noch keine Playlists erstellt',
                  subtitle:
                      'Erstelle eine Playlist und füge Audios direkt über Feed-Karten oder Detailseiten hinzu.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                  itemCount: playlists.length,
                  itemBuilder: (_, idx) {
                    final pl = playlists[idx];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: tokens.surfaceRaised,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: tokens.border,
                            width: tokens.borderWidth,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          onTap: () => _openPlaylistDetail(pl),
                          leading: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              gradient: LinearGradient(
                                colors: [tokens.primary, tokens.accent],
                              ),
                            ),
                            child: const Icon(
                              Icons.library_music_rounded,
                              color: Colors.white,
                            ),
                          ),
                          title: Text(
                            pl.name,
                            style: TextStyle(
                              color: tokens.contentPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${pl.items.length} Einträge',
                            style: TextStyle(
                              color: tokens.contentTertiary,
                              fontSize: 12.5,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (pl.items.isNotEmpty)
                                IconButton(
                                  tooltip: 'Playlist abspielen',
                                  onPressed: () =>
                                      widget.player.playPlaylist(pl.items),
                                  icon: Icon(
                                    Icons.play_circle_filled_rounded,
                                    color: tokens.primaryLight,
                                    size: 28,
                                  ),
                                ),
                              PopupMenuButton<String>(
                                onSelected: (action) {
                                  if (action == 'rename') {
                                    _showRenameDialog(pl);
                                  } else if (action == 'delete') {
                                    widget.library.deletePlaylist(pl.id);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text('Umbenennen'),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Löschen'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildOfflineDownloads(AudiochanThemeTokens tokens) {
    final downloads = widget.library.downloads;
    final totalMb =
        (widget.library.totalOfflineBytes / (1024 * 1024)).toStringAsFixed(1);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Offline-Speicher: $totalMb MB',
                style: TextStyle(
                  color: tokens.contentSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (downloads.isNotEmpty)
                TextButton.icon(
                  onPressed: widget.library.clearAllDownloads,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: const Text('Alle löschen'),
                ),
            ],
          ),
        ),
        Expanded(
          child: downloads.isEmpty
              ? const _EmptyLibraryState(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Keine Offline-Audios gespeichert',
                  subtitle:
                      'Öffentliche direkte Audio-Links können per Download-Symbol für die Offline-Wiedergabe gespeichert werden.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                  itemCount: downloads.length,
                  itemBuilder: (_, idx) {
                    final entry = downloads[idx];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: tokens.surfaceRaised,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: tokens.border,
                            width: tokens.borderWidth,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          onTap: () => widget.player.playItem(entry.item),
                          leading: Container(
                            width: 42,
                            height: 42,
                            decoration: BoxDecoration(
                              color: tokens.primary.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.offline_pin_rounded,
                              color: tokens.primaryLight,
                            ),
                          ),
                          title: Text(
                            entry.item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.contentPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${entry.item.creator.label} • ${entry.formattedSize}',
                            style: TextStyle(
                              color: tokens.contentTertiary,
                              fontSize: 12,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Offline abspielen',
                                onPressed: () =>
                                    widget.player.playItem(entry.item),
                                icon: Icon(
                                  Icons.play_arrow_rounded,
                                  color: tokens.primaryLight,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Download löschen',
                                onPressed: () => widget.library
                                    .deleteOfflineAudio(entry.item.id),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                  color: tokens.contentTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PlaylistDetailScreen extends StatelessWidget {
  const _PlaylistDetailScreen({
    required this.playlistId,
    required this.library,
    required this.player,
    required this.onOpenDetail,
  });

  final String playlistId;
  final LibraryService library;
  final AudioPlayerService player;
  final ValueChanged<AudioItem> onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;

    return ListenableBuilder(
      listenable: library,
      builder: (context, _) {
        final match = library.playlists.where((p) => p.id == playlistId);
        if (match.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Playlist')),
            body: const Center(child: Text('Playlist wurde gelöscht.')),
          );
        }
        final playlist = match.first;

        return Scaffold(
          appBar: AppBar(
            title: Text(playlist.name),
            actions: [
              if (playlist.items.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FilledButton.icon(
                    onPressed: () => player.playPlaylist(playlist.items),
                    icon: const Icon(Icons.play_arrow_rounded, size: 18),
                    label: const Text('Alle spielen'),
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.primaryButton,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          body: playlist.items.isEmpty
              ? const _EmptyLibraryState(
                  icon: Icons.music_note_outlined,
                  title: 'Playlist ist noch leer',
                  subtitle:
                      'Füge Audios über das Playlist-Symbol einer Feed-Karte hinzu.',
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: playlist.items.length,
                  itemBuilder: (_, idx) {
                    final item = playlist.items[idx];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Material(
                        color: tokens.surfaceRaised,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: tokens.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          onTap: () => onOpenDetail(item),
                          leading: CircleAvatar(
                            backgroundColor:
                                tokens.primary.withValues(alpha: 0.2),
                            child: Text(
                              '${idx + 1}',
                              style: TextStyle(
                                color: tokens.primaryLight,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          title: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: tokens.contentPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            '${item.creator.label} • ${item.formattedDuration}',
                            style: TextStyle(
                              color: tokens.contentTertiary,
                              fontSize: 12,
                            ),
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Abspielen',
                                onPressed: () => player.playItem(item),
                                icon: Icon(
                                  Icons.play_arrow_rounded,
                                  color: tokens.primaryLight,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Aus Playlist entfernen',
                                onPressed: () => library.removeItemFromPlaylist(
                                  playlist.id,
                                  item.id,
                                ),
                                icon: Icon(
                                  Icons.remove_circle_outline_rounded,
                                  size: 20,
                                  color: tokens.contentTertiary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}

class _SubTab extends StatelessWidget {
  const _SubTab({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Expanded(
      child: InkWell(
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: active ? tokens.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: active ? tokens.contentPrimary : tokens.contentTertiary,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              fontSize: 12.5,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyLibraryState extends StatelessWidget {
  const _EmptyLibraryState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 46, color: tokens.contentTertiary),
            const SizedBox(height: 12),
            Text(
              title,
              style: TextStyle(
                color: tokens.contentPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: tokens.contentTertiary, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
