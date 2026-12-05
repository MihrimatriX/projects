#!/usr/bin/env node
// DEV Projects dağıtım kataloğu: CI matrisi, uygulama zip'i ve catalog.json üretimi.
//
//   node tools/catalog.mjs matrix [--only a,b]          -> GitHub Actions matrisi (JSON)
//   node tools/catalog.mjs package <klasor> [--out dir]  -> dist\<klasor>\ -> <out>\<klasor>-<surum>-win-x64.zip + .entry.json
//   node tools/catalog.mjs merge --entries dir --tag vX --out catalog.json [--previous eski.json] [--sha commit]
//
// Sözleşme (launcher.ps1 ve proje-launcher ile aynı): publish.ps1, dist\<klasor>\ en üst düzeyinde tek bir .exe üretir.
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync, createReadStream } from 'node:fs';
import { join, resolve } from 'node:path';

const root = resolve(import.meta.dirname, '..');
const repo = process.env.GITHUB_REPOSITORY ?? 'MihrimatriX/projects';
// Launcher katalogda yer almaz: Velopack ile ayrıca paketlenir.
const SKIP = new Set(['proje-launcher', 'site', 'tools', 'dist']);

const readJson = f => JSON.parse(readFileSync(f, 'utf8'));

// proje-launcher DetectStack ile aynı sıra: .csproj > pubspec > main.py > package.json
export function stack(dir) {
  const pkg = join(dir, 'package.json');
  if (!existsSync(pkg) && hasCsproj(dir, 2)) return 'dotnet';
  if (existsSync(join(dir, 'pubspec.yaml'))) return 'flutter';
  if (existsSync(join(dir, 'main.py'))) return 'python';
  if (!existsSync(pkg)) return 'other';
  const { dependencies = {}, devDependencies = {} } = readJson(pkg);
  const deps = { ...dependencies, ...devDependencies };
  return !deps.next && deps.electron ? 'electron' : 'node';
}

function hasCsproj(dir, depth) {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    if (e.isFile() && e.name.endsWith('.csproj')) return true;
    if (e.isDirectory() && depth > 0 && !e.name.startsWith('.') && e.name !== 'node_modules' &&
        hasCsproj(join(dir, e.name), depth - 1)) return true;
  }
  return false;
}

