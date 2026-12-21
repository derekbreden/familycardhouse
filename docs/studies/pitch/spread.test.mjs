import test from "node:test";
import assert from "node:assert/strict";
import { dimensions, spread } from "./spread.mjs";

const sizes = [
  [320, 568], [375, 667], [360, 740], [390, 710], [390, 844], [430, 932],
  [568, 320], [667, 375], [844, 390], [768, 1024], [820, 1180], [1024, 768],
  [951, 680], [1194, 834], [1280, 800], [1440, 900],
];

test("The 116 px study face fits on the phone in either orientation", () => {
  for (const [w, h] of [[390, 844], [844, 390], [1280, 800], [1194, 834]]) {
    assert.ok(dimensions(w, h).size >= 116);
  }
});

test("The six faces stay full size at the reference table", () => {
  assert.equal(dimensions(951, 680).size, 123);
});

test("Every face has its own space for the confirmation, regardless of which one is selected", () => {
  for (const [w, h] of sizes) {
    const d = dimensions(w, h);
    assert.ok(d.label >= 44);
    const height = d.size * 1.4 + d.label;
    for (let n = 1; n <= 6; ++n) {
      const slots = spread(d, n);
      for (const [i, card] of slots.entries()) {
        const context = [w, h, n, i].join(", ");
        assert.ok(card.x >= -w / 2 + 3 && card.x + d.size <= w / 2 - 3, context);
        assert.ok(card.y >= 0 && card.y + height + 24 < h, context);
        for (const other of slots.slice(i + 1)) {
          assert.ok(Math.abs(card.x - other.x) >= d.size + 6 || Math.abs(card.y - other.y) >= height + 6, context);
        }
      }
    }
  }
});
