#!/usr/bin/env python3
"""Render Mac-style keyboard layout PNG images for all 13 Sulekhanee languages."""
import html
import os
import re
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import languages

OUT_DIR = os.path.join(ROOT, "mac", "docs", "layouts")
os.makedirs(OUT_DIR, exist_ok=True)

# Physical Mac ANSI keyboard rows: (scancode, mac_label, width_units)
# scancode == None means modifier/non-mapped key
ROWS = [
    [
        (0x29, "`", 1.0), (0x02, "1", 1.0), (0x03, "2", 1.0), (0x04, "3", 1.0),
        (0x05, "4", 1.0), (0x06, "5", 1.0), (0x07, "6", 1.0), (0x08, "7", 1.0),
        (0x09, "8", 1.0), (0x0A, "9", 1.0), (0x0B, "0", 1.0), (0x0C, "-", 1.0),
        (0x0D, "=", 1.0), (None, "delete", 1.65),
    ],
    [
        (None, "tab", 1.5), (0x10, "Q", 1.0), (0x11, "W", 1.0), (0x12, "E", 1.0),
        (0x13, "R", 1.0), (0x14, "T", 1.0), (0x15, "Y", 1.0), (0x16, "U", 1.0),
        (0x17, "I", 1.0), (0x18, "O", 1.0), (0x19, "P", 1.0), (0x1A, "[", 1.0),
        (0x1B, "]", 1.0), (0x2B, "\\", 1.15),
    ],
    [
        (None, "caps lock", 1.8), (0x1E, "A", 1.0), (0x1F, "S", 1.0), (0x20, "D", 1.0),
        (0x21, "F", 1.0), (0x22, "G", 1.0), (0x23, "H", 1.0), (0x24, "J", 1.0),
        (0x25, "K", 1.0), (0x26, "L", 1.0), (0x27, ";", 1.0), (0x28, "'", 1.0),
        (None, "return", 1.85),
    ],
    [
        (None, "shift", 2.3), (0x2C, "Z", 1.0), (0x2D, "X", 1.0), (0x2E, "C", 1.0),
        (0x2F, "V", 1.0), (0x30, "B", 1.0), (0x31, "N", 1.0), (0x32, "M", 1.0),
        (0x33, ",", 1.0), (0x34, ".", 1.0), (0x35, "/", 1.0), (None, "shift", 2.35),
    ],
]


def decode_u16_literal(lit: str) -> str:
    if lit == "nullptr":
        return ""
    # Strip u"..."
    inner = lit[2:-1]
    out = []
    i = 0
    while i < len(inner):
        if inner[i:i + 2] == "\\u" and i + 6 <= len(inner):
            out.append(chr(int(inner[i + 2:i + 6], 16)))
            i += 6
        elif inner[i] == "\\" and i + 1 < len(inner):
            nxt = inner[i + 1]
            out.append("\\" if nxt == "\\" else '"' if nxt == '"' else nxt)
            i += 2
        else:
            out.append(inner[i])
            i += 1
    return "".join(out)


def fmt_char(s: str) -> str:
    if not s:
        return ""
    if s == "\u200C":
        return "ZWNJ"
    if s == "\u200D":
        return "ZWJ"
    if len(s) == 2 and s[1] == "\u200C":
        return s[0] + "◌"
    # Prefix combining marks with dotted circle for legibility
    c0 = ord(s[0])
    is_mark = (
        0x0300 <= c0 <= 0x036F
        or (
            0x0900 <= c0 <= 0x0DFF
            and (
                (c0 & 0x7F) in (
                    0x00, 0x01, 0x02, 0x03, 0x3C, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57,
                    0x62, 0x63, 0x70, 0x71, 0x75
                )
                or (0x3A <= (c0 & 0x7F) <= 0x4F and (c0 & 0x7F) != 0x3D)
            )
        )
        or (0x1CD0 <= c0 <= 0x1CFF)
    )
    if is_mark:
        return "\u25CC" + s
    return s


def parse_table(lang_id: str):
    path = os.path.join(ROOT, "generated", f"tables_{lang_id.lower()}.h")
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()

    keys = {}
    item_re = re.compile(r'u"(?:\\.|[^"])*"|nullptr')
    key_re = re.compile(
        r'\{0x([0-9A-Fa-f]+),\s*0x[0-9A-Fa-f]+,\s*\d+,\s*\{([^}]+)\},\s*\{([^}]+)\}\}'
    )
    for m in key_re.finditer(text):
        sc = int(m.group(1), 16)
        outs = item_re.findall(m.group(2))
        caps = item_re.findall(m.group(3))
        keys[sc] = {
            "plain": decode_u16_literal(outs[0]),
            "shift": decode_u16_literal(outs[1]),
            "caps": decode_u16_literal(caps[0]),
            "caps_shift": decode_u16_literal(caps[1]),
        }

    vowels = {}
    vowel_re = re.compile(r'\{0x([0-9A-Fa-f]+),\s*(\d+),\s*(u"[^"]*"),\s*(u"[^"]*")\}')
    # Only the kVowels table: key combinations (kCombos, D32) and extensions look the same.
    table = re.search(r'kVowels\[\] = \{(.*?)\n\};', text, re.S)
    for m in vowel_re.finditer(table.group(1) if table else ""):
        sc = int(m.group(1), 16)
        sh = int(m.group(2))
        standalone = decode_u16_literal(m.group(3))
        matra = decode_u16_literal(m.group(4))
        vowels[(sc, sh)] = (standalone, matra)

    return keys, vowels


