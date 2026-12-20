// Byte-mode QR, level M. Four modules of white space are part of the SVG so
// neither dark appearance nor printing can obscure the finder patterns.
const formats = [
  // version, alignment centers, data codewords per block, parity per block
  [4, [6, 26], [32, 32], 18],
  [6, [6, 34], [27, 27, 27, 27], 16],
  [12, [6, 32, 58], [36, 36, 36, 36, 36, 36, 37, 37], 22],
];

function multiply(a, b) {
  let result = 0;
  while (b) {
    if (b & 1) result ^= a;
    a = (a << 1) ^ (a & 128 ? 0x11d : 0);
    b >>= 1;
  }
  return result;
}

function parity(block, length) {
  let generator = [1];
  let root = 1;
  for (let i = 0; i < length; i++) {
    generator.push(0);
    for (let j = i + 1; j > 0; j--) generator[j] ^= multiply(generator[j - 1], root);
    root = multiply(root, 2);
  }
  const result = [...block, ...Array(length).fill(0)];
  for (let i = 0; i < block.length; i++) {
    const first = result[i];
    for (let j = 0; j <= length; j++) result[i + j] ^= multiply(generator[j], first);
  }
  return result.slice(block.length);
}

function codewords(bytes, [version, , sizes, checks]) {
  const bits = [];
  const push = (value, n) => {
    for (let i = n - 1; i >= 0; i--) bits.push((value >> i) & 1);
  };
  push(4, 4);
  push(bytes.length, version < 10 ? 8 : 16);
  for (const byte of bytes) push(byte, 8);
  push(0, 4);
  const data = [];
  for (let i = 0; i < bits.length; i += 8) {
    data.push(bits.slice(i, i + 8).reduce((a, b) => a * 2 + b));
  }
  const capacity = sizes.reduce((a, b) => a + b);
  for (let i = 0; data.length < capacity; i++) data.push(i % 2 ? 0x11 : 0xec);
  const blocks = sizes.map(size => data.splice(0, size));
  const out = [];
  for (const group of [blocks, blocks.map(block => parity(block, checks))]) {
    for (let i = 0; i < group.at(-1).length; i++) {
      for (const block of group) if (i < block.length) out.push(block[i]);
    }
  }
  return out;
}

function encoded(value, length, generator) {
  let rem = value;
  for (let i = 0; i < length; i++) {
    rem = (rem << 1) ^ (rem >> (length - 1) ? generator : 0);
  }
  return (value << length) | rem;
}

const masks = [
  (x, y) => (x + y) % 2,
  (_, y) => y % 2,
  x => x % 3,
  (x, y) => (x + y) % 3,
  (x, y) => (Math.floor(y / 2) + Math.floor(x / 3)) % 2,
  (x, y) => x * y % 2 + x * y % 3,
  (x, y) => (x * y % 2 + x * y % 3) % 2,
  (x, y) => ((x + y) % 2 + x * y % 3) % 2,
];

function matrix([version, centers], words, mask) {
  const n = 17 + 4 * version;
  const rows = Array.from({ length: n }, () => Array(n).fill(null));
  const set = (x, y, dark) => { rows[y][x] = Number(dark); };
  for (let i = 0; i < n; i++) {
    set(i, 6, !(i % 2));
    set(6, i, !(i % 2));
  }
  function rings(cx, cy, radius) {
    for (let y = Math.max(0, cy - radius); y <= Math.min(n - 1, cy + radius); y++) {
      for (let x = Math.max(0, cx - radius); x <= Math.min(n - 1, cx + radius); x++) {
        const d = Math.max(Math.abs(x - cx), Math.abs(y - cy));
        set(x, y, radius === 4 ? d !== 4 && d !== 2 : d !== 1);
      }
    }
  }
  rings(3, 3, 4);
  rings(n - 4, 3, 4);
  rings(3, n - 4, 4);
  for (const x of centers) for (const y of centers) {
    if (x === 6 && (y === 6 || y === n - 7) || y === 6 && x === n - 7) continue;
    rings(x, y, 2);
  }
  if (version >= 7) {
    const bits = encoded(version, 12, 0x1f25);
    for (let i = 0; i < 18; i++) {
      const a = n - 11 + i % 3, b = Math.floor(i / 3);
      set(a, b, bits >> i & 1);
      set(b, a, bits >> i & 1);
    }
  }
  const format = encoded(mask, 10, 0x537) ^ 0x5412;
  for (let i = 0; i < 15; i++) {
    const bit = format >> i & 1;
    if (i <= 7) set(8, i < 6 ? i : i + 1, bit);
    else set(i === 8 ? 7 : 14 - i, 8, bit);
    if (i < 8) set(n - i - 1, 8, bit);
    else set(8, n - 15 + i, bit);
  }
  set(8, n - 8, 1);
  let p = 0, up = true;
  for (let right = n - 1; right > 0; right -= 2) {
    if (right === 6) right--;
    for (let i = 0; i < n; i++) {
      const y = up ? n - 1 - i : i;
      for (let x = right; x >= right - 1; x--) {
        if (rows[y][x] !== null) continue;
        const bit = (words[p >> 3] >> (7 - p % 8)) & 1;
        set(x, y, bit ^ Number(masks[mask](x, y) === 0));
        p++;
      }
    }
    up = !up;
  }
  return rows;
}

function penalty(rows) {
  const n = rows.length;
  let score = 0, dark = 0;
  for (let y = 0; y < n; y++) {
    const row = rows[y];
    for (const line of [row, rows.map(r => r[y])]) {
      let run = 1;
      for (let x = 1; x < n; x++) {
        run = line[x] === line[x - 1] ? run + 1 : 1;
        if (run >= 5) score += run === 5 ? 3 : 1;
      }
      score += 40 * (line.join('').match(/(?=10111010000|00001011101)/g)?.length || 0);
    }
    for (let x = 0; x < n; x++) {
      dark += row[x];
      if (x && y && row[x] === row[x - 1] && row[x] === rows[y - 1][x] && row[x] === rows[y - 1][x - 1]) score += 3;
    }
  }
  return score + 10 * Math.floor(Math.abs(20 * dark / (n * n) - 10));
}

export function linkQR(url) {
  const bytes = new TextEncoder().encode(url);
  const format = formats.find(([v, , blocks]) => bytes.length + (v < 10 ? 2 : 3) <= blocks.reduce((a, b) => a + b));
  if (!format) return null;
  const words = codewords(bytes, format);
  let best, min = Infinity;
  for (let mask = 0; mask < 8; mask++) {
    const rows = matrix(format, words, mask);
    const cost = penalty(rows);
    if (cost < min) { best = rows; min = cost; }
  }
  const side = best.length + 8;
  let path = '';
  best.forEach((row, y) => row.forEach((dark, x) => {
    if (dark) path += 'M' + (x + 4) + ' ' + (y + 4) + 'h1v1h-1z';
  }));
  const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
  svg.setAttribute('viewBox', '0 0 ' + side + ' ' + side);
  svg.setAttribute('shape-rendering', 'crispEdges');
  svg.setAttribute('role', 'img');
  svg.setAttribute('aria-label', 'Scan to join');
  svg.innerHTML = '<rect width="100%" height="100%" fill="white"/><path fill="#0b251e" d="' + path + '"/>';
  return svg;
}
