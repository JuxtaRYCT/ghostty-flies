"""What each part of the cricket screen shows. Gives back lines; screen.py puts them in place."""
import re
import textwrap
import time

from .canvas import BLUE, DARK, DIM, GREEN, INK, LINE, PINK, SOFT, TEXT, VIOLET, YELLOW, big_width, fit, pill, width
from .feed import balls, balls_in

BREAK = re.compile(r"rain|stumps|lunch|tea\b|dinner|innings break|bad light|delay|wet|suspend", re.I)
NAMES = {0: "", 1: "1st", 2: "2nd"}


# ---- Words and numbers ----
def on_break(match):
    return bool(BREAK.search(match["word"]))


def stumps(match):
    return "stumps" in match["word"].lower()


def short_word(word):
    """"Match delayed by rain" is just "Rain"."""
    word = re.sub(r"^match (delayed|suspended|stopped)( by| due to| -)? ?", "", word, flags=re.I) or word
    return word[:1].upper() + word[1:]


def clock(start):
    """18:30, Tomorrow 06:00, or Mon 28 Dec 06:00 in local time."""
    then, today = time.localtime(start), time.localtime()
    days = round((time.mktime(then[:3] + (12, 0, 0, 0, 0, -1)) - time.mktime(today[:3] + (12, 0, 0, 0, 0, -1))) / 86400)
    names = {0: "", 1: "Tomorrow ", -1: "Yesterday "}
    return names.get(days, time.strftime("%a %d %b ", then)) + time.strftime("%H:%M", then)


