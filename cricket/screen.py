"""The cricket screen itself: tabs, keys, loading in the background, and the big moments."""
import os
import re
import select
import signal
import subprocess
import sys
import termios
import threading
import time
import tty

from . import feed, views
from .canvas import (BLANK, BLUE, DARK, DIM, INK, LINE, PINK, SOFT, TEXT, VIOLET, YELLOW, Canvas, big_width, bitmap, blend, fit,
                     paint, pill, width)

STATE = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"), "rice", "cricket")
TABS = ("Matches", "Match", "Scorecard", "Table", "News")
KEY = re.compile(rb"\x1b\[<(\d+);(\d+);(\d+)([Mm])|\x1b[\[O]([\d;]*)([A-Za-z~])|(\x1b)|([^\x1b])")
NAMED = {"A": "up", "B": "down", "C": "right", "D": "left", "H": "home", "F": "end", "Z": "left",
         "5~": "pageup", "6~": "pagedown", "1~": "home", "4~": "end"}


# ---- The match you follow ----
def starred():
    try:
        with open(STATE) as f:
            return f.read().strip() or None
    except OSError:
        return None


def star(match_id):
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        f.write(match_id or "")


def pause(match):
    """Seconds until a match is worth loading again."""
    if match["state"] == "in":
        return 600 if views.stumps(match) else 60 if views.on_break(match) or feed.easy() else 15
    if match["state"] == "pre":
        return 60 if match["start"] - time.time() < 1800 else 300
    return 900


def list_pause(matches):
    if any(m["state"] == "in" and not views.on_break(m) for m in matches):
        return 60 if feed.easy() else 30
    soonest = min((m["start"] for m in matches if m["state"] == "pre"), default=0) - time.time()
    return 60 if soonest < 600 or any(m["state"] == "in" for m in matches) else 300


def shared(name, age, loader):
    """Uses what another cricket window loaded a moment ago, or loads it and shares it."""
    saved = feed.load(name)
    if saved and time.time() - saved["loaded"] < age:
        return saved
    data = loader(saved)
    feed.save(name, data)
    return data


def best_match(matches, wanted=None):
    """What to open first: the starred match, else the live one that ranks highest."""
    live = [m for m in matches if m["state"] == "in"]
    pinned = next((m for m in matches if m["id"] == wanted and m["state"] != "post"), None)
    return pinned or next((m for m in live if feed.followed(m) and not views.stumps(m)), None) or next((m for m in live if feed.followed(m)), None)


def search(matches, words):
    """The first match with all the words in its teams or series."""
    for match in matches:
        text = " ".join([match["series"], match["title"]] + [t["name"] + " " + t["short"] for t in match["teams"]]).lower()
        if all(word in text for word in words):
            return match
    return None


# ---- Loading in the background ----
class Loader(threading.Thread):
    def __init__(self, wake, watched=None):
        super().__init__(daemon=True)
        self.wake, self.watched = wake, watched
        self.change = threading.Condition()
        self.matches, self.match, self.detail, self.tables = [], None, None, {}
        self.due = {"list": 0, "match": 0}
        self.want_table = self.want_older = False
        self.error, self.moment = None, None
        saved = feed.load("matches")
        self.stale = not saved or time.time() - saved["loaded"] > 600  # too old to pick a match from
        if saved:
            self.matches = saved["matches"]

    def open(self, match):
        with self.change:
            if not self.match or match["id"] != self.match["id"]:
                saved = feed.load("match-" + match["id"])
                self.detail, self.moment = saved, None
            self.match = match
            self.due["match"] = 0
            self.change.notify()

    def ask(self, table=False, older=False, now=False):
        with self.change:
            self.want_table, self.want_older = self.want_table or table, self.want_older or older
            if now:
                self.due = {"list": 0, "match": 0}
            self.change.notify()

    def run(self):
        while True:
            with self.change:
                while not (self.want_table or self.want_older or min(self.due.values()) <= time.time()):
                    self.change.wait(max(min(self.due.values()) - time.time(), 0.05))
                match, detail = self.match, self.detail
                table, older = self.want_table, self.want_older
                self.want_table = self.want_older = False
            if self.watched:
                self.watched()  # waits while nobody is looking
            failed = None
            for job, wanted in ((self.load_match, match and self.due["match"] <= time.time()), (self.load_list, self.due["list"] <= time.time()),
                                (self.load_older, older and detail), (self.load_tables, table and detail)):
                if wanted:
                    try:
                        job(match)
                    except Exception as error:  # no network, or an answer in a new shape
                        failed = error
            with self.change:
                self.error = failed
                if failed:
                    self.due = {name: max(due, time.time() + 20) for name, due in self.due.items()}
                elif not self.match:
                    self.due["match"] = time.time() + 3600
            self.wake()

    def load_list(self, _):
        saved = shared("matches", 20, lambda _: {"loaded": time.time(), "matches": feed.matches()})
        with self.change:
            self.matches, self.stale = saved["matches"], False
            if self.match:
                self.match = next((m for m in self.matches if m["id"] == self.match["id"]), self.match)
            self.due["list"] = time.time() + list_pause(self.matches)
        self.wake()

    def load_match(self, match):
        before = self.detail if self.detail and self.detail["id"] == match["id"] else None
        fresh = shared("match-" + match["id"], 10, lambda saved: feed.details(match, before or saved))
        with self.change:
            if not self.match or self.match["id"] != match["id"]:
                return  # another match was opened meanwhile
            if before:
                fresh["balls"] = {**before["balls"], **fresh["balls"]}  # keeps older pages you scrolled to
                if time.time() - before["loaded"] < 300:
                    self.moment = views.moment(before, fresh) or self.moment
            self.detail = fresh
            self.due["match"] = time.time() + pause(dict(match, state=fresh["state"], word=fresh["word"]))
        self.wake()

    def load_older(self, match):
        feed.older(match, self.detail)

    def load_tables(self, match):
        for league in self.detail["tables"]:
            self.tables[league] = shared("table-" + league, 600, lambda _, league=league: feed.table(league))


