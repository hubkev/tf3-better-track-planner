"""Writes better_track_planner/content/better_track_planner/tp_glyphs.lua: the digits of the signs
and the pictures of the buttons, as filled columns.

The overlay of the mod can only draw lines. A wide, short upright line is a filled rectangle, so a
shape is cut into narrow columns, and each column into the runs that are filled.

  writing rendered from a font file (default: Carlito Bold, SIL Open Font License 1.1): the digits
          and units of the signs, and every letter of the menu's words in strings.json
  icons   read from tools/icons/<name>.png: what is opaque is drawn, in the colour of the button

Needs Python 3 and Pillow. Usage: python tools/make_glyphs.py [path to a .ttf]
"""
import glob
import json
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "better_track_planner", "content", "better_track_planner", "tp_glyphs.lua")
CHARS = "0123456789+-.%kmhpft/!"
# The words of the menus: every letter of them, in every language of strings.json, gets a shape.
WORDS = ["Ground", "Bridge", "Tunnel", "Curve", "Straight", "Parallel"]
STRINGS = os.path.join(HERE, "..", "better_track_planner", "strings.json")
FONT_COLUMN = 0.04   # width of a column of a character, in heights of a digit
ICON_COLUMNS = 30    # columns across a picture
GAP = 0.10           # room between two characters, in heights of a digit


def find_font():
    if len(sys.argv) > 1:
        return sys.argv[1]
    for pattern in ("/usr/share/fonts/**/Carlito-Bold.ttf", os.path.expanduser("~/.fonts/**/Carlito-Bold.ttf"),
                    "C:/Windows/Fonts/Carlito-Bold.ttf"):
        found = glob.glob(pattern, recursive=True)
        if found:
            return found[0]
    sys.exit("Carlito-Bold.ttf not found: pass the path of a font file")


def runs_of(column):
    """The filled runs of a column of coverages (0..1, top to bottom): (first row, row after the last)."""
    out, start = [], None
    for y, c in enumerate(column):
        if c >= 0.5 and start is None:
            start = y
        elif c < 0.5 and start is not None:
            out.append((start, y))
            start = None
    if start is not None:
        out.append((start, len(column)))
    return out


def columns(mask, x0, x1, count):
    """Cuts the mask (mode L) between x0 and x1 into `count` columns: for each, its runs in rows."""
    px = mask.load()
    out = []
    for k in range(count):
        a, b = x0 + (x1 - x0) * k / count, x0 + (x1 - x0) * (k + 1) / count
        xs = range(int(round(a)), max(int(round(a)) + 1, int(round(b))))
        column = [sum(px[x, y] for x in xs if 0 <= x < mask.width) / (255.0 * len(xs)) for y in range(mask.height)]
        out.append(runs_of(column))
    return out


def digits(path):
    size = 800
    font = ImageFont.truetype(path, size)
    # The height of a digit is the unit, its foot is v = 0.
    left, top, right, bottom = font.getbbox("0")
    base, height = bottom, float(bottom - top)
    chars = list(CHARS)
    with open(STRINGS, encoding="utf-8") as f:
        for language in json.load(f).values():
            for word in WORDS:
                for ch in language.get(word, word):
                    if ch not in chars and not ch.isspace():
                        chars.append(ch)
    out = {}
    for ch in chars:
        advance = font.getlength(ch)
        mask = Image.new("L", (int(advance) + size, size * 2), 0)
        ImageDraw.Draw(mask).text((size // 4, 0), ch, font=font, fill=255)
        box = mask.getbbox()
        ink0, ink1 = box[0], box[2]
        width = (ink1 - ink0) / height
        count = max(1, int(round(width / FONT_COLUMN)))
        runs = []
        for k, col in enumerate(columns(mask, ink0, ink1, count)):
            u0, u1 = width * k / count, width * (k + 1) / count
            for a, b in col:
                runs.append((u0, (base - b) / height, u1, (base - a) / height))
        out[ch] = (width, runs)
    return out


def icons():
    out = {}
    for path in sorted(glob.glob(os.path.join(HERE, "icons", "*.png"))):
        image = Image.open(path).convert("RGBA")
        mask = image.getchannel("A")
        runs = []
        for k, col in enumerate(columns(mask, 0, mask.width, ICON_COLUMNS)):
            u0, u1 = -1 + 2.0 * k / ICON_COLUMNS, -1 + 2.0 * (k + 1) / ICON_COLUMNS
            for a, b in col:
                runs.append((u0, 1 - 2.0 * b / mask.height, u1, 1 - 2.0 * a / mask.height))
        out[os.path.splitext(os.path.basename(path))[0]] = runs
    return out


def lua_runs(runs):
    return "{ " + ", ".join("{ %.3f, %.3f, %.3f, %.3f }" % r for r in runs) + " }"


def main():
    font_path = find_font()
    name = " ".join(ImageFont.truetype(font_path, 20).getname())
    lines = [
        "-- Better Track Planner: the digits of its signs and the pictures of its buttons. Pure Lua 5.1, no game API.",
        "-- Written by tools/make_glyphs.py: change the pictures in tools/icons or the font there, not this file.",
        "-- Digits: rendered from the font %s (SIL Open Font License 1.1)." % name,
        "--",
        "-- A shape is a list of filled rectangles { u0, v0, u1, v1 }, u to the right and v up: columns side by",
        "-- side, each cut into the runs that are filled.",
        "-- M.font[ch] = { width, runs }: a character in a box `width` wide, a digit being 1 high, its foot at v = 0.",
        "-- M.icons[name] = { runs }: a picture in a box from -1 to 1.",
        "",
        "local M = { font = {}, icons = {} }",
        "",
        "M.GAP = %.2f" % GAP,
        "",
    ]
    total = 0
    for ch, (width, runs) in digits(font_path).items():
        total += len(runs)
        lines.append('M.font["%s"] = { width = %.3f, runs = %s }' % (ch, width, lua_runs(runs)))
    lines.append("")
    for name, runs in icons().items():
        total += len(runs)
        lines.append("M.icons.%s = { runs = %s }" % (name, lua_runs(runs)))
    lines += [
        "",
        "-- The characters of a text, one by one. A text is UTF-8: a letter can be more than one byte.",
        "function M.chars(text)",
        '\treturn string.gmatch(text, "[%z\\1-\\127\\194-\\244][\\128-\\191]*")',
        "end",
        "",
        "-- The width of a text in heights of a digit. A blank is a third of a digit high, wide.",
        "M.BLANK = 0.3",
        "function M.width(text)",
        "\tlocal w, first = 0, true",
        "\tfor ch in M.chars(text) do",
        "\t\tlocal g = M.font[ch]",
        '\t\tlocal width = g ~= nil and g.width or (ch == " " and M.BLANK or nil)',
        "\t\tif width ~= nil then",
        "\t\t\tw = w + width + (first and 0 or M.GAP)",
        "\t\t\tfirst = false",
        "\t\tend",
        "\tend",
        "\treturn w",
        "end",
        "",
        "return M",
        "",
    ]
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    print("%s: %d rectangles" % (os.path.relpath(OUT), total))


if __name__ == "__main__":
    main()
