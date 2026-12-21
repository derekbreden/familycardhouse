// Leave a full press target above every face, even before a card is chosen.
export function dimensions(width, height) {
  const short = height < 500 && width > height;
  const rows = !short && (width < 750 || width < 965 && height > width * 1.24) ? 2 : 1;
  const margin = rows === 2 ? 10 : 14;
  const columns = 6 / rows;
  const available = width - margin * 2;
  const fit = (available - (columns - 1) * 8) / columns;
  const desired = rows === 2 ? Math.min(width < 620 ? 116 : 150, height < 710 ? height * .144 : height * .165)
    : short ? Math.max(76, Math.min(116, (height - 220) / 1.4))
    : Math.max(116, Math.min(150, Math.max(height * .17, width * .13), height * .19));
  const size = Math.floor(Math.min(fit, desired));
  const gap = Math.min(size * .16, (available - size * columns) / (columns - 1));
  const label = Math.max(44, Math.round(size * .35));
  const rowPitch = size * 1.4 + label + 11;
  return { size, gap, label, rowPitch, rows, short };
}

export function spread({ size, gap, rows, rowPitch }, count) {
  const upper = rows === 2 ? Math.max(0, count - 3) : 0;
  return Array.from({ length: count }, (_, i) => {
    const top = i < upper;
    const total = top ? upper : count - upper;
    const index = top ? i : i - upper;
    return {
      x: (index - (total - 1) / 2) * (size + gap) - size / 2,
      y: top ? rowPitch : 0,
    };
  });
}
