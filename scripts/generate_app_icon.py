#!/usr/bin/env python3
"""Generate a crisp 1024x1024 RGB PNG app icon in the KLIM Pixel-Workshop style.

Pure Python standard library only (zlib + struct) — no Pillow required.
"""

from pathlib import Path
import struct
import zlib

OUT = Path(__file__).resolve().parent.parent / (
    "MusicAssistant/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
)

W = H = 1024

# KLIM Pixel-Workshop palette (RGB)
BG = (10, 11, 16)          # #0a0b10
GRID = (20, 23, 33)        # subtle workshop pixel grid
SURFACE = (18, 20, 28)     # #12141c
RAISED = (25, 28, 39)      # #191c27
LINE = (38, 42, 56)        # #262a38
LINE_STRONG = (58, 64, 86) # #3a4056
ACCENT = (255, 107, 26)    # #ff6b1a
ACCENT_HI = (255, 143, 69) # #ff8f45
ACCENT_DK = (184, 67, 8)   # shadow step
OK = (90, 224, 130)        # #5ae082 peak LED
WARN = (255, 179, 71)      # #ffb347 warn LED
TEXT = (243, 241, 236)     # #f3f1ec


def fill_rect(buf: bytearray, x0: int, y0: int, x1: int, y1: int, rgb: tuple[int, int, int]) -> None:
    x0 = max(0, x0)
    y0 = max(0, y0)
    x1 = min(W, x1)
    y1 = min(H, y1)
    r, g, b = rgb
    row_bytes = bytes((r, g, b)) * (x1 - x0)
    stride = W * 3
    for y in range(y0, y1):
        start = y * stride + x0 * 3
        buf[start : start + len(row_bytes)] = row_bytes


def draw_notched_rect(
    buf: bytearray, x0: int, y0: int, x1: int, y1: int, notch: int, rgb: tuple[int, int, int]
) -> None:
    fill_rect(buf, x0 + notch, y0, x1 - notch, y1, rgb)
    fill_rect(buf, x0, y0 + notch, x1, y1 - notch, rgb)


def write_png(path: Path, width: int, height: int, rgb_bytes: bytes) -> None:
    def chunk(ctype: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(ctype + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + ctype + data + struct.pack(">I", crc)

    raw = bytearray()
    stride = width * 3
    for y in range(height):
        raw.append(0)  # filter type None
        start = y * stride
        raw.extend(rgb_bytes[start : start + stride])

    ihdr = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    idat = zlib.compress(bytes(raw), level=9)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(png)


def main() -> None:
    buf = bytearray(W * H * 3)
    # 1. Base background
    fill_rect(buf, 0, 0, W, H, BG)

    # 2. Subtle 32px pixel workshop grid
    for gx in range(0, W, 32):
        fill_rect(buf, gx, 0, gx + 2, H, GRID)
    for gy in range(0, H, 32):
        fill_rect(buf, 0, gy, W, gy + 2, GRID)

    # 3. Outer notched hardware chassis frame
    draw_notched_rect(buf, 88, 88, 936, 936, 48, LINE_STRONG)
    draw_notched_rect(buf, 108, 108, 916, 916, 40, SURFACE)
    # Corner pixel rivets
    for rx, ry in ((152, 152), (848, 152), (152, 848), (848, 848)):
        fill_rect(buf, rx, ry, rx + 24, ry + 24, LINE_STRONG)
        fill_rect(buf, rx + 4, ry + 4, rx + 16, ry + 16, RAISED)

    # 4. Recessed screen well
    draw_notched_rect(buf, 172, 188, 852, 740, 24, LINE)
    draw_notched_rect(buf, 184, 200, 840, 728, 20, BG)

    # 5. Subtle horizontal scanlines inside screen
    for sy in range(216, 720, 28):
        fill_rect(buf, 196, sy, 828, sy + 2, GRID)

    # 6. 7 pixel EQ spectrum columns with segmented blocks & green/amber peak LEDs
    levels = [4, 7, 10, 8, 11, 6, 3]  # out of 12 segments
    bar_w = 64
    gap = 20
    total_w = len(levels) * bar_w + (len(levels) - 1) * gap
    start_x = (W - total_w) // 2
    base_y = 690
    seg_h = 28
    seg_gap = 10

    for idx, segs in enumerate(levels):
        bx = start_x + idx * (bar_w + gap)
        for s in range(12):
            by1 = base_y - s * (seg_h + seg_gap)
            by0 = by1 - seg_h
            if s < segs:
                if s >= 10:
                    col = OK
                elif s == segs - 1:
                    col = ACCENT_HI
                elif s >= 7:
                    col = WARN if idx in (2, 4) else ACCENT_HI
                else:
                    col = ACCENT
                fill_rect(buf, bx, by0, bx + bar_w, by1, col)
                # Bottom pixel bevel shadow
                fill_rect(buf, bx, by1 - 6, bx + bar_w, by1, ACCENT_DK if col == ACCENT else col)
                # Top left highlight pixel
                fill_rect(buf, bx + 4, by0 + 4, bx + bar_w - 8, by0 + 8, TEXT if s >= 10 else ACCENT_HI)
            else:
                fill_rect(buf, bx, by0, bx + bar_w, by1, RAISED)

    # 7. Crisp pixel-stepped play emblem floating at bottom strip
    panel_x0, panel_y0, panel_x1, panel_y1 = 172, 772, 852, 848
    draw_notched_rect(buf, panel_x0, panel_y0, panel_x1, panel_y1, 14, RAISED)
    # 3 status lamps on left
    for i, lamp_col in enumerate((OK, ACCENT, WARN)):
        lx = 212 + i * 44
        fill_rect(buf, lx, 798, lx + 24, 824, lamp_col)

    # Pixel equalizer bars / progress indicator on bottom right
    fill_rect(buf, 368, 804, 712, 818, LINE)
    fill_rect(buf, 368, 804, 592, 818, ACCENT)
    fill_rect(buf, 584, 796, 604, 826, TEXT)

    # Pixel play icon on far right
    px, py = 760, 786
    for step in range(8):
        col_h = (8 - step) * 6
        fill_rect(buf, px + step * 7, py + 24 - col_h // 2, px + step * 7 + 6, py + 24 + col_h // 2, TEXT)

    write_png(OUT, W, H, bytes(buf))
    print(f"Generated {OUT} ({OUT.stat().st_size} bytes, {W}x{H} RGB PNG)")


if __name__ == "__main__":
    main()