def span(seconds):
    minutes = max(0, int(seconds // 60))
    if minutes >= 1440:
        return f"{minutes // 1440} d {minutes % 1440 // 60} h"
    return f"{minutes // 60} h {minutes % 60} min" if minutes >= 60 else f"{minutes} min"


def rate(runs, count):
    return f"{runs * 6 / count:.2f}" if count else "–"


def strike(runs, faced):
    return f"{runs * 100 / faced:.0f}" if faced else "–"


def total(innings):
    text = str(innings["runs"]) if innings["wickets"] >= 10 else f"{innings['runs']}/{innings['wickets']}"
    return text + ("d" if innings["declared"] else "")


def plural(count, word):
    return f"{count} {word}" if count == 1 else f"{count} {word}s"


def current(detail):
    return next((i for i in detail["innings"] if i["now"]), detail["innings"][-1] if detail["innings"] else None)


def turn(detail, innings):
    """"2nd innings" in a match where a team can bat twice."""
    return "" if detail["limited"] or innings["limit"] else f"{NAMES.get(innings['turn'], '')} innings".strip()


def chase(detail, innings):
    """What the batting team still needs, or who leads."""
    if detail["state"] != "in":
        return ""
    need = innings["target"] - innings["runs"]
    if innings["target"] > 0:
        if need <= 0:
            return "Target reached"
        if innings["limit"]:
            left = innings["limit"] - balls_in(innings["overs"])
            return f"Need {plural(need, 'run')} from {plural(left, 'ball')} · required rate {rate(need, left)}" if left > 0 else ""
        return f"Need {plural(need, 'run')} to win"
    if len(detail["innings"]) > 1 and not innings["limit"]:
        lead = innings["lead"]
        return "Scores level" if not lead else f"{'Lead' if lead > 0 else 'Trail'} by {plural(abs(lead), 'run')}"
    return ""


def status_pill(state, word):
    if state == "in":
        paused = BREAK.search(word)
        label = short_word(word).upper() if paused else "LIVE"
        return pill(fit(label, 16), INK, YELLOW if paused else PINK)
    return pill("RESULT" if state == "post" else "NEXT", TEXT, DARK, False)


# ---- Balls ----
def ball_pill(ball):
    label = ball["label"]
    fg, bg = {"W": (INK, PINK), "6": (INK, VIOLET), "4": (INK, BLUE)}.get(label, (SOFT if label == "•" else TEXT, DARK))
    if label not in ("W", "6", "4") and not label.isdigit() and label != "•":
        fg = YELLOW  # extras
    return pill(label, fg, bg, label != "•")


def ball_row(detail, room):
    """The last balls, oldest on the left, with a line between overs."""
    parts, used, last = [], 0, None
    for ball in balls(detail):
        over = (ball["period"], ball["over"])
        piece = ball_pill(ball) + [(" ", TEXT)]
        if last and over != last:
            piece += [("│ ", LINE)]
        size = sum(width(p[0]) for p in piece)
        if used + size > room or (last and ball["period"] != last[0]):
            break
        parts, used, last = piece + parts, used + size, over
    return parts


# ---- The match ----
def headline(detail, match, room):
    names = " v ".join(t["name"] for t in detail["teams"]) or " v ".join(t["name"] for t in match["teams"])
    names = fit(names, room)
    rest = " · ".join(x for x in (match["title"], detail["venue"]) if x)
    return [(names, TEXT, True), (fit("  " + rest, max(room - width(names), 0)), DIM)]


def batting_now(detail, innings, room):
    """Both batters and the bowlers, with the partnership below."""
    name = max(room - 28, 10)
    lines = [[("  " + "Batting".ljust(name - 2), DIM), ("    R    B   4s   6s   SR", DIM)]]
    for p in [p for p in innings["batting"] if p["in"]][:2]:
        lines.append([("\u25b8 " if p["striker"] else "  ", PINK), (fit(p["name"], name - 3).ljust(name - 2), TEXT, p["striker"]),
                      (f"{p['runs']:>5}", PINK if p["striker"] else TEXT, True),
                      (f"{p['balls']:>5}{p['fours']:>5}{p['sixes']:>5}{strike(p['runs'], p['balls']):>5}", SOFT)])
    lines += [[]] * (3 - len(lines)) + [[], [("  " + "Bowling".ljust(name - 2), DIM), ("    O    M    R    W  Econ", DIM)]]
    for p in sorted((p for p in innings["bowling"] if p["now"] or p["before"]), key=lambda p: not p["now"])[:2]:
        lines.append([("\u25b8 " if p["now"] else "  ", BLUE), (fit(p["name"], name - 3).ljust(name - 2), TEXT, p["now"]),
                      (f"{p['overs']:>5}{p['maidens']:>5}{p['runs']:>5}", SOFT), (f"{p['wickets']:>5}", BLUE if p["now"] else TEXT, True),
                      (f"{rate(p['runs'], balls_in(p['overs'])):>6}", SOFT)])
    return lines + [[]] * (7 - len(lines))


def partnership(innings):
    parts, fallen = [], innings["fallen"]
    since = fallen[-1] if fallen else {"runs": 0, "over": 0}
    if innings["wickets"] < 10 and len(fallen) == innings["wickets"]:  # otherwise the numbers would be guesses
        faced = balls_in(innings["overs"]) - balls_in(since["over"])
        parts.append(f"Partnership {innings['runs'] - since['runs']} ({faced})")
    if fallen:
        parts.append(f"Last wicket {since['name']} {since['own']}, at {since['runs']}/{since['wicket']}")
    overs, runs, wickets = innings["recent"]
    if overs and balls_in(innings["overs"]) > overs * 6:
        parts.append(f"Last {overs} overs {runs}/{wickets}")
    return " · ".join(parts)


def innings_list(detail, room, skip=None):
    """Every innings with its best batter and bowler."""
    lines = []
    for i in detail["innings"]:
        if i is skip:
            continue
        line = [(f"{i['short']:<6}", TEXT, True), (f"{total(i):<8}", PINK if skip is None else TEXT, True), (f"({i['overs']})  ".ljust(9), DIM)]
        bat = max(i["batting"], key=lambda p: (p["runs"], -p["balls"]), default=None)
        bowl = max(i["bowling"], key=lambda p: (p["wickets"], -p["runs"]), default=None)
        best = []
        if bat:
            best.append(f"{bat['name']} {bat['runs']}{'*' if bat['out'] == 'not out' else ''}")
        if bowl and bowl["wickets"]:
            best.append(f"{bowl['name']} {bowl['wickets']}/{bowl['runs']}")
        lines.append(line + [(fit(" · ".join(best), max(room - 23, 0)), SOFT)])
    return lines


def _paragraphs(text, room, color):
    lines = []
    for paragraph in text.split("\n"):
        for i, part in enumerate(textwrap.wrap(paragraph, max(room - 12, 20))):
            time_of_day = re.match(r"\d{1,2}[.:]\d\d ?[ap]m\b", part, re.I) if not i else None
            split = time_of_day.end() if time_of_day else 0
            lines.append([(" " * 12 + part[:split], VIOLET), (part[split:], color)])
    return lines


def commentary(detail, room, more):
    lines, room = [], min(room, 130)
    for ball in balls(detail):
        if ball["after"]:
            lines += _paragraphs(ball["after"], room, DIM) + [[]]
        if ball["end"]:
            lines += [[("  " + f"End of over {ball['over']} ".ljust(24, "─"), VIOLET), (f" {ball['score']} ", TEXT, True), ("─" * max(room - 36, 0), LINE)], []]
        mark = ball_pill(ball)
        gap = " " * max(5 - sum(width(p[0]) for p in mark), 1)
        color = PINK if ball["out"] else VIOLET if ball["label"] == "6" else BLUE if ball["label"] == "4" else TEXT
        lines.append([(f"{ball['at']:>5}  ", DIM)] + mark + [(gap, TEXT), (ball["what"], color, True)])
        if ball["out"] and ball["how"]:
            lines += _paragraphs(ball["how"], room, PINK)
        lines += _paragraphs(ball["text"], room, SOFT) + [[]]
        if ball["before"]:
            lines += _paragraphs(ball["before"], room, DIM) + [[]]
    if more:
        lines.append([("            Loading earlier balls…", DIM)])
    if not lines:
        lines = [[("  " + note, SOFT)] for note in reversed(detail["notes"])] or [[("  No ball-by-ball commentary for this match.", DIM)]]
    return lines


def squads(detail, room):
    lines = []
    for squad in detail["squads"]:
        lines.append([("  " + squad["team"], PINK, True)])
        lines += [[("  " + part, SOFT)] for part in textwrap.wrap(", ".join(squad["players"]), max(min(room, 130) - 4, 20))] + [[]]
    return lines or [[("  Teams are not named yet.", DIM)]]


# ---- Scorecard ----
def scorecard(detail, room):
    if not detail["innings"]:
        return squads(detail, room)
    wide, lines = room >= 124, []
    for innings in reversed(detail["innings"]):
        name = " · ".join(x for x in (innings["team"], turn(detail, innings)) if x)
        lines += [[("  " + name + "  ", TEXT, True), (total(innings), PINK, True),
                   (f"  {innings['overs']} overs · run rate {rate(innings['runs'], balls_in(innings['overs']))}", DIM)], []]
        side = 72 if wide else min(room - 2, 96)
        left, right = _batting(innings, side), _bowling(innings, min(room - 80, 56) if wide else side)
        if wide:
            for i in range(max(len(left), len(right))):
                a, b = left[i] if i < len(left) else [], right[i] if i < len(right) else []
                lines.append(a + [(" " * (76 - sum(width(p[0]) for p in a)), TEXT)] + b)
        else:
            lines += left + [[]] + right
        lines.append([])
    return lines


def _batting(innings, room):
    name = min(24, max(room - 46, 14))
    how = max(room - name - 25, 0)
    lines = [[("  " + "Batting".ljust(name + how - 2), DIM), ("    R    B   4s   6s   SR", DIM)]]
    for p in innings["batting"]:
        still = p["out"] == "not out"
        lines.append([("▸ " if p["in"] else "  ", PINK), (fit(p["name"], name - 3).ljust(name - 2), TEXT, still),
                      (fit(p["out"], how - 1).ljust(how), GREEN if still else DIM), (f"{p['runs']:>5}", PINK if p["runs"] >= 50 else TEXT, True),
                      (f"{p['balls']:>5}{p['fours']:>5}{p['sixes']:>5}{strike(p['runs'], p['balls']):>5}", SOFT)])
    kinds = ", ".join(f"{short} {innings[key]}" for short, key in (("b", "byes"), ("lb", "legbyes"), ("w", "wides"), ("nb", "noballs")) if innings[key])
    lines.append([("  " + "Extras".ljust(name - 2), SOFT), (kinds.ljust(how), DIM), (f"{innings['extras']:>5}", TEXT, True)])
    if innings["waiting"] and innings["wickets"] < 10:
        label = "Yet to bat: " if innings["now"] else "Did not bat: "
        lines += [[("  " + part, DIM)] for part in textwrap.wrap(label + ", ".join(innings["waiting"]), max(room - 2, 20))]
    return lines


def _bowling(innings, room):
    name = max(room - 28, 12)
    lines = [[("  " + "Bowling".ljust(name - 2), DIM), ("    O    M    R    W  Econ", DIM)]]
    for p in innings["bowling"]:
        lines.append([("▸ " if p["now"] else "  ", BLUE), (fit(p["name"], name - 3).ljust(name - 2), TEXT, p["now"]),
                      (f"{p['overs']:>5}{p['maidens']:>5}{p['runs']:>5}", SOFT), (f"{p['wickets']:>5}", BLUE if p["wickets"] else SOFT, True),
                      (f"{rate(p['runs'], balls_in(p['overs'])):>6}", SOFT)])
    if innings["fallen"]:
        falls = ", ".join(f"{w['wicket']}-{w['runs']} ({w['name']}, {w['over']})" for w in innings["fallen"])
        lines += [[], [("  Fall of wickets", DIM)]] + [[("  " + part, SOFT)] for part in textwrap.wrap(falls, max(room - 2, 20))]
    return lines


# ---- Points table and news ----
def points(tables, detail):
    teams, lines = {t["name"] for t in detail["teams"]}, []
    for table in tables:
        lines += [[("  " + table["name"], TEXT, True)], []]
        for group in table["groups"]:
            head = "".join(f"{short:>8}" if short == "NRR" else f"{short:>6}" for short, _ in group["columns"])
            lines.append([("  " + group["name"][:32].ljust(34), DIM), (head, DIM)])
            for row in group["rows"]:
                ours = row["team"] in teams
                line = [("▸ " if ours else "  ", PINK), (f"{row['rank']:>2}  ", DIM), (fit(row["team"], 29).ljust(30), TEXT, ours)]
                for short, key in group["columns"]:
                    value = row["stats"].get(key, "")
                    line.append((f"{value:>8}" if short == "NRR" else f"{value:>6}", PINK if short == "Pts" else SOFT, short == "Pts"))
                lines.append(line)
            lines.append([])
    return lines


def news(detail, room):
    lines = []
    for item in detail["news"]:
        age = time.time() - item["time"]
        lines.append([("  " + item["title"], TEXT, True), (f"  {span(age)} ago" if item["time"] else "", DIM)])
        lines += [[("  " + part, SOFT)] for part in textwrap.wrap(item["text"], max(min(room, 130) - 4, 20))] + [[]]
    return lines or [[("  No news for this match.", DIM)]]


# ---- List of matches ----
def match_rows(matches, room, followed_id=None, limit=None):
    """[(line, match or None)] with a heading above each part."""
    rows, last = [], None
    side = min(max((room - 34) // 3, 17), 34)
    for match in matches[:limit]:
        if match["state"] != last:
            last = match["state"]
            rows += [([], None)] * bool(rows) + [([("  " + {"in": "Live", "pre": "Coming up", "post": "Results"}.get(last, last), DIM)], None)]
        line = [("▎", PINK if match["rank"] == 0 else BLUE if match["rank"] == 1 else LINE), ("★" if match["id"] == followed_id else " ", YELLOW)]
        for i, team in enumerate(match["teams"]):
            score = team["score"]
            room_name = side - 1 - (width(score) + 1 if score else 0)
            name = team["name"] if width(team["name"]) <= room_name else team["short"]
            bold = team["batting"] and last == "in" or team["won"]
            shown = fit(name, room_name)
            line += [(shown, TEXT if bold or last != "post" else SOFT, bold)]
            if score:
                line += [(" " + score, PINK if bold else SOFT, bold)]
            line += [(" " * max(side - width(shown) - (width(score) + 1 if score else 0), 1), TEXT)]
        batting = next((t for t in match["teams"] if t["batting"] and t["overs"]), None)
        when = clock(match["start"]) if last != "in" else short_word(match["word"]) if on_break(match) else f"{batting['overs']} overs" if batting else "Live"
        line += [(fit(when, 17).ljust(18), YELLOW if last == "in" and on_break(match) else PINK if last == "in" else SOFT)]
        used = sum(width(p[0]) for p in line)
        where = " · ".join(x for x in (match["kind"], match["title"], match["series"]) if x) if last != "post" else " · ".join(x for x in (match["line"], match["series"]) if x)
        rows.append((line + [(fit(where, max(room - used, 0)), DIM)], match))
    return rows


# ---- Moments ----
def moment(old, new):
    """The biggest thing that happened between two loads: (word, text below it, colors)."""
    if not old or old["id"] != new["id"]:
        return None
    if old["state"] == "in" and new["state"] == "post":
        return ("RESULT", new["line"], (PINK, VIOLET, BLUE))
    seen = {(b["period"], b["order"]) for b in balls(old)}
    if not seen:
        return None
    last, best = max(seen), (0, None)
    for ball in balls(new):
        if (ball["period"], ball["order"]) <= last:
            break
        after, before = ball["total"], ball["total"] - ball["scored"]
        found = []
        if ball["out"]:
            found.append((5, ("WICKET", ball["how"] or ball["what"], (PINK, PINK, VIOLET))))
        if before < 100 <= after:
            found.append((4, ("HUNDRED", f"{ball['batter']} {after}", (PINK, VIOLET, BLUE))))
        elif before < 50 <= after:
            found.append((3, ("FIFTY", f"{ball['batter']} {after}", (PINK, VIOLET, BLUE))))
        if ball["label"] == "6":
            found.append((2, ("SIX", ball["what"], (VIOLET, BLUE, BLUE))))
        if ball["label"] == "4":
            found.append((1, ("FOUR", ball["what"], (BLUE, BLUE, VIOLET))))
        for item in found:
            best = max(best, item, key=lambda x: x[0])
    return best[1]
