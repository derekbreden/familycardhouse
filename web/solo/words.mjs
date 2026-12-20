// Build short crossing words from the opponent's rack and the public board.
// Search through a single existing letter, keeping the other squares clear
// of side words. The game still scores and checks the submitted play.
export function tileMove({ state: { board, my_rack: rack } }, words) {
  const at = (r, c) => board[r]?.[c]?.tile?.letter;
  const anchors = board.flat().filter(cell => cell.tile);
  const opening = !anchors.length;
  if (opening) anchors.push(board[7][7]);
  let best, score = 0;
  for (const { row, col, tile } of anchors) {
    for (const [dr, dc] of [[0, 1], [1, 0]]) {
      if (!opening && (at(row - dr, col - dc) || at(row + dr, col + dc))) continue;
      const clear = sign => {
        let n = 0;
        while (n < 4) {
          const r = row + sign * (n + 1) * dr, c = col + sign * (n + 1) * dc;
          if (!board[r]?.[c] || at(r, c) || at(r + dc, c + dr) || at(r - dc, c - dr) || at(r + sign * dr, c + sign * dc)) break;
          n++;
        }
        return n;
      };
      const left = clear(-1), right = clear(1);
      if (!left && !right) continue;
      for (const word of words) {
        if (word.length > left + right + 1) continue;
        const offset = opening ? Math.floor(word.length / 2) : word.indexOf(tile.letter);
        if (offset < 0 || offset > left || word.length - offset - 1 > right) continue;
        const pool = [...rack], placements = [];
        let value = 0;
        for (let i = 0; i < word.length; i++) {
          if (!opening && i === offset) continue;
          let idx = pool.findIndex(t => t.letter === word[i]);
          if (idx < 0) idx = pool.findIndex(t => !t.letter);
          if (idx < 0) break;
          const [t] = pool.splice(idx, 1);
          value += t.points + 1;
          placements.push({
            tile_id: t.id, row: row + (i - offset) * dr, col: col + (i - offset) * dc,
            assigned_letter: t.letter ? undefined : word[i],
          });
        }
        if (value > score && placements.length === word.length - (opening ? 0 : 1)) {
          best = placements;
          score = value;
        }
      }
    }
  }
  return best ? { action: 'play_tiles', placements: best } : { action: 'pass' };
}
