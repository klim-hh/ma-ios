#!/usr/bin/env python3
"""Bundle all 59 animated lyrics effects + offline fonts into MusicAssistant/Resources/LyricsStage/.

Produces a classic non-module script (`lyrics-stage.js`) so WKWebView can load it directly from
`file://` inside the iOS app bundle without ES-module CORS failures.
"""

from __future__ import annotations

import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC_WWW = Path("/root/ma-animated-lyrics-agy/animated_lyrics/www")
SRC_EXTRA_FONTS = Path("/root/redesign/ma/fonts")
OUT_DIR = ROOT / "MusicAssistant" / "Resources" / "LyricsStage"

IMPORT_RE = re.compile(r'^import \{ ([^}]+) \} from "([^"]+)";\n', re.MULTILINE)
EXPORT_RE = re.compile(r"^export (?=(?:const|let|class|(?:async )?function) (\w+))", re.MULTILINE)


def _mod_name(path: str) -> str:
    return "$" + re.sub(r"\W", "_", Path(path).stem)


def pack_module(path: Path, done: dict[str, str]) -> None:
    if path.name in done:
        return
    code = path.read_text(encoding="utf-8")
    for _, other in IMPORT_RE.findall(code):
        pack_module((path.parent / other).resolve(), done)
    code = IMPORT_RE.sub(
        lambda m: f"const {{ {m[1].replace(' as ', ': ')} }} = {_mod_name(m[2])};\n",
        code,
    )
    names = EXPORT_RE.findall(code)
    code = EXPORT_RE.sub("", code)
    # Expose STYLES & GROUPS on app.js so window.__maStage.getInfo() reports exact metadata.
    if path.name == "app.js":
        needle = "this.mw = this.vw * 0.88;"
        assert needle in code, f"app.js: expected `{needle}` for narrow portrait iPhone patch"
        code = code.replace(
            needle,
            "this.mw = this.vw * (this.W <= 460 && this.H > this.W ? 0.84 : 0.88);",
            1,
        )
        for extra in ("STYLES", "GROUPS", "COLORS", "FACES"):
            if extra not in names:
                names.append(extra)
    left = re.search(r"^(?:import|export)\b.*", code, re.MULTILINE)
    assert not left, f"{path.name}: unresolvable module syntax: {left.group(0)}"
    if names:
        code = (
            f"const {_mod_name(path.name)} = (() => {{\n"
            f"{code}\n"
            f"return {{ {', '.join(names)} }};\n"
            f"}})();\n"
        )
    else:
        code = f"(() => {{\n{code}\n}})();\n"
    done[path.name] = f"/* {path.name} */\n{code}"


