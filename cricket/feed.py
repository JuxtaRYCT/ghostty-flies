"""Cricket scores from ESPN's public feed, turned into small plain dictionaries.

Nothing here draws. Every request is a plain read without a key or any details
about you. What was loaded last stays in ~/.cache/rice/cricket, so the next
start has something to show at once.
"""
import gzip
import html
import json
import os
import re
import time
import unicodedata
import urllib.parse
import urllib.request
from calendar import timegm
from threading import Thread

BASE = "https://site.api.espn.com/apis/"
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "rice", "cricket")
PAGE = 25  # balls per page in the feed

# Who comes first: India, other full members, other countries, big leagues, the rest.
FULL_MEMBERS = {"India", "Australia", "England", "New Zealand", "South Africa", "Pakistan", "Sri Lanka",
                "Bangladesh", "West Indies", "Afghanistan", "Ireland", "Zimbabwe"}
FAVORITE = "India"
IPL = ("indian premier league", "women's premier league")
BIG_LEAGUES = IPL + ("big bash", "sa20", "pakistan super league", "caribbean premier", "hundred", "major league cricket",
                     "international league t20", "super smash", "t20 blast", "ranji", "vijay hazare", "syed mushtaq")


# ---- Loading ----
def get(path, **query):
    url = BASE + path + "?" + urllib.parse.urlencode(query)
    request = urllib.request.Request(url, headers={"User-Agent": "cricket-cli/1.0", "Accept-Encoding": "gzip"})
    with urllib.request.urlopen(request, timeout=12) as answer:
        body = answer.read()
        if answer.headers.get("Content-Encoding") == "gzip":
            body = gzip.decompress(body)
    return json.loads(body)


def together(*jobs):
    """Runs functions at the same time. A failed one gives its error instead of a result."""
    results = [None] * len(jobs)

    def run(i):
        try:
            results[i] = jobs[i]()
        except Exception as error:
            results[i] = error
    threads = [Thread(target=run, args=(i,), daemon=True) for i in range(len(jobs))]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    return results


def save(name, data):
    os.makedirs(CACHE, exist_ok=True)
    path = os.path.join(CACHE, name + ".json")
    with open(f"{path}.{os.getpid()}", "w") as f:
        json.dump(data, f)
    os.replace(f"{path}.{os.getpid()}", path)


def load(name):
    try:
        with open(os.path.join(CACHE, name + ".json")) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def tidy(days=4):
    """Forgets matches that nobody has opened for a while."""
    try:
        for entry in os.scandir(CACHE):
            if entry.name.startswith("match-") and time.time() - entry.stat().st_mtime > days * 86400:
                os.remove(entry.path)
    except OSError:
        pass


# ---- Small tools ----
def easy():
    """Easy mode (bin/easy): load less often, no animations."""
    return os.path.exists(os.path.expanduser("~/.local/state/rice/easy.conf"))


def plain(text):
    """Text without HTML and without control characters, which could steer the terminal."""
    text = html.unescape(re.sub(r"<[^>]*>", "", re.sub(r"<br\s*/?>|</p>", "\n", str(text or ""))))
    return "".join(c for c in text if c == "\n" or unicodedata.category(c)[0] != "C").strip()


def number(value, default=0):
    try:
        value = float(value)
    except (TypeError, ValueError):
        return default
    return int(value) if value == int(value) else value


def balls_in(overs):
    """14.3 overs are 14 * 6 + 3 balls."""
    whole = int(number(overs))
    return whole * 6 + round((number(overs) - whole) * 10)


def when(text):
    """Seconds since 1970 for 2026-12-25T23:30Z, with or without seconds."""
    found = re.match(r"(\d+)-(\d+)-(\d+)T(\d+):(\d+)", text or "")
    return timegm(tuple(int(x) for x in found.groups()) + (0,)) if found else 0


def country(team):
    return re.sub(r" Women$", "", team)


# ---- The list of matches ----
def _match(league, event):
    full = event.get("fullStatus") or {}
    kind = event.get("class") or {}
    batting = str(full.get("battingTeamId") or "")
    match = {
        "id": str(event["id"]), "league": str(league["id"]),
        "series": plain(league.get("name")), "title": plain(event.get("title")).replace(" (D/N)", "").replace(" (N)", ""), "venue": plain(event.get("location")),
        "kind": _kind(kind),
        "international": str(kind.get("internationalClassId") or "0") != "0",
        "start": when(event.get("date")), "state": event.get("status") or "pre",
        "word": plain((full.get("type") or {}).get("description")), "line": plain(full.get("summary")),
        "day": plain(full.get("session")), "teams": [],
    }
    for team in event.get("competitors") or []:
        score, _, rest = plain(team.get("score")).partition(" (")
        overs = re.match(r"([\d.]+)", rest)
        match["teams"].append({
            "name": plain(team.get("displayName") or team.get("name")), "short": plain(team.get("abbreviation")),
            "score": score, "overs": overs.group(1) if overs else "",
            "batting": str(team.get("id")) == batting, "won": str(team.get("winner")).lower() == "true"})
    match["rank"] = _rank(match)
    return match


