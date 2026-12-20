// Only the viewport sets the size of a face. Keep it through the last trick.
export function dimensions(width, height) {
  const short = height < 500 && width > height;
  const twoRows = width < 620 && height >= 710;
  let size;
  if (twoRows) size = Math.min(116, Math.floor((width - 38) / 3));
  else if (short) size = Math.min(116, Math.max(76, Math.floor((height - 220) / 1.4)));
  else if (width < 620) size = Math.max(80, Math.min(116, Math.round(width * 0.255)));
  else size = Math.round(Math.min(150, Math.max(116, height * 0.17)));
  const edge = size >= 120 ? 8 : 6;
  const lift = Math.max(44, Math.round(size * 0.41));
  const margin = width < 620 ? 10 : short ? 14 : 26;
  const rowPitch = twoRows ? size * 1.4 + Math.min(lift + 16, Math.max(12, height - 782)) : 0;
  return { size, edge, lift, space: width - 2 * margin, rowPitch, short };
}

function row({ size, space, edge, short, rowPitch }, count, chosen) {
  const step = count < 2 ? 0 : Math.min(size * 1.16, (space - size) / (count - 1));
  const start = -(size + step * (count - 1)) / 2;
  const open = count > 2 && step < size + edge && chosen >= 0 && chosen < count - 1;
  const arc = !short && !rowPitch && step > size + edge * 2;
  return Array.from({ length: count }, (_, i) => {
    const offset = i - (count - 1) / 2;
    let x = start + i * step;
    if (open) {
      // Reserve a full face at the end and a full framed face at the selection.
      // Every exposed strip stays inside its card's eventual confirmation target.
      const strip = (space - 2 * (size + edge)) / (count - 2);
      if (i < chosen) x = start + i * strip;
      if (i === chosen) x = start + i * strip + edge;
      if (i > chosen) x = start + (i - 1) * strip + size + 2 * edge;
    }
    return { x, y: arc ? 1.65 * offset ** 2 : 0, tilt: arc ? offset * 1.45 : 0 };
  });
}

export function spread(d, count, chosen = -1) {
  if (!d.rowPitch || count <= 3) return row(d, count, chosen);
  const top = count - 3;
  // When the two rows sit close together, borrow the upper row's unused
  // lift space. The lower card can rise without covering the upper card.
  const room = d.size * 1.4 + d.lift + d.edge + 6;
  const pitch = chosen >= top ? Math.max(room, d.rowPitch) : d.rowPitch;
  const above = row(d, top, chosen).map(slot => ({ ...slot, y: -pitch }));
  return [...above, ...row(d, 3, chosen - top)];
}
