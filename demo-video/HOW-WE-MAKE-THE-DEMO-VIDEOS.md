# How we make the demo videos, end to end

This is the full production pipeline behind the Tema demo videos (T1 the 30-second spiel, T2 the 2-minute proof, T3 the 5-minute walk-through, and DQ the data quality video). It covers every step from the idea to the finished MP4: what each program is, which of its features we use, why we picked it, and what you could use instead on a company stack.

The short version: **the video is code.** The script lives in one JSON file. A Python script turns each line into narration with an AI voice and measures how long it is. A Node script drives Databricks in Chrome and records the screen while logging every click. A React-based video framework (Remotion) draws the motion graphics and then stitches graphics, screen recordings and narration together, sized to the narration, into a finished 1080p MP4. Nothing is edited by hand on a timeline. To change a line, you edit the JSON and re-run two commands.

---

## Contents

1. [The pipeline at a glance](#1-the-pipeline-at-a-glance)
2. [Who does what](#2-who-does-what)
3. [The tools: what, why, and what to use instead](#3-the-tools-what-why-and-what-to-use-instead)
4. [Stage 0: the demo data and Databricks set-up](#4-stage-0-the-demo-data-and-databricks-set-up)
5. [Stage 1: concept and script](#5-stage-1-concept-and-script)
6. [Stage 2: scenes.json and the shot lists](#6-stage-2-scenesjson-and-the-shot-lists)
7. [Stage 3: narration with ElevenLabs](#7-stage-3-narration-with-elevenlabs)
8. [Stage 4: motion graphics with Remotion](#8-stage-4-motion-graphics-with-remotion)
9. [Stage 5: automated screen recording](#9-stage-5-automated-screen-recording)
10. [Stage 6: assembly into the finished video](#10-stage-6-assembly-into-the-finished-video)
11. [Stage 7: review and iteration](#11-stage-7-review-and-iteration)
12. [Privacy and content rules](#12-privacy-and-content-rules)
13. [Replicating it on a company stack](#13-replicating-it-on-a-company-stack)
14. [Run book: every command in order](#14-run-book-every-command-in-order)
15. [Lessons learned](#15-lessons-learned)
16. [File map](#16-file-map)

---

## 1. The pipeline at a glance

```mermaid
flowchart LR
    A[Concept<br/>Gap Selling script<br/>docs/demo-scripts-gap-selling.md] --> B[scenes.json<br/>one entry per scene:<br/>picture, action, narration]
    B --> C[build_shot_lists.py<br/>shot-lists.md]
    B --> D[generate_narration.py<br/>ElevenLabs API]
    D --> E[audio/*.mp3 + *.srt<br/>durations.json]
    B --> F[recorder/ Playwright<br/>drives Databricks in Chrome]
    F --> G[capture/&lt;scene&gt;/<br/>JPEG frames + capture.json timeline]
    E --> H[Remotion<br/>graphics + FullVideo composition]
    G --> H
    I[src/data.ts<br/>every on-screen number] --> H
    H --> J[npm run assemble<br/>renders/final/T2.mp4 ...]
    J --> K[Review: watch, note,<br/>edit scenes.json, re-run]
    K --> B
```

| Stage | Input | Program | Output |
|---|---|---|---|
| 0. Data | Generator scripts | Databricks (notebooks, SQL, Genie API) | Synthetic 70,000-person Tema data, metric views, Genie spaces, alerts |
| 1. Concept | Audience and the problem | Claude, Gap Selling framework | `docs/demo-scripts-gap-selling.md`, `docs/demo-script-data-quality.md` |
| 2. Scenes | The script | A JSON file + a small Python script | `narration/scenes.json`, `shot-lists.md` |
| 3. Narration | `scenes.json` | Python + ElevenLabs API | `audio/<scene>.mp3`, `audio/<scene>.srt`, `durations.json` |
| 4. Graphics | `durations.json`, `src/data.ts` | Remotion (React) | Title cards, number reveals, diagrams, end cards |
| 5. Screen | `config.json` (Databricks URLs) | Node + Playwright, driving your real Chrome | JPEG frames + a timeline of clicks, zooms and waits per scene |
| 6. Assembly | Everything above | Remotion (`npm run assemble`) | `renders/final/T1.mp4`, `T2.mp4`, `T3.mp4`, `DQ-Genie.mp4` |
| 7. Review | The MP4 | You, a Claude Doc with a notes column | Edits to `scenes.json` or `scenes.mjs`, then re-run |

Finished lengths: T1 about 30 to 40 seconds, T2 about 2 minutes, T3 about 5 minutes, DQ about 4.5 minutes.

---

## 2. Who does what

The work was split between Claude (working in a cloud session on the GitHub repo) and you (on your Windows PC), and that split was deliberate.

| Claude, in the cloud | You, on your PC |
|---|---|
| Writes the scripts, `scenes.json`, the shot lists | Reviews and edits the narration lines |
| Writes all the code: narration script, recorder, Remotion graphics and assembly | Holds the ElevenLabs API key and runs `generate_narration.py` / `narrate.py` |
| Fixes bugs from your screenshots and error messages, commits to a branch | Pulls the branch (`git pull`) into `C:\Users\Ashley\Videos\tema-demo` |
| Builds the Databricks objects as code (SQL, Genie API script) | Logs in to Databricks in the recording Chrome, runs `npm run record` |
| Renders graphics previews in the cloud for you to look at | Runs `npm run assemble`, watches the result, sends notes |

**Why this split.** Three things have to stay on your machine: the ElevenLabs key (it's tied to your account and your cloned voice), your Databricks login (Google sign-in won't work in a cloud browser), and the final renders (big files you want to keep). Your PC's security check also stops Claude from running downloaded code with your key, so you run the commands yourself. Everything else is code, which Claude can write, test (as far as it can without your login) and version in Git.

**A note on "Claude driving Chrome".** During recording, no AI is clicking around live. The browser is driven by a fixed Playwright script (`recorder/scenes.mjs`) that Claude wrote. That's what makes the recordings repeatable: the same scene records the same way every time, and you can redo one scene without touching the others.

---

## 3. The tools: what, why, and what to use instead

| Tool | What it is | What we use it for | Why we chose it | Company-stack alternatives |
|---|---|---|---|---|
| **Claude** (Claude Code in a project) | AI assistant that reads and writes the repo | Writing scripts, narration, all the code; debugging from your screenshots; keeping memory of your rules | One collaborator across script, code and data; works in Git so every change is reviewable | Your company's approved AI coding assistant (GitHub Copilot, an internal LLM), or write the code once and reuse it |
| **Gap Selling** (Keenan) | Sales framework: current state, future state, the gap | Story structure of every script | You asked for it; it forces the video to lead with the problem and its cost, not the product | Any problem-first framework (SCQA, Challenger) |
| **GitHub** | Git hosting | Versioning everything; branches and PRs between Claude and you | Every script, line of narration and graphic is reviewable and reversible | GitHub Enterprise, Azure DevOps, GitLab, Bitbucket |
| **ElevenLabs** | AI text-to-speech with voice cloning | Narration in your cloned voice *demo-voice-remix1*, model **Eleven v4**, with per-character timestamps | Most natural voice we tried; the `with-timestamps` endpoint gives exact clip lengths and word timings for captions and cue points | Azure AI Speech (neural and custom neural voices, word-boundary events), Amazon Polly (speech marks), Google Cloud Text-to-Speech (timepoints), OpenAI TTS, or record your own voice in Descript/Audacity |
| **Python 3.9+** (standard library only) | Scripting language | `generate_narration.py`, `narrate.py`, `build_shot_lists.py`, `create_genie_spaces.py` | No packages to install, so nothing for IT to approve beyond Python itself | PowerShell, or Python in a Databricks notebook |
| **Node.js + npm** | JavaScript runtime | Runs the recorder and Remotion | Both Playwright and Remotion are Node tools | Same; Playwright also exists for Python if Node isn't allowed |
| **Playwright** 1.64.1 | Browser automation library (Microsoft) | Drives Databricks in Chrome: navigation, clicks, pasting SQL, running queries, asking Genie, running notebook cells. Streams frames with Chrome's screencast | Repeatable takes, no mis-clicks, exact zooms; attaches to a real Chrome so your login works | Selenium, Puppeteer; or record by hand with Camtasia, FocuSee, Tella, Loom, OBS |
| **Google Chrome** with a separate recording profile | Browser | The window that gets recorded, started by `npm run chrome` with a debugging port | Google sign-in refuses automated browsers, so we start a normal Chrome and let Playwright attach | Microsoft Edge works the same way (also Chromium) |
| **Remotion** 4.0.290 | Framework for making videos with React code | All motion graphics; the drawn cursor, click ripples and zooms over recordings; final assembly and render to MP4 | Graphics are code, so every number comes from one data file and every graphic re-sizes itself to the narration; no hand editing | After Effects/Premiere, Camtasia, Descript, Clipchamp, PowerPoint "Export as video", Motion Canvas (open source), or ffmpeg/MoviePy for scripted assembly |
| **React + TypeScript** | UI library and typed JavaScript | Writing the Remotion graphics | Remotion is built on them | (part of Remotion) |
| **Inter** (via `@fontsource/inter`) | Open-source font | All on-screen text | Bundled from npm, so renders work offline and look the same on every machine | Your company's brand font |
| **ffmpeg** (bundled inside Remotion) | Video encoder | H.264 MP4 (CRF 18) for videos, ProRes 4444 with transparency for the lower third | Comes with Remotion; no separate install | HandBrake, Adobe Media Encoder |
| **Databricks** | The product being demoed | SQL Editor, metric views, Catalog Explorer, notebooks, Genie spaces (via the Genie API), SQL alerts, Slack notification destination, Genie in Slack | It's the subject of the demo | Same, in the company workspace |
| **Slack** (a free demo workspace) | Chat | `#hr-analytics-data-alerts` for alerts; DM with the Databricks Genie app for the VP's question | Shows the warning reaching people where they work | Microsoft Teams (Databricks alerts support a Teams destination); check what your company has approved for Genie |
| **Claude Docs** | Shared documents | The narration review doc with a "Your notes" column per scene | Easy to comment line by line; Claude reads the notes back and applies them | Google Docs, Confluence, SharePoint/Word |
| **Windows PowerShell** | Shell | Running everything on your PC | Your machine | Terminal on Mac; the commands are the same |

### Rejected options (and why)

- **Recording by hand with FocuSee or Tella, then editing in Descript.** This was the first plan and the README still describes it as a fallback. You chose automation instead, because every narration change would have meant re-recording and re-editing by hand. With the recorder, re-doing a scene is one command, and the edit re-fits itself.
- **An automated (Playwright-launched) Chrome.** Google sign-in blocks it, so the recorder attaches to a Chrome you started yourself instead.
- **Typing SQL character by character.** The Databricks editor's autocomplete joined lines ("headcountFROM ..."). We paste the query, then read it back with copy to check it landed exactly.
- **ElevenLabs Multilingual v2.** It sounded flatter; you preferred Eleven v4. It's still available with `--model eleven_multilingual_v2`.
- **Slack take of the Genie question (DQ-09).** In testing, the Slack Genie app answered 1,095 instead of 1,125, leaked a raw `:citation` token and showed your name. The final DQ video uses the Genie UI take (DQ-09b) and slides in a cropped screenshot of just the Slack reply.

---

## 4. Stage 0: the demo data and Databricks set-up

The videos only work if Databricks is in a known, rehearsed state. All of it is built from code in this repo, never by clicking.

1. **Synthetic data.** `hr_people_analytics/00_generate_hr_data.py` generates Tema, a fictional ad-tech company, at 70,000 people (your company's real size, so the numbers feel right). Seed 42, so the numbers are the same every rebuild. For the DQ video, `data_quality/00_generate_agent_logs.py` generates the Tema Assist logs with five planted problems.
2. **Reference build.** `reference/00_build_reference` builds gold tables, metric views, the HRBP access model and (for DQ) the quality checks. With the `tema_hr` prefix it produces the same object names the scenes query.
3. **Genie spaces.** `hr_people_analytics/genie/create_genie_spaces.py` uses the Genie API (with a personal access token in `DATABRICKS_TOKEN`) to create *Tema raw (baseline)* and *HR Tech Analytics Assistant*, ask both a test question, and write their URLs into `recorder/config.json`. The DQ video uses a third, *HR Assistant Insights*, set up from `genie/hr_assistant_insights.md`.
4. **Benchmark.** The Week 7 benchmark, run on the 70,000-person data (raw 9.5/20, semantic layer 17.5/20), supplies the numbers in T3-08 and the BenchmarkCard graphic.
5. **Alerts and Slack (DQ only).** A free demo Slack workspace with `#hr-analytics-data-alerts`, a second member named *Gabriel Sharma (demo)*, the Databricks Genie app, and a Databricks SQL alert pointed at that channel.
6. **Same-day rebuild.** HRBP scope uses today's date, so the access model is re-run on recording day. The DQ video needs two separate data states (logs replayed to 3 Oct 07:00 for the alert scenes, then the full build for the rest), so it's recorded in two sessions. Details: `docs/demo-script-data-quality.md`, "Before recording".

**Why this matters for replication:** a scripted demo needs a deterministic environment. If your company workspace data changes daily, the recorder's checks (see stage 5) will catch it, but you'll want a frozen, synthetic demo schema.

---

## 5. Stage 1: concept and script

**Framework.** Every script follows Keenan's *Gap Selling*: describe the current state (environment, problem, impact, root cause, emotion), then the future state, and let the distance between them carry the value. In practice that means:

- Lead with the problem, not the product. "Semantic layer" appears late, after the listener agrees there's a problem.
- Never sell to need: go from problem to **impact** (the $190M a year of regretted attrition, two days reconciling headcount).
- Show few features, each tied to a problem. T3 shows three proofs: numbers, AI, access.
- One root cause for every audience: *the migration moves tables, but the meaning of the numbers and the rules about who sees what don't move with them.*

**Tiers.** The same story at four lengths (`docs/demo-scripts-gap-selling.md`), each adding proof rather than starting over: 30 seconds, 2 minutes, 5 minutes, and a live 30-minute demo. The first three became videos. The data quality video has its own plan (`docs/demo-script-data-quality.md`) with its audience table, the story in numbers and the set-up steps.

**The anchor numbers.** Every number on screen and in narration comes from a real query on the synthetic data, for example Q2 2025 headcount 58,862 (metric view) against 175,524 (naive sum), and 421 logged against 1,125 routed requests in the DQ video. They live in two places that must agree: the narration in `scenes.json` and the graphics data in `remotion/src/data.ts`. The recorder also checks them on screen (stage 5).

**How it was written.** Claude drafted the scripts from the lab material and your notes; you edited the lines in a review doc; Claude applied the edits. Standing rules from your feedback are in [section 12](#12-privacy-and-content-rules).

---

## 6. Stage 2: scenes.json and the shot lists

`narration/scenes.json` (and `data-quality/scenes.json` for DQ) is the **single source of truth**. Each video is a list of scenes; each scene has:

```json
{
  "id": "T1-02",
  "visual": "graphic",
  "graphic": "Spiel30 (part 2: one table, two answers)",
  "action": "None.",
  "text": "And tables arrive without their meaning. Ask the same table for headcount at the end of Q2, and you get fifty-eight thousand, eight hundred sixty-two. <break time=\"0.3s\" /> Or one hundred seventy-five thousand, five hundred twenty-four. Depending on who writes the query."
}
```

- `visual` is `graphic` or `screen`. That decides whether the scene is drawn by Remotion or recorded.
- `action` is the human-readable description of what happens on screen (the recorder's code in `scenes.mjs` is the machine version).
- `text` is the narration, with two small markup conventions: `<break time="0.3s" />` for a pause and `*word*` for emphasis.

`build_shot_lists.py` turns this into `shot-lists.md`: one table per video with scene, start time, length, picture, on-screen action and narration. Timings are estimated from word count until the narration exists, then real. It's the document you'd hand to anyone recording by hand, and the quickest way to read the whole video.

**Why JSON and not a doc?** Because three programs read it: the narration script (text), the shot-list builder (everything) and the Remotion edit (scene order and which scenes are screen recordings). Change a line once and all three follow.

---

## 7. Stage 3: narration with ElevenLabs

**What ElevenLabs is.** A text-to-speech service with very natural voices and voice cloning. You made a cloned voice, *demo-voice-remix1* (voice ID `qZSejYSnvHeHshc7ymtE`), and we use model **Eleven v4** (`eleven_v4`).

**What the script does** (`narration/generate_narration.py`; `data-quality/narrate.py` is a self-contained copy with the same settings):

1. Reads `ELEVENLABS_API_KEY` from your environment. The key is never printed or written to disk.
2. For each scene, prepares the text so v4 reads it correctly:
   - **Spells out numbers** (`58,862` becomes "fifty-eight thousand, eight hundred sixty-two"; `2025` becomes "twenty twenty-five"), so v4 can't misread them.
   - **Writes acronyms phonetically** via a `PRONOUNCE` map: HR becomes "aitch-are", HRBP "aitch-are-bee-pee", VP "vee-pee", BI "bee-eye", KPIs "kay-pee-eyes". v4 read "HR" and even "H.R." as "H and R". SQL is written as "Sequel" directly in the text. The fallback, if a word still slips, is IPA in slashes. `scenes.json` stays readable; the mapping happens only in what's sent.
   - Converts `<break>` tags to v4's `[pause]` audio tag, and `*word*` to CAPITALS (v4 stresses capitalised words).
3. Calls `POST /v1/text-to-speech/{voice_id}/with-timestamps?output_format=mp3_44100_128` with voice settings stability 0.5, similarity boost 0.8, style 0, speaker boost on, speed 1.0.
4. Saves `audio/<scene>.mp3`, builds `audio/<scene>.srt` captions (up to seven words per line) from the per-character timestamps, and writes the real clip length (last character's end time + 0.25 s) into `durations.json`.
5. Skips clips that already exist unless you pass `--force`, so you only pay for lines you changed.

Useful flags: `--only T2-04 --force` (redo one line), `--only T1` (one video), `--list-voices`, `--voice-info` (which models your voice is tuned for), `--model eleven_multilingual_v2` (older model; it also gets the neighbouring lines as `previous_text`/`next_text` for consistent intonation).

**Why timestamps matter.** They're what make the rest automatic. `durations.json` sizes every graphic and screen scene to the narration, and the SRT word timings let a graphic animate on a spoken phrase (the $190M cost splits apart exactly when the narrator says "number can be"; the future-state column of GapSummary comes in on "the future state").

**Why one clip per scene** rather than one long narration: you can re-record one line without touching the others, and each clip is an anchor for its picture.

---

## 8. Stage 4: motion graphics with Remotion

**What Remotion is.** A framework where each video is a React component: you describe what's on screen at frame *n*, and Remotion renders every frame in a headless browser and encodes them with ffmpeg. Animations are functions of the frame number (`interpolate`, `spring`, `Easing`).

**What we built with it** (`demo-video/remotion/src/`):

| File | What's in it |
|---|---|
| `theme.ts` | The palette (dark navy background, coral `#FF5A3C` for "the problem", teal `#2EC4A6` for "the semantic layer", amber) and the Inter font |
| `ui.tsx` | Shared pieces: background, rise-in, count-up numbers, pills, the table icon |
| `data.ts` | **Every number shown on screen**: headcounts, $190M and its split by team, benchmark scores |
| `Graphics.tsx` | TitleCard, GapIntro, NumberReveal, CostCallout, SectionCard, QuestionCard, BenchmarkCard, AccessRule, GapSummary, FutureState, EndCard, LowerThird |
| `Spiel30.tsx` | The whole 30-second T1, fully animated in five parts |
| `dq/DQGraphics.tsx` | The DQ video's title, Unity story card, agent diagram, TwoCounts, the two "half of the fix" cards, the automatic matrix |
| `ScreenScene.tsx` | Plays a recorded scene with a drawn cursor, click ripples, smooth zooms and labels (stage 6) |
| `FullVideo.tsx`, `dq/DQVideo.tsx` | The edit: which graphic or recording goes with each scene |
| `Root.tsx` | Registers every composition at 1920×1080, 30 fps |

**How graphics fit the narration.** `Root.tsx` imports `durations.json` and sets each graphic's length to its scene's narration plus a hold. Re-generate a line, and the graphic re-sizes on the next render. Graphics that animate on a phrase look up that phrase's time in the scene's SRT file; if there's no SRT yet, they estimate from the position of the words in the text.

**Commands** (in `demo-video/remotion`):

- `npm install` once.
- `npm run studio` opens Remotion Studio, a live preview in the browser where you can scrub every graphic and the full videos. This is the fastest way to review a change.
- `npm run render:all` renders every graphic on its own into `renders/` (handy for previews or to hand to someone using another editor). The lower third renders as a transparent ProRes 4444 `.mov` so it can sit over any footage.

**Why code instead of After Effects.** Numbers can't drift between narration and graphics (both read from the repo), graphics re-time themselves, and Claude can write and fix them. The cost is that design changes go through code, not a timeline: fine for clean, typographic explainer graphics, less good for illustration-heavy work.

---

## 9. Stage 5: automated screen recording

Everything in `demo-video/recorder/`.

### How it connects to Databricks

1. `npm run chrome` (`chrome.mjs`) starts **your own Google Chrome** with a separate profile (`recorder/.chrome-profile`), a fixed window size, and a local debugging port (9222). It also turns off Chrome's background throttling, so pages keep painting while the window isn't in front.
2. You log in to Databricks in that window once; the profile remembers it.
3. `npm run record` (`record.mjs`) **attaches** Playwright to that Chrome over the Chrome DevTools Protocol (CDP), opens a new tab, and sets the page to 1536×864 at 125 % zoom, which produces exactly 1920×1080 frames with large, readable text.

Why attach instead of launching: Google sign-in detects and blocks browsers under automation. A Chrome you start yourself is a normal browser, so sign-in works. Chrome only allows a debugging port on a non-default profile, hence the separate profile.

### What happens in a scene

Each scene in `scenes.mjs` has three parts:

- `setup()` runs **before** recording: navigate, open the right query or notebook cell, close Genie's right-hand panel, scroll to the right place.
- `run()` is what the camera sees: click, paste SQL, run, wait for the result, zoom on the number.
- `cleanup()` always runs afterwards, even if `run()` failed. T3-11 really ends an HRBP assignment on camera, so its cleanup always puts it back and resets to HR admin.

The `Director` class (`director.mjs`) is the camera operator. While recording it:

- **Streams frames** with Chrome's screencast (`Page.startScreencast`, JPEG quality 92, up to 1920×1080) into `remotion/public/capture/<scene>/f000001.jpg ...`. This captures the page itself, not your desktop, so other windows, notifications and the taskbar never appear.
- **Logs a timeline** of everything it does, with timestamps: cursor moves (start, end, duration), clicks, typing on/off, key presses, zoom targets (`focus` on an element's box with a zoom level), `unfocus`, and on-screen labels (e.g. "Catalog Explorer: hr_assistant_metrics").
- **Marks segments** as `action` (real time), `wait` (a query running, Genie thinking: fast-forwarded later) or `cut` (a step you did by hand: shrunk to one frame).
- Saves it all as `capture.json` next to the frames.

### Making it robust

- **Several ways to find each thing.** `d.find([...])` tries a list of locators (Monaco editor, CodeMirror, a role-based textbox ...) because the Databricks UI changes.
- **Pop-ups.** `dismissDialogs()` closes tours, "what's new" and feature announcements that block clicks; `closeToasts()` closes toasts that sit over results.
- **SQL is pasted, then verified.** The query is pasted from the clipboard (typing lost line breaks), then read back with select-all and copy and compared. A stopped warehouse's "Start compute?" dialog is accepted automatically.
- **It checks the numbers.** `config.json`'s `expect` block (`58,?862`, `175,?524`) and per-scene checks (e.g. "Data warning" in Genie's answer, "permanently incomplete" from `data_caveat`) fail the scene if the expected number isn't on screen. A demo that shows the wrong number is worse than no demo.
- **Waiting for Genie properly.** It waits until there's no "Analyzing", "Skip to a faster answer" or stop button for three seconds, not just until the page is quiet.
- **A human fallback.** If it can't find something, it pauses and tells you in PowerShell what to do ("Run the notebook cell that contains ..."). You do it in Chrome and press Enter. That stretch is marked `cut`, so it doesn't appear in the video.
- **Failures don't stop the run.** A failed scene is listed at the end with a screenshot `failed-<scene>.png`, and you redo just that one: `node record.mjs --scene T3-06`.
- `npm run warmup` runs the queries once first (not recorded) so the warehouse is warm and results come back fast.

### Privacy, built in

- Genie's right-hand panel shows the space owner's email: `hideGeniePanel()` closes it before every Genie scene, in a `cut` segment.
- Before Genie and Slack scenes, the recorder looks for anything shaped like a personal email address (gmail, outlook, hotmail, yahoo, icloud) and **stops** until you've closed whatever shows it.
- In Slack, `tidySlack()` hides the sidebar (real names), notification and trial banners with CSS. This is display only: nothing in Slack changes. For the alert scene it also hides every other message, the date dividers and the composer, so the zoom shows only the newest alert.
- Anything that can't be automated safely is a manual crop: the email version of the alert (body only, no To or From line), and the Slack Genie reply image used in DQ-09b (just the reply, no question, no names).

---

## 10. Stage 6: assembly into the finished video

`npm run assemble` in `demo-video/remotion` (`assemble.mjs`):

1. Copies the narration (`audio/*.mp3`, `*.srt`, and `data-quality/audio/`) into Remotion's `public/` folder.
2. For each video asked for (default T1, T2, T3; or `-- DQ DQ-Genie`), renders the `FullVideo-<id>` composition to `renders/final/<id>.mp4` with H.264 at CRF 18.
3. **Never overwrites a finished render.** If the output exists, it's renamed with its time stamp first (e.g. `DQ-Genie_2026-11-29_1942.mp4`). `--name DQ-Genie_v3` saves a render under your own versioned name.

### What the edit does (`FullVideo.tsx`, `dq/DQVideo.tsx`)

- **A plan per scene.** A small table says what's on screen for each scene id, e.g. `'T3-02': [SectionCard-1 for 3.5 s, then the screen recording]`. Parts with a fixed length get it; the last part fills whatever time the narration needs.
- **Narration placement.** Each scene's MP3 starts at the scene's start, and each scene lasts its narration plus 0.5 s of breathing room. The composition's total length is calculated before rendering (`calculateMetadata`), so the video is exactly as long as the narration.
- **Fitting a recording to its narration** (`fitCapture` in `ScreenScene.tsx`). Action segments play in real time. Waits are sped up by one factor *k* chosen so the scene fits the narration, never faster than 10×, and no single wait lasts more than 3 seconds on screen. Cut segments get one frame. So a 40-second Genie "thinking" becomes a 2-second fast-forward, automatically.
- **Drawn cursor and camera.** The real mouse isn't in the screencast, so Remotion draws a cursor and replays the logged moves with easing, adds click ripples, fades the pointer out after a second of no movement, and eases the "camera" between zoom targets over 0.7 s. That's what gives the polished "Screen Studio" look.
- **Overlays.** The lower third ("Tema is fictional: 70,000 synthetic people", and in DQ "Ashley · HR Tech, People Ops") sits over the first screen scene. In DQ-Genie, a cropped screenshot of Genie's Slack reply (`public/slack/genie-reply.png`) slides in when the narrator says "the same agent answers in Slack", found from the SRT.
- **Alternate takes.** `FullVideo-DQ` uses the Slack take (DQ-09), `FullVideo-DQ-Genie` swaps in the Genie UI take (DQ-09b). Record both, keep the better one.
- **Placeholders.** A scene not recorded yet shows "Screen recording for T3-06 goes here", so you can review timing and graphics before recording anything.

---

## 11. Stage 7: review and iteration

The loop, in practice:

1. **Watch** the MP4 (once on a phone too: small SQL text is the usual problem).
2. **Note** what's wrong. For narration, the Claude Doc *Tema demo video scripts* had one table per video with a "Your notes" column next to every line. For picture problems, a screenshot or a timestamp in the thread is enough.
3. **Claude applies the change** in the repo: a line in `scenes.json`, a pronunciation in `PRONOUNCE`, a zoom or wait in `scenes.mjs`, a graphic in `Graphics.tsx`, then commits to the branch.
4. **You pull and re-run only what changed:**
   - narration: `python generate_narration.py --only T2-04 --force`
   - one recording: `node record.mjs --scene T3-07`
   - the video: `npm run assemble -- T3 --name T3_v4`
5. Repeat. Old renders stay, under versioned or time-stamped names.

Examples of what the loop fixed (from the Git history): v4 saying "H and R"; "lives" read as a noun until the line said "each one lives"; SQL lines fusing in the editor; the pointer covering the result; Genie's panel showing an email; the raw Genie agent getting headcount right after a rebuild, so T3-06 switched to trailing 12-month attrition; Genie's Slack answer cutting "the week of" at Saturday, fixed in the Genie instructions; a VP referred to as "he", changed to "they" everywhere.

Graphics previews can also be rendered in the cloud by Claude (the clips in project files `demo-video/graphics-preview/`) so you can review them without running anything.

---

## 12. Privacy and content rules

These came from your feedback and are applied to every video:

- **Synthetic data only.** Everything on screen is Tema. Never record a workspace with real employee data.
- **No personal account details on screen.** Close Genie's right-hand pane; no personal email, account name or "Triggered by" line (the Slack destination test message shows your email: never record it). Use the demo Slack workspace and the *Gabriel Sharma (demo)* persona.
- **Tableau, not Power BI**, in every script, lab and demo.
- **Your team is HR Tech, in People Ops**, never "People Analytics".
- **Gender-neutral.** Refer to VPs and other people as "they".
- **Shared, not live:** the videos end on the point, not on a question.
- **Never overwrite a finished render.** Keep v1, v2, v3.
- **The voice is a clone of a real person.** Keep the API key on your PC only, in `ELEVENLABS_API_KEY`.

---

## 13. Replicating it on a company stack

### Decide the level of automation

| Level | What you need | Effort | Best for |
|---|---|---|---|
| **A. Hand-made** | A screen recorder (Camtasia, Loom, FocuSee), TTS or your own voice, a video editor (Camtasia, Descript, Clipchamp), PowerPoint for graphics | Lowest set-up, highest effort per change | A one-off video |
| **B. Scripted narration and graphics, hand-recorded screen** | Level A, plus a TTS API and either Remotion or PowerPoint "Export as video" | Medium | Videos whose wording changes often |
| **C. Fully automated (what we built)** | Python, Node, Playwright, Remotion, a TTS API, a frozen demo dataset | Highest set-up (days), lowest effort per change (minutes) | A series of videos you'll keep updating |

You can mix levels per stage. The pieces are independent: the recorder only writes frames and a timeline; Remotion only needs MP3s and a `durations.json`; the narration script only needs text.

### Stage by stage, what to check with IT

| Stage | What we use | Questions for IT | Likely substitutes |
|---|---|---|---|
| Scripting and code | Claude | Which AI assistants are approved for code? | Copilot, an internal LLM; or reuse this repo's code as is |
| Narration | ElevenLabs API, voice clone | Is ElevenLabs an approved vendor? Is sending script text to it allowed? Is cloning an employee's voice allowed (consent, retention)? | **Azure AI Speech** is the most likely approved option in a Microsoft shop: neural voices, custom neural voice, SSML for pauses, emphasis and pronunciation (`<phoneme>`, lexicons), and word-boundary events that give the same timings as our SRTs. Amazon Polly (speech marks) and Google Cloud TTS (timepoints) also give timings. Or record your own voice |
| Screen recording | Playwright attaching to Chrome over CDP | Can you install Node and npm packages? Does the managed Chrome or Edge policy allow remote debugging (`RemoteDebuggingAllowed`)? Does company SSO allow a second browser profile? | Edge instead of Chrome (same code); Python Playwright if Node isn't allowed; hand recording with Camtasia or FocuSee |
| Graphics and assembly | Remotion | **Licence:** Remotion is free for individuals and companies of up to three people; a larger company needs a paid company licence (check remotion.dev/license). Can you install Node? | Buy the Remotion licence; or Motion Canvas (open source) for graphics; ffmpeg or MoviePy for scripted assembly; PowerPoint with timings exported to video; Camtasia or Descript on a timeline |
| Databricks | Personal workspace, Genie API, alerts, Genie in Slack | Can you create Genie spaces, SQL alerts and notification destinations in your catalog? Is a personal access token allowed, or must you use OAuth? Is Genie approved in Slack or Teams? | Build Genie spaces by hand (Week 7) if the API isn't allowed; email or Teams alert destinations instead of Slack |
| Review | Claude Docs | | Google Docs, Confluence, SharePoint |
| Storage | GitHub, local `renders/` | Where may videos live (SharePoint, Stream, Drive)? | Same pattern: keep versioned names |

### Changes the code would need

- **Catalog and schema names.** The T2/T3 SQL in `recorder/scenes.mjs` names `workspace.tema_hr_semantic.*` directly. In a company catalog, change those (the DQ scenes already read `catalog` and `prefix` from `config.json`).
- **Login.** Company SSO may behave differently in a separate Chrome profile. Log in once in the `npm run chrome` window, the same as now.
- **Locators.** The recorder finds Databricks elements by role and text; a different Databricks release or UI language may need a fix-up round. The `manual` fallback keeps you moving meanwhile.
- **Privacy checks.** The email check looks for personal email domains. Add your company domain to the pattern in `hideGeniePanel()` and `noEmailOnScreen()` so a work email can't slip into a frame.
- **TTS swap.** Only `generate_narration.py` talks to ElevenLabs. A replacement must produce, per scene, an MP3, an SRT and a length in `durations.json`. Nothing downstream changes.
- **Branding.** Colours in `theme.ts`, font via `@fontsource` or a local font file, logos in `public/`.

### A minimum version to try first

1. Write the script as `scenes.json` (or a table with the same columns).
2. Generate narration per scene with whatever TTS is approved; note each clip's length.
3. Record each screen scene by hand, silently, following the shot list (1920×1080, browser zoom 125 %, light theme, bookmarks bar hidden, notifications off).
4. Make the title and number cards in PowerPoint with your brand template, exported as video or images.
5. Assemble in Camtasia, Descript or Clipchamp: picture on the video track, its MP3 under it, trim each picture to its audio, 0.3 to 0.5 s between scenes.

That gets you 80 % of the look. Automate the stage that costs you the most re-work.

---

## 14. Run book: every command in order

On Windows PowerShell, from your clone (`C:\Users\Ashley\Videos\tema-demo`). One-time steps are marked.

```powershell
# --- Get the latest kit ---
git pull

# --- Databricks (once per rebuild) ---
#   run 00_generate_hr_data.py and reference/00_build_reference in Databricks
#   then, for the Genie spaces (needs DATABRICKS_TOKEN):
python hr_people_analytics\genie\create_genie_spaces.py

# --- Narration (needs ELEVENLABS_API_KEY) ---
cd demo-video\narration
python generate_narration.py                 # new clips only
python generate_narration.py --only T2-04 --force
python build_shot_lists.py                   # refresh shot-lists.md with real timings
#   DQ video: cd ..\data-quality ; python narrate.py ; python build_shot_list.py

# --- Recorder ---
cd ..\recorder
npm install                                  # once
copy config.example.json config.json         # once, then paste your URLs
npm run chrome                               # log in to Databricks in that window (once per profile)
npm run warmup
npm run record                               # all T2/T3 screen scenes
node record.mjs --scene T3-06                # redo one
node record.mjs --scene DQ-03,DQ-09b,DQ-10   # DQ scenes (two data states: see the DQ README)

# --- Graphics and the finished videos ---
cd ..\remotion
npm install                                  # once
npm run studio                               # preview everything
npm run assemble                             # T1, T2, T3 -> ..\renders\final\
npm run assemble -- DQ-Genie --name DQ-Genie_v4
```

---

## 15. Lessons learned

- **Make the narration the clock.** Generate audio first, measure it, and size everything else to it. Re-timing a hand-edited timeline after every script change is where the hours go.
- **Keep one source of truth per thing.** Words in `scenes.json`, numbers in `data.ts`, screen actions in `scenes.mjs`. Duplicates drift.
- **Record the page, not the desktop.** Chrome's screencast can't capture notifications, other windows or your taskbar.
- **Log actions, draw the polish later.** Recording a clean page plus a timeline means cursor, zooms and speed-ups can be changed without re-recording.
- **Fast-forward waits, cut manual steps.** Viewers see a query run in two seconds; nobody sees you fixing something by hand.
- **Make the recorder fail loudly.** Check the expected number is on screen. A beautiful video with a wrong number is worse than a failed scene.
- **Write for the voice, not the eye.** Spell out numbers, write acronyms phonetically, and listen to every clip once. Each model has its own quirks.
- **AI answers change.** Genie's answers moved after rebuilds and instruction changes. Re-run the questions right before recording, and keep an alternate take.
- **Privacy is a step, not a hope.** Automate what you can (close panels, hide sidebars, stop on an email) and crop the rest by hand.
- **Keep every render.** Versioned names cost disk space, not regret.

---

## 16. File map

All paths are in this repo (`aceadon/databricks_complete`).

| Path | What it is |
|---|---|
| `docs/demo-scripts-gap-selling.md` | The Gap Selling scripts: 30 s, 2 min, 5 min, 30 min |
| `docs/demo-script-data-quality.md` | The DQ video plan: audience, numbers, set-up, recording sessions |
| `demo-video/README.md` | The kit's quick start |
| `demo-video/shot-lists.md` | T1 to T3 shot lists (generated) |
| `demo-video/narration/scenes.json` | T1 to T3 scenes and narration (source of truth) |
| `demo-video/narration/generate_narration.py` | ElevenLabs narration, captions and durations |
| `demo-video/narration/build_shot_lists.py` | Builds `shot-lists.md` |
| `demo-video/narration/durations.json` | Real clip lengths |
| `demo-video/data-quality/` | The DQ video's `scenes.json`, `narrate.py`, `build_shot_list.py`, `shot-list.md`, `durations.json` |
| `demo-video/recorder/chrome.mjs` | Starts the recording Chrome with a debugging port |
| `demo-video/recorder/record.mjs` | Attaches to Chrome and records the scenes |
| `demo-video/recorder/director.mjs` | Screencast frames, action timeline, waits and cuts |
| `demo-video/recorder/scenes.mjs` | What happens on screen in each scene |
| `demo-video/recorder/config.example.json` | Databricks and Slack URLs, keys, expected numbers |
| `demo-video/remotion/src/` | Graphics, theme, numbers, the edit (`FullVideo.tsx`, `dq/DQVideo.tsx`) and `ScreenScene.tsx` |
| `demo-video/remotion/assemble.mjs` | Renders the finished videos, keeps old renders |
| `demo-video/remotion/render-all.mjs` | Renders each graphic on its own |
| `hr_people_analytics/genie/create_genie_spaces.py` | Creates and tests the Genie spaces through the API |
| `audio/`, `renders/`, `remotion/public/capture/` | Generated narration, renders and recordings (not in Git) |
