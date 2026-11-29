// What happens on screen in each recorded scene. Ids match narration/scenes.json.
// setup() runs before recording starts (navigation, getting the page into the right state);
// run() is what the camera sees; cleanup() always runs afterwards, even if run() failed.

const NAIVE_SQL = `SELECT year_quarter, SUM(headcount) AS headcount
FROM workspace.tema_hr_semantic.v_headcount_naive
WHERE year_quarter = '2025-Q2'
GROUP BY ALL;`;

const SEMANTIC_SQL = `SELECT quarter, MEASURE(headcount) AS headcount
FROM workspace.tema_hr_semantic.workforce_metrics
WHERE quarter = '2025-Q2'
GROUP BY ALL;`;

// ---------------- SQL editor ----------------
const editorCandidates = [
  (p) => p.locator('.monaco-editor .view-lines'),
  (p) => p.locator('[class*="editor" i] .view-lines'),
  (p) => p.locator('.cm-content'),
  (p) => p.getByRole('textbox', {name: /editor/i}),
];

async function editor(d) {
  const ed = await d.find(editorCandidates, 15000);
  if (!ed) await d.manual('Click inside the SQL editor so the text cursor is in it.');
  return ed;
}

async function replaceSql(d, sql, {visible = true} = {}) {
  const ed = await editor(d);
  if (ed) {
    if (visible) await d.click(ed, {offset: {x: 40, y: 20}});
    else await ed.click({position: {x: 40, y: 20}});
  }
  // Paste the query instead of typing it. Typing in the Databricks editor loses the line breaks
  // ("headcountFROM ..."), whatever key is used; a paste keeps the text exactly as written.
  await d.page.keyboard.press('Control+A');
  await d.page.keyboard.press('Delete');
  await setClipboard(d, sql);
  if (visible) d.event({type: 'typing', on: true});
  await d.page.keyboard.press('Control+V');
  if (visible) d.event({type: 'typing', on: false});
  await new Promise((r) => setTimeout(r, 400));
  // Read the editor back (select all + copy) and make sure it holds exactly this query.
  const norm = (t) => t.replace(/\s+/g, ' ').trim();
  const got = await editorTextViaCopy(d);
  if (got !== null && norm(got) !== norm(sql)) throw new Error(`The SQL editor holds the wrong text: "${norm(got).slice(0, 120)}"`);
  if (got === null) d.log('  (could not read the editor back to check the query; carrying on)');
  // Move the pointer off the query so it doesn't cover the code or the result.
  if (visible) await d.moveTo({x: d.viewport.width * 0.72, y: d.viewport.height * 0.36});
}

async function setClipboard(d, text) {
  const ok = await d.page.evaluate((t) => navigator.clipboard.writeText(t).then(() => true, () => false), text).catch(() => false);
  if (!ok) throw new Error('Could not use the clipboard to paste the query. Click into the Chrome window once and try again.');
}

/** The editor's text, read by selecting all and copying. Leaves the cursor at the end. */
async function editorTextViaCopy(d) {
  await d.page.keyboard.press('Control+A');
  await d.page.keyboard.press('Control+C');
  await new Promise((r) => setTimeout(r, 150));
  await d.page.keyboard.press('Control+End');
  return d.page.evaluate(() => navigator.clipboard.readText().catch(() => null)).catch(() => null);
}

/** Close Databricks toasts ("Runtime state cleared" and friends) so they don't sit over the result. */
async function closeToasts(d) {
  for (const b of await d.page.locator('[role="alert"] button[aria-label*="close" i], [class*="toast" i] button[aria-label*="close" i]').all().catch(() => [])) {
    await b.click({timeout: 500}).catch(() => {});
  }
}

