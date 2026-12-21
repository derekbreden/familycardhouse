// Build crossing words (up to 7 letters) from the opponent's rack and the public board.
// Searches every occurrence of each anchor letter while keeping side-squares clear of
// accidental side words. The engine still scores and verifies every submitted play.
export function tileMove({ state: { board, my_rack: rack } }, words) {
  const tileChar = (t) => (t?.assigned_letter || t?.letter || '').toUpperCase();
  const at = (r, c) => tileChar(board[r]?.[c]?.tile);
  const anchors = board.flat().filter((cell) => cell.tile);
  const opening = !anchors.length;
  if (opening) anchors.push(board[7][7]);
  let best = null;
  let score = 0;

  for (const { row, col, tile } of anchors) {
    const anchorChar = opening ? '' : tileChar(tile);
    if (!opening && !anchorChar) continue;
    for (const [dr, dc] of [[0, 1], [1, 0]]) {
      if (!opening && (at(row - dr, col - dc) || at(row + dr, col + dc))) continue;
      const clear = (sign) => {
        let n = 0;
        while (n < 6) {
          const r = row + sign * (n + 1) * dr;
          const c = col + sign * (n + 1) * dc;
          if (!board[r]?.[c] || at(r, c) || at(r + dc, c + dr) || at(r - dc, c - dr) || at(r + sign * dr, c + sign * dc)) break;
          n++;
        }
        return n;
      };
      const left = clear(-1);
      const right = clear(1);
      if (!left && !right) continue;

      for (const word of words) {
        if (word.length < 2 || word.length > 7 || word.length > left + right + 1) continue;
        // Collect all valid anchor alignments (every occurrence of anchorChar in word!)
        const offsets = [];
        if (opening) {
          const mid = Math.floor(word.length / 2);
          if (mid <= left && word.length - mid - 1 <= right) offsets.push(mid);
        } else {
          for (let pos = word.indexOf(anchorChar); pos >= 0; pos = word.indexOf(anchorChar, pos + 1)) {
            if (pos <= left && word.length - pos - 1 <= right) offsets.push(pos);
          }
        }
        for (const offset of offsets) {
          const pool = [...rack];
          const placements = [];
          let value = 0;
          for (let i = 0; i < word.length; i++) {
            if (!opening && i === offset) continue;
            const ch = word[i];
            let idx = pool.findIndex((t) => t.letter && t.letter.toUpperCase() === ch);
            if (idx < 0) idx = pool.findIndex((t) => !t.letter);
            if (idx < 0) break;
            const [t] = pool.splice(idx, 1);
            value += (t.points || 0) + 1;
            placements.push({
              tile_id: t.id,
              row: row + (i - offset) * dr,
              col: col + (i - offset) * dc,
              assigned_letter: t.letter ? undefined : ch,
            });
          }
          if (placements.length === word.length - (opening ? 0 : 1) && value > score) {
            best = placements;
            score = value;
          }
        }
      }
    }
  }
  return best ? { action: 'play_tiles', placements: best } : { action: 'pass' };
}
