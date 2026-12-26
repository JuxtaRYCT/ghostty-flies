"""A small drawing surface for the terminal: cells, big letters, pills, and writing only what changed."""
import unicodedata

TEXT, SOFT, DIM = "dde4f5", "9aa7c7", "7785a6"
INK, DARK, LINE = "0b1020", "222c4a", "2c3860"
PINK, VIOLET, BLUE, YELLOW, GREEN = "ff6fb5", "b084f0", "6ea8ff", "f2dc7e", "7fd6a4"
BLANK = (" ", None, None, False)

# 8 pixels tall, drawn with half blocks, so a letter is 4 rows high.
_ROWS = {
    "0": ".####. ##..## ##..## ##..## ##..## ##..## ##..## .####.", "1": "..##.. .###.. ####.. ..##.. ..##.. ..##.. ..##.. ######",
    "2": ".####. ##..## ....## ....## ..###. .##... ##.... ######", "3": ".####. ##..## ....## ..###. ....## ....## ##..## .####.",
    "4": "...### ..#### .##.## ##..## ##..## ###### ....## ....##", "5": "###### ##.... ##.... #####. ....## ....## ##..## .####.",
    "6": ".####. ##..## ##.... #####. ##..## ##..## ##..## .####.", "7": "###### ....## ....## ...##. ..##.. ..##.. ..##.. ..##..",
    "8": ".####. ##..## ##..## .####. ##..## ##..## ##..## .####.", "9": ".####. ##..## ##..## ##..## .##### ....## ##..## .####.",
    "/": "....## ....## ...##. ...##. ..##.. ..##.. .##... .##...", ":": ".. ## ## .. .. ## ## ..", " ": "... ... ... ... ... ... ... ...",
    "-": "..... ..... ..... ##### ##### ..... ..... .....", "&": ".###.. ##.##. ##.##. .###.. ####.# ##.### ##.##. .###.#",
    "!": "## ## ## ## ## .. ## ##", "C": ".####. ##..## ##.... ##.... ##.... ##.... ##..## .####.",
    "D": "#####. ##..## ##..## ##..## ##..## ##..## ##..## #####.", "E": "###### ##.... ##.... #####. ##.... ##.... ##.... ######",
    "F": "###### ##.... ##.... #####. ##.... ##.... ##.... ##....", "H": "##..## ##..## ##..## ###### ##..## ##..## ##..## ##..##",
    "I": "###### ..##.. ..##.. ..##.. ..##.. ..##.. ..##.. ######", "K": "##..## ##..## ##.##. ####.. ####.. ##.##. ##..## ##..##",
    "L": "##.... ##.... ##.... ##.... ##.... ##.... ##.... ######", "N": "##..## ###.## ###### ##.### ##..## ##..## ##..## ##..##",
    "O": ".####. ##..## ##..## ##..## ##..## ##..## ##..## .####.", "R": "#####. ##..## ##..## #####. ####.. ##.##. ##..## ##..##",
    "S": ".####. ##..## ##.... .####. ....## ....## ##..## .####.", "T": "###### ..##.. ..##.. ..##.. ..##.. ..##.. ..##.. ..##..",
    "U": "##..## ##..## ##..## ##..## ##..## ##..## ##..## .####.", "W": "##...## ##...## ##...## ##.#.## ##.#.## ####### ###.### ##...##",
    "X": "##..## ##..## .####. ..##.. ..##.. .####. ##..## ##..##", "Y": "##..## ##..## ##..## .####. ..##.. ..##.. ..##.. ..##..",
}
GLYPHS = {letter: rows.split() for letter, rows in _ROWS.items()}


def bitmap(word, scale=1):
    """Rows of true and false for a word in big letters."""
    rows = [".".join(GLYPHS.get(c, GLYPHS[" "])[y] for c in word) for y in range(8)]
    return [[c == "#" for c in row for _ in range(scale)] for row in rows for _ in range(scale)]


