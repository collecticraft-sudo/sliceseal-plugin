// Aggiunge un modello al plugin SliceSeal e lo rende il modello "attivo" (campo Modello = auto).
//
// Accetta:
//   .stl  modello da firmare
//   .obj  modello da firmare (convertito in STL)
//   .3mf  progetto PrusaSlicer 3 con il modello (si usa l'oggetto piu' grande, con rotazione e scala)
//
// Per ogni modello: copia nella cartella modelli (unica cartella leggibile dal plugin), profilo sezioni,
// controllo auto-intersezioni, elenco dei modelli e modello attivo.
//
// Uso: node aggiungi_modello.js [--installato <cartella plugin installato>] <file> [<file> ...]
const fs = require('fs');
const os = require('os');
const path = require('path');
const { execFileSync } = require('child_process');
const { readStl } = require('./stl_info');

function writeBinaryStl(file, tris) {
  const n = tris.length / 9;
  const buf = Buffer.alloc(84 + n * 50);
  buf.write('SliceSeal model', 0);
  buf.writeUInt32LE(n, 80);
  let o = 84;
  for (let t = 0; t < tris.length; t += 9) {
    const a = [tris[t], tris[t + 1], tris[t + 2]], b = [tris[t + 3], tris[t + 4], tris[t + 5]], c = [tris[t + 6], tris[t + 7], tris[t + 8]];
    const u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]], v = [c[0] - a[0], c[1] - a[1], c[2] - a[2]];
    let nrm = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
    const l = Math.hypot(...nrm) || 1;
    nrm = nrm.map(x => x / l);
    for (const vec of [nrm, a, b, c]) for (const x of vec) { buf.writeFloatLE(x, o); o += 4; }
    o += 2;
  }
  fs.writeFileSync(file, buf);
}

function objToTriangles(file) {
  const verts = [];
  const tris = [];
  for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
    const p = line.trim().split(/\s+/);
    if (p[0] === 'v') verts.push([+p[1], +p[2], +p[3]]);
    else if (p[0] === 'f') {
      const idx = p.slice(1).map(s => {
        const i = parseInt(s.split('/')[0], 10);
        return i < 0 ? verts.length + i : i - 1;
      });
      for (let k = 1; k + 1 < idx.length; k++) {
        for (const i of [idx[0], idx[k], idx[k + 1]]) tris.push(...verts[i]);
      }
    }
  }
  if (tris.length === 0) throw new Error("L'OBJ non contiene triangoli");
  return tris;
}

// Modello da un progetto .3mf: l'oggetto con piu' triangoli, con la trasformazione dell'istanza
// (rotazione e scala applicate in PrusaSlicer; la posizione sul piano non conta).
function modelFrom3mf(file) {
  const { loadProject, applyTransform } = require('./esporta_firmato');
  const objects = loadProject(file).filter(o => o.positives.length > 0);
  if (objects.length === 0) throw new Error('Nel progetto non c\'e\' nessun modello');
  const size = o => o.positives.reduce((n, t) => n + t.length, 0);
  objects.sort((a, b) => size(b) - size(a));
  const obj = objects[0];
  const m = obj.instance;
  const noTranslation = [m[0], m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8], 0, 0, 0];
  const tris = [];
  for (const part of obj.positives) {
    for (let i = 0; i < part.length; i += 3) tris.push(...applyTransform(noTranslation, part[i], part[i + 1], part[i + 2]));
  }
  // una scala negativa (specchiatura) inverte l'orientamento dei triangoli
  const det = m[0] * (m[4] * m[8] - m[5] * m[7]) - m[1] * (m[3] * m[8] - m[5] * m[6]) + m[2] * (m[3] * m[7] - m[4] * m[6]);
  if (det < 0) {
    for (let t = 0; t < tris.length; t += 9) {
      for (let k = 0; k < 3; k++) [tris[t + 3 + k], tris[t + 6 + k]] = [tris[t + 6 + k], tris[t + 3 + k]];
    }
  }
  return { tris, others: objects.length - 1 };
}

function safeBase(name) {
  return name.normalize('NFD').replace(/[̀-ͯ]/g, '')
    .replace(/[^A-Za-z0-9 ._-]+/g, '_').replace(/\s+/g, ' ').trim() || 'modello';
}

function writeLua(file, text) {
  fs.writeFileSync(file, text.replace(/\r?\n/g, '\n'));
}

function updateIndex(dir, active) {
  const models = fs.readdirSync(dir).filter(f => /\.stl$/i.test(f)).sort((a, b) => a.localeCompare(b));
  writeLua(path.join(dir, 'elenco.lua'),
    `-- Generato da tools/aggiungi_modello.js: modelli disponibili.\nreturn { ${models.map(m => JSON.stringify(m)).join(', ')} }\n`);
  if (active) {
    writeLua(path.join(dir, 'attivo.lua'),
      `-- Modello usato quando nel campo Modello c'e' "auto" (tools/aggiungi_modello.js).\nreturn { file = ${JSON.stringify(active)} }\n`);
  }
}

function main() {
  const args = process.argv.slice(2);
  let installed = null;
  const files = [];
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--installato') installed = args[++i];
    else files.push(args[i]);
  }
  if (files.length === 0) {
    console.error('Uso: node aggiungi_modello.js [--installato <cartella plugin>] <modello.stl|.obj|.3mf> [...]');
    process.exit(1);
  }
  const repoModels = path.resolve(__dirname, '..', 'com.collecticraft.sliceseal', 'modelli');
  const destinations = [repoModels];
  if (installed) destinations.push(path.join(installed, 'modelli'));
  for (const d of destinations) fs.mkdirSync(d, { recursive: true });

  let active = null;
  let failed = false;
  for (const file of files) {
    const ext = path.extname(file).toLowerCase();
    const base = safeBase(path.basename(file, path.extname(file)));
    const target = path.join(repoModels, `${base}.stl`);
    try {
      if (ext === '.stl') {
        readStl(file); // verifica che sia un STL leggibile
        if (path.resolve(file) !== target) fs.copyFileSync(file, target);
      } else if (ext === '.obj') {
        writeBinaryStl(target, objToTriangles(file));
      } else if (ext === '.3mf') {
        const { tris, others } = modelFrom3mf(file);
        writeBinaryStl(target, tris);
        if (others > 0) console.log(`Nel progetto ci sono ${others + 1} oggetti: uso il piu' grande.`);
      } else {
        throw new Error('formato non supportato (usa .stl, .obj o un progetto .3mf)');
      }
      console.log(`Modello: ${base}.stl`);
      execFileSync(process.execPath, [path.join(__dirname, 'profilo_stl.js'), target], { stdio: 'inherit' });
      try {
        execFileSync(process.execPath, [path.join(__dirname, 'controlla_mesh.js'), target], { stdio: 'inherit' });
      } catch (e) {
        if (e.status !== 3) throw e;
      }
      for (const d of destinations.slice(1)) {
        fs.copyFileSync(target, path.join(d, `${base}.stl`));
        fs.copyFileSync(path.join(repoModels, `${base}_profilo.lua`), path.join(d, `${base}_profilo.lua`));
      }
      active = `${base}.stl`;
    } catch (e) {
      console.error(`ERRORE con ${path.basename(file)}: ${e.message}`);
      failed = true;
    }
  }
  for (const d of destinations) updateIndex(d, active);
  if (active) console.log(`ATTIVO: ${active}`);
  if (failed) process.exitCode = 1;
}

main();