def _kind(kind):
    """T20I, ODI, Test, T20, List A or First-class. The feed's shorter field calls domestic one-day matches ODI too."""
    name = plain(kind.get("generalClassCard") or kind.get("eventType"))
    name = re.sub(r"^(Women's|Women|Other|Youth) ", "", name).replace("Twenty20", "T20")
    if name == "T20" and str(kind.get("internationalClassId") or "0") != "0":
        return "T20I"
    return {"OD": "One-day", "match": ""}.get(name, name)


def _rank(match):
    countries = {country(team["name"]) for team in match["teams"]}
    series = match["series"].lower()
    if match["international"]:
        return 0 if FAVORITE in countries else 1 if countries & FULL_MEMBERS else 2
    return 3 if any(name in series for name in BIG_LEAGUES) else 4


def followed(match):
    """Worth a place in the ribbon without being asked."""
    return match["rank"] <= 1 or any(name in match["series"].lower() for name in IPL)


def _events(day=None):
    query = {"sport": "cricket", "lang": "en", "region": "in"}
    if day:
        query["dates"] = day
    found = []
    for sport in get("v2/scoreboard/header", **query).get("sports") or []:
        for league in sport.get("leagues") or []:
            for event in league.get("events") or []:
                try:
                    found.append(_match(league, event))
                except (KeyError, TypeError, AttributeError):
                    pass  # one odd entry must not hide the others
    return [match for match in found if len(match["teams"]) == 2]


_other_days = [0, []]  # when they were loaded, and the matches


def matches(only_now=False):
    """Live matches first, then coming ones, then results. India leads each part."""
    if only_now:
        found = _events()
    else:
        now, old = time.time(), time.time() - _other_days[0] > 1200
        days = [time.strftime("%Y%m%d", time.localtime(now + 86400 * d)) for d in (-2, -1, 0, 1)] if old else []
        first, *rest = together(_events, *[lambda day=day: _events(day) for day in days])
        if isinstance(first, Exception):
            raise first
        if old and not any(isinstance(part, Exception) for part in rest):
            older, *rest = rest
            _other_days[:] = [now, [match for part in rest for match in part] + [match for match in older if followed(match)]]
        found = first + _other_days[1]
    unique = {}
    for match in found:
        unique.setdefault(match["id"], match)
    order = {"in": 0, "pre": 1, "post": 2}
    return sorted(unique.values(), key=lambda m: (order.get(m["state"], 1), m["rank"], -m["start"] if m["state"] == "post" else m["start"]))


# ---- One match ----
def _stats(line):
    return {stat["name"]: stat.get("displayValue", stat.get("value"))
            for group in (line.get("statistics") or {}).get("categories") or [] for stat in group.get("stats") or []}


def _players(rosters, period):
    """Batting and bowling in one innings. The feed also has ready-made cards, but those lag behind."""
    batting, bowling, wickets = [], [], []
    for side in rosters:
        for player in side.get("roster") or []:
            who = player.get("athlete") or {}
            name = plain(who.get("displayName"))
            role = player.get("activeName") or ""
            for innings in player.get("linescores") or []:
                if innings.get("period") != period:
                    continue
                for line in innings.get("linescores") or []:
                    stat = _stats(line)
                    if number(stat.get("batted")):
                        out = ((line.get("statistics") or {}).get("batting") or {}).get("outDetails") or {}
                        gone = number(stat.get("outs"))
                        batting.append({
                            "name": name, "order": number(stat.get("battingPosition"), 99), "runs": number(stat.get("runs")),
                            "balls": number(stat.get("ballsFaced")), "fours": number(stat.get("fours")), "sixes": number(stat.get("sixes")),
                            "out": plain(out.get("shortText")) or ("out" if gone else plain(stat.get("retiredDescription")) or "not out"),
                            "in": role in ("striker", "non-striker"), "striker": role == "striker"})
                        details = out.get("details") or {}
                        if gone and (details.get("innings") or {}).get("wickets"):
                            wickets.append({"name": plain(who.get("shortName")) or name, "wicket": number(details["innings"]["wickets"]),
                                            "runs": number(details["innings"].get("runs")), "own": number(stat.get("runs")),
                                            "over": number((details.get("over") or {}).get("overs"))})
                    elif number(stat.get("inningsBowled")):
                        bowling.append({
                            "name": name, "order": number(stat.get("bowlingPosition"), 99), "overs": number(stat.get("overs")),
                            "maidens": number(stat.get("maidens")), "runs": number(stat.get("conceded")), "wickets": number(stat.get("wickets")),
                            "wides": number(stat.get("wides")), "noballs": number(stat.get("noballs")),
                            "now": role == "current bowler", "before": role == "previous bowler"})
    batting.sort(key=lambda p: p["order"])
    bowling.sort(key=lambda p: p["order"])
    wickets.sort(key=lambda w: w["wicket"])
    return batting, bowling, wickets


