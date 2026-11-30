// The finished data quality video: graphics + screen recordings + narration, following
// demo-video/data-quality/scenes.json. Two takes of the VP scene: FullVideo-DQ uses DQ-09 (Slack),
// FullVideo-DQ-Genie swaps in DQ-09b (the Genie UI). Keep whichever works best.
import React from 'react';
import {AbsoluteFill, Audio, CalculateMetadataFunction, Img, Sequence, interpolate, spring, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import scenesJson from '../../../data-quality/scenes.json';
import durationsJson from '../../../data-quality/durations.json';
import {C} from '../theme';
import {Capture, ScreenScene, fitCapture} from '../ScreenScene';
import {EndCard, LowerThird} from '../Graphics';
import {AgentDiagram, AutomaticMatrix, DQTitleCard, HalfCard, StoryCard, TwoCounts} from './DQGraphics';

const FPS = 30;
const GAP = 0.5; // seconds of breathing room after each line
const D = durationsJson as unknown as Record<string, number>;
const sec = (id: string) => D[id] ?? 6;

export const DQ_GRAPHICS = {
  'DQ-Title': () => <DQTitleCard />,
  'DQ-Story': () => <StoryCard />,
  'DQ-Agent': () => <AgentDiagram />,
  'DQ-TwoCounts': () => <TwoCounts />,
  'DQ-Half1': () => <HalfCard n={1} title="Know within the hour" who="The HR Analytics team" />,
  'DQ-Half2': () => <HalfCard n={2} title="Warn the person asking" who="VPs, HRBPs, anyone asking an agent" />,
  'DQ-Automatic': () => <AutomaticMatrix />,
  'DQ-End': () => (
    <EndCard
      ask="Tell people before they decide"
      sub="A release log from engineering, a short contract, an alert destination for HR Analytics, and one status table everyone can read."
    />
  ),
};
type G = keyof typeof DQ_GRAPHICS;
type Part = {g: G; sec?: number; hold?: number} | {screen: true};

const PLAN: Record<string, Part[]> = {
  'DQ-01': [{g: 'DQ-Title', sec: 4}, {g: 'DQ-Story'}],
  'DQ-02': [{g: 'DQ-Agent'}],
  'DQ-03': [{screen: true}],
  'DQ-04': [{g: 'DQ-TwoCounts'}],
  'DQ-05': [{g: 'DQ-Half1'}],
  'DQ-06': [{screen: true}],
  'DQ-07': [{screen: true}],
  'DQ-08': [{g: 'DQ-Half2'}],
  'DQ-09': [{screen: true}],
  'DQ-09b': [{screen: true}],
  'DQ-10': [{screen: true}],
  'DQ-11': [{g: 'DQ-Automatic'}],
  'DQ-12': [{g: 'DQ-End', hold: 3}], // hold the end card three seconds after the narration
};

type Block = {from: number; len: number; part: Part; sceneId: string; cap?: Capture | null; k?: number; slackAt?: number};

// The Genie UI take ends on "The same agent answers in Slack": from that phrase, Genie's reply in Slack slides in
// over the recording. Put a screenshot of just the reply (no question, no names) at remotion/public/slack/genie-reply.png.
const SLACK_REPLY = 'slack/genie-reply.png';
const SLACK_CUE = /same agent answers/i;

/** Frame (from the start of the scene) where `re` is spoken: from the clip's captions, else a guess from the text. */
const cueFrame = async (sceneId: string, re: RegExp, text: string): Promise<number> => {
  try {
    const r = await fetch(staticFile(`audio/${sceneId}.srt`));
    if (r.ok) {
      const first = re.source.split(' ')[0];
      for (const b of (await r.text()).split(/\r?\n\r?\n/)) {
        const m = b.match(/(\d+):(\d+):(\d+),(\d+) -->/);
        if (m && new RegExp(first, 'i').test(b)) return Math.max(0, Math.round((+m[1] * 3600 + +m[2] * 60 + +m[3] + +m[4] / 1000) * FPS) - 6);
      }
    }
  } catch {}
  const plain = text.replace(/<[^>]+>/g, '');
  const i = plain.search(re);
  return Math.round((i < 0 ? 0.85 : i / plain.length) * sec(sceneId) * FPS);
};
type Props = {take: 'slack' | 'genie'; blocks: Block[]; audio: {id: string; from: number}[]};

const exists = async (path: string) => {
  try {
    return (await fetch(staticFile(path), {method: 'HEAD'})).ok;
  } catch {
    return false;
  }
};

type Scene = {id: string; text: string; replaces?: string};
export const dqScenes = (take: Props['take']): Scene[] => {
  const v = scenesJson.videos.find((x) => x.id === 'DQ')!;
  const alts = ((v as {alternates?: Scene[]}).alternates ?? []) as Scene[];
  if (take === 'slack') return v.scenes;
  return v.scenes.map((s) => alts.find((a) => a.replaces === s.id) ?? s);
};

export const calcDQVideo: CalculateMetadataFunction<Props> = async ({props}) => {
  const blocks: Block[] = [];
  const audio: Props['audio'] = [];
  let from = 0;
  for (const s of dqScenes(props.take)) {
    const parts = PLAN[s.id] ?? [{g: 'DQ-Title'}];
    const fixed = parts.reduce((a, p) => a + ('sec' in p && p.sec ? p.sec : 0), 0);
    const hold = parts.reduce((a, p) => a + ('hold' in p && p.hold ? p.hold : 0), 0);
    let fill = Math.max(sec(s.id) + GAP + hold - fixed, 2);
    let cap: Capture | null = null;
    let k = 1;
    if (parts.some((p) => 'screen' in p)) {
      try {
        const r = await fetch(staticFile(`capture/${s.id}/capture.json`));
        if (r.ok) cap = await r.json();
      } catch {}
      if (cap) {
        const fit = fitCapture(cap, fill);
        k = fit.k;
        fill = Math.max(fill, fit.length + 0.3);
      }
    }
    if (await exists(`audio/${s.id}.mp3`)) audio.push({id: s.id, from});
    let slackAt: number | undefined;
    if (SLACK_CUE.test(s.text) && (await exists(SLACK_REPLY))) {
      slackAt = await cueFrame(s.id, SLACK_CUE, s.text);
      fill = Math.max(fill, slackAt / FPS + 5); // at least 5 s of the Slack reply
    }
    for (const part of parts) {
      const len = Math.ceil(('sec' in part && part.sec ? part.sec : fill) * FPS);
      blocks.push({from, len, part, sceneId: s.id, cap, k, slackAt: 'screen' in part ? slackAt : undefined});
      from += len;
    }
  }
  return {durationInFrames: from, props: {...props, blocks, audio}};
};

const Fade: React.FC<{len: number; children: React.ReactNode}> = ({len, children}) => {
  const f = useCurrentFrame();
  const o = interpolate(f, [0, 8, len - 8, len], [0, 1, 1, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
  return <AbsoluteFill style={{opacity: o, background: C.bg}}>{children}</AbsoluteFill>;
};

export const DQVideo: React.FC<Props> = ({blocks, audio}) => (
  <AbsoluteFill style={{background: C.bg}}>
    {blocks.map((b, i) => {
      const Gr = 'g' in b.part ? DQ_GRAPHICS[b.part.g] : null;
      return (
        <Sequence key={i} from={b.from} durationInFrames={b.len}>
          <Fade len={b.len}>{Gr ? <Gr /> : <ScreenScene cap={b.cap ?? null} k={b.k ?? 1} sceneId={b.sceneId} />}</Fade>
          {b.slackAt !== undefined && (
            <Sequence from={b.slackAt} durationInFrames={Math.max(b.len - b.slackAt, 1)}>
              <SlackReply />
            </Sequence>
          )}
          {b.sceneId === 'DQ-03' && (
            <>
              <Sequence from={15} durationInFrames={5 * FPS}>
                <LowerThird title="Ashley" sub="HR Tech, People Ops" />
              </Sequence>
              <Sequence from={15 + 5 * FPS} durationInFrames={5 * FPS}>
                <LowerThird title="Tema is fictional" sub="70,000 synthetic people" />
              </Sequence>
            </>
          )}
        </Sequence>
      );
    })}
    {audio.map((a) => (
      <Sequence key={a.id} from={a.from}>
        <Audio src={staticFile(`audio/${a.id}.mp3`)} />
      </Sequence>
    ))}
  </AbsoluteFill>
);

/** Genie's reply in Slack, cropped to the reply, sliding in over the Genie UI recording. */
const SlackReply: React.FC = () => {
  const f = useCurrentFrame();
  const {fps, durationInFrames} = useVideoConfig();
  const p = spring({frame: f, fps, config: {damping: 200}});
  const out = interpolate(f, [durationInFrames - 8, durationInFrames], [1, 0], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
  return (
    <AbsoluteFill style={{background: `rgba(13,27,38,${0.55 * p})`, opacity: out, alignItems: 'center', justifyContent: 'center'}}>
      <div style={{transform: `translateY(${(1 - p) * 80}px) scale(${0.96 + 0.04 * p})`, opacity: p, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 22}}>
        <div style={{fontFamily: 'Inter, sans-serif', fontSize: 30, fontWeight: 700, color: '#F4F7FA', letterSpacing: 3, textTransform: 'uppercase'}}>The same answer, in Slack</div>
        <Img src={staticFile(SLACK_REPLY)} style={{maxWidth: 1500, maxHeight: 820, borderRadius: 16, boxShadow: '0 20px 60px rgba(0,0,0,0.5)', background: 'white', padding: 24}} />
      </div>
    </AbsoluteFill>
  );
};
