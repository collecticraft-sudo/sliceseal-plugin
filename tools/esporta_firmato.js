// Esporta un STL firmato da un progetto PrusaSlicer 3 (.3mf) salvato dopo "Firma modello STL".
//
// Perche': l'export STL di PrusaSlicer sottrae i volumi negativi con CGAL, che rifiuta i modelli
// con auto-intersezioni (molto comuni nei modelli scaricati o scolpiti) ed esporta allora il
// modello SENZA firma. Le cavita' di SliceSeal pero' non toccano mai la superficie (almeno 3 mm
// di parete), quindi non serve alcuna operazione booleana: il file firmato e' la mesh originale,
// intatta, piu' le cavita' come gusci interni con le normali rivolte verso l'interno.
//
// Uso: node esporta_firmato.js <progetto.3mf> [cartella_output]
// Output: <progetto>_firmato.stl (uno per ogni oggetto con volumi negativi).
const fs = require('fs');
const path = require('path');
const zlib = require('zlib');

// --- ZIP minimo (solo lettura, metodi store/deflate) ---------------------------------------
function readZip(file) {
  const buf = fs.readFileSync(file);
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--) {
    if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  }
  if (eocd < 0) throw new Error('Il file non e\' un .3mf valido (ZIP non riconosciuto)');
  const count = buf.readUInt16LE(eocd + 10);
  let p = buf.readUInt32LE(eocd + 16);
  const entries = {};
  for (let n = 0; n < count; n++) {
    if (buf.readUInt32LE(p) !== 0x02014b50) throw new Error('ZIP danneggiato');
    const method = buf.readUInt16LE(p + 10);
    const csize = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28), extraLen = buf.readUInt16LE(p + 30), commentLen = buf.readUInt16LE(p + 32);
    const local = buf.readUInt32LE(p + 42);
    const name = buf.toString('utf8', p + 46, p + 46 + nameLen);
    entries[name] = () => {
      const start = local + 30 + buf.readUInt16LE(local + 26) + buf.readUInt16LE(local + 28);
      const data = buf.subarray(start, start + csize);
      if (method === 0) return data;
      if (method === 8) return zlib.inflateRawSync(data);
      throw new Error(`Compressione ZIP non supportata (${method})`);
    };
    p += 46 + nameLen + extraLen + commentLen;
  }
  return entries;
}

// --- 3MF ----------------------------------------------------------------------------------
function attr(tag, name) {
  const m = tag.match(new RegExp(`\\s${name}="([^"]*)"`));
  return m ? m[1] : null;
}

// Matrice 3MF "m00 m01 m02 m10 m11 m12 m20 m21 m22 m30 m31 m32": p' = [x y z 1] * M
function parseTransform(s) {
  if (!s) return [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0];
  const v = s.trim().split(/\s+/).map(Number);
  if (v.length !== 12 || v.some(Number.isNaN)) throw new Error('Trasformazione 3MF non valida: ' + s);
  return v;
}
function applyTransform(m, x, y, z) {
  return [x * m[0] + y * m[3] + z * m[6] + m[9], x * m[1] + y * m[4] + z * m[7] + m[10], x * m[2] + y * m[5] + z * m[8] + m[11]];
}

function parseModel(xml) {
  const meshes = new Map();      // id -> Float64Array triangoli (9 valori per triangolo)
  const components = new Map();  // id -> [{objectid, transform}]
  const objectNames = new Map();
  const objRe = /<object\b([^>]*)>([\s\S]*?)<\/object>/g;
  let m;
  while ((m = objRe.exec(xml))) {
    const id = attr(m[1], 'id');
    objectNames.set(id, attr(m[1], 'name') || '');
    const body = m[2];
    if (body.includes('<mesh>')) {
      const verts = [];
      for (const v of body.matchAll(/<vertex\s+x="([^"]+)"\s+y="([^"]+)"\s+z="([^"]+)"\s*\/>/g)) verts.push(+v[1], +v[2], +v[3]);
      const tris = [];
      for (const t of body.matchAll(/<triangle\s+v1="(\d+)"\s+v2="(\d+)"\s+v3="(\d+)"/g)) {
        for (const k of [t[1], t[2], t[3]]) tris.push(verts[k * 3], verts[k * 3 + 1], verts[k * 3 + 2]);
      }
      meshes.set(id, Float64Array.from(tris));
    } else if (body.includes('<components>')) {
      const list = [];
      for (const c of body.matchAll(/<component\b([^>]*)\/>/g)) {
        list.push({ objectid: attr(c[1], 'objectid'), transform: parseTransform(attr(c[1], 'transform')) });
      }
      components.set(id, list);
    }
  }
  const build = [...xml.matchAll(/<item\b([^>]*)\/>/g)].map(i => ({
    objectid: attr(i[1], 'objectid'),
    transform: parseTransform(attr(i[1], 'transform')),
  }));
  return { meshes, components, objectNames, build };
}

