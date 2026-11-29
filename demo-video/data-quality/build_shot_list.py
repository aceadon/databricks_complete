"""Rebuild shot-list.md from scenes.json (and durations.json once narrate.py has made the audio)."""
import json
import re
from pathlib import Path

HERE = Path(__file__).resolve().parent
data = json.loads((HERE / "scenes.json").read_text(encoding="utf-8"))
dpath = HERE / "durations.json"
dur = json.loads(dpath.read_text(encoding="utf-8")) if dpath.exists() else {}
measured = dur.get("_source", "").startswith("audio")


def plain(text):
    return re.sub(r"<[^>]+>|\*", "", text)


def length(scene):
    """Real clip length if narrated, else about 2.5 words a second plus pauses."""
    if scene["id"] in dur:
        return dur[scene["id"]]
    pauses = sum(float(x) for x in re.findall(r'<break time="([\d.]+)s"', scene["text"]))
    return round(len(plain(scene["text"]).split()) / 2.5 + pauses + 0.5, 1)


def mmss(t):
    return f"{int(t // 60)}:{int(t % 60):02}"


out = [
    "# Shot list: the data quality demo",
    "",
    "Generated from `scenes.json` by `build_shot_list.py`. Edit the JSON, not this file.",
    "Timings are " + ("measured from the audio." if measured else "estimated from the word count (run `narrate.py`, then this script again, for real timings)."),
    "",
    "**Recording:** keep this page on a second screen. For each `screen` scene, do the action slowly and silently (the narration "
    "is added later), pause two seconds before and after each click, and record each scene as its own clip named by its scene id. "
    "`graphic` scenes need no recording. Before every take, close the Genie right-hand pane and any account menus, and check that no "
    "personal email address or account name is visible: use the demo Slack workspace and the 'Gabriel Sharma (demo)' persona.",
    "",
]
for v in data["videos"]:
    total = sum(length(s) for s in v["scenes"])
    out += [f"## {v['id']}: {v['title']} ({v['length_target']}, narration {mmss(total)})", "", v["notes"], ""]
    out += ["| Scene | At | Length | Picture | What to do on screen | Narration |", "|---|---|---|---|---|---|"]
    t = 0.0
    for s in v["scenes"]:
        d = length(s)
        text = re.sub(r'<break time="([\d.]+)s" />', r"*(pause)*", s["text"]).replace("|", "\\|")
        pic = ("🎬 Screen" if s["visual"] == "screen" else "🎨 Graphic") + f": {s['graphic']}"
        out.append(f"| {s['id']} | {mmss(t)} | {d:.0f}s | {pic} | {s['action'].replace('|', '/')} | {text} |")
        t += d
    out.append("")
    if v.get("alternates"):
        out += ["### Alternate takes", "", "Record these as well and keep whichever works best; each one swaps in for the scene it names.", "",
                "| Scene | Replaces | Length | Picture | What to do on screen | Narration |", "|---|---|---|---|---|---|"]
        for s in v["alternates"]:
            text = re.sub(r'<break time="([\d.]+)s" />', r"*(pause)*", s["text"]).replace("|", "\\|")
            pic = ("🎬 Screen" if s["visual"] == "screen" else "🎨 Graphic") + f": {s['graphic']}"
            out.append(f"| {s['id']} | {s['replaces']} | {length(s):.0f}s | {pic} | {s['action'].replace('|', '/')} | {text} |")
        out.append("")
(HERE / "shot-list.md").write_text("\n".join(out), encoding="utf-8")
print("Wrote shot-list.md")
