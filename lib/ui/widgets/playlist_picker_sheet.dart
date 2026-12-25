import 'package:material_ui/material_ui.dart';

import '../../data/models/audio_models.dart';
import '../../services/library_service.dart';
import '../theme/audiochan_theme.dart';

/// Opens a modal sheet allowing the user to save [item] into an existing
/// playlist or create a brand new playlist on the spot.
Future<void> showAddToPlaylistSheet({
  required BuildContext context,
  required AudioItem item,
  required LibraryService library,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.acTokens.surfaceRaised,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _PlaylistPickerSheet(item: item, library: library),
  );
}

class _PlaylistPickerSheet extends StatefulWidget {
  const _PlaylistPickerSheet({
    required this.item,
    required this.library,
  });

  final AudioItem item;
  final LibraryService library;

  @override
  State<_PlaylistPickerSheet> createState() => _PlaylistPickerSheetState();
}

class _PlaylistPickerSheetState extends State<_PlaylistPickerSheet> {
  final TextEditingController _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _createAndAdd() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    final playlist = await widget.library.createPlaylist(name);
    await widget.library.addItemToPlaylist(playlist.id, widget.item);
    _nameController.clear();
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Zu neuer Playlist "${playlist.name}" hinzugefügt'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.acTokens;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: ListenableBuilder(
        listenable: widget.library,
        builder: (context, _) {
          final playlists = widget.library.playlists;
          return Column(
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
              const SizedBox(height: 14),
              Text(
                'In Playlist speichern',
                style: TextStyle(
                  color: tokens.contentPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                widget.item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: tokens.contentTertiary, fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _nameController,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _createAndAdd(),
                      decoration: const InputDecoration(
                        hintText: 'Neue Playlist benennen…',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _createAndAdd,
                    style: FilledButton.styleFrom(
                      backgroundColor: tokens.primaryButton,
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Erstellen'),
                  ),
                ],
              ),
              if (playlists.isNotEmpty) ...[
                const SizedBox(height: 14),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: playlists.length,
                    itemBuilder: (_, idx) {
                      final pl = playlists[idx];
                      final alreadyIn =
                          pl.items.any((e) => e.id == widget.item.id);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          alreadyIn
                              ? Icons.playlist_add_check_rounded
                              : Icons.queue_music_rounded,
                          color: alreadyIn
                              ? tokens.primaryLight
                              : tokens.contentSecondary,
                        ),
                        title: Text(
                          pl.name,
                          style: TextStyle(
                            color: tokens.contentPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${pl.items.length} Einträge',
                          style: TextStyle(
                            color: tokens.contentTertiary,
                            fontSize: 12,
                          ),
                        ),
                        trailing: alreadyIn
                            ? Icon(
                                Icons.check_circle_rounded,
                                color: tokens.primaryLight,
                                size: 20,
                              )
                            : const Icon(Icons.add_rounded, size: 20),
                        onTap: () async {
                          final added = await widget.library
                              .addItemToPlaylist(pl.id, widget.item);
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                added
                                    ? 'Zu "${pl.name}" hinzugefügt'
                                    : 'Bereits in "${pl.name}" enthalten',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