# ---- The screen ----
class Screen:
    def __init__(self, panel=False, watched=None, words=()):
        self.read_end, self.write_end = os.pipe()
        os.set_blocking(self.write_end, False)
        os.set_blocking(self.read_end, False)
        self.loader = Loader(self.wake, watched)
        self.panel, self.words = panel, words
        self.tab, self.scroll, self.picked, self.chosen = 0, 0, 0, False
        self.shown, self.spots, self.body, self.cache = [], [], (0, 0, 0), {}
        self.prefix, self.score_at = False, 1

    def wake(self):
        try:
            os.write(self.write_end, b".")
        except OSError:
            pass

    # ---- Drawing ----
    def draw(self):
        try:
            size = os.get_terminal_size(sys.stdout.fileno())
        except OSError:
            size = os.terminal_size((80, 24))
        canvas = Canvas(max(size.columns, 20), max(size.lines, 6))
        if (self.shown and (len(self.shown), len(self.shown[0])) != (canvas.h, canvas.w)):
            self.shown = []
            sys.stdout.write("\033[0m\033[2J")
        self.spots = []
        with self.loader.change:
            self.panel_view(canvas) if self.panel else self.full_view(canvas)
        self.show(canvas)
        return canvas

    def show(self, canvas):
        sys.stdout.write(paint(canvas.rows, self.shown))
        sys.stdout.flush()
        self.shown = canvas.rows

    def lines(self, name, room, make):
        """Lines are only made again when something they show has changed."""
        detail = self.loader.detail
        key = (name, room, detail and (detail["id"], detail["loaded"], len(detail["balls"])), len(self.loader.tables), int(time.time() // 60))
        if self.cache.get("key") != key:
            self.cache = {"key": key, "lines": make()}
        return self.cache["lines"]

    def full_view(self, canvas):
        load = self.loader
        x = 1
        for i, name in enumerate(TABS):
            label = f" {name} "
            if i == self.tab:
                end = canvas.line(x, 0, pill(label, INK, PINK))
            else:
                end = canvas.put(x, 0, " " + label + " ", SOFT if i == 0 or load.match else LINE)
            self.spots.append((x, end, 0, ("tab", i)))
            x = end + 1
        self.footer(canvas)
        top = 2
        if self.tab == 0:
            self.list_view(canvas, top)
        elif not load.detail:
            canvas.put(2, top, "Loading…" if not load.error else "", DIM)
        elif self.tab == 1:
            detail = load.detail
            more = min((int(p) for p in detail["balls"]), default=1) > 1
            below, x = canvas, 0
            if canvas.h < 28 and canvas.w >= 160:  # short and wide, like the drop-down: commentary on the right
                head = Canvas(108, canvas.h - 1 - top)
                self.match_head(head, 0, head.h, rule=False)
                self.score_at += top
                canvas.paste(0, top, head)
                below, x = Canvas(canvas.w - 110, canvas.h), 110
                for y in range(top, canvas.h - 2):
                    canvas.put(108, y, "│", LINE)
            else:
                top = self.match_head(canvas, top, canvas.h - 1)
            room = below.w - 2
            make = (lambda: views.squads(detail, room)) if detail["state"] == "pre" else (lambda: views.commentary(detail, room, more))
            self.scrolled(below, top, self.lines("match", room, make))
            if x:
                for y in range(top, canvas.h - 1):
                    canvas.rows[y][x:] = below.rows[y]
            if more and not load.error and self.scroll + self.body[1] >= self.body[2] - 5:
                load.want_older = True
                load.change.notify()
        else:
            detail = load.detail
            canvas.line(2, top, views.headline(detail, load.match, canvas.w - 4))
            top += 2
            if self.tab == 2:
                lines = self.lines("card", canvas.w - 2, lambda: views.scorecard(detail, canvas.w - 2))
            elif self.tab == 3:
                tables = [load.tables[t] for t in detail["tables"] if t in load.tables]
                missing = len(tables) < len(detail["tables"])
                lines = self.lines("table", canvas.w, lambda: views.points(tables, detail)) if tables else [
                    [("  Loading…" if missing and not load.error else "  This series has no points table.", DIM)]]
                if missing and not load.want_table and not load.error:
                    load.want_table = True
                    load.change.notify()
            else:
                lines = self.lines("news", canvas.w - 2, lambda: views.news(detail, canvas.w - 2))
            self.scrolled(canvas, top, lines)

    def footer(self, canvas):
        y = canvas.h - 1
        if self.loader.error:
            when = (self.loader.detail or {}).get("loaded") if self.tab else (feed.load("matches") or {}).get("loaded")
            text = "No connection to the scores. " + (f"These are from {views.clock(when)}. " if when else "") + "Trying again every 20 seconds."
            canvas.put(1, y, text, YELLOW)
            return
        keys = [("↑↓", "move" if self.tab == 0 else "scroll"), ("←→", "tabs"), ("esc", "close")]
        keys.insert(1, ("enter", "open") if self.tab == 0 else ("o", "open in browser"))
        keys.insert(2, ("f", "follow in the ribbon"))
        x = 1
        for key, what in keys:
            if x + width(key + what) + 3 < canvas.w:
                x = canvas.put(canvas.put(x, y, key + " ", PINK), y, what + "   ", DIM)

    def scrolled(self, canvas, top, lines):
        room = max(canvas.h - 1 - top - 1, 1)
        self.scroll = min(max(self.scroll, 0), max(len(lines) - room, 0))
        self.body = (top, room, len(lines))
        for i, line in enumerate(lines[self.scroll:self.scroll + room]):
            canvas.line(0, top + i, line, canvas.w - 2)
        if len(lines) > room:
            size = max(room * room // len(lines), 1)
            start = (room - size) * self.scroll // max(len(lines) - room, 1)
            for i in range(size):
                canvas.put(canvas.w - 1, top + start + i, "▐", LINE)

    def list_view(self, canvas, top):
        load = self.loader
        if not load.matches:
            canvas.put(2, top, "" if load.error else "Loading…", DIM)
            return
        rows = views.match_rows(load.matches, canvas.w - 2, starred())
        places = [i for i, (_, match) in enumerate(rows) if match]
        if load.match and not self.chosen:
            self.picked = next((n for n, i in enumerate(places) if rows[i][1]["id"] == load.match["id"]), 0)
            self.chosen = True
        self.picked = min(max(self.picked, 0), len(places) - 1)
        at, room = places[self.picked], max(canvas.h - top - 2, 1)
        if at < self.scroll + 2:
            self.scroll = max(at - 2, 0)
        elif at >= self.scroll + room:
            self.scroll = at - room + 1
        self.scrolled(canvas, top, [line for line, _ in rows])
        for y in range(top, min(top + room, top + len(rows) - self.scroll)):
            match = rows[self.scroll + y - top][1]
            if match:
                self.spots.append((0, canvas.w, y, ("match", places.index(self.scroll + y - top))))
        canvas.fill(0, top + at - self.scroll, canvas.w - 2, DARK)

    def match_head(self, canvas, top, bottom, rule=True):
        """The big score with everything around it. Gives back the first free row."""
        load, w = self.loader, canvas.w
        detail, match = load.detail, load.match
        innings = views.current(detail)
        badge = views.status_pill(detail["state"], detail["word"])
        size = sum(width(p[0]) for p in badge)
        canvas.line(2, top, views.headline(detail, match, w - size - 6))
        canvas.line(w - size - 2, top, badge)
        y = top + 2
        if detail["state"] == "pre" or not innings:
            start = time.localtime(match["start"])
            if bottom - y > 8:
                end = canvas.big(2, y, time.strftime("%H:%M", start), (PINK, VIOLET, BLUE))
                left = match["start"] - time.time()
                canvas.put(end + 3, y + 1, views.clock(match["start"]).rsplit(" ", 1)[0] if " " in views.clock(match["start"]) else "Today", TEXT, True)
                canvas.put(end + 3, y + 2, f"Starts in {views.span(left)}" if left > 0 else "About to start", SOFT)
                y += 5
            else:
                canvas.put(2, y, views.clock(match["start"]), PINK, True)
                y += 1
            for text in (match["series"], detail["toss"]):
                if text:
                    canvas.put(2, y, text, SOFT, room=w - 4)
                    y += 1
            return y + 1

        live = detail["state"] == "in"
        word = views.total(innings).rstrip("d")
        wide = w >= 104
        x = max(big_width(word) + 8, 38)
        big = bottom - y > (24 if not wide else 14 if rule else 11)
        label = " · ".join(t for t in (innings["team"], views.turn(detail, innings)) if t)
        canvas.put(2, y, label, SOFT, True, room=(x - 4) if wide else w - 4)
        self.score_at = y
        if big:
            canvas.big(2, y + 1, word, (PINK, VIOLET, BLUE))
            low = y + 5
        else:
            canvas.put(2, y + 1, views.total(innings), PINK, True)
            low = y + 2
        limit = f" of {innings['limit'] // 6}" if innings["limit"] and innings["limit"] % 6 == 0 else ""
        canvas.put(2, low, f"{innings['overs']}{limit} overs · run rate {views.rate(innings['runs'], feed.balls_in(innings['overs']))}", TEXT, room=(x - 3) if wide else w - 4)

        side = views.batting_now(detail, innings, min(w - x - 2, 62) if wide else min(w - 4, 62)) if live and any(p["in"] for p in innings["batting"]) \
            else [[("Innings", DIM)]] + views.innings_list(detail, w - x - 2 if wide else w - 4)
        if wide:
            for i, line in enumerate(side):
                canvas.line(x, y + i, line, w - x - 1)
            y = max(low + 1, y + len(side))
        else:
            y = low + 2
            for line in side[:max(bottom - y - 6, 0)]:
                canvas.line(1, y, line, w - 2)
                y += 1
        y += rule
        paused = live and views.on_break(detail)
        story = [detail["word"] if paused else "", views.chase(detail, innings), detail["line"] if not live or len(detail["innings"]) < 2 else ""]
        if detail["best"]:
            story.append(f"Player of the match: {detail['best']}")
        story = " · ".join(s for s in story if s)
        if story:
            canvas.put(2, y, story, YELLOW if paused else PINK, True, room=w - 4)
            y += 1
        if live:
            others = [i for i in detail["innings"] if i is not innings]
            if others:
                canvas.put(2, y, "   ".join(f"{i['short']} {views.total(i)} ({i['overs']})" for i in others), SOFT, room=w - 4)
                y += 1
            more = views.partnership(innings)
            if more:
                canvas.put(2, y, more, SOFT, room=w - 4)
                y += 1
        row = views.ball_row(detail, w - 5)
        if row and bottom - y > 2:
            canvas.line(2, y + 1, row)
            y += 2
        if rule and bottom - y > 2:
            canvas.put(0, y + 1, "─" * w, LINE)
            y += 2
        return y + 1 if bottom - y > 3 else y

    def panel_view(self, canvas):
        """The dashboard: the followed match, then what else is on."""
        load, top = self.loader, 0
        if load.match and load.detail:
            top = self.match_head(canvas, 0, canvas.h)
        rows = views.match_rows([m for m in load.matches if not load.match or m["id"] != load.match["id"]], canvas.w - 1, starred())
        if not rows:
            canvas.put(2, top, "No connection to the scores yet." if load.error else "Loading…", DIM)
        for i, (line, _) in enumerate(rows[:max(canvas.h - top, 0)]):
            canvas.line(0, top + i, line, canvas.w - 1)
        self.spots = [(0, canvas.w, y, ("popup", None)) for y in range(canvas.h)]

    # ---- Big moments ----
    def celebrate(self, canvas, moment):
        """A pink and blue wipe with the word in big letters. Any key skips it."""
        word, text, colors = moment
        scale = 2 if (big_width(word) * 2 + 8 <= canvas.w and canvas.h >= 16) else 1
        if big_width(word) + 4 > canvas.w or canvas.h < 8:
            return
        dots = bitmap(word, scale)
        wide, tall = len(dots[0]), 4 * scale
        height = tall + 4
        first = max(min(self.score_at - 1, canvas.h - height), 0)
        left, base = (canvas.w - wide) // 2, canvas.rows
        text = fit(text, canvas.w - 4)
        text_x = (canvas.w - width(text)) // 2
        fill = [blend(colors, x / max(canvas.w - 1, 1)) for x in range(canvas.w)]
        cover = Canvas(canvas.w, height)
        for y in range(height):
            cover.rows[y] = [(" ", INK, fill[x], True) for x in range(canvas.w)]
        for y in range(tall):
            for x in range(wide):
                up, down = dots[y * 2][x], dots[y * 2 + 1][x]
                if up or down:
                    cover.put(left + x, y + 1, "█" if up and down else "▀" if up else "▄", INK)
        cover.put(text_x, tall + 2, text, INK, True)
        edge = [blend(("ffffff", colors[0]), i / 5) for i in range(6)]
        enter, hold, leave = 0.26, 0.55 if word == "FOUR" else 0.95, 0.24
        begin, slant = time.monotonic(), 2
        while True:
            now = time.monotonic() - begin
            if now >= enter + hold + leave or select.select([sys.stdin], [], [], 0)[0]:
                break
            reach = canvas.w + height * slant + 8
            front = (1 - (1 - min(now / enter, 1)) ** 2) * reach
            back = max((now - enter - hold) / leave, 0) ** 2 * reach
            rows = list(base)
            for y in range(height):
                head, tail = int(front) - y * slant, int(back) - y * slant
                a, b = min(max(head, 0), canvas.w), min(max(tail, 0), canvas.w)
                row = base[first + y][:b] + cover.rows[y][b:a] + base[first + y][a:]
                for i, color in enumerate(edge):  # bright front
                    for x in (head - 1 - i, tail + i if back else -1):
                        if 0 <= x < canvas.w and b <= x < a:
                            row[x] = (row[x][0], row[x][1], color, True)
                if row[0][0] == "" or len(row) != canvas.w:
                    row = (row + [BLANK] * canvas.w)[:canvas.w]
                rows[first + y] = row
            sys.stdout.write(paint(rows, self.shown))
            sys.stdout.flush()
            self.shown = rows
            time.sleep(1 / 60)
        canvas.rows = base
        self.show(canvas)

    # ---- Keys and mouse ----
    def keys(self):
        data = os.read(sys.stdin.fileno(), 4096)
        if not data:
            return ["quit"]
        if data.endswith(b"\x1b") and select.select([sys.stdin], [], [], 0.03)[0]:
            data += os.read(sys.stdin.fileno(), 4096)
        found = []
        for m in KEY.finditer(data):
            if m.group(1):
                found.append((int(m.group(1)), int(m.group(2)) - 1, int(m.group(3)) - 1, m.group(4) == b"M"))
            elif m.group(6):
                last = m.group(6).decode()
                found.append(NAMED.get(m.group(5).decode() + last if last == "~" else last, ""))
            elif m.group(7):
                found.append("quit")
            else:
                found.append({b"\r": "enter", b"\n": "enter", b"\t": "right", b"\x03": "quit", b"\x7f": "back"}.get(m.group(8), m.group(8).decode("latin-1")))
        return found

    def go(self, tab):
        if tab and not self.loader.match:
            return
        self.tab, self.scroll = tab % len(TABS), 0

    def open_picked(self):
        places = [m for _, m in views.match_rows(self.loader.matches, 80) if m]
        if places:
            self.loader.open(places[min(self.picked, len(places) - 1)])
            self.go(1)

    def press(self, key):
        """False closes the screen."""
        self.ready = True  # you are choosing yourself now
        page = max(self.body[1] - 2, 1)
        if isinstance(key, tuple):
            button, x, y, down = key
            if button in (64, 65):
                self.move(-3 if button == 64 else 3, wheel=True)
            elif button == 0 and down:
                for x0, x1, row, (kind, value) in self.spots:
                    if row == y and x0 <= x < x1:
                        if kind == "tab":
                            self.go(value)
                        elif kind == "match":
                            self.picked = value
                            self.open_picked()
                        elif kind == "popup":
                            self.popup()
                        break
            return True
        if self.prefix:  # the key that opened the popup closes it too
            self.prefix = False
            return key not in ("s", "\x13")
        if key == "\x02":
            self.prefix = True
        elif self.panel:
            if key == "enter":
                self.popup()
        elif key in ("quit", "q"):
            return False
        elif key in ("up", "k"):
            self.move(-1)
        elif key in ("down", "j"):
            self.move(1)
        elif key == "pageup":
            self.move(-page)
        elif key in ("pagedown", " "):
            self.move(page)
        elif key in ("home", "g"):
            self.move(-10 ** 6)
        elif key in ("end", "G"):
            self.move(10 ** 6)
        elif key in ("right", "l"):
            self.go((self.tab + 1) % len(TABS))
        elif key in ("left", "h"):
            self.go((self.tab - 1) % len(TABS))
        elif key == "back":
            self.go(0)
        elif key and key in "12345":
            self.go(int(key) - 1)
        elif key == "enter" and self.tab == 0:
            self.open_picked()
        elif key == "r":
            self.loader.ask(now=True)
        elif key == "f":
            self.follow()
        elif key == "o" and self.tab and self.loader.detail:
            link = self.loader.detail["link"]
            if link.startswith("https://"):
                subprocess.Popen(["open", link], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        return True

    def move(self, step, wheel=False):
        if self.tab == 0:
            self.picked += step if not wheel else (1 if step > 0 else -1)
        else:
            self.scroll += step

    def follow(self):
        places = [m for _, m in views.match_rows(self.loader.matches, 80) if m]
        match = self.loader.match if self.tab else places[min(self.picked, len(places) - 1)] if places else None
        if match:
            star(None if starred() == match["id"] else match["id"])
            subprocess.Popen([os.path.abspath(sys.argv[0]), "ribbon"], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                             stderr=subprocess.DEVNULL, start_new_session=True)

    def popup(self):
        subprocess.Popen(["tmux", "display-popup", "-E", "-w", "90%", "-h", "90%", "-b", "rounded", "-S", "fg=magenta", "-T", " cricket ",
                          os.path.abspath(sys.argv[0])], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    # ---- Running ----
    def choose(self):
        """Opens the best match by itself, once the list is known."""
        load = self.loader
        if not load.matches or load.stale:
            return
        if self.panel:
            best = best_match(load.matches, starred())
            if best and (not load.match or best["id"] != load.match["id"]):
                load.open(best)
            elif not best and load.match:
                with load.change:
                    load.match = load.detail = None
        elif not self.ready:
            best = search(load.matches, self.words) if self.words else best_match(load.matches, starred())
            if best:
                load.open(best)
                self.tab = 1
        self.ready = True

    def run(self):
        self.ready = False
        self.choose()
        self.loader.start()
        stdin, saved = sys.stdin.fileno(), termios.tcgetattr(sys.stdin.fileno())
        for name in (signal.SIGTERM, signal.SIGHUP):
            signal.signal(name, lambda *_: sys.exit(0))
        signal.signal(signal.SIGWINCH, lambda *_: None)
        if self.panel:
            signal.signal(signal.SIGINT, signal.SIG_IGN)  # ctrl+c must not close the dashboard's panel
        signal.set_wakeup_fd(self.write_end, warn_on_full_buffer=False)
        try:
            tty.setcbreak(stdin)
            sys.stdout.write("\033[?1049h\033[?25l\033[?1000h\033[?1006h\033[2J")
            while True:
                canvas = self.draw()
                with self.loader.change:
                    moment, self.loader.moment = self.loader.moment, None
                if moment and (self.panel or self.tab == 1) and not feed.easy():
                    self.celebrate(canvas, moment)
                # Wakes for a key, for news from the loader, and at the next minute.
                ready = select.select([stdin, self.read_end], [], [], 60 - time.time() % 60)[0]
                if self.read_end in ready:
                    os.read(self.read_end, 4096)
                    self.choose()
                if stdin in ready and not all([self.press(key) for key in self.keys()]):
                    return
        except KeyboardInterrupt:
            pass
        finally:
            sys.stdout.write("\033[0m\033[?1000l\033[?1006l\033[?25h\033[?1049l")
            sys.stdout.flush()
            termios.tcsetattr(stdin, termios.TCSADRAIN, saved)
