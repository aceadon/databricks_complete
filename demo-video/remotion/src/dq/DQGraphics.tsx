// Graphics for the data quality video (demo-video/data-quality/scenes.json). Numbers: Tema, 70,000 people, full replay.
import React from 'react';
import {AbsoluteFill, interpolate, useCurrentFrame, useVideoConfig} from 'remotion';
import {C} from '../theme';
import {Bg, CountUp, Footer, Kicker, Pill, Rise, SceneOut, TableIcon, useIn} from '../ui';

const pad: React.CSSProperties = {padding: '110px 140px', display: 'flex', flexDirection: 'column'};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

/** Frame at `share` of the way through the composition, so builds land with the narration whatever its length. */
const useAt = () => {
  const {durationInFrames} = useVideoConfig();
  return (share: number) => Math.round(durationInFrames * share);
};

export const DQ = {
  vp: 'Gabriel Sharma',
  vpOrg: 'VP, Trust & Safety Operations · 1,610 people',
  weeks: ['7 Sep', '14 Sep', '21 Sep', '28 Sep', '5 Oct', '12 Oct'],
  telemetry: [1035, 1106, 1093, 987, 421, 1123],
  routed: [1035, 1106, 1093, 1059, 1125, 1123],
  septAvg: '1,073',
};

export const DQTitleCard: React.FC = () => {
  const bar = useIn(14);
  return (
    <Bg>
      <SceneOut>
        <AbsoluteFill style={{...pad, justifyContent: 'center'}}>
          <Rise>
            <Kicker color={C.good}>Data quality for AI agents</Kicker>
          </Rise>
          <Rise delay={6}>
            <div style={{fontSize: 120, fontWeight: 800, lineHeight: 1.05, marginTop: 24}}>When the logs go quiet</div>
          </Rise>
          <div style={{height: 8, width: 360 * bar, background: C.accent, borderRadius: 4, marginTop: 40}} />
          <Rise delay={18}>
            <div style={{fontSize: 40, color: C.muted, marginTop: 36, maxWidth: 1300}}>
              How the person asking gets warned, in the same answer
            </div>
          </Rise>
        </AbsoluteFill>
        <Footer />
      </SceneOut>
    </Bg>
  );
};

export const StoryCard: React.FC = () => {
  const at = useAt();
  const steps = [
    {k: 'Bad data in', d: 'from one large customer, plus a fault in its own platform'},
    {k: 'A tool degraded', d: 'its ad targeting got worse, quietly'},
  ];
  return (
    <Bg>
      <SceneOut>
        <AbsoluteFill style={pad}>
          <Rise>
            <Kicker>A real example · 2022</Kicker>
          </Rise>
          <Rise delay={6}>
            <div style={{fontSize: 84, fontWeight: 800, marginTop: 14}}>Unity Software</div>
          </Rise>
          <div style={{display: 'flex', gap: 36, marginTop: 64, alignItems: 'stretch'}}>
            {steps.map((s, i) => (
              <Rise key={s.k} delay={18 + i * 16} style={{flex: 1}}>
                <div style={{background: C.panel, borderRadius: 24, padding: 44, borderTop: `8px solid ${C.line}`, height: 300}}>
                  <div style={{fontSize: 52, fontWeight: 700}}>{s.k}</div>
                  <div style={{fontSize: 32, color: C.muted, marginTop: 18, lineHeight: 1.35}}>{s.d}</div>
                </div>
              </Rise>
            ))}
            <Rise delay={50} style={{flex: 1}}>
              <div style={{background: C.panel, borderRadius: 24, padding: 44, borderTop: `8px solid ${C.accent}`, height: 300}}>
                <div style={{fontSize: 30, color: C.muted, fontWeight: 600}}>Cost, by its own estimate</div>
                <div style={{fontSize: 120, fontWeight: 800, color: C.accent, lineHeight: 1.1, marginTop: 10}}>
                  ~$<CountUp to={110} start={56} dur={30} />M
                </div>
                <div style={{fontSize: 30, color: C.muted}}>of revenue</div>
              </div>
            </Rise>
          </div>
          <Rise delay={at(0.62)}>
            <div style={{fontSize: 46, fontWeight: 700, marginTop: 64, maxWidth: 1600, lineHeight: 1.25}}>
              Check it on the way in. <span style={{color: C.good}}>Tell the people using it when it's wrong.</span>
            </div>
          </Rise>
        </AbsoluteFill>
        <div style={{position: 'absolute', bottom: 48, left: 140, fontSize: 22, color: C.muted}}>
          Source: Unity Software, Q1 2022 results (May 2022)
        </div>
      </SceneOut>
    </Bg>
  );
};