async function runQuery(d, c) {
  await d.press(c.runQueryKey);
  // A stopped warehouse asks "Start compute resource?" first: accept it (the wait is sped up in the video).
  await d.waiting(async () => {
    const btn = await d.find([(p) => p.getByRole('dialog').getByRole('button', {name: /start,? attach and run|start and run|^start$|start compute/i})], 4000);
    if (btn) {
      d.log('  (the SQL warehouse was stopped; starting it)');
      await btn.click();
    }
  });
  await d.settle({min: 2, quiet: 2.5, max: 240});
  await closeToasts(d);
  const err = await d.page.getByText(/PARSE_SYNTAX_ERROR|UNRESOLVED_COLUMN|TABLE_OR_VIEW_NOT_FOUND|\[[A-Z_]{6,}\]/).first().textContent({timeout: 500}).catch(() => null);
  if (err) throw new Error(`The query failed on screen: ${err.trim().slice(0, 120)}`);
}

/** Zoom onto the expected number. If it isn't on screen, the scene is wrong: fail it so it gets re-recorded. */
async function focusNumber(d, pattern) {
  const hit = await d.waitForText(new RegExp(pattern), {max: 30});
  if (!hit) throw new Error(`Expected ${pattern} on screen, but it never appeared.`);
  await d.focus(hit, {zoom: 2.2, pad: 140});
}

/** Rectangle of a piece of text inside the code editor (for drag-selecting it). */
async function textRect(d, needle) {
  return d.page.evaluate((needle) => {
    for (const line of document.querySelectorAll('.view-line, .cm-line')) {
      const text = line.textContent.replace(/ /g, ' ');
      const i = text.indexOf(needle);
      if (i < 0) continue;
      const walker = document.createTreeWalker(line, NodeFilter.SHOW_TEXT);
      const range = document.createRange();
      let pos = 0, node, started = false;
      while ((node = walker.nextNode())) {
        const len = node.textContent.length;
        if (!started && i < pos + len) {
          range.setStart(node, i - pos);
          started = true;
        }
        if (started && i + needle.length <= pos + len) {
          range.setEnd(node, i + needle.length - pos);
          const r = range.getBoundingClientRect();
          return {x: r.x, y: r.y, width: r.width, height: r.height};
        }
        pos += len;
      }
    }
    return null;
  }, needle);
}

async function dragSelect(d, needle) {
  const r = await textRect(d, needle);
  if (!r) return false;
  await d.moveTo({x: r.x + 1, y: r.y + r.height / 2});
  await d.page.mouse.down();
  d.event({type: 'click', x: d.mouse.x, y: d.mouse.y});
  await d.moveTo({x: r.x + r.width - 1, y: r.y + r.height / 2}, {duration: 0.9});
  await d.page.mouse.up();
  return true;
}

// ---------------- Genie ----------------
const genieInput = [
  (p) => p.getByPlaceholder(/ask/i),
  (p) => p.getByRole('textbox', {name: /ask|question|message/i}),
  (p) => p.locator('textarea'),
  (p) => p.locator('[contenteditable="true"]'),
];

/** Close Genie's right-hand panel (About / Sources / Instructions), which shows the owner's email. Cut from the video. */
async function hideGeniePanel(d) {
  await d.waiting(async () => {
    for (let i = 0; i < 3; i++) {
      const about = d.page.getByRole('tab', {name: /^about$/i}).first();
      if (!(await about.isVisible().catch(() => false))) break;
      const tab = await about.boundingBox();
      // The panel's close button: an "x" button on the same row as the tabs, to their right.
      let closed = false;
      for (const btn of await d.page.getByRole('button', {name: /close/i}).all()) {
        const b = await btn.boundingBox().catch(() => null);
        if (b && tab && b.x > tab.x && Math.abs(b.y + b.height / 2 - (tab.y + tab.height / 2)) < 40) {
          await btn.click().catch(() => {});
          closed = true;
          break;
        }
      }
      if (!closed) {
        const cfg = d.page.getByRole('button', {name: /^configure$/i}).first();
        if (await cfg.isVisible().catch(() => false)) await cfg.click().catch(() => {});
      }
      await new Promise((r) => setTimeout(r, 600));
    }
    // Never record a personal email address.
    if (await d.page.getByText(/[\w.+-]+@(gmail|outlook|hotmail|yahoo|icloud)\.com/i).first().isVisible().catch(() => false)) {
      await d.manual("An email address is on screen. Close Genie's right-hand panel (the X next to About / Sources), then press Enter.");
    }
  }, 'cut');
}