LABELS = {"six": "6", "four": "4", "no run": "•"}
EXTRAS = {"wide": "wd", "no ball": "nb", "leg bye": "lb", "bye": "b"}


def _ball(item):
    kind = plain((item.get("playType") or {}).get("description"))
    over, dismissal, batter = item.get("over") or {}, item.get("dismissal") or {}, item.get("batsman") or {}
    runs, out = number(item.get("scoreValue")), bool(dismissal.get("dismissal"))
    label = "W" if out else LABELS.get(kind) or (f"{runs}{EXTRAS[kind]}" if kind in EXTRAS else str(runs))
    return {
        "order": number(item.get("sequence")), "period": number(item.get("period")), "over": number(over.get("number")),
        "at": f"{number(over.get('overs')):.1f}", "label": label, "runs": runs, "out": out, "end": bool(over.get("complete")),
        "what": plain(item.get("shortText")), "text": plain(item.get("text")), "before": plain(item.get("preText")),
        "after": plain(item.get("postText")), "how": plain(dismissal.get("text")),
        "batter": plain((batter.get("athlete") or {}).get("displayName")), "total": number(batter.get("totalRuns")),
        "scored": number(batter.get("runs")),
        "score": f"{number((item.get('innings') or {}).get('runs'))}/{number((item.get('innings') or {}).get('wickets'))}"}


def pages(match, wanted):
    """Ball-by-ball pages, oldest first in the feed. Returns {page: balls} and the number of pages."""
    path = f"site/v2/sports/cricket/{match['league']}/playbyplay"
    found, last = {}, 0
    for page, answer in zip(wanted, together(*[lambda p=p: get(path, event=match["id"], page=p) for p in wanted])):
        if isinstance(answer, Exception):
            continue
        part = answer.get("commentary") or {}
        last = max(last, number(part.get("pageCount")))
        found[page] = []
        for item in part.get("items") or []:
            try:
                found[page].append(_ball(item))
            except (KeyError, TypeError, AttributeError, ValueError):
                pass
    return found, last


