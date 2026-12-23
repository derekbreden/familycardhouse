import assert from 'node:assert/strict';
import test from 'node:test';
import { face, RANK_LABELS } from '../games/pitch-deck.js';

const faces = ['clubs', 'diamonds', 'hearts', 'spades'].flatMap(suit =>
  Object.keys(RANK_LABELS).map(rank => ({ suit, rank })));
faces.push({ joker: 'high' }, { joker: 'low' });

test('turning any house card end for end gives exactly the same rank and suit', () => {
  for (const indexSize of ['standard', 'large', 'extra_large']) {
    for (const card of faces) {
      const svg = face({ face: card }, { indexSize });
      const name = JSON.stringify({ ...card, indexSize });
      const [, top, foot] = svg.match(/<g class="pc-indices"[^>]*>\s*([\s\S]+?)\s*<g transform="rotate\(180 90 126\)">([\s\S]+)<\/g>\s*<\/g>\s*<\/svg>$/) ?? [];
      assert.match(top ?? '', /^<g class="pc-index" transform="translate\(29 10\) scale\([\d.]+\) translate\(-29 0\)">/, name);
      assert.equal(foot, top, name);
      assert.equal(top.replace(/<[^>]*>/g, '').trim(), RANK_LABELS[card.rank] || 'JOKER', name);
      assert.ok(top.includes('<path'), name);
    }
  }
});
