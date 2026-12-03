// Genera il "profilo delle sezioni" di un STL per il plugin SliceSeal (formato 2).
//
// Per ogni quota Z (passo 1 mm) e per ogni altezza di riquadro h (2-150 mm) salva:
//   - la larghezza massima di un riquadro h x larghezza che sta dentro il modello,
//   - il centro XY dove quella larghezza e' possibile.
// Il calcolo include gia' lo spessore degli elementi e la parete minima: il riquadro,
// allargato della parete, deve stare nel materiale per tutta la fascia Z
// [z - (spessore/2 + parete), z + (spessore/2 + parete)].
// Tra le posizioni migliori si preferisce quella piu' vicina al centro del modello.
//
// Uso: node profilo_stl.js <modello.stl>
// Output: <modello>_profilo.lua accanto all'STL.
const fs = require('fs');
const path = require('path');
const { readStl } = require('./stl_info');

const DEPTH = 3.0;   // spessore degli elementi (deve coincidere con M.DEPTH del plugin)
const WALL = 3.0;    // parete minima (deve coincidere con M.WALL del plugin)
const Z_STEP = 1.0;
// altezze degli elementi: fitte per le misure piccole (loghi e testi su modelli piccoli), poi ogni 5 mm
const HEIGHTS = [];
for (let h = 2; h <= 30; h += 1) HEIGHTS.push(h);
for (let h = 35; h <= 150; h += 5) HEIGHTS.push(h);