IOS_ADAPTER_JS = r"""
/* ios-host-adapter.js */
(() => {
  const { App, prefs, STYLES, GROUPS, COLORS, FACES } = $app;
  const { LANG, T } = $texts;

  const PREFS_KEY = "ma-ios-lyrics-prefs";
  const postToSwift = (payload) => {
    try {
      window.webkit?.messageHandlers?.maLyrics?.postMessage(payload);
    } catch (_) {}
  };

  try {
    const saved = JSON.parse(localStorage.getItem(PREFS_KEY) || "{}");
    if (saved && typeof saved === "object") Object.assign(prefs, saved);
  } catch (_) {}

  const save = () => {
    try {
      localStorage.setItem(PREFS_KEY, JSON.stringify(prefs));
    } catch (_) {}
    postToSwift({ type: "prefs", prefs: { ...prefs } });
  };

  let state = null; // { song, position, playing, speed, at }
  const lyricsCache = new Map(); // songId -> { lrc, wordLines, songParts, plain, palette, source }
  const lyricsWaiters = new Map(); // songId -> Array<resolve>
  const coverCache = new Map(); // songId -> dataUrl/url

  const normalizeCover = (s) => (s && s.cover) || "";

  const player = {
    now() {
      if (!state) return null;
      const elapsed = state.playing ? Math.max(0, (performance.now() - state.at) / 1000) * (state.speed || 1) : 0;
      return {
        song: state.song,
        position: Math.max(0, (state.position || 0) + elapsed),
        playing: !!state.playing,
      };
    },
    lyrics(song) {
      if (!song) return Promise.resolve({});
      if (lyricsCache.has(song.id)) {
        const entry = lyricsCache.get(song.id);
        return Promise.resolve({
          synced: entry.lrc || "",
          wordLines: Array.isArray(entry.wordLines) && entry.wordLines.length ? entry.wordLines : null,
          songParts: Array.isArray(entry.songParts) ? entry.songParts : null,
          plain: entry.plain || "",
          palette: entry.palette || null,
        });
      }
      postToSwift({ type: "needLyrics", songId: song.id });
      return new Promise((resolve) => {
        const list = lyricsWaiters.get(song.id) || [];
        list.push(resolve);
        lyricsWaiters.set(song.id, list);
        // Never block forever if Swift reports no lyrics slowly.
        setTimeout(() => {
          const cur = lyricsWaiters.get(song.id);
          if (!cur) return;
          const idx = cur.indexOf(resolve);
          if (idx >= 0) {
            cur.splice(idx, 1);
            resolve({});
          }
        }, 12000);
      });
    },
    cover(song) {
      if (!song) return Promise.resolve("");
      if (coverCache.has(song.id)) return Promise.resolve(coverCache.get(song.id));
      return Promise.resolve(normalizeCover(song));
    },
  };

  document.title = T.title;
  document.documentElement.lang = LANG;

  const app = new App({
    player,
    save,
    mount: document.body,
    onClose: () => postToSwift({ type: "close" }),
  });

  // Keep UI awake briefly when host interacts or lyrics load.
  const applyStylePrefs = (next) => {
    if (!next || typeof next !== "object") return;
    if (typeof next.color === "string" && COLORS.includes(next.color)) prefs.color = next.color;
    if (typeof next.font === "string" && (next.font === "mix" || FACES.some((f) => f.id === next.font))) {
      prefs.font = next.font;
    }
    if (typeof next.offset === "number" && Number.isFinite(next.offset)) {
      prefs.offset = Math.round(next.offset * 10) / 10;
    }
    if (typeof next.style === "string") {
      app.setStyle(next.style);
    } else {
      app.paint(app.palette);
      app.label();
      app.rebuild();
    }
    save();
  };

  const resolveLyricsWaiters = (songId, payload) => {
    const waiters = lyricsWaiters.get(songId);
    if (!waiters) return;
    lyricsWaiters.delete(songId);
    for (const fn of waiters) fn(payload);
  };

  const bridge = {
    pushState(payload) {
      if (!payload || !payload.id) {
        state = { song: null, position: 0, playing: false, speed: 1, at: performance.now() };
        return true;
      }
      const prevId = state?.song?.id;
      const cover = payload.cover || (prevId === payload.id ? coverCache.get(payload.id) || "" : "");
      if (payload.cover) coverCache.set(payload.id, payload.cover);
      const song = {
        id: String(payload.id),
        title: String(payload.title || ""),
        artist: String(payload.artist || ""),
        album: String(payload.album || ""),
        duration: Number(payload.duration || 0),
        art: !!cover,
        cover,
      };
      state = {
        song,
        position: Math.max(0, Number(payload.position || 0)),
        playing: !!payload.playing,
        speed: Number(payload.speed || 1),
        at: performance.now(),
      };
      // If cover arrived after song already started loading, refresh cover glow.
      if (app.song && app.song.id === song.id && cover && app.cover !== cover) {
        app.song.art = true;
        app.loadCover(app.song);
      }
      return true;
    },

    pushLyrics(payload) {
      if (!payload || !payload.songId) return false;
      const songId = String(payload.songId);
      const entry = {
        lrc: String(payload.lrc || ""),
        wordLines: Array.isArray(payload.wordLines) ? payload.wordLines : [],
        songParts: Array.isArray(payload.songParts) ? payload.songParts : [],
        plain: String(payload.plain || ""),
        palette: payload.palette || null,
        source: String(payload.source || ""),
      };
      lyricsCache.set(songId, entry);
      if (lyricsCache.size > 40) {
        const firstKey = lyricsCache.keys().next().value;
        lyricsCache.delete(firstKey);
      }
      const resolved = {
        synced: entry.lrc,
        wordLines: entry.wordLines.length ? entry.wordLines : null,
        songParts: entry.songParts.length ? entry.songParts : null,
        plain: entry.plain,
        palette: entry.palette,
      };
      resolveLyricsWaiters(songId, resolved);
      if (app.song && app.song.id === songId && state?.song?.id === songId) {
        // Reload song scene immediately so newly selected/fetched lyrics take effect.
        app.load(app.song);
      }
      return true;
    },

    setPrefs(next) {
      applyStylePrefs(next);
      return { ...prefs };
    },

    wake() {
      app.wake();
      return true;
    },

    getInfo() {
      return {
        styleCount: STYLES.length,
        groups: GROUPS.map((g) => ({
          id: g.id,
          name: typeof g.name === "string" ? g.name : g.name[LANG] || g.name.en,
          count: g.styles.length,
          styles: g.styles.map((s) => ({
            id: s.id,
            name: typeof s.name === "string" ? s.name : s.name[LANG] || s.name.en,
            deep: !!s.deep,
          })),
        })),
        colors: [...COLORS],
        prefs: { ...prefs },
        currentStyle: app.style ? app.style.id : null,
        state: app.state || "",
        lineCount: app.lines?.length || 0,
        wordCount: app.words?.length || 0,
      };
    },
  };

  window.__maStage = bridge;
  app.open().then(() => {
    postToSwift({ type: "ready", info: bridge.getInfo() });
  });
})();
"""