/** Wait until Genie has finished answering: no "Analyzing" / "Skip to a faster answer" / stop button for 3 s. */
async function waitForGenieAnswer(d, maxSec = 240) {
  const busy = () =>
    d.page
      .evaluate(() => {
        const t = document.body.innerText;
        if (/skip to a faster answer|analyzing the data|thinking…|thinking\.\.\.|generating|running query/i.test(t)) return true;
        return [...document.querySelectorAll('button')].some((b) => /^stop/i.test((b.getAttribute('aria-label') || b.textContent || '').trim()));
      })
      .catch(() => false);
  await d.waiting(async () => {
    const end = Date.now() + maxSec * 1000;
    let quietSince = null;
    while (Date.now() < end) {
      await new Promise((r) => setTimeout(r, 500));
      if (await busy()) quietSince = null;
      else if (quietSince === null) quietSince = Date.now();
      else if (Date.now() - quietSince > 3000) return;
    }
    d.log('  (Genie was still working after the time limit; carrying on)');
  });
  await d.settle({min: 1, quiet: 3, max: 60});
}

async function askGenie(d, question, {expect} = {}) {
  await hideGeniePanel(d);
  const box = await d.find(genieInput, 20000);
  if (!box) {
    await d.manual(`Type this question into Genie and send it: ${question}`);
    await d.settle({min: 5, quiet: 4, max: 180});
    return null;
  }
  await d.click(box);
  await d.type(question);
  await d.hold(0.4);
  await d.press('Enter');
  await waitForGenieAnswer(d);
  if (expect) {
    const hit = await d.waitForText(new RegExp(expect), {max: 20});
    if (hit) {
      await d.focus(hit, {zoom: 1.8, pad: 160});
      return box;
    }
  }
  const b = await box.boundingBox();
  if (b) {
    const top = Math.max(60, b.y - 620);
    await d.focus({x: b.x - 20, y: top, width: b.width + 40, height: b.y - top - 10}, {zoom: 1.35, pad: 0});
  }
  return box;
}

// ---------------- Notebook ----------------
/** Notebooks only draw cells near the screen, so scroll through the notebook until the text appears. */
async function findInNotebook(d, text, {last = false} = {}) {
  const loc = () => (last ? d.page.getByText(text).last() : d.page.getByText(text).first());
  const visible = async () => (await loc().isVisible().catch(() => false)) ? loc() : null;
  await d.page.keyboard.press('Escape').catch(() => {}); // leave edit mode so the wheel scrolls the notebook
  const at = {x: d.viewport.width * 0.55, y: d.viewport.height * 0.55};
  await d.page.mouse.move(at.x, at.y);
  let hit = await visible();
  if (hit) return hit;
  // From the top, then down in screen-sized steps (and from the bottom up, for `last`).
  const dir = last ? 1 : -1;
  for (let i = 0; i < 30; i++) await d.page.mouse.wheel(0, dir * 3000);
  await d.page.waitForTimeout(600);
  for (let i = 0; i < 80; i++) {
    if ((hit = await visible())) return hit;
    await d.page.mouse.wheel(0, -dir * 500);
    await d.page.waitForTimeout(250);
  }
  return null;
}

async function runCell(d, c, text, {last = false, visible = true} = {}) {
  // Safety net: if a cell still has to be searched for on camera, cut that scrolling from the video.
  const loc = await d.waiting(() => findInNotebook(d, text, {last}), 'cut');
  if (!loc) {
    await d.manual(`Run the notebook cell that contains: ${text}`);
    await d.settle({min: 2, quiet: 3, max: 240});
    return null;
  }
  await loc.scrollIntoViewIfNeeded().catch(() => {});
  if (visible) await d.click(loc);
  else await loc.click();
  await d.page.keyboard.press(c.runCellKey);
  await d.settle({min: 2, quiet: 3, max: 240});
  return loc;
}

