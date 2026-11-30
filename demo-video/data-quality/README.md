# Demo video: when the logs go quiet (data quality, Phase 7)

One narrated video, about 5 minutes, for the data quality weeks: an upstream logging change halves a VP's numbers, the checks alert the **HR Analytics team** within the hour, and when the VP asks Genie in Slack the answer **leads with the warning**. It's shared as a recording, so it ends on the point, not a question.

| File | What it is |
|---|---|
| [`../../docs/demo-script-data-quality.md`](../../docs/demo-script-data-quality.md) | The plan: audience, numbers, set-up in two recording sessions, the expected Slack answer, a 60-second spoken version, fixes |
| [`shot-list.md`](shot-list.md) | Every scene: picture, what to do on screen, narration, timing. Your recording script |
| [`scenes.json`](scenes.json) | The single source of truth for narration and actions. Edit lines here |
| [`narrate.py`](narrate.py) | Makes one MP3 and SRT per scene in `audio/` (not in Git), with the same voice and settings as the main kit: Eleven v4, demo-voice-remix1, numbers spelled out, acronyms phonetic |
| [`build_shot_list.py`](build_shot_list.py) | Rebuilds `shot-list.md`; timings are estimated until `narrate.py` has written `durations.json` |
| `durations.json` | Clip lengths the Remotion edit uses: word-count estimates until `narrate.py` replaces them with real ones |

## Make it

1. **Narration** (on your PC, where `ELEVENLABS_API_KEY` is set): `cd demo-video/data-quality`, `python narrate.py`, then `python build_shot_list.py` for real timings. Listen to each clip; to change a line, edit `scenes.json` and run `python narrate.py --only DQ-04 --force`.
2. **Screen scenes**, recorded by the main kit's recorder in your recording Chrome (`npm run chrome` in `../recorder` first). Add the `dq` block from `config.example.json` to your `config.json` (Genie space, Slack channel and DM URLs), then, in `../recorder`:
   - Session A (logs reloaded as of 3 Oct 07:00, alert fired): `node record.mjs --scene DQ-06,DQ-07`
   - Session B (full build through week 16): `node record.mjs --scene DQ-03,DQ-09,DQ-09b,DQ-10`

   DQ-09 is the VP question in Slack and DQ-09b the same question in the Genie UI: record both and keep whichever works best. The email crop for DQ-07 is by hand (body only, no To or From line).
3. **Graphics** are Remotion compositions in `../remotion/src/dq/` (title, Unity story card, agent diagram, the two counts, the two "half of the fix" cards, the automatic matrix, the end card). Preview them with `npm run studio` in `../remotion`. Lower thirds on DQ-03: **Ashley · HR Tech, People Ops**, then **Tema is fictional: 70,000 synthetic people**.
4. **Assemble**, in `../remotion`: `npm run assemble -- DQ DQ-Genie`. That writes `../renders/final/DQ.mp4` (Slack take) and `DQ-Genie.mp4` (Genie UI take) with the narration under each scene. A scene not recorded yet shows a placeholder, so you can check the edit first.

**On screen, always:** synthetic Tema data only, the demo Slack workspace and the *Gabriel Sharma (demo)* persona, the Genie right-hand pane closed, and no personal email or account details anywhere.
