// Run node tools/export-icons.mjs [--check] after editing the mark, lettering or court cards.
// Uses librsvg and the same Tauri CLI as the desktop app.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';

process.chdir(join(import.meta.dirname, '..'));
const master = readFileSync('site/icon.svg', 'utf8');
const wordmark = readFileSync('site/wordmark.svg');
const background = master.match(/<rect\b[^>]*\/>/)?.[0];
const color = background?.match(/fill="(#[a-f0-9]{6})"/i)?.[1];
const bounds = master.match(/viewBox="0 0 (\d+) \1"/);
if (!bounds || !color || /\br[xy]=/.test(background)) {
  throw new Error('Use a square viewBox and a flat, full-bleed background rect in site/icon.svg');
}
const mark = master.replace(background, '');
const desktop = master.replace(background, background.replace('<rect', '<rect rx="22%"'));
// Leave room for the tilted card corners inside Android's 66 dp safe circle.
const side = Number(bounds[1]);
const layer = side * 108 / 62;
const origin = (side - layer) / 2;
const adaptive = mark.replace(bounds[0], `viewBox="${origin} ${origin} ${layer} ${layer}"`);

const files = new Map();
const png = (input, width, height = width) =>
  execFileSync('rsvg-convert', ['-w', String(width), '-h', String(height)], { input });
const catalog = 'mobile/ios/FCHMobile/Resources/Assets.xcassets';
const valley = readFileSync('site/illustrations/valley.svg');
const houseScenes = [
  ['valley.svg', 'Valley.pdf'],
  ['porch-night.svg', 'PorchNight.pdf'],
  ['house-closed.svg', 'HouseClosed.pdf'],
  ['front-door.svg', 'FrontDoor.pdf'],
  ['parlor-lamp.svg', 'ParlorLamp.pdf'],
  ['game-shelf.svg', 'GameShelf.pdf'],
];
for (const [svgFile, pdfFile] of houseScenes) {
  files.set(`mobile/ios/FCHMobile/Resources/${pdfFile}`,
    execFileSync('rsvg-convert', ['-f', 'pdf'], {
      input: readFileSync(`site/illustrations/${svgFile}`),
      env: { ...process.env, SOURCE_DATE_EPOCH: '1704067200' },
    }));
}
const icon = png(master, 1024);
if (icon[25] !== 2) throw new Error('iOS requires an RGB app icon without an alpha channel');
files.set(`${catalog}/AppIcon.appiconset/AppIcon-1024.png`, icon);
files.set(`${catalog}/HouseMark.imageset/HouseMark.png`, png(mark, 144));
files.set(`${catalog}/HouseWordmark.imageset/HouseWordmark.svg`, wordmark);
files.set('site/apple-touch-icon.png', png(master, 180));
files.set('desktop/tauri/dist/icon.svg', Buffer.from(master));
files.set('desktop/tauri/dist/wordmark.svg', wordmark);
files.set('desktop/tauri/dist/front-door.svg', readFileSync('site/illustrations/front-door.svg'));
files.set('desktop/tauri/dist/house-closed.svg', readFileSync('site/illustrations/house-closed.svg'));
files.set('mobile/android/web/icon.svg', Buffer.from(master));
files.set('mobile/android/web/wordmark.svg', wordmark);

const svgUrl = svg => 'data:image/svg+xml;base64,' + Buffer.from(svg).toString('base64');
files.set('relay/src/icon.mjs', Buffer.from(
  `// From site/icon.svg via tools/export-icons.mjs\nexport default "${svgUrl(master)}";\n`
));

// A shared link shows the same two players even in clients that skip SVG and CSS.
function court(name, x, tilt) {
  const art = png(readFileSync(`site/illustrations/${name}.svg`), 780, 1092);
  return `<g transform="translate(${x} 391) rotate(${tilt})">
    <rect x="-130" y="-171" width="260" height="364" rx="15" fill="#012f32" opacity=".56"/>
    <rect x="-130" y="-178" width="260" height="364" rx="15" fill="#e0cca0"/>
    <image x="-130" y="-182" width="260" height="364" xlink:href="data:image/png;base64,${art.toString('base64')}"/>
  </g>`;
}
files.set('site/sunday.png', png(`<svg xmlns="http://www.w3.org/2000/svg"
    xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 1200 630">
  <rect width="1200" height="630" fill="${color}"/>
  <image width="1200" height="263.333" x="0" y="-27" xlink:href="${svgUrl(valley)}"/>
  ${court('king', 246, -12)}
  ${court('queen', 954, 12)}
  <image width="196" height="196" x="502" y="310" xlink:href="${svgUrl(mark)}"/>
</svg>`, 1200, 630));

const dir = mkdtempSync(join(tmpdir(), 'fch-icons-'));
try {
  writeFileSync(join(dir, 'desktop.svg'), desktop);
  writeFileSync(join(dir, 'adaptive.svg'), adaptive);
  writeFileSync(join(dir, 'manifest.json'), JSON.stringify({
    default: 'desktop.svg', bg_color: color, android_fg: 'adaptive.svg',
  }));
  execFileSync('npx', ['--yes', '--prefer-offline', '@tauri-apps/cli@2.13.1', 'icon', 'manifest.json', '-o', 'icons'], {
    cwd: dir, stdio: 'pipe',
  });
  for (const file of ['32x32.png', '128x128.png', '128x128@2x.png', 'icon.png', 'icon.ico', 'icon.icns']) {
    files.set(`desktop/tauri/src-tauri/icons/${file}`, readFileSync(join(dir, 'icons', file)));
  }
  const res = 'mobile/android/android/app/src/main/res';
  const android = file => files.set(`${res}/${file}`, readFileSync(join(dir, 'icons/android', file)));
  android('values/ic_launcher_background.xml');
  android('mipmap-anydpi-v26/ic_launcher.xml');
  for (const dpi of ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
    android(`mipmap-${dpi}/ic_launcher.png`);
    android(`mipmap-${dpi}/ic_launcher_foreground.png`);
  }
} finally {
  rmSync(dir, { recursive: true, force: true });
}

for (const [file, data] of files) {
  if (existsSync(file) && readFileSync(file).equals(data)) continue;
  if (process.argv.includes('--check')) {
    console.error(`Out of date: ${file}`);
    process.exitCode = 1;
  } else {
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, data);
  }
}