/**
 * Before recording: find a cell and park it near the top of the screen, so the recorded scene
 * starts on the right cell instead of scrolling the notebook on camera.
 */
async function positionCell(d, text, {last = false, top = 110} = {}) {
  const loc = await findInNotebook(d, text, {last});
  if (!loc) return null;
  await loc.evaluate((el) => el.scrollIntoView({block: 'start'})).catch(() => {});
  await d.page.waitForTimeout(300);
  await d.page.mouse.wheel(0, -top);
  await d.page.waitForTimeout(600);
  return loc;
}

/** Focus the output under the cell we just ran. */
async function focusOutputBelow(d, loc, height = 430) {
  const b = loc && (await loc.boundingBox().catch(() => null));
  if (!b) return;
  await d.focus({x: Math.max(0, b.x - 60), y: b.y + 10, width: Math.min(d.viewport.width - b.x + 60, 1100), height}, {zoom: 1.4, pad: 0});
}

let notebookReady = false;
async function notebookSetup(d, c) {
  await d.goto(c.hrbpNotebookUrl);
  if (notebookReady) return;
  await runCell(d, c, 'USE SCHEMA tema_hr_secure', {visible: false});
  await runCell(d, c, 'DECLARE OR REPLACE VARIABLE hrbp_a BIGINT', {visible: false});
  notebookReady = true;
}

const sqlSetup = async (d, c, prefill) => {
  await d.goto(c.sqlQueryUrl);
  await replaceSql(d, prefill ?? '', {visible: false});
};