// Triangoli di un "volume" (oggetto con un solo componente-mesh), trasformati nel sistema dell'oggetto.
function volumeTriangles(model, volumeId, transform) {
  const comps = model.components.get(volumeId);
  const out = [];
  const pushMesh = (meshId, t) => {
    const mesh = model.meshes.get(meshId);
    if (!mesh) throw new Error('Mesh 3MF mancante: ' + meshId);
    for (let i = 0; i < mesh.length; i += 3) out.push(...applyTransform(t, mesh[i], mesh[i + 1], mesh[i + 2]));
  };
  if (model.meshes.has(volumeId)) {
    pushMesh(volumeId, transform);
  } else {
    for (const c of comps || []) {
      // trasformazione del volume = trasformazione del componente interno seguita da quella esterna
      const inner = c.transform;
      const composed = [
        inner[0] * transform[0] + inner[1] * transform[3] + inner[2] * transform[6],
        inner[0] * transform[1] + inner[1] * transform[4] + inner[2] * transform[7],
        inner[0] * transform[2] + inner[1] * transform[5] + inner[2] * transform[8],
        inner[3] * transform[0] + inner[4] * transform[3] + inner[5] * transform[6],
        inner[3] * transform[1] + inner[4] * transform[4] + inner[5] * transform[7],
        inner[3] * transform[2] + inner[4] * transform[5] + inner[5] * transform[8],
        inner[6] * transform[0] + inner[7] * transform[3] + inner[8] * transform[6],
        inner[6] * transform[1] + inner[7] * transform[4] + inner[8] * transform[7],
        inner[6] * transform[2] + inner[7] * transform[5] + inner[8] * transform[8],
        ...applyTransform(transform, inner[9], inner[10], inner[11]),
      ];
      pushMesh(c.objectid, composed);
    }
  }
  return Float64Array.from(out);
}

function zRange(tris) {
  let lo = Infinity, hi = -Infinity;
  for (let i = 2; i < tris.length; i += 3) { lo = Math.min(lo, tris[i]); hi = Math.max(hi, tris[i]); }
  return [lo, hi];
}

// Un prisma verticale ha tutti i vertici sul piano inferiore o superiore.
function isVerticalPrism(tris) {
  const [lo, hi] = zRange(tris);
  const tol = Math.max(1e-4, (hi - lo) * 1e-4);
  for (let i = 2; i < tris.length; i += 3) {
    if (Math.abs(tris[i] - lo) > tol && Math.abs(tris[i] - hi) > tol) return false;
  }
  return true;
}

// Firma XY di un volume (per riconoscere le copie impilate dello stesso testo).
function xyKey(tris) {
  let sx = 0, sy = 0, minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
  for (let i = 0; i < tris.length; i += 3) {
    sx += tris[i]; sy += tris[i + 1];
    minX = Math.min(minX, tris[i]); maxX = Math.max(maxX, tris[i]);
    minY = Math.min(minY, tris[i + 1]); maxY = Math.max(maxY, tris[i + 1]);
  }
  const n = tris.length / 3;
  return [tris.length, (sx / n).toFixed(3), (sy / n).toFixed(3), minX.toFixed(3), maxX.toFixed(3), minY.toFixed(3), maxY.toFixed(3)].join('|');
}

// Fonde le copie impilate (stesso prisma, solo sfalsato in Z) in un unico prisma senza sovrapposizioni.
function mergeStacks(negatives) {
  const groups = new Map();
  for (const tris of negatives) {
    const key = isVerticalPrism(tris) ? xyKey(tris) : Symbol('unico');
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(tris);
  }
  const merged = [];
  for (const list of groups.values()) {
    if (list.length === 1) { merged.push(list[0]); continue; }
    const ranges = list.map(zRange);
    const lo = Math.min(...ranges.map(r => r[0])), hi = Math.max(...ranges.map(r => r[1]));
    // le copie devono formare una colonna continua (ognuna tocca o si sovrappone alla successiva)
    const sorted = ranges.slice().sort((a, b) => a[0] - b[0]);
    for (let i = 1; i < sorted.length; i++) {
      if (sorted[i][0] > sorted[i - 1][1] + 1e-3) throw new Error('Copie del testo non contigue: progetto non generato da SliceSeal?');
    }
    const base = Float64Array.from(list[0]);
    const [blo, bhi] = ranges[0];
    const s = (hi - lo) / (bhi - blo);
    for (let i = 2; i < base.length; i += 3) base[i] = lo + (base[i] - blo) * s;
    merged.push(base);
  }
  return merged;
}

