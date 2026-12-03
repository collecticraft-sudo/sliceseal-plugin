// Verifica che un STL esportato contenga la firma nascosta.
// Conta i gusci (parti connesse) della mesh: un modello firmato ha il guscio esterno piu'
// uno o piu' gusci interni (le cavita' del logo/testo) orientati al contrario.
//
// Uso: node verifica_firma.js <modello_firmato.stl> [<modello_originale.stl>]
const { readStl } = require('./stl_info');

function analyze(file) {
  const { tris } = readStl(file);
  const n = tris.length / 9;
  // salda i vertici coincidenti
  const ids = new Map();
  const vid = new Int32Array(n * 3);
  for (let i = 0; i < n * 3; i++) {
    const k = `${tris[i * 3].toFixed(4)},${tris[i * 3 + 1].toFixed(4)},${tris[i * 3 + 2].toFixed(4)}`;
    let id = ids.get(k);
    if (id === undefined) { id = ids.size; ids.set(k, id); }
    vid[i] = id;
  }
  // union-find sui triangoli tramite vertici condivisi
  const parent = new Int32Array(ids.size).map((_, i) => i);
  const find = x => { while (parent[x] !== x) { parent[x] = parent[parent[x]]; x = parent[x]; } return x; };
  for (let t = 0; t < n; t++) {
    const a = find(vid[t * 3]);
    for (let e = 1; e < 3; e++) { const b = find(vid[t * 3 + e]); if (a !== b) parent[b] = a; }
  }
  const shells = new Map();
  for (let t = 0; t < n; t++) {
    const r = find(vid[t * 3]);
    let s = shells.get(r);
    if (!s) { s = { tris: 0, vol: 0, min: [Infinity, Infinity, Infinity], max: [-Infinity, -Infinity, -Infinity] }; shells.set(r, s); }
    const o = t * 9;
    const [ax, ay, az, bx, by, bz, cx, cy, cz] = tris.slice(o, o + 9);
    s.vol += (ax * (by * cz - bz * cy) - ay * (bx * cz - bz * cx) + az * (bx * cy - by * cx)) / 6;
    s.tris++;
    for (let v = 0; v < 3; v++) for (let k = 0; k < 3; k++) {
      s.min[k] = Math.min(s.min[k], tris[o + v * 3 + k]); s.max[k] = Math.max(s.max[k], tris[o + v * 3 + k]);
    }
  }
  const list = [...shells.values()].sort((a, b) => Math.abs(b.vol) - Math.abs(a.vol));
  const volume = list.reduce((acc, s) => acc + s.vol, 0);
  // guscio di appartenenza di ogni triangolo (per la parete minima)
  const shellOf = new Int32Array(n);
  const order = new Map(list.map((s, i) => [s, i]));
  for (let t = 0; t < n; t++) shellOf[t] = order.get(shells.get(find(vid[t * 3])));
  return { triangles: n, shells: list, volume, tris, shellOf };
}

// Distanza punto-triangolo (Ericson, Real-Time Collision Detection).
function pointTriangleDistance(p, a, b, c) {
  const sub = (u, v) => [u[0] - v[0], u[1] - v[1], u[2] - v[2]];
  const dot = (u, v) => u[0] * v[0] + u[1] * v[1] + u[2] * v[2];
  const ab = sub(b, a), ac = sub(c, a), ap = sub(p, a);
  const d1 = dot(ab, ap), d2 = dot(ac, ap);
  let q;
  if (d1 <= 0 && d2 <= 0) q = a;
  else {
    const bp = sub(p, b), d3 = dot(ab, bp), d4 = dot(ac, bp);
    if (d3 >= 0 && d4 <= d3) q = b;
    else {
      const vc = d1 * d4 - d3 * d2;
      if (vc <= 0 && d1 >= 0 && d3 <= 0) { const v = d1 / (d1 - d3); q = [a[0] + v * ab[0], a[1] + v * ab[1], a[2] + v * ab[2]]; }
      else {
        const cp = sub(p, c), d5 = dot(ab, cp), d6 = dot(ac, cp);
        if (d6 >= 0 && d5 <= d6) q = c;
        else {
          const vb = d5 * d2 - d1 * d6;
          if (vb <= 0 && d2 >= 0 && d6 <= 0) { const w = d2 / (d2 - d6); q = [a[0] + w * ac[0], a[1] + w * ac[1], a[2] + w * ac[2]]; }
          else {
            const va = d3 * d6 - d5 * d4;
            if (va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0) {
              const w = (d4 - d3) / ((d4 - d3) + (d5 - d6));
              q = [b[0] + w * (c[0] - b[0]), b[1] + w * (c[1] - b[1]), b[2] + w * (c[2] - b[2])];
            } else {
              const den = 1 / (va + vb + vc), v = vb * den, w = vc * den;
              q = [a[0] + ab[0] * v + ac[0] * w, a[1] + ab[1] * v + ac[1] * w, a[2] + ab[2] * v + ac[2] * w];
            }
          }
        }
      }
    }
  }
  return Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]);
}