IOS_EXTRA_CSS = """
/* iOS WKWebView safe-area, compact HUD & multi-iPhone typography polish */
html, body {
  margin: 0;
  padding: 0;
  width: 100%;
  height: 100%;
  overflow: hidden;
  background: #0a0b10;
  -webkit-user-select: none;
  user-select: none;
  -webkit-touch-callout: none;
  -webkit-tap-highlight-color: transparent;
  touch-action: manipulation;
}
#animated-lyrics {
  position: fixed;
  inset: 0;
  width: 100vw;
  height: 100dvh;
}
#animated-lyrics [data-a="full"] {
  display: none !important;
}
#animated-lyrics .kv-stage {
  padding: 0 env(safe-area-inset-right) 0 env(safe-area-inset-left);
}
#animated-lyrics .kv-top {
  padding-top: max(10px, env(safe-area-inset-top));
  padding-bottom: 8px;
  padding-left: max(10px, env(safe-area-inset-left));
  padding-right: max(10px, env(safe-area-inset-right));
}
#animated-lyrics .kv-bot {
  padding-bottom: max(10px, env(safe-area-inset-bottom));
  padding-left: max(10px, env(safe-area-inset-left));
  padding-right: max(10px, env(safe-area-inset-right));
  gap: 6px;
}
#animated-lyrics .kv-styles {
  -webkit-overflow-scrolling: touch;
  gap: 6px;
}
#animated-lyrics .kv-btn {
  min-height: 34px;
}
#animated-lyrics .kv-rest {
  padding: max(68px, calc(env(safe-area-inset-top) + 48px)) max(20px, calc(env(safe-area-inset-left) + 16px)) max(68px, calc(env(safe-area-inset-bottom) + 48px)) max(20px, calc(env(safe-area-inset-right) + 16px));
  gap: clamp(10px, 2.2vh, 22px);
}
#animated-lyrics .kv-rest img {
  width: min(46vw, 240px);
  max-height: 30vh;
}
#animated-lyrics .kv-rest b {
  font-size: clamp(20px, 6.2vw, 42px);
  max-width: 100%;
  overflow-wrap: anywhere;
  line-height: 1.12;
}
#animated-lyrics .kv-rest span {
  font-size: clamp(14px, 3.8vw, 22px);
  max-width: 100%;
  overflow-wrap: anywhere;
}
#animated-lyrics .kv-rest p {
  font-size: clamp(13px, 3.4vw, 18px);
  max-width: 34ch;
  line-height: 1.45;
}
#animated-lyrics .kv-plain {
  padding: max(84px, calc(env(safe-area-inset-top) + 64px)) max(20px, calc(env(safe-area-inset-left) + 16px)) max(96px, calc(env(safe-area-inset-bottom) + 72px)) max(20px, calc(env(safe-area-inset-right) + 16px));
  font-size: clamp(17px, 4.6vw, 24px);
  line-height: 1.55;
  text-align: left;
  overflow-wrap: anywhere;
}
@media (max-width: 700px) {
  #animated-lyrics .kv-top {
    gap: 6px;
    flex-wrap: wrap;
    align-items: center;
  }
  #animated-lyrics .kv-tools {
    order: 1;
    width: 100%;
    margin-left: 0;
    gap: 4px;
    flex-wrap: nowrap;
    overflow-x: auto;
    scrollbar-width: none;
    align-items: center;
    -webkit-overflow-scrolling: touch;
  }
  #animated-lyrics .kv-tools::-webkit-scrollbar {
    display: none;
  }
  #animated-lyrics .kv-top .kv-btn {
    height: 32px;
    min-height: 32px;
    min-width: 30px;
    padding: 0 7px;
    font-size: 10.5px;
    border-width: 1.5px;
  }
  #animated-lyrics .kv-top .kv-off {
    height: 32px;
    border-width: 1.5px;
    flex: none;
  }
  #animated-lyrics .kv-top .kv-off .kv-btn {
    height: 29px;
    min-height: 29px;
    min-width: 26px;
    padding: 0;
    font-size: 15px;
    border: 0;
  }
  #animated-lyrics .kv-top .kv-off output {
    min-width: 38px;
    font-size: 10.5px;
  }
  #animated-lyrics .kv-top .kv-tools .kv-x {
    margin-left: auto;
    min-width: 32px;
    padding: 0;
  }
  #animated-lyrics .kv-top .kv-btn .kv-svg {
    font-size: 16px;
  }
  #animated-lyrics .kv-song {
    order: 2;
    flex-basis: 100%;
    gap: 8px;
  }
  #animated-lyrics .kv-song img {
    width: 32px;
    height: 32px;
  }
  #animated-lyrics .kv-song b {
    font-size: 13px;
  }
  #animated-lyrics .kv-song span {
    font-size: 11.5px;
  }
  #animated-lyrics .kv-bot .kv-btn {
    height: 34px;
    min-height: 34px;
    padding: 0 11px;
    font-size: 12.5px;
  }
  #animated-lyrics .kv-groups .kv-btn {
    font-size: 13px;
    padding: 0 12px;
  }
}
@media (max-width: 460px) and (orientation: portrait) {
  #animated-lyrics .kv-plane,
  #animated-lyrics .kv-page3,
  #animated-lyrics .kv-m-cin-txt,
  #animated-lyrics .kv-m-mag-words,
  #animated-lyrics .kv-m-arc-txt {
    overflow-wrap: break-word;
  }
}
"""

