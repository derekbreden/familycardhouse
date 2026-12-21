// Run on demand while the first trick is waiting for you.
export function checkHand() {
  const cards = [...document.querySelectorAll(".held:enabled")];
  if (cards.length !== 6) throw new Error("Open the first trick before playing a card.");
  const chosen = document.querySelector(".chosen");
  const chairs = [...document.querySelectorAll(".seat")];
  const frames = chairs.map(chair => chair.querySelector(".camera").getBoundingClientRect());
  const [first] = frames;
  if (frames.length !== 4 || frames.some(r => !r.width || r.width !== first.width || r.height !== first.height)) {
    throw new Error("The video frames differ in size");
  }
  const counts = { Grandpa: 5, May: 5, Frank: 5, Jo: 5 };
  for (const chair of chairs) {
    const cardsLeft = chair.querySelectorAll(".back");
    if (cardsLeft.length !== counts[chair.id]) throw new Error("Wrong hand count for " + chair.id);
    const label = chair.querySelector(".backs").getAttribute("aria-label");
    if (label !== chair.id + " has 5 cards left") throw new Error("Wrong accessible count for " + chair.id);
    for (const back of cardsLeft) {
      const r = back.getBoundingClientRect();
      const top = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2);
      if (top?.closest(".back") !== back) throw new Error("Covered back at " + chair.id);
    }
  }
  const bid = document.querySelector("#Grandpa #bid");
  const turn = document.querySelector("#self .turn");
  if (!bid || !turn || document.querySelectorAll(".turn").length !== 1) {
    throw new Error("The bidder and the active player need distinct seats");
  }
  for (const el of [bid, turn, ...document.querySelectorAll(".camera")]) {
    const r = el.getBoundingClientRect();
    const inset = el === turn ? 9 : 6;
    for (const x of [r.left + inset, r.right - inset]) {
      for (const y of [r.top + inset, r.bottom - inset]) {
        if (!el.contains(document.elementFromPoint(x, y))) throw new Error("Covered " + el.textContent.trim());
      }
    }
  }
  const clear = () => document.querySelector("#field").click();
  const hit = (x, y) => document.elementFromPoint(x, y);
  const finish = () => document.querySelector("#hand").getAnimations({ subtree: true }).forEach(a => a.finish());
  const size = (card) => {
    const art = card.querySelector(".paper");
    const style = getComputedStyle(art);
    const rank = art.lastElementChild.firstElementChild.getBoundingClientRect();
    const { x, y } = art.getBoundingClientRect();
    return [style.width, style.height, rank.width.toFixed(2), rank.height.toFixed(2), x, y];
  };
  let checked = 0;
  try {
    clear();
    finish();
    const original = cards.map(size);
    for (const prior of [null, ...cards]) {
      for (const [index, card] of cards.entries()) {
        if (prior === card) continue;
        clear();
        prior?.click();
        finish();
        const before = card.getBoundingClientRect();
        const points = [];
        for (let y = Math.ceil(before.top); y < before.bottom; y += 5) {
          let left = Math.floor(before.left), right = Math.ceil(before.right);
          while (left <= right && hit(left, y) !== card) left++;
          if (left > right) continue;
          while (hit(right, y) !== card) right--;
          points.push([left, y], [Math.round((right + left) / 2), y], [right, y]);
        }
        if (!points.length) throw new Error("Card unreachable at " + index);
        card.click();
        finish();
        for (const [i, other] of cards.entries()) {
          if (String(size(other)) !== String(original[i])) throw new Error("Face or rank moved or resized at " + i);
        }
        const { left, top, right, bottom } = card.getBoundingClientRect();
        if (left < 0 || right > innerWidth || top < 0 || bottom > innerHeight) {
          throw new Error("Part of the action left the screen at " + index);
        }
        for (const [x, y] of points) {
          if (hit(x, y) !== card) throw new Error("Lost the second press at " + [x, y]);
          checked++;
        }
      }
    }
    return { width: innerWidth, height: innerHeight, cameras: [first.width, first.height], paper: original[0].slice(0, 2), checked };
  } finally {
    clear();
    chosen?.click();
    finish();
  }
}
