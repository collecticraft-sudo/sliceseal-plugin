// Legge un STL (binario o ASCII) e stampa triangoli, ingombro e controlli base.
// Uso: node stl_info.js <file.stl>
const fs = require('fs');
function readStl(file) {
  const buf = fs.readFileSync(file);
  const n = buf.length >= 84 ? buf.readUInt32LE(80) : 0;
  if (buf.length === 84 + n * 50) {
    const tris = new Float32Array(n * 9);
    for (let i = 0; i < n; i++) for (let k = 0; k < 9; k++) tris[i * 9 + k] = buf.readFloatLE(84 + i * 50 + 12 + k * 4);
    return { binary: true, tris };
  }
  const txt = buf.toString('latin1');
  const v = [...txt.matchAll(/vertex\s+(\S+)\s+(\S+)\s+(\S+)/g)].map(m => [+m[1], +m[2], +m[3]]).flat();
  return { binary: false, tris: Float32Array.from(v) };
}
module.exports = { readStl };
if (require.main === module) {
  const { binary, tris } = readStl(process.argv[2]);
  const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < tris.length; i++) { const a = i % 3; min[a] = Math.min(min[a], tris[i]); max[a] = Math.max(max[a], tris[i]); }
  // edge manifold check
  const key = (i) => `${tris[i]},${tris[i+1]},${tris[i+2]}`;
  const edges = new Map();
  for (let t = 0; t < tris.length / 9; t++) for (let e = 0; e < 3; e++) {
    const a = key(t * 9 + e * 3), b = key(t * 9 + ((e + 1) % 3) * 3);
    const k = a < b ? a + '|' + b : b + '|' + a; edges.set(k, (edges.get(k) || 0) + 1);
  }
  let open = 0, nonman = 0; for (const c of edges.values()) { if (c === 1) open++; else if (c > 2) nonman++; }
  // signed volume
  let vol = 0; for (let t = 0; t < tris.length; t += 9) {
    const [ax, ay, az, bx, by, bz, cx, cy, cz] = tris.slice(t, t + 9);
    vol += (ax * (by * cz - bz * cy) - ay * (bx * cz - bz * cx) + az * (bx * cy - by * cx)) / 6;
  }
  console.log({ binary, triangoli: tris.length / 9, min, max, size: max.map((m, i) => +(m - min[i]).toFixed(3)), bordi_aperti: open, bordi_non_manifold: nonman, volume_mm3: +vol.toFixed(1) });
}
