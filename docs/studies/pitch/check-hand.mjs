// Run on demand while the first trick is waiting for you.
export function checkHand() {
  const cards = [...document.querySelectorAll(".held:enabled")];
  if (cards.length !== 6) throw new Error("Open the first trick before playing a card.");
  const raised = document.querySelector(".raised");
  const clear = () => document.querySelector("#field").click();
  const hit = (x, y) => document.elementFromPoint(x, y);
  const finish = () => document.querySelector("#hand").getAnimations({ subtree: true }).forEach(a => a.finish());
  const size = (card) => {
    const art = card.querySelector(".paper");
    const style = getComputedStyle(art);
    const rank = art.lastElementChild.firstElementChild.getBoundingClientRect();
    return [style.width, style.height, rank.width.toFixed(2), rank.height.toFixed(2)];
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
          if (String(size(other)) !== String(original[i])) throw new Error("Face or rank resized at " + i);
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
    return { width: innerWidth, height: innerHeight, paper: original[0].slice(0, 2), checked };
  } finally {
    clear();
    raised?.click();
    finish();
  }
}
