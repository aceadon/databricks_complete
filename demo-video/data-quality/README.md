# Demo video: when the logs go quiet (data quality, Phase 7)

One narrated video, about 5 minutes, for the data quality weeks: an upstream logging change halves a VP's numbers, the checks alert the **HR Analytics team** within the hour, and when the VP asks Genie in Slack the answer **leads with the warning**. It's shared as a recording, so it ends on the point, not a question.

| File | What it is |
|---|---|
| [`../../docs/demo-script-data-quality.md`](../../docs/demo-script-data-quality.md) | The plan: audience, numbers, set-up in two recording sessions, the expected Slack answer, a 60-second spoken version, fixes |
| [`shot-list.md`](shot-list.md) | Every scene: picture, what to do on screen, narration, timing. Your recording script |
| [`scenes.json`](scenes.json) | The single source of truth for narration and actions. Edit lines here |
| [`narrate.py`](narrate.py) | Makes one MP3 and SRT per scene in `audio/` (not in Git), with the same voice and settings as the main kit: Eleven v4, demo-voice-remix1, numbers spelled out, acronyms phonetic |
| [`build_shot_list.py`](build_shot_list.py) | Rebuilds `shot-list.md`; timings are estimated until `narrate.py` has written `durations.json` |

## Make it

1. **Narration** (on your PC, where `ELEVENLABS_API_KEY` is set): `cd demo-video/data-quality`, `python narrate.py`, then `python build_shot_list.py` for real timings. Listen to each clip; to change a line, edit `scenes.json` and run `python narrate.py --only DQ-04 --force`.
2. **Screen scenes** (DQ-03, 06, 07, 09, 10, plus DQ-09b, the same VP question in the Genie UI; keep whichever take of 09 works best): follow `shot-list.md` and the two sessions in the demo script. Record silently, one clip per scene, named by scene id.
3. **Graphics** (DQ-01, 02, 04, 05, 08, 11, 12): the main kit's Remotion components cover the title, section and end cards and the lower third (`TitleCard`, `SectionCard`, `EndCard`, `LowerThird` in `../remotion/src/Graphics.tsx`). The story card, agent diagram, two-counts chart and automatic matrix are new: build them in Remotion the same way, or as simple slides, from the descriptions in `scenes.json`. Lower third on DQ-03: **Ashley · HR Tech, People Ops**, then **Tema is fictional: 70,000 synthetic people**.
4. **Assemble** in Descript (or `../remotion` if you add the compositions): picture per scene, its MP3 under it, captions from the SRTs. Export 1080p.

**On screen, always:** synthetic Tema data only, the demo Slack workspace and the *Gabriel Sharma (demo)* persona, the Genie right-hand pane closed, and no personal email or account details anywhere.