function writeStl(file, parts) {
  const total = parts.reduce((n, p) => n + p.tris.length / 9, 0);
  const buf = Buffer.alloc(84 + total * 50);
  buf.write('SliceSeal signed model', 0);
  buf.writeUInt32LE(total, 80);
  let o = 84;
  for (const { tris, flip } of parts) {
    for (let t = 0; t < tris.length; t += 9) {
      let a = [tris[t], tris[t + 1], tris[t + 2]], b = [tris[t + 3], tris[t + 4], tris[t + 5]], c = [tris[t + 6], tris[t + 7], tris[t + 8]];
      if (flip) [b, c] = [c, b];
      const u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], v = [c[0] - a[0], c[1] - a[1], c[2] - a[2]];
      let nrm = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
      const l = Math.hypot(...nrm) || 1;
      nrm = nrm.map(x => x / l);
      for (const vec of [nrm, a, b, c]) for (const x of vec) { buf.writeFloatLE(x, o); o += 4; }
      o += 2;
    }
  }
  fs.writeFileSync(file, buf);
  return total;
}

// Legge un progetto PrusaSlicer 3: per ogni oggetto sul piano, le parti del modello e i volumi negativi
// (nel sistema dell'oggetto) e la trasformazione dell'istanza (posizione, rotazione, scala).
function loadProject(input) {
  const zip = readZip(input);
  const modelEntry = Object.keys(zip).find(n => /^3D\/.*\.model$/i.test(n));
  const projectEntry = Object.keys(zip).find(n => /PrusaSlicer\d*_project\.json$/i.test(n));
  if (!modelEntry || !projectEntry) {
    throw new Error('Progetto non riconosciuto: salvalo da PrusaSlicer 3 (File > Save project)');
  }
  const model = parseModel(zip[modelEntry]().toString('utf8'));
  const project = JSON.parse(zip[projectEntry]().toString('utf8'));
  const volumeTypes = new Map();
  for (const obj of project.objects || []) {
    for (const v of obj.volumes || []) volumeTypes.set(String(v.id), v.type);
  }
  const objects = [];
  for (const item of model.build) {
    const comps = model.components.get(item.objectid) || [];
    const positives = [], negatives = [];
    for (const c of comps) {
      const type = volumeTypes.get(String(c.objectid)) || 'ModelPart';
      const tris = volumeTriangles(model, c.objectid, c.transform);
      if (type === 'ModelPart') positives.push(tris);
      else if (type === 'NegativeVolume') negatives.push(tris);
    }
    objects.push({ objectId: item.objectid, name: model.objectNames.get(item.objectid) || '', instance: item.transform, positives, negatives });
  }
  return objects;
}

function isSigned(obj) {
  return obj.negatives.length > 0 && obj.positives.length > 0;
}

// Scrive <progetto>_firmato.stl per ogni oggetto firmato. Restituisce i percorsi scritti.
function exportSigned(input, outDir) {
  const objects = loadProject(input).filter(isSigned);
  if (objects.length === 0) {
    throw new Error("Nel progetto non c'e' nessun oggetto firmato (volumi negativi): usa prima Plugins > SliceSeal > Firma modello STL");
  }
  const dir = outDir || path.dirname(input);
  const baseName = path.basename(input, path.extname(input));
  return objects.map((obj, i) => {
    const cavities = mergeStacks(obj.negatives);
    const out = path.join(dir, `${baseName}${objects.length > 1 ? `_${i + 1}` : ''}_firmato.stl`);
    const parts = [
      ...obj.positives.map(tris => ({ tris, flip: false })),
      ...cavities.map(tris => ({ tris, flip: true })),
    ];
    const n = writeStl(out, parts);
    console.log(`Scritto: ${out}`);
    console.log(`  ${obj.positives.length} parte/i del modello + ${cavities.length} cavita' della firma (${obj.negatives.length} volumi negativi), ${n} triangoli`);
    // resoconto per elemento: misura reale e altezza dalla base del modello
    const base = Math.min(...obj.positives.map(t => zRange(t)[0]));
    const bbox = tris => {
      const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
      for (let i = 0; i < tris.length; i++) { const a = i % 3; lo[a] = Math.min(lo[a], tris[i]); hi[a] = Math.max(hi[a], tris[i]); }
      return { lo, hi };
    };
    cavities.map(bbox).sort((a, b) => b.lo[2] - a.lo[2]).forEach((b, k) => {
      console.log(`  ELEMENTO ${k + 1}: ${(b.hi[0] - b.lo[0]).toFixed(1)} x ${(b.hi[1] - b.lo[1]).toFixed(1)} mm, ` +
        `a ${(b.lo[2] - base).toFixed(1)}-${(b.hi[2] - base).toFixed(1)} mm di altezza`);
    });
    return out;
  });
}

module.exports = { readZip, loadProject, isSigned, exportSigned, writeStl, applyTransform };

if (require.main === module) {
  const [input, outDirArg] = process.argv.slice(2);
  if (!input || !/\.3mf$/i.test(input)) {
    console.error('Uso: node esporta_firmato.js <progetto.3mf> [cartella_output]');
    process.exit(1);
  }
  try {
    exportSigned(input, outDirArg);
  } catch (e) {
    console.error('ERRORE: ' + e.message);
    process.exitCode = 1;
  }
}
