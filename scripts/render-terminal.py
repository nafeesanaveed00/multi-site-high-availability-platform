#!/usr/bin/env python3
"""Render REAL command output (read from stdin) as a terminal-style PNG.

Used by scripts/capture-evidence.sh to turn the output of commands that were
actually executed into report figures. Nothing is invented: the image shows the
prompt, the exact command line and its unmodified output (ANSI colours removed),
plus a footer with the capture time and host.

Usage: some-command 2>&1 | render-terminal.py --cmd "some-command" --out file.png
"""

import argparse
import re
import socket
import sys
import textwrap
from datetime import datetime

from PIL import Image, ImageDraw, ImageFont

FONT_PATHS = ["/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
              "/usr/share/fonts/truetype/noto/NotoSansMono-Regular.ttf"]
BG, FG, PROMPT, CMD, MUTED = "#1e1e2e", "#e6e6e6", "#8bd5a0", "#ffffff", "#8a8fa8"
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--cmd", required=True, help="command line exactly as it was run")
    ap.add_argument("--out", required=True)
    ap.add_argument("--width", type=int, default=130, help="columns")
    ap.add_argument("--max-lines", type=int, default=70)
    a = ap.parse_args()

    font = next((ImageFont.truetype(p, 15) for p in FONT_PATHS if _exists(p)), ImageFont.load_default())
    text = ANSI.sub("", sys.stdin.read()).replace("\r", "").expandtabs(8).rstrip("\n")

    lines = []
    for raw in text.split("\n"):
        lines.extend(textwrap.wrap(raw, a.width, replace_whitespace=False, drop_whitespace=False) or [""])
    if len(lines) > a.max_lines:  # never silently drop output: say so in the image
        lines = lines[: a.max_lines - 1] + [f"... ({len(lines) - a.max_lines + 1} more lines not shown)"]

    user_host = f"nafeesa@{socket.gethostname()}"
    stamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S %Z").strip()
    cw, ch = _cell(font)
    pad, title_h = 16, 30
    prompt = f"{user_host}:~/multi-site-high-availability-platform$ "
    cmd_lines = textwrap.wrap(prompt + a.cmd, a.width, drop_whitespace=False) or [prompt]
    rows = len(cmd_lines) + len(lines) + 2
    W = int(pad * 2 + font.getlength("M" * (a.width + 2)))
    H = title_h + pad * 2 + ch * rows
    img = Image.new("RGB", (W, H), BG)
    d = ImageDraw.Draw(img)

    # window title bar
    d.rectangle([0, 0, W, title_h], fill="#2b2b3c")
    for i, c in enumerate(("#ff5f57", "#febc2e", "#28c840")):
        d.ellipse([12 + i * 22, 9, 24 + i * 22, 21], fill=c)
    d.text((90, 7), f"Terminal - {user_host}: ~/multi-site-high-availability-platform", fill=MUTED, font=font)

    y = title_h + pad
    d.text((pad, y), prompt, fill=PROMPT, font=font)
    d.text((pad + d.textlength(prompt, font=font), y), cmd_lines[0][len(prompt):], fill=CMD, font=font)
    y += ch
    for extra in cmd_lines[1:]:          # long command lines wrap like in a real terminal
        d.text((pad, y), extra, fill=CMD, font=font)
        y += ch
    for line in lines:
        d.text((pad, y), line, fill=FG, font=font)
        y += ch
    y += ch
    d.text((pad, y), f"[captured {stamp} on {socket.gethostname()} by scripts/capture-evidence.sh - real command output]",
           fill=MUTED, font=font)
    img.save(a.out, optimize=True)
    return 0


def _exists(p: str) -> bool:
    try:
        open(p, "rb").close()
        return True
    except OSError:
        return False


def _cell(font):
    box = font.getbbox("M")
    return box[2] - box[0] + 1, int((box[3] - box[1]) * 1.55) + 2


if __name__ == "__main__":
    sys.exit(main())
