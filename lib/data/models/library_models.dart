import 'audio_models.dart';

/// User-created local playlist storing ordered [AudioItem] entries.
class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.createdAt,
    this.items = const [],
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final List<AudioItem> items;

  UserPlaylist copyWith({
    String? name,
    List<AudioItem>? items,
  }) {
    return UserPlaylist(
      id: id,
      name: name ?? this.name,
      createdAt: createdAt,
      items: items ?? this.items,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory UserPlaylist.fromJson(Map<String, dynamic> json) {
    return UserPlaylist(
      id: json['id'] as String,
      name: json['name'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (json['createdAt'] as int?) ?? 0,
      ),
      items: ((json['items'] as List?) ?? const [])
          .map((e) => AudioItem.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }
}

/// Locally downloaded audio entry stored in app documents directory.
class OfflineAudioEntry {
  const OfflineAudioEntry({
    required this.item,
    required this.localFilePath,
    required this.sizeBytes,
    required this.downloadedAt,
  });

  final AudioItem item;
  final String localFilePath;
  final int sizeBytes;
  final DateTime downloadedAt;

  String get formattedSize {
    if (sizeBytes < 1024) return '$sizeBytes B';
    if (sizeBytes < 1024 * 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Map<String, dynamic> toJson() => {
        'item': item.toJson(),
        'localFilePath': localFilePath,
        'sizeBytes': sizeBytes,
        'downloadedAt': downloadedAt.millisecondsSinceEpoch,
      };

  factory OfflineAudioEntry.fromJson(Map<String, dynamic> json) {
    return OfflineAudioEntry(
      item: AudioItem.fromJson(json['item'] as Map<String, dynamic>),
      localFilePath: json['localFilePath'] as String,
      sizeBytes: (json['sizeBytes'] as int?) ?? 0,
      downloadedAt: DateTime.fromMillisecondsSinceEpoch(
        (json['downloadedAt'] as int?) ?? 0,
      ),
    );
  }
}
