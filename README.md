# Music Assistant iOS App (Swift / SwiftUI)

Native iPhone-App (iOS 17.0+, Swift 5.0) für **Music Assistant (v2.11.3+, Schema 133)** im **KLIM Pixel-Workshop Design** (Dark `#0a0b10` / `#ff6b1a` Orange + Hell-Theme).

## Funktionen
- **Vollständige MA-Steuerung:** WebSocket JSON-RPC Client (`ws(s)://<host>/ws`) mit Benutzername/Passwort-Login oder Access-Token (Keychain), Live-Events, Auto-Reconnect.
- **Start, Mediathek & Suche:** Empfehlungen, Zuletzt gehört, Titel/Alben/Interpreten/Playlists/Radios/Podcasts/Hörbücher, Favoriten, Playlist-Erstellung, globale Multi-Provider-Suche.
- **Now Playing, Queue & Player:** Audio-Format-Badge, Lockscreen & Control Center (`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`), Shuffle/Repeat/Endlos-Radio, Drag-to-Reorder Queue, Queue-Transfer, Multiroom-Gruppen, Quellen-Auswahl, AirPlay (`AVRoutePickerView`).
- **iPhone als lokaler Player (Sendspin):** Optionaler PCM-Audio-Receiver über `/sendspin` + `AVAudioEngine` / `AVAudioPlayerNode` mit Hintergrund-Audio.
- **DSP Studio:**
  - Live **64-Band vDSP-RTA** (Apple Accelerate `vDSP_fft_zrip` gegen `/milkdrop_visualizer`) mit Peak-Hold, RMS/Peak & Beat-LED.
  - Interaktiver **Parametric-EQ Canvas** mit exakter RBJ-Biquad-Kurve und per Finger ziehbaren Band-Punkten.
  - Alle **6 MA Pro-Filter** (`Compressor`, `Tone Control`, `High/Low Pass`, `Balance`, `Crossfeed`, `Safety Limiter`) + **Pitch/Transpose** (inkl. 432 Hz / 444 Hz) + **Stereo-Breite** + Presets + A/B-Bypass.
  - Alle **10 stackbaren Studio-FX** (`Hall`, `Reverb`, `Delay`, `Chorus`, `3D Raum`, `Tape / Vinyl`, `Sub-Punch`, `Harmonizer`, `Flanger`, `Megaphon`) mit nativer On-Device Swift-IR-Synthese (`IRSynthesizer.swift`, kompatibel mit `__studio_<fx>_<sha1_10>`).
  - Optionales **Home Assistant Light Sync** (`ma_dsp_studio` WebSocket mit 12 Show-Presets).
- **Lyrics (Doppellösung):**
  - **Native SwiftUI Synced-Lyrics** (Wort-/Zeilen-Sync, Tap-to-Seek, manuelle Multi-Quellen-Suche über MA, LyricsPlus, LRCLIB, Karalyr, Lyrics.ovh).
  - **Offline 59-Effekte-Stage** (16× 3D Pixel-Art inkl. Kassette, Vinyl, E-Mail-Inbox, Wellen-Regie & 4 Farbprofile) komplett offline in `MusicAssistant/Resources/LyricsStage/`.

## Build & Installation (wie `docmost-ios`)
Da `xcodebuild` macOS benötigt, wird die App über **XcodeGen (`project.yml`) + GitHub Actions (`.github/workflows/release.yml` auf `macos-latest`)** gebaut:
1. Projekt in ein GitHub-Repository pushen.
2. Workflow **`Build & Release (iOS IPA)`** erzeugt automatisch das Artifact **`MusicAssistant-iOS-unsigned.ipa`** (bei `v*`-Tag als GitHub Release).
3. `.ipa` per **SideStore**, **AltStore** oder **Sideloadly** auf dem iPhone installieren (oder auf einem Mac lokal `xcodegen generate && open MusicAssistant.xcodeproj`).

## Lokale Hilfsskripte
- `python3 scripts/generate_app_icon.py` — erzeugt `AppIcon-1024.png` (1024×1024 RGB PNG).
- `python3 scripts/bundle_lyrics_stage.py` — bündelt alle 59 Effekte + 14 Fonts offline für `WKWebView`.
- `python3 scripts/verify_ios_project.py` — prüft YAML/Plists/Assets, alle 34 Swift-Dateien (Lexer, Imports, Duplikate, `appState.*`-Referenzen) und testet `LyricsStage` live in headless Chromium (390×844).
