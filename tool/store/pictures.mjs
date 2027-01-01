#!/usr/bin/env node
// Makes the pictures for the store pages from the real app, on sample data:
//
//   node tool/store/pictures.mjs             build the app, then every picture
//   node tool/store/pictures.mjs --no-build  use the last build
//   node tool/store/pictures.mjs --no-build today wardrobe   only these
//
// Needs Flutter, and Playwright (npm install -g playwright). Run it from the
// project folder. The person, the clothes and the weather are made up; see
// integration_test/sample_backend.dart and `skies` below. The app is built from
// app.dart, which shows the scan with what the Android app found in real photos.
import { execFileSync, spawnSync } from 'node:child_process';
import { createServer } from 'node:http';
import { cpSync, createReadStream, existsSync, mkdirSync, readFileSync, statSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { extname, join, normalize, resolve } from 'node:path';

const globals = execFileSync('npm', ['root', '-g'], { encoding: 'utf8' }).trim();
const { chromium } = createRequire(`${globals}/`)('playwright');

const app = resolve('.'), work = join(tmpdir(), 'clothesly-store'), web = join(work, 'web'), store = join(app, 'store/play');
const args = process.argv.slice(2), wanted = args.filter((a) => !a.startsWith('--'));
mkdirSync(join(store, 'phone'), { recursive: true });
mkdirSync(join(work, 'photos'), { recursive: true });

if (!args.includes('--no-build')) {
  const built = spawnSync('flutter', ['build', 'web', '-t', 'tool/store/app.dart', '--release', '--no-tree-shake-icons', '--no-web-resources-cdn', '--no-wasm-dry-run', '--output', web], { stdio: 'inherit' });
  if (built.status) process.exit(1);
}
cpSync(join(app, 'tool/store/scan'), join(web, 'scan'), { recursive: true });

// ─── Sample data ─────────────────────────────────────────────────────────────

const dart = readFileSync('integration_test/sample_backend.dart', 'utf8');
const between = (from, to) => {
  const at = dart.indexOf(from), end = dart.indexOf(to, at);
  if (at < 0 || end < 0) throw new Error(`sample_backend.dart has no "${from}" any more`);
  return dart.slice(at + from.length, end);
};
// Maps of plain words and numbers read the same in Dart and JavaScript.
const profile = new Function(`return ({${between('_profile = <String, Object?>{', '\n  };')}\n})`)();
profile.temp_unit = 'Fahrenheit'; // the page is in US English
const maya = { ...profile, full_name: 'Maya Rivera', gender: 'woman', wears: 'womenswear', body_shape: 'hourglass', skin_depth: 'medium', undertone: 'warm', height_cm: 165, weight_kg: 58, model: { hair: 'long', hair_color: '#6B452E' } };
const clothes = [...between('_clothes = <Map<String, Object?>>[', '].indexed)').matchAll(/\('([^']+)', '([^']+)'\)/g)].map(([, name, category], i) => ({
  id: `s${i}`, user_id: 'sample', name, category, image_url: null, weather_tags: [], favorite: i % 5 === 0, created_at: '2027-01-01T00:00:00Z',
}));
const user = { id: 'sample', aud: 'authenticated', role: 'authenticated', email: 'sam@example.com', app_metadata: {}, user_metadata: { full_name: 'Sam Rivera' }, created_at: '2027-01-01T00:00:00Z' };

const morning = new Date(2027, 3, 14, 8, 20); // a Wednesday in spring
const part = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
const expires = Math.floor(morning / 1000) + 30 * 86400;
const session = {
  access_token: `${part({ alg: 'HS256', typ: 'JWT' })}.${part({ sub: 'sample', exp: expires })}.sample`,
  refresh_token: 'sample', token_type: 'bearer', expires_in: 30 * 86400, expires_at: expires, user,
};

const skies = {
  rain: { words: ['Light rain', 'Light rain', 'Overcast', 'Partly cloudy'], temp: 11, feels: 9, rain: 70 },
  fair: { words: ['Partly cloudy', 'Sunny', 'Sunny', 'Sunny'], temp: 13, feels: 13, rain: 5 },
  hot: { words: ['Sunny', 'Sunny', 'Sunny', 'Sunny'], temp: 29, feels: 30, rain: 0 },
};
function weather(city, sky) {
  const { words, temp, feels, rain } = skies[sky];
  const is = (value) => [{ value }];
  const at = (h, word) => (word === 'Sunny' && (h < 2 || h > 5) ? 'Clear' : word); // what the service says by night
  return {
    current_condition: [{ temp_C: `${temp}`, FeelsLikeC: `${feels}`, windspeedKmph: '14', humidity: '72', weatherDesc: is(words[0]) }],
    request: [{ query: city }],
    nearest_area: [{ areaName: is(city), country: is(''), region: is(''), latitude: '47.61', longitude: '-122.33' }],
    weather: [0, 1, 2].map((d) => ({
      date: new Date(morning.getTime() + d * 864e5 + 432e5).toISOString().slice(0, 10),
      maxtempC: `${temp + 3 + d * 2}`, mintempC: `${temp - 4 + d}`, uvIndex: '4',
      hourly: [-4, -3, -1, 1, 3, 2, 0, -2].map((by, h) => ({
        time: `${h * 300}`, tempC: `${temp + by + d}`, chanceofrain: `${d ? 20 : rain}`, chanceofsnow: '0', weatherDesc: is(at(h, words[(Math.max(h - 2, 0) + d) % 4])),
      })),
    })),
  };
}

/** The app's own library photos, fetched once. */
function photo(url) {
  const file = join(work, 'photos', url.replace(/\W+/g, '_').slice(-120));
  if (!existsSync(file)) spawnSync('curl', ['-fsSL', '-o', file, url]);
  return existsSync(file) ? readFileSync(file) : null;
}

/** Answers everything the app asks the internet for. */
async function internet(context, origin, sky, person) {
  const cors = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' };
  const looks = [];
  await context.route('**/*', async (route) => {
    const request = route.request(), url = new URL(request.url()), { host, pathname: path } = url;
    if (url.origin === origin || !url.protocol.startsWith('http')) return route.continue();
    if (context.offline) return route.abort('internetdisconnected');
    if (request.method() === 'OPTIONS') return route.fulfill({ status: 204, headers: cors });
    const send = (body, status = 200) => route.fulfill({ status, headers: cors, contentType: 'application/json', body: JSON.stringify(body) });
    if (host === 'images.unsplash.com') {
      const body = photo(request.url());
      return body ? route.fulfill({ headers: cors, contentType: 'image/jpeg', body }) : route.fulfill({ status: 404, headers: cors });
    }
    if (host === 'wttr.in') return send(weather(decodeURIComponent(path.slice(1)).replaceAll('+', ' '), sky));
    if (host.startsWith('nominatim')) return send({ address: { city: 'Seattle', state: 'Washington', country: 'United States' } });
    if (host.startsWith('air-quality')) return send({ current: { us_aqi: 38 } });
    if (!host.endsWith('.supabase.co')) return route.abort();
    if (path.includes('/auth/')) return send(path.endsWith('/user') ? user : session);
    const rows = { profiles: [person], clothes, saved_looks: looks }[path.split('/').pop()];
    if (!rows) return send([]);
    let reply = rows;
    if (request.method() === 'POST') rows.unshift(...(reply = [request.postDataJSON()].flat().map((r, i) => ({ id: `n${i}`, user_id: 'sample', created_at: morning.toISOString(), ...r }))));
    if (request.method() === 'PATCH') reply = [{ id: 'sample' }];
    const one = (request.headers().accept ?? '').includes('vnd.pgrst.object');
    return !one ? send(reply) : reply.length === 1 ? send(reply[0]) : send({ code: 'PGRST116', message: 'not one row' }, 406);
  });
}

// ─── Finding and touching things ─────────────────────────────────────────────

const width = 360, height = 800, bar = height - 110; // the tab bar floats below this
const rest = (page, ms) => page.waitForTimeout(ms);
const middle = (b) => [b.x + b.width / 2, b.y + b.height / 2];

async function find(page, name, { ms = 30000, top = 0, bottom = height } = {}) {
  for (const end = Date.now() + ms; ; await rest(page, 200)) {
    for (const found of [...['button', 'tab', 'img', 'heading'].map((r) => page.getByRole(r, { name, exact: true })), page.getByLabel(name, { exact: true }), page.getByText(name, { exact: true })]) {
      for (const el of await found.all()) {
        const box = await el.boundingBox().catch(() => null);
        if (box && box.width > 1 && middle(box)[1] > top && middle(box)[1] < bottom && middle(box)[0] > 0 && middle(box)[0] < width) return box;
      }
    }
    if (Date.now() > end) throw new Error(`nothing called ${name} on the screen`);
  }
}
async function scroll(page, dy) {
  await page.mouse.move(8, height * 0.6); // the edge, clear of everything that slides
  for (let left = Math.abs(dy); left > 0; left -= 100) {
    await page.mouse.wheel(0, Math.sign(dy) * Math.min(100, left) * 9); // the browser and Flutter each divide by the 3x screen
    await rest(page, 40);
  }
  await rest(page, 700);
}
/** Down the page until [name] stands [at] pixels from the top. */
async function bring(page, name, at) {
  for (let i = 0, last; i < 60; i++) {
    const box = await find(page, name, { ms: 0 }).catch(() => null);
    if (box && (Math.abs(box.y - at) < 12 || box.y === last)) return; // there, or at the end of the page
    last = box?.y;
    await scroll(page, box ? box.y - at : 300);
  }
  throw new Error(`scrolled down but could not bring up ${name}`);
}
async function tap(page, name, where) {
  await page.mouse.click(...middle(await find(page, name, where)));
  await rest(page, 1200);
}
async function drag(page, [x, y], dx) {
  await page.mouse.move(x, y);
  await page.mouse.down();
  for (let i = 1; i <= 12; i++) {
    await page.mouse.move(x + (dx * i) / 12, y);
    await rest(page, 25);
  }
  await rest(page, 200);
  await page.mouse.up();
  await rest(page, 1500);
}
const model = /^A model wearing/;
const today = (page) => find(page, model).then(() => rest(page, 4000));
const tab = (label) => async (page) => {
  await today(page);
  await tap(page, label, { top: bar });
  await rest(page, 3500);
};

// ─── The pictures ────────────────────────────────────────────────────────────

/** file name: [words above it, the weather, how to get there, and who or where if not Sam on Today] */
const pictures = {
  '1-today': ['See the weather.\nSee what to wear.', 'fair', today],
  '2-rain': ['Ready for rain,\nwind and cold', 'rain', today, { who: maya }],
  '3-looks': ['Whole looks\nto try', 'fair', async (page) => {
    await today(page);
    await bring(page, 'More looks to try', 400);
    await tap(page, 'More looks to try');
    await rest(page, 5000);
  }, { who: maya }],
  '4-scan': ['Scan your clothes\nfrom photos', 'fair', async (page) => {
    await find(page, 'Add 5 pieces');
    await rest(page, 3000);
  }, { path: '/?scan' }],
  '5-wardrobe': ['Your clothes\non the rail', 'fair', tab('Wardrobe')],
  '6-model': ['Make the model\nyour own', 'fair', async (page) => {
    await tab('Profile')(page);
    await bring(page, /^Your model/, 300);
    await tap(page, /^Your model/);
    await rest(page, 3500);
    await tap(page, 'Show outfit');
    await rest(page, 3000);
  }],
  '7-forecast': ['Plan the\nnext three days', 'fair', tab('Forecast')],
  '8-offline': ['Works without\ninternet too', 'hot', async (page) => {
    await today(page);
    page.context().offline = true;
    await page.reload();
    await today(page);
  }],
};

const types = { '.html': 'text/html', '.js': 'text/javascript', '.mjs': 'text/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.webp': 'image/webp', '.ttf': 'font/ttf' };
const server = createServer((request, response) => {
  const path = normalize(decodeURIComponent(new URL(request.url, 'http://x').pathname)).replace(/^(\.\.[/\\])+/, '');
  let file = join(web, path);
  if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html');
  if (!existsSync(file)) return response.writeHead(404).end();
  response.writeHead(200, { 'content-type': types[extname(file)] ?? 'application/octet-stream' });
  createReadStream(file).pipe(response);
});
await new Promise((ready) => server.listen(0, '127.0.0.1', ready));
const origin = `http://127.0.0.1:${server.address().port}`;
const browser = await chromium.launch({ args: ['--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });

async function open(sky, scale, { who = profile, path = '/' } = {}) {
  const context = await browser.newContext({
    viewport: { width, height }, deviceScaleFactor: scale, locale: 'en-US', timezoneId: 'America/Los_Angeles', serviceWorkers: 'block',
    geolocation: { latitude: 47.61, longitude: -122.33 }, permissions: ['geolocation'],
  });
  await internet(context, origin, sky, who);
  await context.addInitScript(({ ahead, session }) => {
    const Real = Date;
    globalThis.Date = class extends Real {
      constructor(...a) { a.length ? super(...a) : super(Real.now() + ahead); }
      static now() { return Real.now() + ahead; }
    };
    localStorage.setItem('sb-cmfllxmnkyepzgvzwuub-auth-token', JSON.stringify(session));
  }, { ahead: new Date(2027, 3, 14, 15, 20) - Date.now(), session });
  const page = await context.newPage();
  await page.goto(origin + path);
  return page;
}

// AppColors and the app's own font.
const face = (weight) => `@font-face{font-family:H;font-weight:${weight};src:url(data:font/ttf;base64,${readFileSync(`assets/fonts/HankenGrotesk-${weight}.ttf`, 'base64')})}`;
const look = `${face(500)}${face(800)}*{margin:0;box-sizing:border-box}body{font-family:H;color:#1a1714;background:radial-gradient(120% 60% at 20% 0,#fffdf8,#f5f2ed 55%,#e9e2d7);overflow:hidden}`;
const inline = (png) => `data:image/png;base64,${png.toString('base64')}`;
async function compose(w, h, html, path) {
  const page = await browser.newPage({ viewport: { width: w, height: h } });
  await page.setContent(`<style>${look}</style>${html}`);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path }); // no alpha: Google Play refuses it
  await page.close();
}

let failed = 0;
const chosen = (name) => !wanted.length || wanted.some((w) => name.includes(w));
for (const [name, [words, sky, act, where]] of Object.entries(pictures)) {
  if (!chosen(name)) continue;
  const page = await open(sky, 3, where);
  try {
    await act(page);
    await page.mouse.move(2, 2);
    const shot = await page.screenshot();
    await compose(1080, 2400, `<h1 style="position:absolute;top:96px;width:100%;text-align:center;font-size:92px;line-height:1.08;font-weight:800;letter-spacing:-.025em;height:220px;display:flex;align-items:center;justify-content:center;white-space:pre-line">${words}</h1>
      <img src="${inline(shot)}" style="position:absolute;top:400px;left:90px;width:900px;border-radius:64px 64px 0 0;box-shadow:0 30px 90px rgba(58,44,34,.28)">`, join(store, 'phone', `${name}.png`));
    console.log(`ok   ${name}`);
  } catch (e) {
    failed++;
    await page.screenshot({ path: join(work, `${name}.failed.png`) }).catch(() => {});
    console.log(`FAIL ${name}: ${e.message.split('\n')[0]} (${join(work, `${name}.failed.png`)})`);
  }
  await page.context().close();
}

if (chosen('feature')) {
  // Three outfits side by side, each cut out of Today as the app draws it.
  const people = [];
  for (const [sky, who] of [['fair', profile], ['rain', maya], ['hot', profile]]) {
    const page = await open(sky, 3, { who });
    await today(page);
    const at = await find(page, model);
    people.push(inline(await page.screenshot({ clip: { x: 168, y: at.y - 4, width: 178, height: at.height - 44 } })));
    await page.context().close();
  }
  const cut = 'linear-gradient(90deg,transparent,#000 8% 95%,transparent)';
  await compose(1024, 500, `<div style="position:absolute;right:4px;top:0;display:flex">${people.map((p) => `<img src="${p}" style="height:500px;margin-left:-26px;-webkit-mask:${cut}">`).join('')}</div>
    <div style="position:absolute;left:64px;top:0;height:500px;display:flex;flex-direction:column;justify-content:center">
      <img src="${inline(readFileSync('docs/icon.png'))}" style="width:88px;margin:0 0 22px -4px">
      <b style="font-size:84px;font-weight:800;letter-spacing:-.03em;line-height:1">Clothesly</b>
      <span style="font-size:30px;line-height:1.25;margin-top:16px;font-weight:500;color:#5b534a">What to wear today,<br>from the weather outside</span></div>`, join(store, 'feature-graphic.png'));
  console.log('ok   feature-graphic');
}
await browser.close();
server.close();
process.exit(failed ? 1 : 0);
