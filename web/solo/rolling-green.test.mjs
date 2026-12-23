import test from 'node:test';
import assert from 'node:assert/strict';
import { rollingGreenHandLayout } from '../games/rolling_green.js';

test('A draw keeps the same rows and leaves each lifted corner in reach from either side', () => {
  for (const [width, heightLimit, stack, short] of [
    [320, 106, true, false], [390, 300, true, false], [410, 78, false, true],
    [820, 420, true, false], [574, 240, false, false],
  ]) {
    for (let held = 1; held <= 13; held++) {
      const fan = (hasDraw, left = false) => rollingGreenHandLayout({
        width, heightLimit, stack, short, count: held + Number(hasDraw), hasDraw, left, inPlay: true,
      });
      const before = fan(false);
      const { slots, w, height } = fan(true);
      const mirrored = fan(true, true).slots;
      assert.equal(w, before.w);
      assert.equal(height, before.height);
      assert.ok(height <= heightLimit);
      for (const hand of [slots, mirrored]) {
        const cards = hand.slice(0, held);
        const front = cards.filter(c => c.y > w * 1.4);
        if (front.length) {
          const rightEdge = row => Math.max(...row.map(c => c.x));
          assert.ok(Math.abs(rightEdge(cards) - rightEdge(front)) < 0.01);
        }
      }
      for (const [i, card] of slots.entries()) {
        if (i === held) assert.equal(card.x, -mirrored[i].x);
        assert.equal(card.rotation, -mirrored[i].rotation);
        assert.ok(Math.abs(card.x) + 0.55 * w <= width / 2);
        assert.ok(card.y - card.lift >= 0.7 * w);
        assert.ok(card.y + 0.74 * w <= height);
        if (i === held) continue;
        assert.equal(card.y, before.slots[i].y);
        assert.ok(slots[held].x - card.x > 1.15 * w);
        assert.ok(mirrored[i].x - mirrored[held].x > 1.15 * w);
        for (let j = i + 1; j < held; j++) {
          const next = slots[j];
          assert.ok(next.depth > card.depth);
          if (Math.abs(next.y - card.y) < 0.1 * w) {
            assert.ok(next.x - card.x >= 0.34 * w);
            assert.ok(mirrored[j].depth < mirrored[i].depth);
          } else {
            assert.ok(mirrored[j].depth > mirrored[i].depth);
            assert.ok(next.y - next.lift - card.y > 0.76 * w);
          }
        }
      }
    }
  }
});
