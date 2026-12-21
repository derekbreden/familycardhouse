// The native vector pages follow WireSuit and WireRank in RustEngineBridge.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { face } from '../../web/games/pitch-deck.js';
import { RANK_LABELS } from '../../web/games/common.js';

const temp = mkdtempSync(join(tmpdir(), 'pitch-pages-'));
try {
  const cards = ['clubs', 'diamonds', 'hearts', 'spades'].flatMap(suit =>
    Object.keys(RANK_LABELS).map(rank => ({suit, rank})));
  cards.push({joker:'high'}, {joker:'low'});
  // Each group has 54 regular faces and 26 alternate-color clubs and diamonds.
  // The second group supplies the independently positioned corner indexes.
  cards.push(...cards.slice(0,26));
  const pages = [...cards,...cards].map((card, index) => {
    const alternate = index % cards.length >= 54;
    const color = alternate ? (card.suit === 'clubs' ? '#146c3e' : '#1a53a6')
      : card.joker ? (card.joker === 'high' ? '#50236f' : '#353535') : ['diamonds','hearts'].includes(card.suit) ? '#ad1729' : '#172027';
    const whole = face({face:card});
    const start = whole.lastIndexOf('<g fill="currentColor" text-anchor="middle"');
    if (start === -1) throw Error('Missing corner');
    const layer = index < cards.length ? whole.slice(0,start) :
      whole.slice(0,whole.indexOf('>') + 1) + whole.slice(start,whole.lastIndexOf('<g transform="rotate(180 90 126)')) + '</g>';
    const svg = (layer + '</svg>').replace('<svg ', `<svg xmlns="http://www.w3.org/2000/svg" color="${color}" width="180" height="252" `);
    const path = join(temp, index + '.pdf');
    writeFileSync(path, execFileSync('rsvg-convert', ['-f','pdf'], {input:svg}));
    return path;
  });
  execFileSync('pdfunite', [...pages, fileURLToPath(new URL('./FCHMobile/Resources/PitchDeck.pdf', import.meta.url))]);
} finally {
  rmSync(temp, {recursive:true});
}
