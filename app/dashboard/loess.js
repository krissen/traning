// R's loess() at its defaults (degree 2, tricube weights), fitted directly at
// every point instead of R's interpolation between vertices.

// Solves a small linear system; a direction without support gets 0.
function solve(matrix, vector) {
  const n = vector.length;
  const rows = matrix.map((row, i) => [...row, vector[i]]);
  for (let col = 0; col < n; col += 1) {
    let pivot = col;
    for (let r = col + 1; r < n; r += 1) if (Math.abs(rows[r][col]) > Math.abs(rows[pivot][col])) pivot = r;
    [rows[col], rows[pivot]] = [rows[pivot], rows[col]];
    if (Math.abs(rows[col][col]) < 1e-10) continue;
    for (let r = 0; r < n; r += 1) {
      if (r === col) continue;
      const factor = rows[r][col] / rows[col][col];
      for (let c = col; c <= n; c += 1) rows[r][c] -= factor * rows[col][c];
    }
  }
  return rows.map((row, i) => (Math.abs(row[i]) < 1e-10 ? 0 : row[n] / row[i]));
}

// points: [x, y] sorted by x. Returns `steps` points of the curve.
export function loess(points, span, steps = 80) {
  const n = points.length;
  const q = Math.max(3, Math.min(n, Math.floor(n * span)));
  const first = points[0][0];
  const width = points[n - 1][0] - first;
  let low = 0;
  return Array.from({ length: steps }, (_, step) => {
    const x0 = first + (width * step) / (steps - 1);
    while (low + q < n && points[low + q][0] - x0 < x0 - points[low][0]) low += 1;
    const h = Math.max(x0 - points[low][0], points[low + q - 1][0] - x0) || 1;
    const s = [0, 0, 0, 0, 0];
    const t = [0, 0, 0];
    for (let i = low; i < low + q; i += 1) {
      const u = (points[i][0] - x0) / h;
      const w = Math.abs(u) < 1 ? (1 - Math.abs(u) ** 3) ** 3 : 0;
      for (let p = 0; p < 5; p += 1) s[p] += w * u ** p;
      for (let p = 0; p < 3; p += 1) t[p] += w * u ** p * points[i][1];
    }
    const [value] = solve([[s[0], s[1], s[2]], [s[1], s[2], s[3]], [s[2], s[3], s[4]]], t);
    return [x0, value];
  });
}