// README "## Özellikler" altındaki üst düzey maddeler (site/build.mjs ile aynı kural)
function features(id) {
  const f = join(root, id, 'README.md');
  if (!existsSync(f)) return [];
  const lines = readFileSync(f, 'utf8').split(/\r?\n/);
  const start = lines.findIndex(l => /^##\s+Özellikler/i.test(l));
  if (start < 0) return [];
  const list = [];
  for (const l of lines.slice(start + 1)) {
    if (l.startsWith('#')) break;
    if (/^[-*] /.test(l) && list.length < 8) list.push(l.slice(2).replace(/\[([^\]]+)\]\([^)]*\)/g, '$1').replace(/\*\*|`/g, '').trim());
  }
  return list;
}

export function projects() {
  return readdirSync(root, { withFileTypes: true })
    .filter(e => e.isDirectory() && !e.name.startsWith('.') && !SKIP.has(e.name))
    .map(e => e.name)
    .filter(id => existsSync(join(root, id, 'assets', 'manifest.json')) && existsSync(join(root, id, 'publish.ps1')))
    .sort();
}

function manifest(id) {
  return readJson(join(root, id, 'assets', 'manifest.json'));
}

function shots(id) {
  const docs = join(root, id, 'docs');
  if (!existsSync(docs)) return [];
  return readdirSync(docs)
    .filter(f => /^ekran.*\.png$/i.test(f))
    .sort((a, b) => (a === 'ekran.png' ? -1 : b === 'ekran.png' ? 1 : a.localeCompare(b)))
    .slice(0, 6)
    .map(f => `${id}/docs/${f}`);
}

function sha256(file) {
  return new Promise((ok, fail) => {
    const h = createHash('sha256');
    createReadStream(file).on('data', d => h.update(d)).on('end', () => ok(h.digest('hex'))).on('error', fail);
  });
}

function args(argv) {
  const o = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    if (argv[i].startsWith('--')) o[argv[i].slice(2)] = argv[i + 1]?.startsWith('--') ? true : argv[++i] ?? true;
    else o._.push(argv[i]);
  }
  return o;
}

function onPath(name) {
  try { execFileSync(process.platform === 'win32' ? 'where' : 'which', [name], { stdio: 'ignore' }); return true; }
  catch { return false; }
}

// --- komutlar ----------------------------------------------------------------

function cmdMatrix(o) {
  const only = typeof o.only === 'string' && o.only.trim() && o.only.trim() !== 'all'
    ? new Set(o.only.split(',').map(s => s.trim()).filter(Boolean)) : null;
  const all = projects();
  if (only) for (const id of only) if (!all.includes(id)) throw new Error(`Bilinmeyen proje: ${id}`);
  const include = all.filter(id => !only || only.has(id)).map(id => ({ id, stack: stack(join(root, id)) }));
  process.stdout.write(JSON.stringify({ include }));
}

async function cmdPackage(o) {
  const id = o._[1];
  if (!id) throw new Error('Kullanım: package <klasor>');
  const out = resolve(o.out ?? join(root, 'dist', '_release'));
  const dir = join(root, 'dist', id);
  if (!existsSync(dir)) throw new Error(`Derleme çıktısı yok: ${dir}`);
  const exes = readdirSync(dir).filter(f => f.toLowerCase().endsWith('.exe') && statSync(join(dir, f)).isFile());
  if (exes.length !== 1) throw new Error(`dist\\${id} en üst düzeyinde tam olarak bir .exe olmalı (bulunan: ${exes.length})`);

  const { version } = manifest(id);
  mkdirSync(out, { recursive: true });
  const file = `${id}-${version}-win-x64.zip`;
  const zip = join(out, file);
  rmSync(zip, { force: true });
  // 7-Zip (Windows runner'da kurulu) > zip (Linux) > Windows'un yerleşik bsdtar'ı.
  // GNU tar -a zip yazamaz; Linux'ta tar'a düşmek .zip adlı bir tar üretirdi.
  if (onPath('7z')) execFileSync('7z', ['a', '-tzip', '-mx=7', '-bso0', '-bsp0', zip, '.'], { cwd: dir, stdio: 'inherit' });
  else if (onPath('zip')) execFileSync('zip', ['-r', '-q', '-9', zip, '.'], { cwd: dir, stdio: 'inherit' });
  else if (process.platform === 'win32') execFileSync('tar', ['-a', '-c', '-f', zip, '.'], { cwd: dir, stdio: 'inherit' });
  else throw new Error('zip ya da 7z gerekli');

  const entry = { id, version, file, exe: exes[0], size: statSync(zip).size, sha256: await sha256(zip) };
  writeFileSync(join(out, `${id}.entry.json`), JSON.stringify(entry, null, 2));
  console.log(`${file}  ${(entry.size / 1048576).toFixed(1)} MB  ${entry.sha256}`);
}

function cmdMerge(o) {
  if (!o.tag || !o.out) throw new Error('Kullanım: merge --entries dir --tag vX --out catalog.json [--previous eski.json]');
  const sha = o.sha ?? process.env.GITHUB_SHA ?? 'main';
  const prev = o.previous && existsSync(o.previous) ? readJson(o.previous) : { apps: [] };
  const prevById = new Map(prev.apps.map(a => [a.id, a]));
  const fresh = new Map();
  if (o.entries && existsSync(o.entries))
    for (const f of readdirSync(o.entries).filter(f => f.endsWith('.entry.json'))) {
      const e = readJson(join(o.entries, f));
      fresh.set(e.id, e);
    }

  const apps = projects().map(id => {
    const m = manifest(id);
    const e = fresh.get(id);
    // Bu çalıştırmada derlenmeyen (ya da derlemesi başarısız olan) uygulama önceki sürümünü korur.
    const download = e
      ? { url: `https://github.com/${repo}/releases/download/${o.tag}/${e.file}`, size: e.size, sha256: e.sha256, exe: e.exe, version: e.version }
      : prevById.get(id)?.download ?? null;
    return {
      id,
      name: m.name ?? id,
      version: m.version ?? '0.0.0',
      description: m.description ?? '',
      category: m.category ?? null,
      tags: m.tags ?? [],
      hotkey: m.hotkey ?? null,
      stack: stack(join(root, id)),
      features: features(id),
      screenshots: shots(id).map(s => `https://raw.githubusercontent.com/${repo}/${sha}/${s}`),
      download,
    };
  });

  const catalog = { schema: 1, repo, tag: o.tag, generatedAt: new Date().toISOString(), apps };
  writeFileSync(o.out, JSON.stringify(catalog, null, 2));
  const ready = apps.filter(a => a.download).length;
  console.log(`catalog.json: ${apps.length} uygulama, ${ready} indirilebilir, bu sürümde ${fresh.size} yeni paket`);
  const missing = apps.filter(a => !a.download).map(a => a.id);
  if (missing.length) console.log(`Paketi olmayanlar: ${missing.join(', ')}`);
}

const o = args(process.argv.slice(2));
const commands = { matrix: cmdMatrix, package: cmdPackage, merge: cmdMerge };
const run = commands[o._[0]];
if (!run) {
  console.error('Komut: matrix | package <klasor> | merge');
  process.exit(2);
}
try { await run(o); }
catch (err) { console.error(`HATA: ${err.message}`); process.exit(1); }