// ---------------- the agent and its logs ----------------
const Node: React.FC<{x: number; y: number; w: number; h: number; title: string; sub?: string; color?: string; dim?: boolean; p: number}> = ({
  x, y, w, h, title, sub, color = C.line, dim, p,
}) => (
  <div
    style={{
      position: 'absolute', left: x, top: y, width: w, height: h, opacity: p * (dim ? 0.4 : 1),
      transform: `translateY(${(1 - p) * 20}px)`, background: C.panel, borderRadius: 20, border: `3px solid ${color}`,
      display: 'flex', flexDirection: 'column', justifyContent: 'center', padding: '0 28px',
    }}
  >
    <div style={{fontSize: 34, fontWeight: 700}}>{title}</div>
    {sub && <div style={{fontSize: 24, color: C.muted, marginTop: 6, lineHeight: 1.3}}>{sub}</div>}
  </div>
);

const Arrow: React.FC<{x1: number; y1: number; x2: number; y2: number; p: number; color?: string; dashed?: boolean}> = ({
  x1, y1, x2, y2, p, color = C.muted, dashed,
}) => {
  const len = Math.hypot(x2 - x1, y2 - y1);
  const ang = (Math.atan2(y2 - y1, x2 - x1) * 180) / Math.PI;
  return (
    <svg style={{position: 'absolute', left: 0, top: 0, overflow: 'visible'}} width={1920} height={1080}>
      <g transform={`translate(${x1} ${y1}) rotate(${ang})`} opacity={p > 0 ? 1 : 0}>
        <line x1={0} y1={0} x2={(len - 14) * p} y2={0} stroke={color} strokeWidth={4} strokeDasharray={dashed ? '12 10' : undefined} />
        {p > 0.95 && <path d={`M ${len - 16} -10 L ${len} 0 L ${len - 16} 10 Z`} fill={color} />}
      </g>
    </svg>
  );
};

export const AgentDiagram: React.FC = () => {
  const frame = useCurrentFrame();
  const at = useAt();
  const s = (start: number, dur = 18) => interpolate(frame, [start, start + dur], [0, 1], clamp);
  const t0 = 10, t1 = at(0.18), t2 = at(0.36), t3 = at(0.52), t4 = at(0.66), t5 = at(0.8);
  return (
    <Bg>
      <SceneOut>
        <AbsoluteFill style={{padding: '90px 120px'}}>
          <Rise>
            <Kicker>Tema Assist: one agent for the whole company</Kicker>
          </Rise>
        </AbsoluteFill>
        <Node x={120} y={250} w={330} h={150} title="An employee" sub={'"How much leave do I have left?"'} p={s(t0)} />
        <Arrow x1={450} y1={325} x2={560} y2={325} p={s(t1, 14)} />
        <Node x={560} y={240} w={360} h={170} title="Orchestrator" sub="Tema Assist's front door: logs every request it routes" p={s(t1)} />
        <Arrow x1={920} y1={325} x2={1040} y2={325} p={s(t2, 14)} />
        <Node x={1040} y={240} w={330} h={170} title="HR subagent" sub="Pay, leave, benefits" color={C.good} p={s(t2)} />
        <Node x={1430} y={210} w={330} h={90} title="IT subagent" dim p={s(t2 + 6)} />
        <Node x={1430} y={330} w={330} h={90} title="Finance subagent" dim p={s(t2 + 10)} />
        {/* logs down into Databricks */}
        <Arrow x1={740} y1={410} x2={740} y2={590} p={s(t3, 14)} />
        <Arrow x1={1205} y1={410} x2={1205} y2={590} p={s(t3, 14)} />
        <Node x={560} y={590} w={810} h={140} title="Their logs, in Databricks" sub="tema_agent_raw: orchestrator requests and HR subagent events" p={s(t3)} />
        <Arrow x1={1370} y1={660} x2={1430} y2={660} p={s(t4, 14)} />
        <Node x={1430} y={570} w={420} h={180} title="Usage by VP org" sub="joined to HR's org chart, so leaders see who uses it" color={C.good} p={s(t4)} />
        <div style={{position: 'absolute', left: 560, top: 775, width: 810, opacity: s(t4), fontSize: 26, color: C.muted, textAlign: 'center'}}>
          Engineering owns the agent and its logs
        </div>
        <div style={{position: 'absolute', left: 1430, top: 775, width: 420, opacity: s(t4), fontSize: 26, color: C.muted, textAlign: 'center'}}>
          HR joins them
        </div>
        <div style={{position: 'absolute', left: 120, bottom: 110, opacity: s(t5), transform: `translateY(${(1 - s(t5)) * 20}px)`}}>
          <Pill color={C.accent}>Nobody in HR is told when engineering changes how the logs are written</Pill>
        </div>
      </SceneOut>
    </Bg>
  );
};

