// Controlla se un STL ha auto-intersezioni (triangoli che si attraversano).
// L'export STL di PrusaSlicer rifiuta la sottrazione booleana se una parte si auto-interseca:
// su questi modelli va usato esporta_firmato (che non fa operazioni booleane).
//
// Uso: node controlla_mesh.js <modello.stl>
// Uscita: 0 = mesh pulita, 3 = auto-intersezioni trovate.
const { readStl } = require('./stl_info');

function weld(tris) {
  const n = tris.length / 9;
  const ids = new Map();
  const verts = [];
  const idx = new Int32Array(n * 3);
  for (let i = 0; i < n * 3; i++) {
    const x = tris[i * 3], y = tris[i * 3 + 1], z = tris[i * 3 + 2];
    const k = `${x.toFixed(5)},${y.toFixed(5)},${z.toFixed(5)}`;
    let id = ids.get(k);
    if (id === undefined) { id = verts.length / 3; ids.set(k, id); verts.push(x, y, z); }
    idx[i] = id;
  }
  return { verts: Float64Array.from(verts), idx, n };
}

const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

// Test di intersezione triangolo-triangolo (Moller), casi complanari ignorati.
function triTri(p, q, eps) {
  const n2 = cross(sub(q[1], q[0]), sub(q[2], q[0]));
  const l2 = Math.hypot(...n2);
  if (l2 < 1e-12) return false;
  const d2 = -dot(n2, q[0]);
  const dp = p.map(v => (dot(n2, v) + d2) / l2);
  // conta solo gli attraversamenti veri: ogni triangolo deve avere vertici strettamente da
  // entrambe le parti del piano dell'altro (contatti, giunzioni a T e complanari non contano)
  const crosses = d => d.some(x => x > eps) && d.some(x => x < -eps);
  if (!crosses(dp)) return false;
  const n1 = cross(sub(p[1], p[0]), sub(p[2], p[0]));
  const l1 = Math.hypot(...n1);
  if (l1 < 1e-12) return false;
  const d1 = -dot(n1, p[0]);
  const dq = q.map(v => (dot(n1, v) + d1) / l1);
  if (!crosses(dq)) return false;
  const dir = cross(n1, n2);
  const ax = Math.abs(dir[0]) > Math.abs(dir[1]) ? (Math.abs(dir[0]) > Math.abs(dir[2]) ? 0 : 2) : (Math.abs(dir[1]) > Math.abs(dir[2]) ? 1 : 2);
  function interval(t, d) {
    // vertice isolato = quello con segno diverso dagli altri due
    let i = 0;
    if ((d[0] > 0) === (d[1] > 0)) i = 2; else if ((d[0] > 0) === (d[2] > 0)) i = 1; else i = 0;
    const a = (i + 1) % 3, b = (i + 2) % 3;
    const pr = v => v[ax];
    const ta = pr(t[a]) + (pr(t[i]) - pr(t[a])) * d[a] / (d[a] - d[i] || 1e-30);
    const tb = pr(t[b]) + (pr(t[i]) - pr(t[b])) * d[b] / (d[b] - d[i] || 1e-30);
    return ta < tb ? [ta, tb] : [tb, ta];
  }
  const [a0, a1] = interval(p, dp), [b0, b1] = interval(q, dq);
  return a1 > b0 + eps && b1 > a0 + eps;
}

function check(file) {
  const { tris } = readStl(file);
  const { verts, idx, n } = weld(tris);
  const V = i => [verts[i * 3], verts[i * 3 + 1], verts[i * 3 + 2]];
  const bbMin = [Infinity, Infinity, Infinity], bbMax = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < verts.length; i++) { const a = i % 3; bbMin[a] = Math.min(bbMin[a], verts[i]); bbMax[a] = Math.max(bbMax[a], verts[i]); }
  const diag = Math.hypot(...bbMax.map((m, a) => m - bbMin[a]));
  // tolleranza quasi nulla: CGAL usa predicati esatti, solo gli attraversamenti veri contano
  const eps = 1e-9;
  const cellSize = Math.max(diag / 150, 0.5);
  const grid = new Map();
  const tmin = new Float64Array(n * 3), tmax = new Float64Array(n * 3);
  for (let t = 0; t < n; t++) {
    for (let a = 0; a < 3; a++) {
      const vs = [0, 1, 2].map(k => verts[idx[t * 3 + k] * 3 + a]);
      tmin[t * 3 + a] = Math.min(...vs); tmax[t * 3 + a] = Math.max(...vs);
    }
    const c0 = [0, 1, 2].map(a => Math.floor((tmin[t * 3 + a] - bbMin[a]) / cellSize));
    const c1 = [0, 1, 2].map(a => Math.floor((tmax[t * 3 + a] - bbMin[a]) / cellSize));
    for (let x = c0[0]; x <= c1[0]; x++) for (let y = c0[1]; y <= c1[1]; y++) for (let z = c0[2]; z <= c1[2]; z++) {
      const key = (x * 1024 + y) * 1024 + z;
      let list = grid.get(key);
      if (!list) grid.set(key, list = []);
      list.push(t);
    }
  }
  let found = 0;
  const examples = [];
  const seen = new Set();
  for (const list of grid.values()) {
    for (let i = 0; i < list.length; i++) {
      const t = list[i];
      for (let j = i + 1; j < list.length; j++) {
        const u = list[j];
        let overlap = true;
        for (let a = 0; a < 3; a++) {
          if (tmax[t * 3 + a] < tmin[u * 3 + a] || tmax[u * 3 + a] < tmin[t * 3 + a]) { overlap = false; break; }
        }
        if (!overlap) continue;
        const it = [idx[t * 3], idx[t * 3 + 1], idx[t * 3 + 2]];
        const iu = [idx[u * 3], idx[u * 3 + 1], idx[u * 3 + 2]];
        if (it.some(v => iu.includes(v))) continue; // triangoli adiacenti
        const pairKey = t < u ? t * n + u : u * n + t;
        if (seen.has(pairKey)) continue;
        seen.add(pairKey);
        if (triTri(it.map(V), iu.map(V), eps)) {
          found++;
          if (examples.length < 5) examples.push(V(it[0]).map(v => v.toFixed(2)).join(', '));
        }
      }
    }
  }
  return { n, found, examples };
}

const file = process.argv[2];
if (!file) {
  console.error('Uso: node controlla_mesh.js <modello.stl>');
  process.exit(1);
}
const r = check(file);
if (r.found === 0) {
  console.log(`Mesh OK: nessuna auto-intersezione (${r.n} triangoli).`);
} else {
  console.log(`ATTENZIONE: ${r.found} coppie di triangoli si auto-intersecano (${r.n} triangoli).`);
  console.log(`Vicino a (mm): ${r.examples.join(' | ')}`);
  console.log("L'export STL di PrusaSlicer fallira' su questo modello (esporta solo il modello, SENZA firma).");
  console.log("Per l'STL firmato trascina il progetto .3mf sull'icona SliceSeal: non ha questo limite.");
  process.exitCode = 3;
}
