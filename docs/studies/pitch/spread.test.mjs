import test from "node:test";
import assert from "node:assert/strict";
import { dimensions, spread } from "./spread.mjs";

const sizes = [
  [320, 568], [375, 667], [360, 740], [390, 710], [390, 844], [430, 932],
  [568, 320], [667, 375], [844, 390], [768, 1024], [820, 1180], [1024, 768],
  [1194, 834], [1280, 800], [1440, 900],
];

test("The 116 px study face fits on the phone in either orientation", () => {
  for (const [w, h] of [[390, 844], [844, 390], [1280, 800], [1194, 834]]) {
    assert.ok(dimensions(w, h).size >= 116);
  }
});

test("A different card may already be raised when the player changes their mind", () => {
  for (const [w, h] of sizes) {
    const d = dimensions(w, h);
    for (let n = 1; n <= 6; ++n) {
      for (let prior = -1; prior < n; ++prior) {
        const start = spread(d, n, prior);
        for (let i = 0; i < n; ++i) {
          if (prior === i) continue;
          const after = spread(d, n, i)[i];
          const old = start[i], next = start[i + 1];
          const edge = i + 1 === prior ? d.edge : 0;
          const right = next && Math.abs(old.y - next.y) < d.size
            ? Math.min(old.x + d.size, next.x - edge)
            : old.x + d.size;
          const context = [w, h, n, prior, i].join(", ");
          assert.equal(old.tilt, after.tilt);
          assert.ok(right - old.x >= d.size * .34, "Index covered at " + context);
          assert.ok(old.x >= after.x - d.edge - .001, "Lost left edge at " + context);
          assert.ok(right <= after.x + d.size + d.edge + .001, "Lost right edge at " + context);
          assert.ok(old.y >= after.y - d.lift - d.edge, "Lost top edge at " + context);
          assert.ok(old.y <= after.y + d.edge, "Lost bottom edge at " + context);
        }
      }
    }
  }
});
