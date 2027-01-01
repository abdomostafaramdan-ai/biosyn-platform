// Dates on the reports are Cairo dates, whatever the manager's own time zone is (summer time included). node backend/tests/cairo_time.test.mjs
import assert from 'node:assert'; import fs from 'node:fs';
const grab = (f, a, b) => { const s = fs.readFileSync(f, 'utf8'); const i = s.indexOf(a); return s.slice(i, s.indexOf(b, i)); };
const D = {}; new Function('D', grab('docs/js/dash-core.js', 'D.cairoStart =', 'D.csv ='))(D);
const T = new Function(grab('docs/js/emails-admin.js', 'const cairoInput', 'window.CairoTime') + ';return { cairoInput, cairoIso }')();
for (const tz of ['UTC', 'America/New_York', 'Asia/Tokyo', 'Africa/Cairo']) {
  process.env.TZ = tz; const at = (s) => new Date(s), d = (...a) => D.cairoStart(...a).toISOString();
  assert.equal(d(0, 'day', at('2027-01-01T13:00:00Z')), '2026-12-31T22:00:00.000Z'); assert.equal(d(0, 'day', at('2026-12-31T22:30:00Z')), '2026-12-31T22:00:00.000Z');
  assert.equal(d(6, 'day', at('2027-01-01T13:00:00Z')), '2026-12-25T22:00:00.000Z'); assert.equal(d(0, 'year', at('2027-07-10T13:00:00Z')), '2026-12-31T22:00:00.000Z');
  assert.equal(d(0, 'day', at('2027-07-10T13:00:00Z')), '2027-07-09T21:00:00.000Z'); assert.equal(d(0, 'month', at('2027-07-10T13:00:00Z')), '2027-06-30T21:00:00.000Z');   // UTC+3 in summer
  assert.equal(T.cairoIso('2027-01-05T10:00'), '2027-01-05T08:00:00.000Z'); assert.equal(T.cairoIso('2027-07-05T10:00'), '2027-07-05T07:00:00.000Z'); assert.equal(T.cairoInput('2027-07-05T07:00:00Z'), '2027-07-05T10:00');
}
console.log('cairo time ok');