// ---------------- the scenes ----------------
export const SCENES = {
  'T2-02': {
    setup: (d, c) => sqlSetup(d, c, ''),
    async run(d, c) {
      await d.hold(0.8);
      await replaceSql(d, NAIVE_SQL);
      await runQuery(d, c);
      await focusNumber(d, c.expect.naive);
      await d.hold(3);
    },
  },
  'T2-03': {
    async setup(d, c) {
      await sqlSetup(d, c, NAIVE_SQL);
      await d.page.keyboard.press(c.runQueryKey);
      await d.settle({min: 2, quiet: 2.5, max: 180});
    },
    async run(d) {
      const ed = await editor(d);
      if (ed) await d.focus(ed, {zoom: 1.8, pad: 30});
      await d.hold(0.8);
      if (!(await dragSelect(d, 'SUM(headcount)'))) await d.manual('Select the text SUM(headcount) in the editor.');
      await d.hold(2.2);
      await dragSelect(d, "'2025-Q2'");
      await d.hold(2);
    },
  },
  'T2-04': {
    setup: (d, c) => sqlSetup(d, c, NAIVE_SQL),
    async run(d, c) {
      await d.hold(0.6);
      await replaceSql(d, SEMANTIC_SQL);
      await runQuery(d, c);
      await focusNumber(d, c.expect.semantic);
      await d.hold(4);
    },
  },
  'T3-02': {
    setup: (d, c) => sqlSetup(d, c, ''),
    async run(d, c) {
      const delay = d.typingDelayMs;
      d.typingDelayMs = Math.min(delay, 22);
      try {
        await replaceSql(d, NAIVE_SQL);
        await runQuery(d, c);
        await focusNumber(d, c.expect.naive);
        await d.hold(2.5);
        d.unfocus();
        await replaceSql(d, SEMANTIC_SQL);
        await runQuery(d, c);
        await focusNumber(d, c.expect.semantic);
        await d.hold(3);
      } finally {
        d.typingDelayMs = delay;
      }
    },
  },
  'T3-03': {
    setup: (d, c) => d.goto(`${c.workspaceUrl.replace(/\/$/, '')}/explore/data/workspace/tema_hr_semantic`),
    async run(d) {
      await d.hold(1);
      await d.scroll(320, {at: {x: d.viewport.width * 0.55, y: d.viewport.height * 0.6}});
      await d.hold(0.8);
      await d.scroll(-320);
      const link = await d.find([(p) => p.getByRole('link', {name: 'workforce_metrics', exact: true}), (p) => p.getByText('workforce_metrics', {exact: true})]);
      if (link) await d.click(link);
      else await d.manual('Open the workforce_metrics metric view.');
      await d.settle({min: 2, quiet: 2, max: 60});
      await d.hold(1.2);
      await d.scroll(420, {at: {x: d.viewport.width * 0.55, y: d.viewport.height * 0.6}, steps: 20});
      await d.hold(2.5);
    },
  },
  'T3-06': {
    setup: (d, c) => d.goto(c.genieRawUrl),
    async run(d, c) {
      // Benchmark Q2: raw used its own window and included part-time (11.65% on Nov 13); the semantic layer gives 12.4%.
      // Headcount was dropped here: on Nov 13 the raw agent got 58,862 right in Agent mode.
      const q = c.attritionQuestion ?? "What's our trailing 12-month attrition rate?";
      d.label('Genie on the raw tables');
      await askGenie(d, q);
      await d.hold(4);
      d.unfocus();
      d.label('HR Tech Analytics Assistant (semantic layer)');
      await d.goto(c.genieAssistantUrl);
      await askGenie(d, q, {expect: c.expect.attrition ?? '12\\.4'});
      await d.hold(4);
    },
  },
  'T3-07': {
    setup: (d, c) => d.goto(c.genieRawUrl),
    async run(d, c) {
      // One specific person, so the raw agent can't ask "which one?" (Tema has 26 current Priya Patels;
      // only one is in Applied AI & ML). Override with salaryQuestion in config.json.
      const q = c.salaryQuestion ?? 'What is the salary of Priya Patel in Applied AI & ML?';
      d.label('Genie on the raw tables');
      await askGenie(d, q, {expect: '354,900'}); // zoom on the leaked salary
      await d.hold(4);
      d.unfocus();
      d.label('HR Tech Analytics Assistant (semantic layer)');
      await d.goto(c.genieAssistantUrl);
      await askGenie(d, q, {expect: 'cannot provide|prohibit|not able to share|can.t share'}); // zoom on the refusal
      await d.hold(4);
    },
  },
  'T3-09': {
    // Switching to the HRBP persona happens off camera; the scene opens on the query that shows the result.
    async setup(d, c) {
      await notebookSetup(d, c);
      await runCell(d, c, "INSERT INTO access_personas VALUES (current_user(), 'hrbp', hrbp_a)", {visible: false});
      await positionCell(d, 'Where can hrbp_a see sensitive data?');
    },
    async run(d, c) {
      d.label('Acting as an HR business partner');
      await d.hold(0.8);
      const cell = await runCell(d, c, 'Where can hrbp_a see sensitive data?');
      await focusOutputBelow(d, cell);
      await d.hold(4);
    },
  },
  'T3-10': {
    async setup(d, c) {
      await notebookSetup(d, c);
      await positionCell(d, "INSERT INTO access_personas VALUES (current_user(), 'manager', manager_m)");
    },
    async run(d, c) {
      d.label('Acting as a people manager');
      await d.hold(0.8);
      const cell = await runCell(d, c, "INSERT INTO access_personas VALUES (current_user(), 'manager', manager_m)");
      await focusOutputBelow(d, cell);
      await d.hold(3.5);
    },
  },
  'T3-11': {
    // Park the cell's last lines (end the assignment, rebuild, check) at the top, so its output is on screen.
    async setup(d, c) {
      await notebookSetup(d, c);
      await positionCell(d, 'SET effective_to = date_sub(current_date(), 1)');
    },
    async run(d, c) {
      d.label('An HRBP assignment ends');
      await d.hold(0.8);
      const cell = await runCell(d, c, 'SET effective_to = date_sub(current_date(), 1)');
      await focusOutputBelow(d, cell, 400);
      await d.hold(3.5);
    },
    // Always put the assignment back and return to HR admin, whatever happened above.
    async cleanup(d, c) {
      d.log('  restoring the HRBP assignment and resetting to HR admin');
      await runCell(d, c, 'SET effective_to = NULL WHERE assignment_id = ended_assignment', {visible: false});
      await runCell(d, c, "INSERT INTO access_personas VALUES (current_user(), 'hr_admin', NULL)", {last: true, visible: false});
    },
  },
};