function main() {
  const file = process.argv[2];
  if (!file) {
    console.error('Uso: node profilo_stl.js <modello.stl>');
    process.exit(1);
  }
  const { tris } = readStl(file);
  const min = [Infinity, Infinity, Infinity], max = [-Infinity, -Infinity, -Infinity];
  for (let i = 0; i < tris.length; i++) {
    const a = i % 3;
    if (tris[i] < min[a]) min[a] = tris[i];
    if (tris[i] > max[a]) max[a] = tris[i];
  }
  const size = [0, 1, 2].map(a => max[a] - min[a]);
  const height = size[2];

  // griglia XY
  const cell = Math.max(0.5, Math.max(size[0], size[1]) / 500);
  const nx = Math.ceil(size[0] / cell) + 2, ny = Math.ceil(size[1] / cell) + 2;
  const ox = min[0] - cell, oy = min[1] - cell;   // un bordo vuoto intorno
  const N = nx * ny;

  // triangoli ordinati per quota minima: si scorrono solo quelli che attraversano z
  const nt = tris.length / 9;
  const tmin = new Float32Array(nt), tmax = new Float32Array(nt);
  for (let t = 0; t < nt; t++) {
    const o = t * 9;
    tmin[t] = Math.min(tris[o + 2], tris[o + 5], tris[o + 8]);
    tmax[t] = Math.max(tris[o + 2], tris[o + 5], tris[o + 8]);
  }

  // maschera "dentro" della sezione a quota z (scanline con regola pari/dispari)
  function sectionMask(z) {
    const mask = new Uint8Array(N);
    const rowsX = Array.from({ length: ny }, () => []);
    for (let t = 0; t < nt; t++) {
      if (tmin[t] > z || tmax[t] < z) continue;
      const o = t * 9;
      const pts = [];
      for (let e = 0; e < 3; e++) {
        const a = o + e * 3, b = o + ((e + 1) % 3) * 3;
        const za = tris[a + 2] - z, zb = tris[b + 2] - z;
        if ((za < 0) !== (zb < 0)) {
          const f = za / (za - zb);
          pts.push(tris[a] + f * (tris[b] - tris[a]), tris[a + 1] + f * (tris[b + 1] - tris[a + 1]));
        }
      }
      if (pts.length !== 4) continue;
      const [x1, y1, x2, y2] = pts;
      const j0 = Math.max(0, Math.ceil((Math.min(y1, y2) - oy) / cell - 0.5));
      const j1 = Math.min(ny - 1, Math.floor((Math.max(y1, y2) - oy) / cell - 0.5));
      for (let j = j0; j <= j1; j++) {
        const yc = oy + (j + 0.5) * cell;
        if ((y1 > yc) === (y2 > yc)) continue;
        rowsX[j].push(x1 + (yc - y1) * (x2 - x1) / (y2 - y1));
      }
    }
    for (let j = 0; j < ny; j++) {
      const xs = rowsX[j].sort((a, b) => a - b);
      for (let k = 0; k + 1 < xs.length; k += 2) {
        const i0 = Math.max(0, Math.ceil((xs[k] - ox) / cell - 0.5));
        const i1 = Math.min(nx - 1, Math.floor((xs[k + 1] - ox) / cell - 0.5));
        for (let i = i0; i <= i1; i++) mask[j * nx + i] = 1;
      }
    }
    return mask;
  }

  const nRows = Math.floor(height / Z_STEP + 1e-6) + 1;
  const sampleZ = r => min[2] + Math.min(Math.max(r * Z_STEP, 0.01), height - 0.01);
  const masks = [];
  // le fette estreme si campionano appena dentro il modello (a Z 0 esatto la sezione risulterebbe vuota)
  for (let r = 0; r < nRows; r++) masks.push(sectionMask(sampleZ(r)));

  const margin = Math.ceil((DEPTH / 2 + WALL) / Z_STEP);
  const cxModel = (min[0] + max[0]) / 2, cyModel = (min[1] + max[1]) / 2;
  const widths = [], centersX = [], centersY = [];

  const slab = new Uint8Array(N);
  const colPrefix = new Int32Array((ny + 1) * nx);
  const free = new Uint8Array(N);
  const left = new Int32Array(nx), right = new Int32Array(nx);

  for (let r = 0; r < nRows; r++) {
    // materiale presente in tutta la fascia Z dell'elemento (+ parete)
    let empty = r - margin < 0 || r + margin >= nRows;
    if (!empty) {
      slab.fill(1);
      for (let k = r - margin; k <= r + margin; k++) {
        const m = masks[k];
        for (let p = 0; p < N; p++) slab[p] &= m[p];
      }
      // somme per colonna per verificare in O(1) una colonna di celle piene
      for (let i = 0; i < nx; i++) {
        colPrefix[i] = 0;
        for (let j = 0; j < ny; j++) colPrefix[(j + 1) * nx + i] = colPrefix[j * nx + i] + slab[j * nx + i];
      }
    }
    const rowW = [], rowX = [], rowY = [];
    for (const h of HEIGHTS) {
      let bestW = 0, bestX = cxModel, bestY = cyModel, bestD = Infinity;
      if (!empty) {
        // meta' altezza in celle del riquadro allargato dalla parete
        const m = Math.ceil(((h + 2 * WALL) / cell - 1) / 2);
        if (2 * m + 1 <= ny) {
          free.fill(0);
          for (let j = m; j < ny - m; j++) {
            for (let i = 0; i < nx; i++) {
              const s = colPrefix[(j + m + 1) * nx + i] - colPrefix[(j - m) * nx + i];
              if (s === 2 * m + 1) free[j * nx + i] = 1;
            }
          }
          for (let j = m; j < ny - m; j++) {
            const base = j * nx;
            let run = 0;
            for (let i = 0; i < nx; i++) { run = free[base + i] ? run + 1 : 0; left[i] = run; }
            run = 0;
            for (let i = nx - 1; i >= 0; i--) { run = free[base + i] ? run + 1 : 0; right[i] = run; }
            const yc = oy + (j + 0.5) * cell;
            for (let i = 0; i < nx; i++) {
              if (!free[base + i]) continue;
              const k = Math.min(left[i], right[i]);
              const w = (2 * k - 1) * cell - 2 * WALL;
              if (w <= 0) continue;
              const xc = ox + (i + 0.5) * cell;
              const d = (xc - cxModel) ** 2 + (yc - cyModel) ** 2;
              // piu' largo vince; a parita' di larghezza vince la posizione piu' vicina al centro
              if (w > bestW + 1e-9 || (Math.abs(w - bestW) <= 1e-9 && d < bestD)) {
                bestW = w; bestX = xc; bestY = yc; bestD = d;
              }
            }
          }
        }
      }
      rowW.push(Math.floor(bestW * 10) / 10);
      rowX.push(+(bestX - min[0]).toFixed(2));
      rowY.push(+(bestY - min[1]).toFixed(2));
    }
    widths.push(rowW); centersX.push(rowX); centersY.push(rowY);
  }

  const out = file.replace(/\.stl$/i, '') + '_profilo.lua';
  const row = a => `        { ${a.join(', ')} },`;
  const lua = [
    '-- Profilo sezioni generato da tools/profilo_stl.js: NON modificare a mano.',
    `-- Sorgente: ${path.basename(file)}, ${new Date().toISOString().slice(0, 10)}`,
    'return {',
    '    format = 2,',
    `    source = "${path.basename(file)}",`,
    `    size = { ${size.map(v => v.toFixed(2)).join(', ')} },`,
    `    depth = ${DEPTH},`,
    `    wall = ${WALL},`,
    `    z_step = ${Z_STEP},`,
    `    heights = { ${HEIGHTS.join(', ')} },`,
    '    -- widths[r][j]: larghezza max di un elemento alto heights[j] centrato a Z = (r-1)*z_step',
    '    -- (spessore e parete gia\' inclusi); cx/cy: centro XY, relativo al minimo dell\'ingombro',
    '    widths = {', ...widths.map(row), '    },',
    '    cx = {', ...centersX.map(row), '    },',
    '    cy = {', ...centersY.map(row), '    },',
    '}',
    '',
  ].join('\n');
  fs.writeFileSync(out, lua);
  const usable = widths.filter(r => r[0] > 0).length;
  console.log(`${out}: ${nRows} quote x ${HEIGHTS.length} altezze, ${usable} quote utilizzabili (griglia ${cell} mm)`);
  if (usable === 0) {
    console.log('ATTENZIONE: il modello non ha spazio per una firma con 3 mm di parete (troppo sottile o cavo).');
  }
}

main();
