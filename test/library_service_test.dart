import 'dart:io';

import 'package:audiochan_client/core/errors/scraper_exceptions.dart';
import 'package:audiochan_client/data/models/audio_models.dart';
import 'package:audiochan_client/services/audio_player_service.dart';
import 'package:audiochan_client/services/library_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const sampleAudio = AudioItem(
    id: 'offline_track_1',
    title: 'Calm Rain Ambience',
    pageUrl: 'https://audiochan.com/a/offline_track_1',
    creator: CreatorInfo(username: 'soundmaker'),
    durationSeconds: 180,
    directAudioUrl: 'https://cdn.example.com/rain.mp3',
  );

  const protectedAudio = AudioItem(
    id: 'protected_track_2',
    title: 'Protected Stream Entry',
    pageUrl: 'https://audiochan.com/a/protected_track_2',
    creator: CreatorInfo(username: 'voiceactor'),
  );

  group('LibraryService (Playlists & Offline Downloads)', () {
    test('creates, renames, populates, and deletes local playlists', () async {
      final library = LibraryService();
      addTearDown(library.dispose);

      final pl = await library.createPlaylist('Einschlafen');
      expect(library.playlists, hasLength(1));
      expect(pl.name, 'Einschlafen');

      final addedFirst = await library.addItemToPlaylist(pl.id, sampleAudio);
      final addedDup = await library.addItemToPlaylist(pl.id, sampleAudio);
      expect(addedFirst, isTrue);
      expect(addedDup, isFalse);
      expect(library.playlists.first.items, hasLength(1));

      await library.renamePlaylist(pl.id, 'Abend-Mix');
      expect(library.playlists.first.name, 'Abend-Mix');

      await library.removeItemFromPlaylist(pl.id, sampleAudio.id);
      expect(library.playlists.first.items, isEmpty);

      await library.deletePlaylist(pl.id);
      expect(library.playlists, isEmpty);
    });

    test('downloads direct public audio to disk and cleans up on delete',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('ac_offline_test_');
      addTearDown(() async {
        if (tempDir.existsSync()) await tempDir.delete(recursive: true);
      });

      final fakeBytes = List<int>.filled(2048, 42);
      final mockClient = MockClient.streaming((request, _) async {
        return http.StreamedResponse(
          Stream.value(fakeBytes),
          200,
          contentLength: fakeBytes.length,
        );
      });

      final library = LibraryService(
        httpClient: mockClient,
        storageDirProvider: () async => tempDir,
      );
      addTearDown(library.dispose);

      final entry = await library.downloadAudio(sampleAudio);
      expect(library.isDownloaded(sampleAudio.id), isTrue);
      expect(entry.sizeBytes, 2048);
      expect(File(entry.localFilePath).existsSync(), isTrue);
      expect(library.getLocalFilePathIfReady(sampleAudio.id), entry.localFilePath);

      // AudioPlayerService prioritizes the local offline file
      final player = AudioPlayerService(
        enableNativeAudio: false,
        offlinePathResolver: library.getLocalFilePathIfReady,
      );
      addTearDown(player.dispose);

      await player.playItem(sampleAudio.copyWith(directAudioUrl: null));
      expect(player.isPlayingOfflineFile, isTrue);
      expect(player.isPlaying, isTrue);
      await player.stopAndDismiss();

      // Deleting removes file from disk
      await library.deleteOfflineAudio(sampleAudio.id);
      expect(library.isDownloaded(sampleAudio.id), isFalse);
      expect(File(entry.localFilePath).existsSync(), isFalse);
    });

    test('refuses download cleanly with MediaProtectedException when stream is gated',
        () async {
      final library = LibraryService();
      addTearDown(library.dispose);

      await expectLater(
        () => library.downloadAudio(protectedAudio),
        throwsA(isA<MediaProtectedException>()),
      );
    });

    test('playPlaylist starts first item and queues remaining tracks', () async {
      final player = AudioPlayerService(enableNativeAudio: false);
      addTearDown(player.dispose);

      await player.playPlaylist([sampleAudio, protectedAudio]);
      expect(player.currentItem?.id, sampleAudio.id);
      expect(player.queue, hasLength(1));
      expect(player.queue.first.id, protectedAudio.id);
      await player.stopAndDismiss();
    });
  });
}
