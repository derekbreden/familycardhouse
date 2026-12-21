// WireSuit × WireRank order, followed by jokers and four-color clubs and diamonds.
// Pages 1–80 carry the art. Pages 81–160 carry a single, independently placed index.
// Pages 161–170 are the road, its small print and the eight DECK_BACKS in Nerts order.
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { face, RANK_LABELS, roadBack, back, nertsBack } from '../../web/games/pitch-deck.js';

const cards = ['clubs', 'diamonds', 'hearts', 'spades'].flatMap(suit =>
  Object.keys(RANK_LABELS).map(rank => ({ suit, rank })));
cards.push({ joker: 'high' }, { joker: 'low' }, ...cards.slice(0, 26));

const layers = ['center', 'corner'].flatMap(layer => cards.map((card, index) => {
  const color = index < 54 ? undefined : card.suit === 'clubs' ? '#146c3e' : '#1a53a6';
  return face({ face: card }, { layer, color });
}));
const sheets = [...layers, roadBack, back, ...Array.from({length: 8}, (_, i) => nertsBack(i))];
const temp = mkdtempSync(join(tmpdir(), 'pitch-pages-'));
try {
  const pages = sheets.map((svg, index) => {
    const input = svg.replace('<svg ', '<svg width="180" height="252" ');
    const path = join(temp, index + '.svg');
    writeFileSync(path, input);
    return path;
  });
  const output = fileURLToPath(new URL('./FCHMobile/Resources/PitchDeck.pdf', import.meta.url));
  execFileSync('rsvg-convert', ['-f', 'pdf', '-o', output, ...pages], {
    env: { ...process.env, SOURCE_DATE_EPOCH: '0' },
  });
} finally {
  rmSync(temp, {recursive:true});
}
