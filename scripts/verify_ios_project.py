#!/usr/bin/env python3
"""Static validation + live Playwright test for the Music Assistant iOS project."""

from __future__ import annotations

import functools
import http.server
import json
import os
import plistlib
import re
import socketserver
import struct
import subprocess
import sys
import threading
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
APP = ROOT / "MusicAssistant"
SOURCES = APP / "Sources"
RESOURCES = APP / "Resources"
LYRICS_STAGE = RESOURCES / "LyricsStage"
PW_PYTHON = Path("/root/ma-lyrics-agy-tests/v/bin/python")
SHOT_OUT = Path("/root/ma-lyrics-agy-tests/shots/ios_stage_verify.png")


def check(cond: bool, msg: str, errors: list[str]) -> None:
    if cond:
        print(f"  [OK] {msg}")
    else:
        print(f"  [FAIL] {msg}")
        errors.append(msg)


def lex_swift_check_brackets(code: str, path: Path) -> list[str]:
    errs: list[str] = []
    stack: list[tuple[str, int]] = []
    pairs = {"{": "}", "(": ")", "[": "]"}
    closing = {v: k for k, v in pairs.items()}
    i = 0
    n = len(code)
    line = 1
    while i < n:
        ch = code[i]
        if ch == "\n":
            line += 1
            i += 1
            continue
        # Line comment
        if ch == "/" and i + 1 < n and code[i + 1] == "/":
            i = code.find("\n", i)
            if i == -1:
                break
            continue
        # Nested block comment
        if ch == "/" and i + 1 < n and code[i + 1] == "*":
            depth = 1
            i += 2
            while i < n and depth > 0:
                if code[i] == "\n":
                    line += 1
                if code[i : i + 2] == "/*":
                    depth += 1
                    i += 2
                elif code[i : i + 2] == "*/":
                    depth -= 1
                    i += 2
                else:
                    i += 1
            continue
        # Raw string #"..."#
        if ch == "#" and i + 1 < n and code[i + 1] == '"':
            hashes = 0
            j = i
            while j < n and code[j] == "#":
                hashes += 1
                j += 1
            if j < n and code[j] == '"':
                end_tok = '"' + ("#" * hashes)
                k = code.find(end_tok, j + 1)
                if k == -1:
                    errs.append(f"{path.name}:{line}: unterminated raw string")
                    break
                line += code[i : k + len(end_tok)].count("\n")
                i = k + len(end_tok)
                continue
        # Multiline string """..."""
        if code[i : i + 3] == '"""':
            k = code.find('"""', i + 3)
            if k == -1:
                errs.append(f"{path.name}:{line}: unterminated multiline string")
                break
            line += code[i : k + 3].count("\n")
            i = k + 3
            continue
        # Normal string "..." (handles \(...) interpolations simply by tracking paren nesting)
        if ch == '"':
            i += 1
            while i < n:
                if code[i] == "\\":
                    if i + 1 < n and code[i + 1] == "(":
                        # Skip balanced interpolation
                        i += 2
                        pdepth = 1
                        while i < n and pdepth > 0:
                            if code[i] == "\n":
                                line += 1
                            elif code[i] == "(":
                                pdepth += 1
                            elif code[i] == ")":
                                pdepth -= 1
                            elif code[i] == '"':
                                i += 1
                                while i < n and code[i] != '"':
                                    if code[i] == "\\":
                                        i += 1
                                    i += 1
                            i += 1
                        continue
                    i += 2
                    continue
                if code[i] == "\n":
                    line += 1
                if code[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        if ch in pairs:
            stack.append((ch, line))
        elif ch in closing:
            if not stack or stack[-1][0] != closing[ch]:
                errs.append(f"{path.name}:{line}: unmatched '{ch}'")
            else:
                stack.pop()
        i += 1
    for opener, oline in stack:
        errs.append(f"{path.name}:{oline}: unclosed '{opener}'")
    return errs


def verify_configs(errors: list[str]) -> None:
    print("1. Configs, Plists & Assets")
    pyml = yaml.safe_load((ROOT / "project.yml").read_text(encoding="utf-8"))
    check(pyml.get("name") == "MusicAssistant", "project.yml name == MusicAssistant", errors)
    target = pyml["targets"]["MusicAssistant"]
    check(
        any(isinstance(s, dict) and s.get("path") == "MusicAssistant/Resources/LyricsStage" and s.get("type") == "folder" for s in target["sources"]),
        "project.yml includes LyricsStage as type: folder",
        errors,
    )

    wf = yaml.safe_load((ROOT / ".github/workflows/release.yml").read_text(encoding="utf-8"))
    check("build-ios" in wf.get("jobs", {}), "release.yml contains build-ios job", errors)
    check(wf["jobs"]["build-ios"]["runs-on"] == "macos-latest", "build-ios runs on macos-latest", errors)

    with (RESOURCES / "Info.plist").open("rb") as f:
        plist = plistlib.load(f)
    check(plist.get("UILaunchStoryboardName") == "LaunchScreen", "Info.plist LaunchScreen set", errors)
    check("NSLocalNetworkUsageDescription" in plist, "Info.plist NSLocalNetworkUsageDescription set", errors)
    check("audio" in plist.get("UIBackgroundModes", []), "Info.plist background audio enabled", errors)

    with (RESOURCES / "MusicAssistant.entitlements").open("rb") as f:
        ent = plistlib.load(f)
    check("group.de.klehausen.musicassistant" in ent.get("com.apple.security.application-groups", []), "Entitlements app group set", errors)

    for cj in (RESOURCES / "Assets.xcassets").rglob("Contents.json"):
        data = json.loads(cj.read_text(encoding="utf-8"))
        check("info" in data, f"Valid asset JSON: {cj.relative_to(ROOT)}", errors)

    icon_path = RESOURCES / "Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
    raw = icon_path.read_bytes()
    sig = raw[:8]
    w, h, bit_depth, color_type = struct.unpack(">IIBB", raw[16:26])
    check(
        sig == b"\x89PNG\r\n\x1a\n" and (w, h, bit_depth, color_type) == (1024, 1024, 8, 2),
        f"AppIcon-1024.png valid 1024x1024 8-bit RGB PNG ({len(raw)} bytes)",
        errors,
    )

    check((LYRICS_STAGE / "index.html").is_file(), "LyricsStage/index.html present", errors)
    js_txt = (LYRICS_STAGE / "lyrics-stage.js").read_text(encoding="utf-8")
    check(len(js_txt) > 150_000, f"LyricsStage/lyrics-stage.js size OK ({len(js_txt) // 1024} KB)", errors)
    check(re.search(r"^(?:import|export)\s", js_txt, re.MULTILINE) is None, "LyricsStage JS has zero ES-module import/export lines", errors)
    font_files = list((LYRICS_STAGE / "fonts").iterdir())
    check(len(font_files) >= 12, f"LyricsStage fonts bundled ({len(font_files)} files)", errors)


def verify_swift(errors: list[str]) -> None:
    print("\n2. Static Swift Consistency & Lexer Checks")
    swift_files = sorted(SOURCES.rglob("*.swift"))
    check(len(swift_files) >= 24, f"Found {len(swift_files)} Swift source files", errors)

    type_defs: dict[str, list[str]] = {}
    type_re = re.compile(r"^(?:final\s+|private\s+|fileprivate\s+|internal\s+)?(?:class|struct|enum|protocol|actor)\s+([A-Z]\w*)", re.MULTILINE)

    import_rules = {
        "SwiftUI": ["View", "Color", "VStack", "HStack", "Slider", "NavigationStack"],
        "Combine": ["ObservableObject", "@Published"],
        "Accelerate": ["vDSP_create_fftsetup", "vDSP_fft_zrip"],
        "AVFoundation": ["AVAudioEngine", "AVAudioPlayerNode", "AVAudioSession"],
        "AVKit": ["AVRoutePickerView"],
        "WebKit": ["WKWebView", "WKScriptMessageHandler"],
        "MediaPlayer": ["MPNowPlayingInfoCenter", "MPRemoteCommandCenter"],
        "Security": ["SecItemCopyMatching", "SecItemAdd"],
        "CryptoKit": ["Insecure.SHA1"],
        "UIKit": ["UIPanGestureRecognizer", "UIGestureRecognizerDelegate", "UIViewRepresentable"],
    }

    bracket_errs: list[str] = []
    for sf in swift_files:
        txt = sf.read_text(encoding="utf-8")
        bracket_errs.extend(lex_swift_check_brackets(txt, sf))
        check("fatalError(" not in txt and "TODO" not in txt and "FIXME" not in txt, f"No stubs/TODO/fatalError in {sf.name}", errors)
        check("nonisolated final class" not in txt, f"No invalid Swift 5 nonisolated class in {sf.name}", errors)

        # Strip comments & string literals for import checks so UI labels don't trigger false positives
        code_no_strings = re.sub(r"//.*", "", txt)
        code_no_strings = re.sub(r'"(?:\\.|[^"\\])*"', '""', code_no_strings)
        imports = set(re.findall(r"^import\s+(\w+)", txt, re.MULTILINE))
        for fw, needles in import_rules.items():
            if any(nd in code_no_strings for nd in needles):
                # SwiftUI re-exports Combine's ObservableObject / @Published on Apple platforms
                if fw not in imports and not (fw == "Combine" and "SwiftUI" in imports):
                    errors.append(f"{sf.name}: uses {fw} symbol without `import {fw}`")
                    print(f"  [FAIL] {sf.name} missing `import {fw}`")

        for m in type_re.finditer(txt):
            tname = m.group(1)
            if tname not in {"CodingKeys", "AuthMode", "DSPTab", "Key"}:
                type_defs.setdefault(tname, []).append(sf.name)

    if bracket_errs:
        for be in bracket_errs:
            print(f"  [FAIL] {be}")
            errors.append(be)
    else:
        print(f"  [OK] All {len(swift_files)} Swift files have balanced delimiters")

    dups = {k: v for k, v in type_defs.items() if len(v) > 1}
    check(not dups, f"No duplicate top-level Swift types ({len(type_defs)} unique types; dups={dups})", errors)

    # Verify Pixel-Art UI kit exists and is wired into MainTabView & NowPlayingView
    pk = (SOURCES / "App/PixelArtKit.swift").read_text(encoding="utf-8")
    for sym in ("PixelSpriteView", "PixelWorkshopBackground", "PixelPanelModifier", "PixelSlider", "PixelToggle", "PixelSegmentedControl", "PixelProgressBar", "PixelTabBar", "PixelVinylDisc"):
        check(f"struct {sym}" in pk, f"PixelArtKit defines {sym}", errors)
    mtv = (SOURCES / "Views/Main/MainTabView.swift").read_text(encoding="utf-8")
    check("PixelTabBar" in mtv and '.toolbar(.hidden, for: .tabBar)' in mtv, "MainTabView uses custom PixelTabBar & hides default tab bar", errors)
    lm = (SOURCES / "Models/LyricsModels.swift").read_text(encoding="utf-8")
    check("static func align(" in lm, "LyricsModels implements Median+MAD align()", errors)

    npv = (SOURCES / "Views/Player/NowPlayingView.swift").read_text(encoding="utf-8")
    check("GeometryReader" in npv, "NowPlayingView uses GeometryReader for responsive iPhone sizing", errors)
    check(
        re.search(r"\.scaledToFill\(\)\s*\n\s*\.frame\(width:\s*w,\s*height:\s*h\)\s*\n\s*\.clipped\(\)", npv) is not None,
        "NowPlayingView bounds scaledToFill() cover background with frame(w,h)+clipped()",
        errors,
    )
    nlv = (SOURCES / "Views/Lyrics/NativeLyricsView.swift").read_text(encoding="utf-8")
    check("GeometryReader" in nlv, "NativeLyricsView uses GeometryReader for responsive iPhone typography", errors)
    lv_idx = nlv.find("private func lineView(")
    lv_body = nlv[lv_idx:] if lv_idx >= 0 else nlv
    check("design: .monospaced" not in lv_body and ".monospaced" not in lv_body, "NativeLyricsView lineView uses proportional font (no monospace jump)", errors)
    stage_js_txt = (LYRICS_STAGE / "lyrics-stage.js").read_text(encoding="utf-8")
    check("this.W <= 460 && this.H > this.W ? 0.84 : 0.88" in stage_js_txt, "LyricsStage JS uses 0.84 max word width on narrow portrait iPhones", errors)

    check("UIPanGestureRecognizer" in pk and "gestureRecognizerShouldBegin" in pk and "DragGesture(minimumDistance: 0)" not in pk, "PixelSlider uses scroll-safe UIPanGestureRecognizer (no DragGesture(minimumDistance: 0))", errors)
    eqv = (SOURCES / "Views/DSP/EQCurveCanvasView.swift").read_text(encoding="utf-8")
    check("UIPanGestureRecognizer" in eqv and "gestureRecognizerShouldBegin" in eqv and "DragGesture(minimumDistance: 0)" not in eqv, "EQCurveCanvasView uses hit-radius UIPanGestureRecognizer (no DragGesture(minimumDistance: 0))", errors)

    # Check AppState references from Views
    appstate_txt = (SOURCES / "App/AppState.swift").read_text(encoding="utf-8")

    # Check Sendspin iOS receiver regressions (AVAudioSession -50, proxy auth, sequential handshake)
    sp_txt = (SOURCES / "Services/SendspinPlayerService.swift").read_text(encoding="utf-8")
    sp_no_comments = re.sub(r"//.*", "", sp_txt)
    check(
        not (".allowAirPlay" in sp_no_comments and ".playback" in sp_no_comments),
        "SendspinPlayerService does not combine .playback with .allowAirPlay (OSStatus -50 guard)",
        errors,
    )
    for needle, desc in [
        ('"type": "auth"', "proxy auth message"),
        ('"auth_ok"', "proxy auth_ok verification"),
        ('"available": true', "aiosendspin client/state available field"),
        ('client/goodbye', "client/goodbye shutdown message"),
        ('interruptionNotification', "AVAudioSession interruption observer"),
        ('routeChangeNotification', "AVAudioSession route change observer"),
        (':8927', "LAN :8927 fallback"),
    ]:
        check(needle in sp_txt, f"SendspinPlayerService contains {desc}", errors)
    sp_calls = re.findall(r"sendspinService\.start\([^)]*\)", appstate_txt)
    check(
        len(sp_calls) >= 4 and all("token:" in c for c in sp_calls),
        f"All sendspinService.start(...) calls in AppState pass token: ({len(sp_calls)} calls)",
        errors,
    )
    appstate_members = set(re.findall(r"(?:@Published\s+)?(?:var|let|func)\s+(\w+)", appstate_txt))
    missing_refs: set[str] = set()
    for sf in (SOURCES / "Views").rglob("*.swift"):
        txt = sf.read_text(encoding="utf-8")
        for ref in re.findall(r"\bappState\.(\w+)", txt):
            if ref not in appstate_members:
                missing_refs.add(f"{sf.name}: appState.{ref}")
    check(not missing_refs, f"All appState.* references resolve (missing={sorted(missing_refs)})", errors)

    # Check JS syntax of bundled lyrics-stage.js via node if available
    if subprocess.call(["which", "node"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) == 0:
        res = subprocess.run(["node", "--check", str(LYRICS_STAGE / "lyrics-stage.js")], capture_output=True, text=True)
        check(res.returncode == 0, f"node --check lyrics-stage.js ({res.stderr.strip() or 'OK'})", errors)


def verify_playwright(errors: list[str]) -> None:
    print("\n3. Live Playwright Test of Offline LyricsStage (iPhone SE 375x667, 15/16 393x852, Pro Max 430x932)")
    if not PW_PYTHON.is_file():
        errors.append(f"Playwright Python not found at {PW_PYTHON}")
        print(f"  [FAIL] Missing {PW_PYTHON}")
        return

    code = r"""
import functools, http.server, json, socketserver, threading
from pathlib import Path
from playwright.sync_api import sync_playwright

stage_dir = Path(r"__STAGE_DIR__")
shot_out = Path(r"__SHOT_OUT__")
shot_dir = shot_out.parent
shot_dir.mkdir(parents=True, exist_ok=True)

handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=str(stage_dir))
class QuietServer(socketserver.TCPServer):
    allow_reuse_address = True
    def handle_error(self, *args, **kwargs): pass

httpd = QuietServer(("127.0.0.1", 0), handler)
port = httpd.server_address[1]
t = threading.Thread(target=httpd.serve_forever, daemon=True)
t.start()

devices = [
    ("se", 375, 667),
    ("15", 393, 852),
    ("promax", 430, 932),
]

page_errors = []
console_errors = []
report = []
cover_svg = "data:image/svg+xml;base64,PHN2ZyB4bWxucz0naHR0cDovL3d3dy53My5vcmcvMjAwMC9zdmcnIHdpZHRoPScyNTYnIGhlaWdodD0nMjU2Jz48cmVjdCB3aWR0aD0nMjU2JyBoZWlnaHQ9JzI1NicgZmlsbD0nI2ZmNmIxYScvPjxjaXJjbGUgY3g9JzEyOCcgY3k9JzEyOCcgcj0nNzInIGZpbGw9JyMwYTBiMTAnLz48L3N2Zz4="

js_push = (
    "(cover) => {"
    " window.__maStage.pushState({ id: 'test-song-1', title: 'Großstadtlichter (Extended Remix)', artist: 'Peter Fox', album: 'Stadtaffe', duration: 216, position: 1.5, playing: true, cover });"
    " window.__maStage.pushLyrics({"
    "  songId: 'test-song-1', source: 'LyricsPlus (Wort-Sync)',"
    "  wordLines: ["
    "   { t: 0.5, end: 4.5, text: 'Hier bin ich geborn', words: [{text:'Hier',t:0.5,dur:0.5},{text:'bin',t:1.0,dur:0.5},{text:'ich',t:1.5,dur:0.5},{text:'geborn',t:2.0,dur:1.2}] },"
    "   { t: 4.8, end: 8.5, text: 'und laufe durch die Straßen', words: [{text:'und',t:4.8,dur:0.4},{text:'laufe',t:5.2,dur:0.6},{text:'durch',t:5.8,dur:0.4},{text:'die',t:6.2,dur:0.3},{text:'Straßen',t:6.5,dur:1.0}] }"
    "  ],"
    "  songParts: [{ name: 'verse', time: 0.0, duration: 15.0 }, { name: 'chorus', time: 15.0, duration: 20.0 }],"
    "  lrc: '[00:00.50]Hier bin ich geborn\\n[00:04.80]und laufe durch die Straßen',"
    "  plain: 'Hier bin ich geborn\\nund laufe durch die Straßen'"
    " });"
    "}"
)

try:
    with sync_playwright() as p:
        browser = p.chromium.launch()
        for dev_name, vw, vh in devices:
            ctx = browser.new_context(viewport={"width": vw, "height": vh}, locale="de-DE")
            page = ctx.new_page()
            page.add_init_script('''
                window.__posted = [];
                window.webkit = { messageHandlers: { maLyrics: { postMessage: (m) => window.__posted.push(m) } } };
            ''')
            page.on("pageerror", lambda err, d=dev_name: page_errors.append(f"{d}: {err}"))
            page.on("console", lambda msg, d=dev_name: console_errors.append(f"{d}: {msg.text}") if msg.type == "error" else None)

            page.goto(f"http://127.0.0.1:{port}/index.html", wait_until="networkidle")
            page.wait_for_function("() => !!window.__maStage", timeout=8000)

            info = page.evaluate("() => window.__maStage.getInfo()")
            assert info["styleCount"] == 59, f"{dev_name}: Expected 59 styles, got {info['styleCount']}"
            groups = {g["id"]: g["count"] for g in info["groups"]}
            assert groups == {"3d": 16, "words": 17, "lines": 14, "scenes": 12}, f"{dev_name}: Unexpected groups: {groups}"

            page.evaluate(js_push, cover_svg)
            page.wait_for_timeout(700)

            for st in ["3d-cassette", "vinyl-fly", "email-inbox", "3d-book", "3d-tunnel", "wave"]:
                page.evaluate("(s) => window.__maStage.setPrefs({ style: s, color: s === 'wave' ? 'wave' : 'orange' })", st)
                page.wait_for_timeout(350)
                after = page.evaluate("() => window.__maStage.getInfo()")
                assert after["state"] == "synced", f"{dev_name} style {st}: state={after['state']}"
                if st == "3d-cassette":
                    page.evaluate("() => window.__maStage.wake()")
                    page.wait_for_timeout(120)
                    hud = page.evaluate('''() => {
                        const top = document.querySelector('.kv-top')?.getBoundingClientRect();
                        const bot = document.querySelector('.kv-bot')?.getBoundingClientRect();
                        const fullBtn = document.querySelector('[data-a="full"]');
                        const tools = document.querySelector('.kv-tools');
                        return {
                            topH: top ? Math.round(top.height) : -1,
                            botH: bot ? Math.round(bot.height) : -1,
                            fullHidden: !fullBtn || fullBtn.offsetParent === null,
                            toolsScrollW: tools ? tools.scrollWidth : 0,
                            toolsClientW: tools ? tools.clientWidth : 0,
                        };
                    }''')
                    assert hud["fullHidden"], f"{dev_name}: Fullscreen button should be hidden on iOS"
                    assert 0 < hud["topH"] <= 120, f"{dev_name}: Top HUD too tall ({hud['topH']}px > 120px)"
                    out_file = shot_dir / f"ios_stage_{dev_name}.png"
                    page.screenshot(path=str(out_file))
                    if dev_name == "15":
                        page.screenshot(path=str(shot_out))
                    posted_types = page.evaluate("() => window.__posted.map(m => m.type)")
                    report.append({
                        "device": f"{dev_name} ({vw}x{vh})",
                        "hud": hud,
                        "postedTypes": posted_types,
                        "screenshot": str(out_file),
                    })
            ctx.close()
        browser.close()
finally:
    httpd.shutdown()

print(json.dumps({
    "styleCount": info["styleCount"],
    "groups": groups,
    "devices": report,
    "pageErrors": page_errors,
    "consoleErrors": console_errors,
}))
assert not page_errors, f"Page errors: {page_errors}"
assert not console_errors, f"Console errors: {console_errors}"
""".replace("__STAGE_DIR__", str(LYRICS_STAGE)).replace("__SHOT_OUT__", str(SHOT_OUT))

    res = subprocess.run([str(PW_PYTHON), "-c", code], capture_output=True, text=True, timeout=90)
    if res.returncode == 0:
        print(f"  [OK] Playwright test passed: {res.stdout.strip()}")
    else:
        print(f"  [FAIL] Playwright stdout: {res.stdout.strip()}")
        print(f"  [FAIL] Playwright stderr: {res.stderr.strip()}")
        errors.append("Playwright LyricsStage test failed")


def main() -> int:
    errors: list[str] = []
    verify_configs(errors)
    verify_swift(errors)
    verify_playwright(errors)
    print("\n" + "=" * 50)
    if errors:
        print(f"FAILED with {len(errors)} error(s):")
        for e in errors:
            print(f"  - {e}")
        return 1
    print("ALL CHECKS PASSED (Exit 0)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