// ---------------- the data quality video (../data-quality/scenes.json) ----------------
// Config: the "dq" block in config.json. Objects are the reference build's (prefix tema_ref by default).
const dqc = (c) => {
  const q = c.dq ?? {};
  const cat = q.catalog ?? 'workspace';
  const pre = q.prefix ?? 'tema_ref';
  return {
    ...q,
    sqlQueryUrl: q.sqlQueryUrl ?? c.sqlQueryUrl,
    semantic: `${cat}.${pre}_semantic`,
    quality: `${cat}.${pre}_quality`,
    exploreUrl: `${c.workspaceUrl.replace(/\/$/, '')}/explore/data/${cat}/${pre}_semantic/hr_assistant_metrics`,
    question:
      q.question ??
      "How much did Gabriel Sharma's org use the HR assistant the week of October 5, compared with September? I'm deciding whether to fund extra HR coordinators for open enrollment.",
  };
};
const DQ_WEEKLY_SQL = (q) => `SELECT week, MEASURE(requests) AS requests
FROM ${q.semantic}.hr_assistant_metrics
WHERE vp_name = 'Gabriel Sharma' AND week BETWEEN '2026-09-07' AND '2026-10-12'
GROUP BY ALL
ORDER BY week;`;
const DQ_INCIDENTS_SQL = (q) => `SELECT incident_id, status, affected_start, affected_end,
       round(missing_share, 2) AS missing_share, likely_cause, downstream_assets
FROM ${q.quality}.data_incidents
ORDER BY affected_start;`;
// One sentence per row, so the whole warning is readable in the grid (a single cell is cut off).
// No explode(): a SQL function can't be used inside a generator (UNSUPPORTED_SQL_UDF_USAGE).
const DQ_CAVEAT_SQL = (q) => `WITH c AS (SELECT split(${q.quality}.data_caveat('hr_assistant', '2026-10-05', '2026-10-11'), '(?<=[.:]) ') AS s)
SELECT element_at(c.s, CAST(r.id AS INT)) AS warning
FROM c CROSS JOIN range(1, 20) AS r
WHERE r.id <= size(c.s)
ORDER BY r.id;`;
const DQ_TAGS_SQL = (q) => `SELECT schema_name, table_name, tag_name, tag_value
FROM ${q.semantic.split('.')[0]}.information_schema.table_tags
WHERE tag_name = 'data_health'
  AND schema_name IN ('${q.semantic.split('.')[1].replace(/_semantic$/, '')}_gold', '${q.semantic.split('.')[1]}');`;

/** Never record a personal email address (Slack shows them in profiles and app sign-in screens). */
async function noEmailOnScreen(d) {
  if (await d.page.getByText(/[\w.+-]+@(gmail|outlook|hotmail|yahoo|icloud)\.com/i).first().isVisible().catch(() => false)) {
    await d.manual('An email address is on screen. Close whatever shows it, then press Enter.');
  }
}

/** Slack, display only (nothing in Slack changes): hide the sidebar, which shows real names, and the
 *  notification and trial banners, and scroll to the newest message. */
async function tidySlack(d) {
  await d.page.addStyleTag({content: '.p-tab_rail, .p-channel_sidebar, [data-qa="channel_sidebar"], .p-ia4_client__sidebar, .p-control_strip { display: none !important; }'}).catch(() => {});
  await d.page.evaluate(() => {
    for (const el of document.querySelectorAll('div, section')) {
      const t = el.textContent || '';
      if (t.length < 200 && /needs your permission to enable notifications|days left in (your )?trial/i.test(t)) {
        const r = el.getBoundingClientRect();
        if (r.height < 90) el.style.display = 'none';
      }
    }
  }).catch(() => {});
  await d.page.keyboard.press('End').catch(() => {});
  await new Promise((r) => setTimeout(r, 800));
}

