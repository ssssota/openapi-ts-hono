import { execFileSync } from "node:child_process";
import {
  copyFileSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  renameSync,
  writeFileSync,
} from "node:fs";
import { basename, resolve } from "node:path";
import { pathToFileURL } from "node:url";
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
const tarballs = ["hono", "mapper"].map((pkg) =>
  npm("pack", "../../../packages/" + pkg, "--silent"),
);
npm(
  "install",
  "--offline",
  "--ignore-scripts",
  "--no-audit",
  "--no-fund",
  "--legacy-peer-deps",
  ...tarballs,
);
for (const file of ["app.mts", "openapi.yml", "tsconfig.json"])
  copyFileSync("e2e/" + file, resolve(cwd, file));
const dir = resolve(cwd, "node_modules/openapi-content-mapper");
const { transform } = await import(pathToFileURL(resolve(dir, "index.js")));
const source = readFileSync("e2e/openapi.yml", "utf8");
assert.match(transform(source).text, /getPet/);
assert.ok(transform("openapi: [").diagnostics.length);
function check() {
  return execFileSync(
    process.execPath,
    [resolve("node_modules/typescript/bin/tsc"), "--runExternalCode", "--pretty", "false"],
    { cwd, encoding: "utf8" },
  );
}
try {
  check();
  const binary = resolve(
    dir,
    "dist",
    process.platform + "-" + process.arch + (process.platform === "win32" ? ".exe" : ""),
  );
  // Verify TypeScript can launch the platform executable without Node.
  const manifest = resolve(dir, "package.json");
  const original = readFileSync(manifest, "utf8");
  const direct = JSON.parse(original);
  direct.typescript.contentMapper.exec = ["./dist/" + basename(binary)];
  writeFileSync(manifest, JSON.stringify(direct));
  check();
  writeFileSync(manifest, original);
  renameSync(binary, binary + ".disabled");
  check();
  writeFileSync(
    resolve(cwd, "openapi.yml"),
    source.replace("name: { type: string }", "name: { type: integer }"),
  );
  assert.throws(check, (e) => /app.mts.*error TS2322/.test(e.stdout));
  writeFileSync(resolve(cwd, "openapi.yml"), "openapi: 2.0");
  assert.throws(check, (e) => /Expected an OpenAPI 3 document/.test(e.stdout));
  console.log("Native launcher, direct executable, Wasm fallback, contract changes and diagnostics passed");
} catch (e) {
  console.error(e.stdout);
  throw e;
}