def render_svg(lang: dict, keys: dict, vowels: dict) -> str:
    unit = 76
    gap = 7
    pad_x = 28
    header_h = 84
    footer_h = 46

    total_units = sum(w for _, _, w in ROWS[0])
    kb_w = total_units * unit + (len(ROWS[0]) - 1) * gap
    width = int(kb_w + pad_x * 2)
    height = int(header_h + len(ROWS) * unit + (len(ROWS) - 1) * gap + footer_h)

    parts = [
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
        '<defs>',
        '  <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1">',
        '    <stop offset="0%" stop-color="#f6f7f9"/>',
        '    <stop offset="100%" stop-color="#eaedf2"/>',
        '  </linearGradient>',
        '</defs>',
        f'<rect width="{width}" height="{height}" rx="18" fill="url(#bg)"/>',
        f'<text x="{pad_x}" y="38" font-family="SF Pro Display, -apple-system, Helvetica Neue, sans-serif" font-size="24" font-weight="700" fill="#111827">{html.escape(lang["english"])} — {html.escape(lang["name"].replace("(India)", ""))} (Mac Keyboard)</text>',
        f'<text x="{pad_x}" y="62" font-family="SF Pro Text, -apple-system, Helvetica Neue, sans-serif" font-size="13" fill="#4b5563">Black (bottom-left): Plain key   |   Blue (top-right): Shift   |   Amber (bottom-right): Caps Lock   |   Tinted keys: Vowels (standalone / matra)</text>',
    ]

    y = header_h
    for row in ROWS:
        x = pad_x
        for sc, label, w_units in row:
            kw = w_units * unit + (w_units - 1) * gap * 0.0
            if sc is None:
                # Modifier key
                parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{kw:.1f}" height="{unit}" rx="9" fill="#d9dde4" stroke="#c3c9d3" stroke-width="1"/>')
                parts.append(f'<text x="{x + kw / 2:.1f}" y="{y + unit / 2 + 5:.1f}" text-anchor="middle" font-family="SF Pro Text, -apple-system, sans-serif" font-size="12" font-weight="500" fill="#4b5563">{html.escape(label)}</text>')
            else:
                kinfo = keys.get(sc, {})
                is_vowel = (sc, 0) in vowels or (sc, 1) in vowels
                fill = "#eff6ff" if is_vowel else "#ffffff"
                stroke = "#93c5fd" if is_vowel else "#cbd5e1"
                parts.append(f'<rect x="{x:.1f}" y="{y:.1f}" width="{kw:.1f}" height="{unit}" rx="9" fill="{fill}" stroke="{stroke}" stroke-width="1.2"/>')
                # Mac keycap label (top-left)
                parts.append(f'<text x="{x + 8:.1f}" y="{y + 18:.1f}" font-family="SF Pro Text, -apple-system, sans-serif" font-size="11" font-weight="600" fill="#64748b">{html.escape(label)}</text>')

                plain = fmt_char(kinfo.get("plain", ""))
                shift = fmt_char(kinfo.get("shift", ""))
                caps = fmt_char(kinfo.get("caps", ""))

                if plain:
                    fs = 24 if len(plain) <= 2 else 13
                    parts.append(f'<text x="{x + 10:.1f}" y="{y + unit - 14:.1f}" font-family="Kohinoor Devanagari, Kannada MN, Telugu MN, Tamil MN, Malayalam MN, Gujarati MT, Gurmukhi MN, Bangla MN, Oriya MN, Noto Sans, sans-serif" font-size="{fs}" font-weight="600" fill="#111827">{html.escape(plain)}</text>')
                if shift and shift != plain:
                    fs = 18 if len(shift) <= 2 else 11
                    parts.append(f'<text x="{x + kw - 9:.1f}" y="{y + 25:.1f}" text-anchor="end" font-family="Kohinoor Devanagari, Kannada MN, Telugu MN, Tamil MN, Malayalam MN, Gujarati MT, Gurmukhi MN, Bangla MN, Oriya MN, Noto Sans, sans-serif" font-size="{fs}" font-weight="600" fill="#2563eb">{html.escape(shift)}</text>')
                if caps and caps != plain and caps != shift:
                    fs = 15 if len(caps) <= 2 else 10
                    parts.append(f'<text x="{x + kw - 9:.1f}" y="{y + unit - 12:.1f}" text-anchor="end" font-family="Kohinoor Devanagari, Kannada MN, Telugu MN, Tamil MN, Malayalam MN, Gujarati MT, Gurmukhi MN, Bangla MN, Oriya MN, Noto Sans, sans-serif" font-size="{fs}" font-weight="600" fill="#b45309">{html.escape(caps)}</text>')

            x += kw + gap
        y += unit + gap

    parts.append(
        f'<text x="{pad_x}" y="{height - 16}" font-family="SF Pro Text, -apple-system, sans-serif" font-size="12" fill="#6b7280">Sulekhanee Native Keyboard v{languages.VERSION} for macOS • Use Option (⌥) for custom AltGr keys • Vowels auto-switch between standalone and matra</text>'
    )
    parts.append("</svg>")
    return "\n".join(parts)


def main():
    for lang in languages.LANGUAGES:
        keys, vowels = parse_table(lang["id"])
        svg = render_svg(lang, keys, vowels)
        svg_path = os.path.join(OUT_DIR, f"{lang['id']}.svg")
        png_path = os.path.join(OUT_DIR, f"{lang['id']}.png")
        with open(svg_path, "w", encoding="utf-8") as f:
            f.write(svg)
        subprocess.run(
            ["rsvg-convert", "--zoom=2", "-o", png_path, svg_path],
            check=True,
        )
        os.remove(svg_path)
    print(f"Generated {len(languages.LANGUAGES)} keyboard layout PNGs in {OUT_DIR}")


if __name__ == "__main__":
    main()