def details(match, known=None):
    """Everything about one match. "known" is the last answer, so finished pages of balls aren't loaded again."""
    data = get(f"site/v2/sports/cricket/{match['league']}/summary", event=match["id"], lang="en", region="in")
    header = data.get("header") or {}
    game = (header.get("competitions") or [{}])[0]
    status, info, notes = game.get("status") or {}, data.get("gameInfo") or {}, data.get("notes") or []
    kind = status.get("type") or {}
    result = {
        "id": match["id"], "loaded": time.time(), "state": kind.get("state") or match["state"], "word": plain(kind.get("description")),
        "line": plain(status.get("summary")), "day": plain(status.get("session")), "innings": [], "teams": [],
        "venue": plain((info.get("venue") or {}).get("fullName")), "limited": bool(game.get("limitedOvers")),
        "link": next((l.get("href") for l in header.get("links") or [] if str(l.get("href")).startswith("https://")), ""),
        "toss": next((plain(n.get("text")).replace(" ,", ",") for n in notes if n.get("type") == "toss"), ""),
        "notes": [plain(n.get("text")) for n in notes if n.get("type") == "matchnote"],
        "umpires": [plain(o.get("displayName")) for o in info.get("officials") or []][:3],
        "best": next((plain((a.get("athlete") or {}).get("displayName")) for a in status.get("featuredAthletes") or [] if a.get("name") == "playerOfTheMatch"), ""),
        "news": [{"title": plain(a.get("headline")), "text": plain(a.get("description")), "time": when(a.get("published"))}
                 for a in (data.get("news") or {}).get("articles") or []][:15],
        "tables": [], "balls": {}, "pages": 0, "squads": [],
    }
    for group, key in (("rosters", "roster"), ("squads", "athletes")):
        for side in data.get(group) or []:
            names = [plain((p.get("athlete") or p).get("displayName")) for p in side.get(key) or []]
            if names:
                result["squads"].append({"team": plain((side.get("team") or {}).get("displayName")), "players": names})
        if result["squads"]:
            break
    # Points tables: the series itself if it is a tournament, and bigger ones it counts for.
    for league in [header.get("league") or {}] + (header.get("leagues") or []):
        if league.get("isTournament") and str(league.get("id")) not in result["tables"]:
            result["tables"].append(str(league["id"]))

    rosters, turns = data.get("rosters") or [], {}
    for side in game.get("competitors") or []:
        team = side.get("team") or {}
        name, short = plain(team.get("displayName")), plain(team.get("abbreviation"))
        result["teams"].append({"name": name, "short": short, "score": plain(side.get("score")).partition(" (")[0],
                                "won": str(side.get("winner")).lower() == "true"})
        for line in side.get("linescores") or []:
            if not line.get("isBatting"):
                continue
            stat = _stats(line)
            turns[short] = turns.get(short, 0) + 1
            batting, bowling, wickets = _players(rosters, line.get("period"))
            played = {p["name"] for p in batting}
            result["innings"].append({
                "period": number(line.get("period")), "team": name, "short": short, "turn": turns[short],
                "runs": number(line.get("runs")), "wickets": number(line.get("wickets")), "overs": number(line.get("overs")),
                "now": bool(line.get("isCurrent")), "declared": "declared" in plain(line.get("description")).lower(),
                "target": number(line.get("target")), "limit": number(stat.get("ballLimit")), "lead": number(stat.get("lead")),
                "recent": [number(stat.get("recentOvers")), number(stat.get("runInRecentOvers")), number(stat.get("wicketInRecentOvers"))],
                "extras": number(stat.get("extras")), "wides": number(stat.get("wides")), "noballs": number(stat.get("noballs")),
                "byes": number(stat.get("byes")), "legbyes": number(stat.get("legbyes")),
                "batting": batting, "bowling": bowling, "fallen": wickets,
                "waiting": [plain((p.get("athlete") or {}).get("displayName")) for r in rosters
                            if plain((r.get("team") or {}).get("displayName")) == name
                            for p in r.get("roster") or [] if plain((p.get("athlete") or {}).get("displayName")) not in played]})
    result["innings"].sort(key=lambda i: i["period"])
    for innings in result["innings"]:  # who is in now belongs to the innings being played, not to earlier ones
        if not (innings["now"] and result["state"] == "in"):
            for player in innings["batting"] + innings["bowling"]:
                player.update({key: False for key in ("in", "striker", "now", "before") if key in player})

    # The last two pages of balls. A full page never changes, so it is kept.
    count = number(game.get("commentaryCount"))
    if count:
        if known:
            result["balls"] = {p: b for p, b in known["balls"].items() if len(b) >= PAGE}
        last = max(1, -(-count // PAGE))
        for _ in range(3):
            wanted = [p for p in (last - 1, last) if p > 0 and str(p) not in result["balls"]]
            found, newest = pages(match, wanted) if wanted else ({}, last)
            result["balls"].update({str(p): b for p, b in found.items()})
            if newest <= last:
                break
            last = newest
        result["pages"] = last
    return result


def older(match, detail):
    """Adds the page of balls before the oldest one there is. False when there are no more."""
    first = min((int(p) for p in detail["balls"]), default=1)
    if first <= 1:
        return False
    found, _ = pages(match, [first - 1])
    if not found:
        raise OSError("no answer")
    detail["balls"].update({str(p): b for p, b in found.items()})
    return True


def balls(detail):
    """All balls loaded so far, newest first."""
    return sorted((b for page in detail["balls"].values() for b in page), key=lambda b: (b["period"], b["order"]), reverse=True)


# ---- Points table ----
COLUMNS = (("M", "matchesPlayed"), ("W", "matchesWon"), ("L", "matchesLost"), ("D", "matchesDraw"), ("T", "matchesTied"),
           ("N/R", "noresult"), ("Pts", "matchPoints"), ("NRR", "netrr"))


def table(league):
    data = get(f"v2/sports/cricket/{league}/standings")
    result = {"name": plain(data.get("name")), "loaded": time.time(), "groups": []}
    for group in data.get("children") or []:
        rows = []
        for entry in (group.get("standings") or {}).get("entries") or []:
            stat = {s["name"]: str(s.get("displayValue", "")) for s in entry.get("stats") or []}
            rows.append({"team": plain((entry.get("team") or {}).get("displayName")), "rank": number(stat.get("rank"), 99), "stats": stat})
        rows.sort(key=lambda r: r["rank"])
        used = [[short, key] for short, key in COLUMNS if any(r["stats"].get(key) not in (None, "") for r in rows)]
        # Draws and ties are rare, so leave out a column of zeros.
        used = [c for c in used if c[0] not in "DT" or any(number(r["stats"].get(c[1])) for r in rows)]
        if rows:
            result["groups"].append({"name": plain(group.get("name")), "columns": used, "rows": rows})
    return result
