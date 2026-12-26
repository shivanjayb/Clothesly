// Draws the app icon and writes every size Android, iOS and the web need.
// Run from the project folder with Playwright installed: node tool/icon.js
const { chromium } = require('playwright');
const fs = require('fs');

const back = `<defs>
  <linearGradient id="n" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#33456f"/><stop offset="1" stop-color="#141a2c"/></linearGradient>
  <radialGradient id="g" cx=".8" cy=".86" r=".5"><stop offset="0" stop-color="#ffc772" stop-opacity=".55"/><stop offset="1" stop-color="#ffc772" stop-opacity="0"/></radialGradient>
</defs><rect x="-512" y="-512" width="2048" height="2048" fill="#141a2c"/><rect width="1024" height="1024" fill="url(#n)"/><rect width="1024" height="1024" fill="url(#g)"/>`;
// Wide enough to leave the frame on both sides, whatever shape the launcher cuts.
const front = `<path d="M-400 90Q512 480 1424 90" fill="none" stroke="#9c8c6c" stroke-width="30"/>
<path d="M-400 84Q512 474 1424 84" fill="none" stroke="#e9dfc9" stroke-width="20"/>
<g transform="rotate(-5 512 280)">
  <path d="M400 330 270 392 176 560l118 70 42-60v282q0 26 26 26h300q26 0 26-26V570l42 60 118-70-94-168-130-62q-112 92-224 0Z" fill="#f4eee2" stroke="#26222b" stroke-width="24" stroke-linejoin="round"/>
  <path d="M400 330q112 150 224 0" fill="none" stroke="#26222b" stroke-width="24" stroke-linecap="round"/>
  <rect x="474" y="206" width="76" height="216" rx="20" fill="#e0b77e" stroke="#26222b" stroke-width="18"/>
  <path d="M512 226v176" stroke="#a87b45" stroke-width="10"/><rect x="462" y="286" width="100" height="24" rx="12" fill="#dfe4ee" stroke="#26222b" stroke-width="12"/>
</g>`;
const svg = (inner, box = '0 0 1024 1024') => `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${box}">${inner}</svg>`;
const full = svg(back + front);
const round = svg(`<clipPath id="c"><rect x="40" y="40" width="944" height="944" rx="210"/></clipPath><g clip-path="url(#c)">${back + front}</g>`);

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage();
  const draw = async (markup, size, path, clear = false) => {
    await page.setViewportSize({ width: size, height: size });
    await page.setContent(`<style>*{margin:0}svg{display:block;width:${size}px;height:${size}px}</style>${markup}`);
    fs.mkdirSync(path.replace(/\/[^/]+$/, ''), { recursive: true });
    await page.screenshot({ path, omitBackground: clear });
  };
  const res = 'android/app/src/main/res';
  // Adaptive icons are 108dp, of which launchers show the middle 72dp.
  const wide = '-256 -256 1536 1536';
  for (const [d, k] of [['mdpi', 1], ['hdpi', 1.5], ['xhdpi', 2], ['xxhdpi', 3], ['xxxhdpi', 4]]) {
    await draw(round, 48 * k, `${res}/mipmap-${d}/ic_launcher.png`, true);
    await draw(svg(back, wide), 108 * k, `${res}/mipmap-${d}/ic_launcher_background.png`);
    await draw(svg(`<g transform="translate(77 77) scale(.85)">${front}</g>`, wide), 108 * k, `${res}/mipmap-${d}/ic_launcher_foreground.png`, true);
  }
  const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  for (const { size, scale, filename } of JSON.parse(fs.readFileSync(`${ios}/Contents.json`)).images) {
    await draw(full, Math.round(parseFloat(size) * parseInt(scale)), `${ios}/${filename}`);
  }
  await draw(round, 32, 'web/favicon.png', true);
  for (const s of [192, 512]) {
    await draw(round, s, `web/icons/Icon-${s}.png`, true);
    await draw(svg(back + `<g transform="translate(102 102) scale(.8)">${front}</g>`), s, `web/icons/Icon-maskable-${s}.png`);
  }
  await browser.close();
})();