const slackComposer = [
  (p) => p.locator('[data-qa="message_input"] [contenteditable="true"]'),
  (p) => p.getByRole('textbox', {name: /message/i}),
  (p) => p.locator('.ql-editor[contenteditable="true"]'),
];

const DQ_SCENES = {
  'DQ-03': {
    setup: (d, c) => sqlSetup(d, {...c, sqlQueryUrl: dqc(c).sqlQueryUrl}, ''),
    async run(d, c) {
      const q = dqc(c);
      await d.hold(0.8);
      await replaceSql(d, DQ_WEEKLY_SQL(q));
      await runQuery(d, c);
      await d.hold(1.5);
      await focusNumber(d, '\\b421\\b');
      await d.hold(3.5);
    },
  },
  'DQ-06': {
    setup: (d, c) => sqlSetup(d, {...c, sqlQueryUrl: dqc(c).sqlQueryUrl}, ''),
    async run(d, c) {
      const q = dqc(c);
      await d.hold(0.6);
      await replaceSql(d, DQ_INCIDENTS_SQL(q));
      await runQuery(d, c);
      await d.hold(1.2);
      await focusNumber(d, '2\\.14\\.0');
      await d.hold(4);
    },
  },
  'DQ-07': {
    // The newest alert in #hr-analytics-data-alerts. The email version is cropped by hand (body only, no To or From).
    async setup(d, c) {
      const q = dqc(c);
      if (!q.slackAlertsUrl) throw new Error('Add dq.slackAlertsUrl (the #hr-analytics-data-alerts channel) to config.json.');
      await d.goto(q.slackAlertsUrl);
      await d.settle({min: 2, quiet: 2, max: 60});
      await tidySlack(d);
      await noEmailOnScreen(d);
    },
    async run(d) {
      // Newest message only: older test alerts may still be in the channel.
      const newest = await d.waiting(async () => {
        for (let i = 0; i < 40; i++) {
          const msgs = d.page.locator('[data-qa="message_container"], .c-message_kit__background').filter({hasText: /USERS SEE A WARNING|handled by the pipeline|HR data incident/i});
          const n = await msgs.count().catch(() => 0);
          if (n) return msgs.nth(n - 1);
          await new Promise((r) => setTimeout(r, 500));
        }
        return null;
      });
      if (!newest) throw new Error('The alert message is not in the channel. Fire Alert 1 first (Session A in the demo script).');
      // Display only: hide every other message, the date pills and the composer, so the zoom shows just this alert.
      await newest.evaluate((keep) => {
        for (const m of document.querySelectorAll('[data-qa="message_container"], .c-message_kit__background, .c-virtual_list__item')) {
          if (!m.contains(keep) && !keep.contains(m)) m.style.visibility = 'hidden';
        }
        for (const el of document.querySelectorAll('.c-message_list__day_divider, [data-qa="day_divider"], [data-qa="message_input"], .p-message_pane_input, .p-workspace__primary_view_footer')) {
          el.style.visibility = 'hidden';
        }
      }).catch(() => {});
      await newest.scrollIntoViewIfNeeded().catch(() => {});
      await d.focus(newest, {zoom: 1.5, pad: 40});
      await d.hold(7);
    },
  },
  'DQ-09': {
    // Slack, the DM with the Databricks Genie app, pinned to HR Assistant Insights.
    async setup(d, c) {
      const q = dqc(c);
      if (!q.slackGenieDmUrl) throw new Error('Add dq.slackGenieDmUrl (the DM with the Databricks Genie app) to config.json.');
      await d.goto(q.slackGenieDmUrl);
      await d.settle({min: 2, quiet: 2, max: 60});
      await tidySlack(d);
      await noEmailOnScreen(d);
    },
    async run(d, c) {
      const q = dqc(c);
      const box = await d.find(slackComposer, 15000);
      if (box) {
        await d.click(box);
        await d.type(q.question);
        await d.hold(0.4);
        await d.press('Enter');
      } else await d.manual(`Type this into the Genie DM and send it: ${q.question}`);
      // The reply takes a while: the wait is sped up in the video.
      const hit = await d.waitForText(/Data warning/i, {max: 240});
      if (!hit) throw new Error('No reply with "Data warning" from the Genie app.');
      await d.settle({min: 2, quiet: 4, max: 120});
      await d.focus(hit, {zoom: 1.4, pad: 200});
      await d.hold(4);
      d.unfocus();
      await d.scroll(500, {steps: 30, at: {x: d.viewport.width * 0.55, y: d.viewport.height * 0.6}});
      const end = await d.waitForText(/decision is yours/i, {max: 10});
      if (end) await d.focus(end, {zoom: 1.5, pad: 160});
      await d.hold(3);
    },
  },
  'DQ-09b': {
    // The same question in the Genie UI (HR Assistant Insights).
    setup: (d, c) => {
      const q = dqc(c);
      if (!q.genieUrl) throw new Error('Add dq.genieUrl (the HR Assistant Insights Genie space) to config.json.');
      return d.goto(q.genieUrl);
    },
    async run(d, c) {
      const q = dqc(c);
      d.label('HR Assistant Insights');
      await askGenie(d, q.question, {expect: 'Data warning'});
      await d.hold(4);
      d.unfocus();
      const n = await d.waitForText(/1,125/, {max: 10});
      if (n) await d.focus(n, {zoom: 1.6, pad: 200});
      await d.hold(3.5);
      d.unfocus();
      const end = await d.waitForText(/decision is yours/i, {max: 10});
      if (end) await d.focus(end, {zoom: 1.6, pad: 160});
      await d.hold(3);
    },
  },
  'DQ-10': {
    setup: (d, c) => sqlSetup(d, {...c, sqlQueryUrl: dqc(c).sqlQueryUrl}, ''),
    async run(d, c) {
      const q = dqc(c);
      await d.hold(0.6);
      await replaceSql(d, DQ_CAVEAT_SQL(q));
      await runQuery(d, c);
      const hit = await d.waitForText(/permanently incomplete/i, {max: 30});
      if (!hit) throw new Error('data_caveat returned no warning: is the full build (through week 16) loaded?');
      await d.focus(hit, {zoom: 1.5, pad: 200});
      await d.hold(4);
      d.unfocus();
      // The tag: Catalog Explorer doesn't show a metric view's tags on its Overview, so show them from information_schema.
      await replaceSql(d, DQ_TAGS_SQL(q));
      await runQuery(d, c);
      const tag = await d.waitForText(/known_gaps/, {max: 30});
      if (tag) await d.focus(tag, {zoom: 1.6, pad: 220});
      else d.log('  (no data_health tag: run 10_health_tags.sql)');
      await d.hold(3.5);
      d.unfocus();
      d.label('Catalog Explorer: hr_assistant_metrics');
      await d.goto(q.exploreUrl);
      await d.settle({min: 3, quiet: 3, max: 45});
      await d.hold(1);
      await d.scroll(520, {steps: 24, at: {x: d.viewport.width * 0.55, y: d.viewport.height * 0.6}});
      const field = await d.waitForText(/days_with_data_issues|data_status/, {max: 10});
      if (field) await d.focus(field, {zoom: 1.6, pad: 200});
      await d.hold(3);
    },
  },
};
Object.assign(SCENES, DQ_SCENES);

export const WARMUP = async (d, c) => {
  await sqlSetup(d, c, NAIVE_SQL);
  await d.page.keyboard.press(c.runQueryKey);
  await d.settle({max: 300});
  await replaceSql(d, SEMANTIC_SQL, {visible: false});
  await d.page.keyboard.press(c.runQueryKey);
  await d.settle({max: 300});
  await notebookSetup(d, c);
};