// ---------------- the two counts ----------------
export const TwoCounts: React.FC = () => {
  const frame = useCurrentFrame();
  const at = useAt();
  const plot = {x: 220, y: 300, w: 1480, h: 520};
  const max = 1300;
  const n = DQ.weeks.length;
  const slot = plot.w / n;
  const barW = 120;
  const yOf = (v: number) => plot.y + plot.h - (v / max) * plot.h;
  const bars = interpolate(frame, [10, 40], [0, 1], clamp);
  const drop = interpolate(frame, [40, 60], [0, 1], clamp);
  const release = interpolate(frame, [at(0.12), at(0.12) + 15], [0, 1], clamp);
  const routed = interpolate(frame, [at(0.4), at(0.4) + 30], [0, 1], clamp);
  const valid = interpolate(frame, [at(0.74), at(0.74) + 15], [0, 1], clamp);
  // Friday 2 Oct 16:00 is 4.67 days into the week that starts Monday 28 Sep.
  const relX = plot.x + slot * 3 + slot * (4.67 / 7);
  const pts = DQ.routed.map((v, i) => [plot.x + slot * i + slot / 2, yOf(v)] as const);
  const visible = Math.max(1, Math.ceil(routed * n));
  return (
    <Bg>
      <SceneOut>
        <AbsoluteFill style={{padding: '80px 140px'}}>
          <Kicker>{DQ.vp}'s org · HR assistant requests a week</Kicker>
          <div style={{display: 'flex', gap: 40, marginTop: 22, fontSize: 28, color: C.text}}>
            <span><span style={{display: 'inline-block', width: 22, height: 22, borderRadius: 4, background: C.accent, marginRight: 10, verticalAlign: -3}} />HR subagent's own logs (telemetry)</span>
            <span style={{opacity: routed > 0 ? 1 : 0.25}}>
              <span style={{display: 'inline-block', width: 18, height: 18, borderRadius: 9, background: C.good, marginRight: 10, verticalAlign: -2}} />
              Orchestrator: requests it routed to HR
            </span>
          </div>
        </AbsoluteFill>
        <svg width={1920} height={1080} style={{position: 'absolute', left: 0, top: 0}}>
          {[0, 500, 1000].map((v) => (
            <g key={v}>
              <line x1={plot.x} x2={plot.x + plot.w} y1={yOf(v)} y2={yOf(v)} stroke={C.line} strokeWidth={v === 0 ? 2 : 1} />
              <text x={plot.x - 20} y={yOf(v) + 9} fill={C.muted} fontSize={26} textAnchor="end">{v.toLocaleString('en-US')}</text>
            </g>
          ))}
          {DQ.telemetry.map((v, i) => {
            const x = plot.x + slot * i + (slot - barW) / 2;
            const shown = i === 4 ? v + (DQ.telemetry[3] - v) * (1 - drop) : v;
            const h = (shown / max) * plot.h * bars;
            return (
              <g key={i}>
                <path
                  d={`M ${x} ${yOf(0)} V ${yOf(0) - h + 4} Q ${x} ${yOf(0) - h} ${x + 4} ${yOf(0) - h} H ${x + barW - 4} Q ${x + barW} ${yOf(0) - h} ${x + barW} ${yOf(0) - h + 4} V ${yOf(0)} Z`}
                  fill={C.accent}
                  opacity={i === 4 ? 1 : 0.55}
                />
                <text x={x + barW / 2} y={yOf(0) + 44} fill={C.muted} fontSize={26} textAnchor="middle">{DQ.weeks[i]}</text>
              </g>
            );
          })}
          {/* the 421 label */}
          <g opacity={drop}>
            <text x={plot.x + slot * 4 + slot / 2} y={yOf(421) - 70} fill={C.muted} fontSize={28} fontWeight={600} textAnchor="middle">"down 60%"</text>
            <text x={plot.x + slot * 4 + slot / 2} y={yOf(421) - 22} fill={C.text} fontSize={46} fontWeight={800} textAnchor="middle">421</text>
          </g>
          {/* the release */}
          <g opacity={release}>
            <line x1={relX} x2={relX} y1={plot.y - 20} y2={yOf(0)} stroke={C.amber} strokeWidth={3} strokeDasharray="10 8" />
            <text x={relX - 14} y={plot.y - 34} fill={C.amber} fontSize={26} fontWeight={600} textAnchor="end">HR subagent 2.14.0 · Fri 2 Oct 16:00</text>
          </g>
          {/* the orchestrator's count */}
          <g opacity={routed > 0 ? 1 : 0}>
            <polyline points={pts.slice(0, visible).map((p) => p.join(',')).join(' ')} fill="none" stroke={C.good} strokeWidth={3} />
            {pts.slice(0, visible).map(([x, y], i) => (
              <circle key={i} cx={x} cy={y} r={i === 4 ? 12 : 8} fill={C.good} stroke={C.bg} strokeWidth={3} />
            ))}
            {visible >= 5 && (
              <text x={pts[4][0]} y={pts[4][1] - 30} fill={C.text} fontSize={46} fontWeight={800} textAnchor="middle">1,125</text>
            )}
          </g>
        </svg>
        <div style={{position: 'absolute', left: 140, right: 140, bottom: 70, display: 'flex', justifyContent: 'space-between', alignItems: 'center'}}>
          <div style={{fontSize: 30, color: C.muted, opacity: routed}}>September: about {DQ.septAvg} a week routed to HR. Usage was steady.</div>
          <div style={{opacity: valid}}>
            <Pill color={C.amber}>Every row that arrived was valid</Pill>
          </div>
        </div>
      </SceneOut>
    </Bg>
  );
};

