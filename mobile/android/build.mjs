import { copyFile, mkdir, readFile, writeFile } from 'node:fs/promises';

// Capacitor serves the same offline tables, settings and illustrations as the site.
await mkdir('web/generated', { recursive: true });
await mkdir('web/solo', { recursive: true });
await copyFile('node_modules/jsqr/dist/jsQR.js', 'web/generated/jsQR.js');
await copyFile('node_modules/jsqr/LICENSE', 'web/generated/jsQR-LICENSE.txt');
for (const name of ['bridge.js', 'invite.js', 'prefs.js']) {
  await copyFile('dist/' + name, 'web/generated/' + name);
}
for (const name of ['art.js', 'shelf-art.css']) {
  await copyFile('../../site/' + name, 'web/generated/' + name);
}
for (const scene of ['valley.svg', 'porch-night.svg', 'house-closed.svg', 'front-door.svg', 'parlor-lamp.svg', 'game-shelf.svg']) {
  await copyFile('../../site/illustrations/' + scene, 'web/generated/' + scene);
}
const hostsSvg = await readFile('../../site/illustrations/hosts.svg', 'utf8');
const laptopGroup = hostsSvg.match(/<g id="laptop">[\s\S]*?<\/g>\s*(?=<g id="cloud">)/)?.[0] || '';
const laptopFelt = laptopGroup
  .replace('id="laptop"', 'id="laptop-felt"')
  .replace('#cd8723', '#e1bd78');
await writeFile(
  'web/generated/hosts.svg',
  laptopFelt ? hostsSvg.replace('</defs>', `    ${laptopFelt.trim()}\n  </defs>`) : hostsSvg,
);
for (const name of ['table.js', 'table.css', 'solo.wasm']) {
  await copyFile('../../site/solo/' + name, 'web/solo/' + name);
}
const table = await readFile('../../site/solo/index.html', 'utf8');
await writeFile('web/solo/index.html', table
  .replace('  <script type="module" src="table.js">', '  <script type="module" src="../native.js"></script>\n  <script type="module" src="table.js">')
  .replace(/ +<link rel="apple-touch-icon".*\n/, ''));
