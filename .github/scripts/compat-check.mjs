#!/usr/bin/env node
// Checks docs/compatibility.md against the release-please manifest, the replay schema
// constants in the code and the Helm chart defaults. Run by release-check.yml on release PRs;
// locally: `node .github/scripts/compat-check.mjs` from the repo root (Node 24, no dependencies).
// Exits 1 with one line per problem.

import { readFileSync } from "node:fs";
import { execFileSync } from "node:child_process";

const read = (p) => readFileSync(p, "utf8");
const problems = [];
const fail = (msg) => problems.push(msg);

// manifest path -> component name (release-please config, `component`)
const config = JSON.parse(read(".github/release-please/config.json"));
const manifest = JSON.parse(read(".github/release-please/manifest.json"));
const versions = {};
for (const [path, pkg] of Object.entries(config.packages)) {
  if (!(path in manifest)) fail(`${path}: in config.json but not in manifest.json`);
  versions[pkg.component] = manifest[path];
}

const parse = (v) => {
  const m = /^(\d+)\.(\d+)\.(\d+)(?:-.+)?$/.exec(v);
  if (!m) throw new Error(`not a version: ${v}`);
  return m.slice(1, 4).map(Number);
};
const cmp = (a, b) => {
  const [x, y] = [parse(a), parse(b)];
  for (let i = 0; i < 3; i++) if (x[i] !== y[i]) return x[i] - y[i];
  return 0;
};
const line = (v) => parse(v).slice(0, 2).join(".");

const md = read("docs/compatibility.md");
// Markdown table that follows `<!-- compat:<name> -->`, as row objects keyed by header.
function tableAt(name) {
  const at = md.indexOf(`<!-- compat:${name} -->`);
  if (at < 0) throw new Error(`docs/compatibility.md: marker compat:${name} missing`);
  const lines = md.slice(at).split("\n").slice(1);
  const rows = [];
  for (const l of lines) {
    if (l.startsWith("|")) rows.push(l);
    else if (rows.length) break;
  }
  const cells = (l) => l.slice(1, -1).split("|").map((c) => c.trim());
  const [head, , ...body] = rows;
  const keys = cells(head);
  return body.map((l) => Object.fromEntries(cells(l).map((c, i) => [keys[i], c])));
}

// 1. Every component's current line has a row; bounds point at existing versions.
// A release PR that starts a new minor has no row yet (release-please cannot write one): the
// newest earlier line's row stands for it, with a warning to add the row, instead of a failure.
const lines = tableAt("lines");
const needCols = { "Needs collector": "collector" };
const warnings = [];
for (const [component, version] of Object.entries(versions)) {
  if (lines.some((r) => r.Component === component && r.Line === line(version))) continue;
  // Only an earlier line of the same major: a new major always needs its own row.
  const earlier = lines
    .filter((r) => r.Component === component && /^\d+\.\d+$/.test(r.Line))
    .filter((r) => parse(`${r.Line}.0`)[0] === parse(version)[0] && cmp(`${r.Line}.0`, version) < 0)
    .sort((a, b) => cmp(`${b.Line}.0`, `${a.Line}.0`))[0];
  if (!earlier) {
    fail(`${component} ${version}: no "${component} | ${line(version)}" row and no earlier line of the same major in docs/compatibility.md (add the line and what it needs)`);
  } else {
    warnings.push(`${component} ${version}: no "${component} | ${line(version)}" row in docs/compatibility.md; the ${earlier.Line} row stands for it (add the line when it needs something new)`);
  }
}
for (const row of lines) {
  if (!(row.Component in versions)) fail(`docs/compatibility.md: unknown component "${row.Component}"`);
  if (!/^\d+\.\d+$/.test(row.Line)) fail(`docs/compatibility.md: ${row.Component} line "${row.Line}" is not major.minor`);
  for (const [col, dep] of Object.entries(needCols)) {
    const cell = row[col] ?? "-";
    if (cell === "-") continue;
    const m = /^>=\s*(\S+)$/.exec(cell);
    if (!m) { fail(`${row.Component} ${row.Line}: "${col}" must be "-" or ">= x.y.z", got "${cell}"`); continue; }
    if (cmp(m[1], versions[dep]) > 0) {
      fail(`${row.Component} ${row.Line}: needs ${dep} ${cell} but ${dep} is at ${versions[dep]}`);
    }
  }
}

// 2. Replay schema_version in the doc equals the code.
const schemaRows = tableAt("schema");
const extract = (file, re) => {
  const m = re.exec(read(file));
  if (!m) { fail(`${file}: could not find the schema_version constant (update compat-check.mjs if it moved)`); return undefined; }
  return Number(m[1]);
};
const code = {
  "collector/receiver/ouosentryreceiver/replay.go": extract("collector/receiver/ouosentryreceiver/replay.go", /SchemaVersion:\s*(\d+)/),
  "sdk/ios/Sources/OuoReplayCore/Models.swift": extract("sdk/ios/Sources/OuoReplayCore/Models.swift", /static let schemaVersion = (\d+)/),
};
for (const row of schemaRows) {
  const src = row.Source.replace(/`/g, "");
  if (!(src in code)) { fail(`docs/compatibility.md schema table: unknown source ${src}`); continue; }
  if (code[src] !== undefined && Number(row.schema_version) !== code[src]) {
    fail(`replay schema_version: docs/compatibility.md says ${row.schema_version} for "${row.Where}", ${src} has ${code[src]}`);
  }
}
for (const src of Object.keys(code)) {
  if (!schemaRows.some((r) => r.Source.replace(/`/g, "") === src)) fail(`docs/compatibility.md schema table: no row for ${src}`);
}

// 3. Helm chart defaults point at tagged images: every ghcr.io/ouo11y/<image> the chart names.
const values = read("deploy/helm/ouo11y/values.yaml");
let tags = [];
try {
  tags = execFileSync("git", ["tag", "--list"], { encoding: "utf8" }).split("\n");
} catch {
  fail("git tag --list failed (run from a clone with tags: actions/checkout fetch-depth 0)");
}
for (const m of values.matchAll(/repository: ghcr\.io\/ouo11y\/([\w-]+)\s*\n\s*tag: "?([^"\s]+)"?/g)) {
  const [, image, tag] = m;
  if (tags.length && !tags.includes(`${image}-v${tag}`)) {
    fail(`deploy/helm/ouo11y/values.yaml defaults ${image} to ${tag} but tag ${image}-v${tag} does not exist`);
  }
}

// Report.
console.log("component versions (manifest):");
for (const [c, v] of Object.entries(versions)) console.log(`  ${c.padEnd(13)} ${v}`);
console.log(`replay schema_version in code: ${JSON.stringify(Object.values(code))}`);
for (const w of warnings) console.log(`::warning title=compatibility matrix::${w}`);
if (problems.length) {
  console.error(`\n${problems.length} compatibility problem(s):`);
  for (const p of problems) console.error(`  - ${p}`);
  process.exit(1);
}
console.log("\ncompatibility matrix OK");