// Distanza minima tra i vertici delle cavita' e la superficie esterna (guscio 0).
function minWall(a, maxSearch = 10) {
  const { tris, shellOf } = a;
  const n = tris.length / 9;
  const cell = 2.0;
  const grid = new Map();
  const key = (x, y, z) => `${x},${y},${z}`;
  const V = (t, k) => [tris[t * 9 + k * 3], tris[t * 9 + k * 3 + 1], tris[t * 9 + k * 3 + 2]];
  for (let t = 0; t < n; t++) {
    if (shellOf[t] !== 0) continue;
    const vs = [V(t, 0), V(t, 1), V(t, 2)];
    const lo = [0, 1, 2].map(i => Math.floor(Math.min(vs[0][i], vs[1][i], vs[2][i]) / cell));
    const hi = [0, 1, 2].map(i => Math.floor(Math.max(vs[0][i], vs[1][i], vs[2][i]) / cell));
    for (let x = lo[0]; x <= hi[0]; x++) for (let y = lo[1]; y <= hi[1]; y++) for (let z = lo[2]; z <= hi[2]; z++) {
      const k = key(x, y, z);
      if (!grid.has(k)) grid.set(k, []);
      grid.get(k).push(t);
    }
  }
  let best = Infinity;
  const r = Math.ceil(maxSearch / cell);
  for (let t = 0; t < n; t++) {
    if (shellOf[t] === 0) continue;
    for (let k = 0; k < 3; k++) {
      const p = V(t, k);
      const c = p.map(v => Math.floor(v / cell));
      const seen = new Set();
      for (let x = -r; x <= r; x++) for (let y = -r; y <= r; y++) for (let z = -r; z <= r; z++) {
        const list = grid.get(key(c[0] + x, c[1] + y, c[2] + z));
        if (!list) continue;
        for (const u of list) {
          if (seen.has(u)) continue;
          seen.add(u);
          const d = pointTriangleDistance(p, V(u, 0), V(u, 1), V(u, 2));
          if (d < best) best = d;
        }
      }
    }
  }
  return best;
}

const [signed, original] = process.argv.slice(2);
if (!signed) {
  console.error('Uso: node verifica_firma.js <modello_firmato.stl> [<modello_originale.stl>]');
  process.exit(1);
}
const a = analyze(signed);
const outer = a.shells[0];
const cavities = a.shells.slice(1).filter(s => s.vol < 0);
console.log(`File: ${signed}`);
console.log(`Triangoli: ${a.triangles}, gusci: ${a.shells.length}, volume netto: ${a.volume.toFixed(1)} mm3`);
console.log(`Ingombro: ${outer.max.map((m, i) => (m - outer.min[i]).toFixed(1)).join(' x ')} mm`);
if (cavities.length === 0) {
  console.log('RISULTATO: NESSUNA CAVITA\' INTERNA -> la firma NON e\' presente nel file.');
  process.exitCode = 2;
} else {
  const cavVol = cavities.reduce((acc, s) => acc - s.vol, 0);
  const zs = cavities.map(s => [s.min[2], s.max[2]]);
  const zMin = Math.min(...zs.map(z => z[0])), zMax = Math.max(...zs.map(z => z[1]));
  console.log(`RISULTATO: FIRMA PRESENTE -> ${cavities.length} cavita' interne, ${cavVol.toFixed(1)} mm3 scavati, tra Z ${zMin.toFixed(1)} e ${zMax.toFixed(1)} mm (dalla base del file).`);
  const wall = minWall(a);
  if (wall === Infinity) {
    console.log('Parete minima: oltre 10 mm.');
  } else {
    console.log(`Parete minima tra firma e superficie: ${wall.toFixed(2)} mm${wall < 1 ? '  ATTENZIONE: la firma e\' quasi in superficie' : ''}`);
  }
}
if (original) {
  const b = analyze(original);
  console.log(`Originale: volume ${b.volume.toFixed(1)} mm3 -> differenza ${(b.volume - a.volume).toFixed(1)} mm3`);
}
