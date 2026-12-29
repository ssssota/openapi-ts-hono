import { execFileSync } from "node:child_process";
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  writeFileSync,
} from "node:fs";
import { resolve } from "node:path";
import assert from "node:assert/strict";

mkdirSync("e2e/dist", { recursive: true });
const cwd = mkdtempSync(resolve("e2e/dist/consumer-"));
function npm(...args) {
  const options = { cwd, encoding: "utf8" };
  if (process.platform !== "win32") return execFileSync("npm", args, options).trim();
  for (const arg of args) assert.match(arg, /^[\w./-]+$/);
  return execFileSync("cmd.exe", ["/d", "/c", "npm.cmd", ...args], options).trim();
}
writeFileSync(resolve(cwd, "package.json"), '{"private":true,"type":"module"}');
const tarball = npm("pack", "../../../packages/hono", "--silent");
npm("install", "--offline", "--ignore-scripts", "--no-audit", "--no-fund", tarball);
for (const file of [
  "app.mts",
  "openapi.yml",
  "tsconfig.json",
  "status.yaml",
  "status.mts",
  "schema-tests.mjs",
])
  copyFileSync("e2e/" + file, resolve(cwd, file));
const installed = readdirSync(resolve(cwd, "node_modules")).filter((name) => !name.startsWith("."));
assert.deepEqual(installed, ["openapi-ts-hono"]);
const files = readdirSync(resolve(cwd, "node_modules/openapi-ts-hono/dist/mapper"));
assert.deepEqual(
  files.filter((name) => name.endsWith(".wasm")),
  ["binding.wasm"],
);
assert.ok(!files.some((name) => /^(win32|linux|darwin)-/.test(name)));
const source = readFileSync("e2e/openapi.yml", "utf8");
execFileSync(
  process.execPath,
  [
    "--input-type=module",
    "-e",
    `
  import { transform } from "openapi-ts-hono/mapper";
  import assert from "node:assert/strict";
  import { readFileSync } from "node:fs";
  assert.match(transform(readFileSync("openapi.yml", "utf8")).text, /getPet/);
  assert.ok(transform("openapi: [").diagnostics.length);
`,
  ],
  { cwd },
);
execFileSync(process.execPath, ["schema-tests.mjs"], { cwd });
function check() {
  return execFileSync(
    process.execPath,
    [resolve("node_modules/typescript/bin/tsc"), "--runExternalCode", "--pretty", "false"],
    { cwd, encoding: "utf8" },
  );
}
try {
  check();
  writeFileSync(
    resolve(cwd, "openapi.yml"),
    source.replace("name: { type: string }", "name: { type: integer }"),
  );
  assert.throws(check, (e) => /app.mts.*error TS2322/.test(e.stdout));
  writeFileSync(resolve(cwd, "openapi.yml"), "openapi: 2.0");
  assert.throws(check, (e) => /Expected an OpenAPI 3 document/.test(e.stdout));
  console.log(
    "Single-package install, /mapper, Wasm GC CLI, contract changes and diagnostics passed",
  );
} catch (e) {
  console.error(e.stdout);
  throw e;
}
