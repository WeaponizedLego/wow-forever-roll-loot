#!/usr/bin/env node
// Builds the addon for release and, when asked, uploads it to CurseForge.
//
//   node tools/release.mjs                    test and zip to dist/FFALootWheel-<version>.zip
//   node tools/release.mjs --upload [--type alpha|beta|release]
//                                             the same, then upload the zip to CurseForge
//   node tools/release.mjs --versions         list CurseForge's WoW game versions (to fill in
//                                             release/curseforge.json's gameVersions)
//   --skip-test                               don't run the tests first
//
// The version is the TOC's `## Version`, and ns.VERSION in Core.lua has to match it. The
// upload's changelog is that version's section of CHANGELOG.md ("## 1.3.0" up to the next
// "## "), which has to exist.
// CurseForge: the project id and the game versions are in release/curseforge.json; the API
// token is read from the CF_API_TOKEN environment variable (made at
// https://legacy.curseforge.com/account/api-tokens) and never written anywhere.
import { execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { join, relative } from 'node:path';
import { zip } from './lib/zip.mjs';

const ADDON = 'FFALootWheel';
const TOC = join(ADDON, 'FFALootWheel.toc');
const CONFIG = 'release/curseforge.json';
const CHANGELOG = 'CHANGELOG.md';
const API = 'https://wow.curseforge.com/api';

const args = process.argv.slice(2);
const flag = (name) => args.includes(name);
const option = (name, fallback) => {
  const i = args.indexOf(name);
  return i >= 0 && args[i + 1] ? args[i + 1] : fallback;
};

function token() {
  const t = process.env.CF_API_TOKEN;
  if (!t) throw new Error('Set CF_API_TOKEN to a CurseForge API token (https://legacy.curseforge.com/account/api-tokens).');
  return t;
}

async function api(path, init = {}) {
  const res = await fetch(`${API}${path}`, { ...init, headers: { 'X-Api-Token': token(), ...(init.headers ?? {}) } });
  const text = await res.text();
  if (!res.ok) throw new Error(`CurseForge ${path}: ${res.status} ${res.statusText}\n${text}`);
  return text ? JSON.parse(text) : null;
}

if (flag('--versions')) {
  const [types, versions] = await Promise.all([api('/game/version-types'), api('/game/versions')]);
  const typeName = Object.fromEntries(types.map((t) => [t.id, t.name]));
  const rows = versions
    .map((v) => ({ id: v.id, name: v.name, type: typeName[v.gameVersionTypeID] ?? v.gameVersionTypeID }))
    .sort((a, b) => String(a.type).localeCompare(String(b.type)) || b.id - a.id);
  for (const r of rows) console.log(`${String(r.id).padStart(6)}  ${r.type.padEnd(28)} ${r.name}`);
  process.exit(0);
}

// The version, in the TOC and in Core.lua.
const toc = readFileSync(TOC, 'utf8');
const version = toc.match(/^## Version:\s*(\S+)/m)?.[1];
if (!version) throw new Error(`${TOC} has no ## Version`);
const iface = toc.match(/^## Interface:\s*(\S+)/m)?.[1];
const coreVersion = readFileSync(join(ADDON, 'Core.lua'), 'utf8').match(/ns\.VERSION\s*=\s*"([^"]+)"/)?.[1];
if (coreVersion !== version) throw new Error(`${TOC} says ${version} but ns.VERSION in Core.lua says ${coreVersion}; keep them the same.`);

// The tests.
if (!flag('--skip-test')) {
  try {
    execFileSync('lua', ['tests/run.lua'], { stdio: 'inherit' });
  } catch {
    throw new Error('the tests failed (lua tests/run.lua)');
  }
}

// Every file the TOC loads has to be in the folder.
for (const line of toc.split(/\r?\n/)) {
  const file = line.trim();
  if (file && !file.startsWith('#') && !existsSync(join(ADDON, file.replace(/\\/g, '/')))) {
    throw new Error(`${TOC} loads ${file}, which isn't there`);
  }
}

// The zip: the addon's folder as FFALootWheel/, nothing else.
function walk(dir, out = []) {
  for (const name of readdirSync(dir).sort()) {
    const path = join(dir, name);
    if (name.startsWith('.')) continue;
    if (statSync(path).isDirectory()) walk(path, out);
    else out.push(path);
  }
  return out;
}
const entries = walk(ADDON).map((path) => ({ name: `${ADDON}/${relative(ADDON, path).replace(/\\/g, '/')}`, data: readFileSync(path) }));
mkdirSync('dist', { recursive: true });
const zipName = `${ADDON}-${version}.zip`;
const zipPath = join('dist', zipName);
const archive = zip(entries);
writeFileSync(zipPath, archive);
console.log(`wrote ${zipPath}: ${entries.length} files, ${(archive.length / 1024).toFixed(0)} KB (Interface ${iface}, version ${version})`);

// This version's section of the changelog ("## 1.3.0" exactly, up to the next "## "), also
// kept beside the zip as dist/notes-<version>.md (the GitHub release's notes).
const lines = readFileSync(CHANGELOG, 'utf8').split(/\r?\n/);
const at = lines.findIndex((l) => l.trim() === `## ${version}`);
let changelog = null;
if (at >= 0) {
  const end = lines.findIndex((l, i) => i > at && l.startsWith('## '));
  changelog = lines.slice(at, end < 0 ? undefined : end).join('\n').trim();
  writeFileSync(join('dist', `notes-${version}.md`), `${changelog}\n`);
  console.log(`wrote dist/notes-${version}.md`);
} else {
  console.log(`${CHANGELOG} has no "## ${version}" section yet (needed to upload)`);
}

if (!flag('--upload')) process.exit(0);

// The upload.
const config = JSON.parse(readFileSync(CONFIG, 'utf8'));
if (!config.projectId) throw new Error(`${CONFIG}: set projectId (the number on the project's CurseForge page, "Project ID").`);
if (!Array.isArray(config.gameVersions) || config.gameVersions.length === 0) {
  throw new Error(`${CONFIG}: set gameVersions to the ids to tag the file with (node tools/release.mjs --versions lists them).`);
}
if (changelog === null) throw new Error(`${CHANGELOG} has no "## ${version}" section.`);
const releaseType = option('--type', config.releaseType ?? 'release');
if (!['alpha', 'beta', 'release'].includes(releaseType)) throw new Error(`--type is alpha, beta or release, not ${releaseType}`);

const form = new FormData();
form.append(
  'metadata',
  JSON.stringify({
    changelog,
    changelogType: 'markdown',
    displayName: `${config.displayName ?? ADDON}-${version}`, // as the earlier uploads: FFALootWheel-1.3.0
    gameVersions: config.gameVersions,
    releaseType,
  }),
);
form.append('file', new Blob([archive], { type: 'application/zip' }), zipName);
const result = await api(`/projects/${config.projectId}/upload-file`, { method: 'POST', body: form });
console.log(`uploaded ${zipName} to CurseForge project ${config.projectId} as ${releaseType}: file id ${result?.id}`);
