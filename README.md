# Audiochan Android Client (Flutter)

Ein mobiler Android-Client und `robots.txt`-konformer Scraper für öffentlich zugängliche Inhalte von [audiochan.com](https://audiochan.com), entwickelt mit **Flutter**.

## Features

- **Originalgetreues Design:** Dark Mode (*Classic Dark*), Light Mode (*Classic Light* & *Lavender Dream*) sowie **High-Contrast**-Option basierend auf der CSS-Farbpalette und dem mobilen Layout von `audiochan.com`.
- **Persistenter Mini-Audio-Player:** Läuft beim Scrollen, Suchen und Tab-Wechsel weiter (`just_audio` + `audio_session`), inklusive gespiegelter Waveform-Seekbar, Speed (`0.75×–2.0×`), Mute, Loop und Warteschlange.
- **Feed, Kategorien, Suche & Filter:** `Audios` / `Scripts` / `Tags` (mit `Combine tags 0/5`), Sortierung (`For You`, `Trending`, `New`), Filter (`Audience`, `Länge`, SFW/`18+`), Pull-to-Refresh sowie Such-Shortcuts (`u/creator`, `#tag`, `!tag`, `a/`, `s/`).
- **Bibliothek (Gemerkt, Playlists & Offline-Downloads):**
  - Eigene lokale Playlists erstellen, umbenennen, verwalten und sequenziell abspielen.
  - Direkte öffentliche Audio-Links lokal herunterladen und offline direkt von Disk abspielen.
- **Saubere Scraping-Architektur:**
  - Strenge Trennung von UI, Repository, Scraper, HTML/XML-Parser (`package:http` + `package:html`) und Audio-Engine.
  - `robots.txt`-Prüfung (RFC 9309), sequenzielles Rate-Limiting (`>= 1.15 s` bzw. `Crawl-delay`), zweistufiges TTL-Caching mit Offline-Fallback und typisierte Fehlerbehandlung.
  - Respektiert Cloudflare-Turnstile-Schutz auf Stream-Endpunkten ohne Umgehung (bietet direkten In-App-Browser-Zugriff).

## Download (APK)

Die fertige Android-APK (`app-release.apk`) findest du unter **[Releases](https://github.com/Koonachi/audiochan-android-client/releases)**.

## Selbst bauen

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
