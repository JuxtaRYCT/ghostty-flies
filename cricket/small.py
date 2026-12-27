"""The small outputs: plain text, the score in the ribbon, and the dashboard's nap."""
import fcntl
import os
import re
import subprocess
import time

from . import feed, views
from .screen import best_match, starred

RIBBON = os.path.join(feed.CACHE, "ribbon")


def now(words):
    """Prints what is on as plain text."""
    try:
        matches = feed.matches()
    except Exception as error:
        print(f"Could not load the scores: {error}")
        return 1
    if words:
        from .screen import search
        first = search(matches, words)
        matches = [m for m in matches if search([m], words)] if first else []
    if not matches:
        print("No matches found.")
        return 0
    last = None
    for match in matches:
        if match["state"] != last:
            print(("" if last is None else "\n") + {"in": "LIVE", "pre": "COMING UP", "post": "RESULTS"}.get(match["state"], ""))
            last = match["state"]
        teams = " v ".join(" ".join(x for x in (t["name"], t["score"], f"({t['overs']})" if t["overs"] else "") if x) for t in match["teams"])
        when = {"in": match["word"], "pre": views.clock(match["start"])}.get(last, match["line"])
        print(f"  {teams}  |  {when}  |  {match['title']}, {match['series']}")
    return 0


# ---- Ribbon ----
def ribbon_text(match):
    team = next((t for t in match["teams"] if t["batting"]), None) or next((t for t in match["teams"] if t["score"]), match["teams"][0])
    score = team["score"].split("&")[-1].strip() or match["teams"][0]["short"] + " v " + match["teams"][1]["short"]
    text = f"{team['short']} {score}" + (f" ({team['overs']})" if team["overs"] else "") if team["score"] else score
    return re.sub(r"[^\w /&().-]", "", text)[:28]  # nothing that means something to tmux


def ribbon():
    """Writes when to look again, and the pill for tmux. The compiled ribbon helper reads and prints it."""
    os.makedirs(feed.CACHE, exist_ok=True)
    with open(RIBBON + ".lock", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            return  # somebody else is on it
        text = ""
        try:
            matches = feed.matches(only_now=True)
            # The match you follow only comes first while it is played, or it would hide the others
            match = best_match([m for m in matches if m["state"] == "in" and not views.stumps(m)], starred())
            if match:
                text = f"#[fg=#222c4a]\ue0b6#[bg=#222c4a,fg=#ff6fb5]\U000f0d6d #[fg=#dde4f5]{ribbon_text(match)}#[bg=default,fg=#222c4a]\ue0b4 "
                wait = 60 if views.on_break(match) or feed.easy() else 20
            else:
                starts = [m["start"] for m in matches if m["state"] == "pre" and (feed.followed(m) or m["id"] == starred())]
                resting = any(views.stumps(m) and (feed.followed(m) or m["id"] == starred()) for m in matches if m["state"] == "in")
                most = 300 if resting else 900  # nobody says when a Test goes on in the morning
                wait = min(max(min(starts) - time.time(), 60) if starts else most, most)
        except Exception:
            wait = 60
            try:  # keep the last score for a while when the network drops
                if time.time() - os.stat(RIBBON + ".good").st_mtime < 600:
                    with open(RIBBON) as f:
                        text = f.read().partition("\n")[2]
            except OSError:
                pass
        else:
            with open(RIBBON + ".good", "w"):
                pass
        with open(RIBBON + ".new", "w") as f:
            f.write(f"{int(time.time() + wait)}\n{text}")
        os.replace(RIBBON + ".new", RIBBON)


# ---- Dashboard and drop-down ----
def wait_until_watched():
    """Waits while nobody looks at the dashboard, so it loads nothing in the background."""
    pane = os.environ.get("TMUX_PANE")
    while pane:
        seen = subprocess.run(["tmux", "display-message", "-p", "-t", pane, "#{&&:#{session_attached},#{window_active}}"], capture_output=True, text=True)
        if seen.returncode or seen.stdout.strip() != "0":
            return
        subprocess.run(["tmux", "wait-for", "dash-shown"], capture_output=True)
        time.sleep(0.2)


def close_when_hidden(client):
    """The drop-down only slides away, so the scores in it end themselves before the next load."""
    begin = time.time()

    def check():
        if time.time() - begin < 3:
            return
        flags = subprocess.run(["tmux", "display-message", "-p", "-c", client, "#{client_flags}"], capture_output=True, text=True)
        if flags.returncode == 0 and "focused" not in flags.stdout:
            os._exit(0)
    return check
