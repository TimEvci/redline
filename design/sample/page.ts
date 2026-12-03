export const SAMPLE_WIDTH = 1600;
export const SAMPLE_HEIGHT = 1000;

const week = [
  ["Mon", "Draft the Q3 proposal", "9:00"],
  ["Tue", "Review designs with Ana", "11:30"],
  ["Wed", "Focus block: onboarding copy", "14:00"],
  ["Thu", "Send the invoice batch", "10:00"],
  ["Fri", "Plan next week", "16:00"],
];

const features = [
  ["Focus view", "See only today. Everything else waits quietly until you need it."],
  ["Shared weeks", "Plan together without a meeting. Everyone sees the same calm page."],
  ["Gentle reminders", "One nudge a day, at the hour you pick. Never a streak, never a badge."],
];

const rows = week
  .map(
    ([day, task, time]) => `
      <div class="row">
        <span class="day">${day}</span>
        <span class="task">${task}</span>
        <span class="time">${time}</span>
      </div>`,
  )
  .join("");

const columns = features
  .map(
    ([name, text]) => `
      <div class="feature">
        <h3>${name}</h3>
        <p>${text}</p>
      </div>`,
  )
  .join("");

export const samplePage = () => `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  :root {
    --ink: #1c1e23;
    --muted: #5d616b;
    --line: #e6e4de;
    --bg: #ffffff;
    --warm: #f7f5f0;
    --brand: #2f6f5e;
    --serif: ui-serif, "New York", "Iowan Old Style", Georgia, serif;
    --sans: -apple-system, "SF Pro Text", "Helvetica Neue", Arial, sans-serif;
  }
  html, body { width: ${SAMPLE_WIDTH}px; height: ${SAMPLE_HEIGHT}px; background: var(--bg); color: var(--ink); font-family: var(--sans); }
  .page { width: ${SAMPLE_WIDTH}px; height: ${SAMPLE_HEIGHT}px; display: flex; flex-direction: column; }
  nav { display: flex; align-items: center; justify-content: space-between; padding: 36px 96px; }
  .logo { display: flex; align-items: center; gap: 12px; font-family: var(--serif); font-weight: 600; font-size: 30px; letter-spacing: -0.01em; }
  .logo i { width: 26px; height: 26px; border-radius: 8px; background: var(--brand); display: block; position: relative; }
  .logo i::after { content: ""; position: absolute; left: 7px; top: 7px; width: 12px; height: 12px; border-radius: 50%; background: #fff; opacity: 0.9; }
  .links { display: flex; align-items: center; gap: 44px; font-size: 20px; color: var(--muted); }
  .links .cta { color: #fff; background: var(--ink); padding: 14px 26px; border-radius: 999px; font-weight: 600; }
  .hero { display: grid; grid-template-columns: 1fr 640px; gap: 96px; align-items: center; padding: 40px 96px 0; flex: 1; }
  .eyebrow { font-size: 18px; font-weight: 600; letter-spacing: 0.12em; text-transform: uppercase; color: var(--brand); margin-bottom: 28px; }
  h1 { font-family: var(--serif); font-weight: 600; font-size: 92px; line-height: 1.02; letter-spacing: -0.025em; }
  .lede { margin-top: 32px; font-size: 26px; line-height: 1.5; color: var(--muted); max-width: 640px; }
  .buttons { display: flex; gap: 20px; margin-top: 44px; }
  .btn { font-size: 22px; font-weight: 600; padding: 20px 36px; border-radius: 999px; }
  .btn.primary { background: var(--ink); color: #fff; }
  .btn.ghost { border: 2px solid var(--line); color: var(--ink); }
  .fine { margin-top: 28px; font-size: 18px; color: var(--muted); }
  .card { background: var(--warm); border: 1px solid var(--line); border-radius: 28px; padding: 36px 40px; }
  .card h2 { font-family: var(--serif); font-size: 30px; font-weight: 600; margin-bottom: 8px; }
  .card .sub { font-size: 18px; color: var(--muted); margin-bottom: 24px; }
  .row { display: grid; grid-template-columns: 70px 1fr auto; align-items: center; padding: 20px 0; border-top: 1px solid var(--line); font-size: 21px; }
  .row .day { font-weight: 600; color: var(--brand); }
  .row .time { color: var(--muted); font-variant-numeric: tabular-nums; }
  .features { display: grid; grid-template-columns: repeat(3, 1fr); padding: 0 96px; border-top: 1px solid var(--line); margin-top: 44px; }
  .feature { padding: 36px 40px 40px 0; }
  .feature + .feature { padding-left: 40px; border-left: 1px solid var(--line); }
  .feature h3 { font-family: var(--serif); font-size: 26px; font-weight: 600; margin-bottom: 10px; }
  .feature p { font-size: 19px; line-height: 1.5; color: var(--muted); max-width: 400px; }
</style>
</head>
<body>
  <div class="page">
    <nav>
      <div class="logo"><i></i>Marlow</div>
      <div class="links"><span>Product</span><span>Pricing</span><span>Stories</span><span>Sign in</span><span class="cta">Start free</span></div>
    </nav>
    <section class="hero">
      <div>
        <div class="eyebrow">Weekly planning, simplified</div>
        <h1>Plan the week you actually want.</h1>
        <p class="lede">Marlow turns scattered tasks into one calm weekly view. No streaks, no noise, just the next thing to do.</p>
        <div class="buttons"><span class="btn primary">Start free</span><span class="btn ghost">Watch the tour</span></div>
        <p class="fine">Free for up to three projects. No card needed.</p>
      </div>
      <div class="card">
        <h2>This week</h2>
        <p class="sub">5 things, 1 focus block</p>
        ${rows}
      </div>
    </section>
    <section class="features">${columns}</section>
  </div>
</body>
</html>
`;
