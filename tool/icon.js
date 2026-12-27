// Draws the app icon and writes every size Android, iOS, the web and the public site need.
// Run from the project folder with Playwright installed: node tool/icon.js
const { chromium } = require('playwright');
const fs = require('fs');

// AppColors.canvas, rail and glow in lib/theme/app_theme.dart.
const back = `<defs>
  <radialGradient id="sun" cx=".22" cy=".12" r="1.05"><stop offset="0" stop-color="#fffdf8"/><stop offset=".55" stop-color="#f5f2ed"/><stop offset="1" stop-color="#e4dbce"/></radialGradient>
</defs><rect x="-512" y="-512" width="2048" height="2048" fill="#f5f2ed"/><rect x="-256" y="-256" width="1536" height="1536" fill="url(#sun)"/>`;
const shirt = `M376 322C344 340 304 352 274 372C222 408 170 492 134 576Q128 592 143 600L254 652Q269 658 277 644L304 596C310 700 306 814 297 908Q296 928 316 931Q512 950 708 931Q728 928 727 908C718 814 714 700 720 596L747 644Q755 658 770 652L881 600Q896 592 890 576C854 492 802 408 750 372C720 352 680 340 648 322Q512 500 376 322Z`;
const hook = 'M512 292V238C512 210 574 202 574 138A62 62 0 0 0 450 138';
const hanger = 'M320 388Q392 340 474 290Q512 268 550 290Q632 340 704 388L684 432Q602 384 544 360Q512 348 480 360Q422 384 340 432Z';
// The rail is wide enough to leave the frame on both sides, whatever shape the launcher cuts.
const front = `<defs>
  <linearGradient id="cloth" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#ff8a3d"/><stop offset=".5" stop-color="#f26b1d"/><stop offset="1" stop-color="#cf4e0b"/></linearGradient>
  <linearGradient id="wood" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#e0ad72"/><stop offset="1" stop-color="#a9713a"/></linearGradient>
  <linearGradient id="rail" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#26221e"/><stop offset=".28" stop-color="#6e655c"/><stop offset=".5" stop-color="#26221e"/><stop offset="1" stop-color="#0f0d0b"/></linearGradient>
  <filter id="far" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="26"/></filter>
  <filter id="fold" x="-60%" y="-30%" width="220%" height="160%"><feGaussianBlur stdDeviation="15"/></filter>
  <clipPath id="shirt"><path d="${shirt}"/></clipPath>
</defs>
<g filter="url(#far)" fill="#3a2c22" opacity=".34"><path d="${shirt}" transform="translate(44 48)"/><rect x="-600" y="190" width="2224" height="44"/></g>
<path d="M376 322Q512 266 648 322Q512 500 376 322Z" fill="#8f3406"/>
<rect x="-600" y="104" width="2224" height="64" fill="url(#rail)"/>
<path d="${hook}" fill="none" stroke="#a39b90" stroke-width="24" stroke-linecap="round"/>
<path d="${hanger}" fill="url(#wood)"/>
<path d="${shirt}" fill="url(#cloth)"/>
<g clip-path="url(#shirt)">
  <g filter="url(#fold)" fill="none" stroke-linecap="round">
    <path d="M300 610Q340 540 366 430M724 610Q684 540 658 430" stroke="#a83c04" stroke-width="26" opacity=".6"/>
    <path d="M430 950Q446 820 408 700M650 950Q618 840 640 730" stroke="#a83c04" stroke-width="26" opacity=".42"/>
    <path d="M356 930Q366 800 350 680M560 950Q530 850 548 730M236 440Q200 500 178 580" stroke="#ffb07a" stroke-width="24" opacity=".42"/>
  </g>
  <path d="M376 322Q512 500 648 322" fill="none" stroke="#b9440a" stroke-width="62"/><path d="M376 322Q512 500 648 322" fill="none" stroke="#e55f14" stroke-width="50"/>
  <path d="M280 894Q512 918 744 894M150 566L290 632M874 566L734 632" fill="none" stroke="#b9440a" stroke-width="7" opacity=".7"/>
</g>`;
// One color, for Android's themed icons and the status bar.
const vector = (dp, box, group, paths) => `<?xml version="1.0" encoding="utf-8"?>
<!-- Drawn by tool/icon.js -->
<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="${dp}dp" android:height="${dp}dp"
    android:viewportWidth="${box}" android:viewportHeight="${box}">
    <group ${group}>
${paths.map((p) => `        <path ${p} />`).join('\n')}
    </group>
</vector>
`;
const flat = [
  `android:fillColor="#FFFFFFFF" android:pathData="${shirt}"`,
  `android:fillColor="#FFFFFFFF" android:pathData="${hanger}"`,
  `android:strokeColor="#FFFFFFFF" android:strokeWidth="40" android:strokeLineCap="round" android:pathData="${hook}"`,
];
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
  fs.mkdirSync(`${res}/drawable`, { recursive: true });
  fs.writeFileSync(`${res}/drawable/ic_monochrome.xml`, vector(108, 1536,
    'android:translateX="333" android:translateY="333" android:scaleX=".85" android:scaleY=".85"',
    ['android:fillColor="#FFFFFFFF" android:pathData="M-600 104H1624V168H-600Z"', ...flat]));
  fs.writeFileSync(`${res}/drawable/ic_notification.xml`, vector(24, 1024, 'android:translateY="4"', flat));
  await draw(svg(back + `<g transform="translate(77 77) scale(.85)">${front}</g>`), 512, 'store/play/icon-512.png');
  const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
  for (const { size, scale, filename } of JSON.parse(fs.readFileSync(`${ios}/Contents.json`)).images) {
    await draw(full, Math.round(parseFloat(size) * parseInt(scale)), `${ios}/${filename}`);
  }
  await draw(round, 32, 'web/favicon.png', true);
  await draw(round, 192, 'docs/icon.png', true);
  for (const s of [192, 512]) {
    await draw(round, s, `web/icons/Icon-${s}.png`, true);
    await draw(svg(back + `<g transform="translate(102 102) scale(.8)">${front}</g>`), s, `web/icons/Icon-maskable-${s}.png`);
  }
  await browser.close();
})();