/** "1 of 2" and "2 of 2": the two halves of the fix. */
export const HalfCard: React.FC<{n: 1 | 2; title: string; who: string}> = ({n, title, who}) => {
  const p = useIn(0);
  return (
    <Bg>
      <SceneOut>
        <AbsoluteFill style={{...pad, justifyContent: 'center'}}>
          <div style={{fontSize: 340, fontWeight: 800, color: C.good, opacity: 0.9 * p, lineHeight: 0.9, transform: `translateX(${(1 - p) * -60}px)`}}>
            {n}
          </div>
          <Rise delay={8}>
            <Kicker>Half {n} of the fix</Kicker>
          </Rise>
          <Rise delay={12}>
            <div style={{fontSize: 92, fontWeight: 800, marginTop: 12}}>{title}</div>
          </Rise>
          <Rise delay={20}>
            <div style={{fontSize: 36, color: C.muted, marginTop: 20}}>{who}</div>
          </Rise>
        </AbsoluteFill>
      </SceneOut>
    </Bg>
  );
};

export const AutomaticMatrix: React.FC = () => {
  const at = useAt();
  const auto = [
    'Health checks, every hour',
    'An incident, with the likely cause',
    'Slack and email alert to HR Analytics',
    'The warning in the agent\'s answer',
    'The data_health tag',
    'The "permanently incomplete" message',
  ];
  const people = ['Fix the logging exporter', 'A short post-incident review', 'Change the rules: announce logging releases, check them in staging, no Friday releases'];
  const col = (title: string, color: string, items: string[], start: number, gap: number) => (
    <div style={{flex: 1, background: C.panel, borderRadius: 24, padding: '40px 44px', borderTop: `8px solid ${color}`}}>
      <Rise delay={start}>
        <div style={{fontSize: 44, fontWeight: 800, color}}>{title}</div>
      </Rise>
      {items.map((it, i) => (
        <Rise key={it} delay={start + 8 + i * gap}>
          <div style={{display: 'flex', gap: 18, alignItems: 'flex-start', fontSize: 32, marginTop: 24, lineHeight: 1.3}}>
            <span style={{color, fontWeight: 800}}>{color === C.good ? '✓' : '●'}</span>
            <span>{it}</span>
          </div>
        </Rise>
      ))}
    </div>
  );
  return (
    <Bg>
      <SceneOut>
        <AbsoluteFill style={pad}>
          <Rise>
            <Kicker>Before the VP was protected, the data team did:</Kicker>
          </Rise>
          <Rise delay={at(0.14)}>
            <div style={{fontSize: 92, fontWeight: 800, marginTop: 10}}>Nothing.</div>
          </Rise>
          <div style={{display: 'flex', gap: 40, marginTop: 44}}>
            {col('Automatic', C.good, auto, at(0.2), 7)}
            {col('Still a person', C.muted, people, at(0.55), 10)}
          </div>
        </AbsoluteFill>
      </SceneOut>
    </Bg>
  );
};

export {TableIcon};