def big_width(word):
    return sum(len(GLYPHS.get(c, GLYPHS[" "])[0]) + 1 for c in word) - 1


def cells(char):
    if ord(char) < 0x300:
        return 1
    if unicodedata.combining(char):
        return 0
    return 2 if unicodedata.east_asian_width(char) in "WF" else 1


def width(text):
    return len(text) if text.isascii() else sum(cells(c) for c in text)


def fit(text, room):
    """Shortens text with an ellipsis when it is too wide."""
    if width(text) <= room:
        return text
    kept, used = "", 0
    for char in text:
        if used + cells(char) > room - 1:
            break
        kept, used = kept + char, used + cells(char)
    return kept.rstrip() + "…" if room > 0 else ""


def blend(colors, at):
    """A color at 0..1 along a row of colors."""
    at = min(max(at, 0), 1) * (len(colors) - 1)
    i = min(int(at), len(colors) - 2)
    a, b, part = colors[i], colors[i + 1], at - i
    return "".join("%02x" % round(int(a[k:k + 2], 16) * (1 - part) + int(b[k:k + 2], 16) * part) for k in (0, 2, 4))


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w, h
        self.rows = [[BLANK] * w for _ in range(h)]

    def put(self, x, y, text, fg=TEXT, bold=False, bg=None, room=None):
        """Writes text and gives back the column after it. Without bg the cell keeps its own."""
        end = self.w if room is None else min(self.w, x + room)
        if not 0 <= y < self.h or x >= end:
            return x
        row = self.rows[y]
        for char in fit(text, end - x):
            size = cells(char)
            if size and 0 <= x < self.w:
                back = bg or row[x][2]
                row[x] = (char, fg, back, bold)
                if size == 2 and x + 1 < self.w:
                    row[x + 1] = ("", fg, back, bold)
            x += size
        return x

    def line(self, x, y, parts, room=None):
        """Parts are (text, color, bold, background); the last ones may be left out."""
        end = self.w if room is None else x + room
        for part in parts:
            x = self.put(x, y, *part, room=end - x)
        return x

    def fill(self, x, y, w, bg):
        for i in range(max(x, 0), min(x + w, self.w)):
            char, fg, _, bold = self.rows[y][i]
            self.rows[y][i] = (char, fg, bg, bold)

    def paste(self, x, y, other):
        for i, row in enumerate(other.rows[:self.h - y]):
            self.rows[y + i][x:x + other.w] = row

    def big(self, x, y, word, colors):
        dots = bitmap(word)
        wide = len(dots[0])
        for row in range(4):
            for i in range(wide):
                top, low = dots[row * 2][i], dots[row * 2 + 1][i]
                if top or low:
                    self.put(x + i, y + row, "█" if top and low else "▀" if top else "▄", blend(colors, i / max(wide - 1, 1)))
        return x + wide


def pill(label, fg, bg, bold=True):
    return [("\ue0b6", bg), (label, fg, bold, bg), ("\ue0b4", bg)]


def _code(cell):
    _, fg, bg, bold = cell
    code = "0;1" if bold else "0"
    for kind, color in ((38, fg), (48, bg)):
        if color:
            code += ";%d;2;%d;%d;%d" % (kind, int(color[:2], 16), int(color[2:4], 16), int(color[4:], 16))
    return "\033[" + code + "m"


def paint(rows, old, codes={}):
    """Terminal text that turns the old rows into the new ones."""
    out = []
    for y, row in enumerate(rows):
        if y < len(old) and old[y] == row:
            continue
        out.append("\033[%d;1H" % (y + 1))
        style = None
        for cell in row:
            if cell[1:] != style:
                style = cell[1:]
                if style not in codes:
                    codes[style] = _code(cell)
                out.append(codes[style])
            out.append(cell[0])
    if not out:
        return ""
    return "\033[?2026h" + "".join(out) + "\033[0m\033[?2026l"
