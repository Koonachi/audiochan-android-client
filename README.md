# Audiochan Lite (Android / Flutter)

Ein extrem leichtgewichtiger, optimierter Android-Client für [audiochan.com](https://audiochan.com), entwickelt mit **Flutter**, der das Einfrieren mobiler Browser durch schwere CSS-/Canvas-Effekte verhindert.

## Highlights (v2.0.0 — Audiochan Lite)

- **Ultra-Lite / Lite / Original Performance-Modi:**
  - Entfernt GPU-lastige `backdrop-filter: blur`-Effekte, CSS-Animationen, Transitions, Box-/Text-Shadows und schwere Rive-`<canvas>`-Animationen.
  - Aktiviert `content-visibility: auto` auf Feed-Karten (`<article>`), sodass Android nur sichtbare Einträge rendert.
  - Ersetzt im **Ultra-Lite**-Modus riesige SVG-Waveforms durch eine ressourcenschonende, klickbare Fortschrittsleiste (~80 % weniger DOM-Knoten pro Karte).
  - Erzwingt `loading="lazy"` & `decoding="async"` für Bilder/Avatare.
- **Volle Website-Funktionalität:** Echte Titel, Tags, Creator, Filter, Suche, Login, persistente Session-Cookies und reguläre Audio-Wiedergabe (ohne Cloudflare-Turnstile-Schutz zu umgehen).
- **Native Android-Ergonomie:** Echte Android-Zurück-Taste für Web-Navigation, Vollbild-Modus, 1-Tap-RAM/Cache-Reset, dunkler Hintergrund (`#100D18`) ohne weißes Aufblitzen sowie optionaler Handoff an den nativen `just_audio`-Mini-Player.

## Download (APK)

Die fertige Android-APK findest du unter **[Releases](https://github.com/Koonachi/audiochan-android-client/releases)**.

## Selbst bauen

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```