INDEX_HTML = """<!DOCTYPE html>
<html lang="de">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0, viewport-fit=cover, user-scalable=no" />
  <meta name="color-scheme" content="dark" />
  <title>Animierte Lyrics</title>
  <link rel="stylesheet" href="lyrics-stage.css" />
</head>
<body>
  <script src="lyrics-stage.js" defer></script>
</body>
</html>
"""


def main() -> None:
    if not SRC_WWW.is_dir():
        raise SystemExit(f"Source directory missing: {SRC_WWW}")

    if OUT_DIR.exists():
        shutil.rmtree(OUT_DIR)
    fonts_out = OUT_DIR / "fonts"
    fonts_out.mkdir(parents=True, exist_ok=True)

    # 1. Copy fonts from www/fonts + extra fonts from redesign/ma/fonts
    copied_fonts: list[str] = []
    for f in sorted((SRC_WWW / "fonts").iterdir()):
        if f.is_file():
            shutil.copy2(f, fonts_out / f.name)
            copied_fonts.append(f.name)
    if SRC_EXTRA_FONTS.is_dir():
        for f in sorted(SRC_EXTRA_FONTS.iterdir()):
            if f.is_file() and f.suffix.lower() in {".woff2", ".otf", ".ttf"} and not (fonts_out / f.name).exists():
                shutil.copy2(f, fonts_out / f.name)
                copied_fonts.append(f.name)

    # 2. Pack JS modules into classic non-module IIFE bundle
    done: dict[str, str] = {}
    pack_module((SRC_WWW / "app.js").resolve(), done)
    js_bundle = (
        "// Music Assistant iOS — Offline 59-Effect Animated Lyrics Stage\n"
        "// Generated by scripts/bundle_lyrics_stage.py\n"
        "(() => {\n"
        + "".join(done.values())
        + IOS_ADAPTER_JS
        + "\n})();\n"
    )

    # Guard against accidental ES-module tokens at line starts
    bad_line = re.search(r"^(?:import|export)\s", js_bundle, re.MULTILINE)
    if bad_line:
        raise SystemExit(f"Found leftover module statement: {bad_line.group(0)}")

    (OUT_DIR / "lyrics-stage.js").write_text(js_bundle, encoding="utf-8")

    # 3. Combine page.css (@font-face) + style.css + iOS safe-area rules
    page_css = (SRC_WWW / "page.css").read_text(encoding="utf-8")
    style_css = (SRC_WWW / "style.css").read_text(encoding="utf-8")
    extra_faces = """
@font-face { font-family: "KV Retro"; font-display: swap; src: url('./fonts/retro.otf') format('opentype'); }
@font-face { font-family: "KV Schreib"; font-display: swap; src: url('./fonts/schreib.otf') format('opentype'); }
@font-face { font-family: "KV Maschine"; font-display: swap; src: url('./fonts/maschine.otf') format('opentype'); }
"""
    (OUT_DIR / "lyrics-stage.css").write_text(
        page_css + "\n" + extra_faces + "\n" + style_css + "\n" + IOS_EXTRA_CSS,
        encoding="utf-8",
    )

    # 4. Write index.html
    (OUT_DIR / "index.html").write_text(INDEX_HTML, encoding="utf-8")

    print(
        f"Bundled LyricsStage -> {OUT_DIR}\n"
        f"  lyrics-stage.js:  {len(js_bundle) // 1024} KB ({len(done)} modules)\n"
        f"  lyrics-stage.css: {(OUT_DIR / 'lyrics-stage.css').stat().st_size // 1024} KB\n"
        f"  fonts ({len(copied_fonts)}): {', '.join(copied_fonts)}"
    )


if __name__ == "__main__":
    main()
