// Stage a single-package consumer without changing the published manifests.
// Run from the workspace root after pnpm build and the mapper benchmark.
import { execFileSync } from "node:child_process";
import { copyFileSync, cpSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import assert from "node:assert/strict";

const read = (path) => readFileSync(path, "utf8");
mkdirSync("e2e/dist", { recursive: true });
const cwd = mkdtempSync(resolve("e2e/dist/compare-"));
const pkg = resolve(cwd, "node_modules/openapi-ts-hono");
const mapper = "packages/mapper";
const manifest = JSON.parse(read("packages/hono/package.json"));
manifest.typescript = JSON.parse(read(mapper + "/package.json")).typescript;
manifest.exports["./mapper"] = { types: "./dist/mapper.d.ts", default: "./dist/mapper.js" };
const dist = pkg + "/dist";
cpSync("packages/hono/dist", dist, { recursive: true });
const exe = process.platform + "-" + process.arch + (process.platform === "win32" ? ".exe" : "");
copyFileSync(mapper + "/dist/" + exe, dist + "/" + exe);
copyFileSync(mapper + "/index.d.ts", dist + "/mapper.d.ts");
copyFileSync(mapper + "/wasm.js", pkg + "/wasm.js");
copyFileSync(mapper + "/_build/js/release/build/binding/binding.min.js", dist + "/binding.js");
writeFileSync(
  dist + "/mapper.js",
  'import { transform as generate } from "./binding.js"; export const transform = text => JSON.parse(generate(text));',
);
const server = read(mapper + "/server.js");
writeFileSync(pkg + "/server.js", server);
const loop = server.slice(server.indexOf("let buffer"), server.lastIndexOf("}"));
assert.ok(loop.includes("process.stdin"));
writeFileSync(pkg + "/js.js", 'import { respond } from "./dist/binding.js";\n' + loop);
for (const target of ["wasm", "wasm-gc"]) {
  copyFileSync(
    mapper + "/_build/" + target + "/release/build/binding/binding.wasm",
    dist + "/" + target + ".wasm",
  );
  writeFileSync(
    pkg + "/run-" + target + ".js",
    'import { readFileSync } from "node:fs"; import { bind } from "./wasm.js"; const respond = bind(readFileSync(new URL("./dist/' +
      target +
      '.wasm", import.meta.url)));\n' +
      loop,
  );
}
writeFileSync(
  cwd + "/tsconfig.json",
  read("e2e/tsconfig.json").replace("openapi-content-mapper", "openapi-ts-hono"),
);
writeFileSync(
  cwd + "/app.mts",
  read("e2e/app.mts").replace("openapi-content-mapper", "openapi-ts-hono/mapper"),
);
const sample = read("e2e/openapi.yml");
writeFileSync(cwd + "/openapi.yml", sample);
const frame = (id, method, params) => {
  const message = JSON.stringify({ jsonrpc: "2.0", id, method, params });
  return "Content-Length: " + Buffer.byteLength(message) + "\r\n\r\n" + message;
};
const input =
  frame(1, "initialize", { positionEncodings: ["utf-16"] }) +
  frame(2, "openProject", { projectHandle: "a", compilerOptions: {} }) +
  frame(3, "transform", { content: sample, projectHandle: "a", fileName: "openapi.yml" }) +
  frame(4, "closeProject", { projectHandle: "a" });
const commands = {
  native: ["./dist/" + exe],
  launcher: ["node", "server.js"],
  js: ["node", "js.js"],
  wasm: ["node", "run-wasm.js"],
  gc: ["node", "run-wasm-gc.js"],
};
const results = Object.fromEntries(
  Object.keys(commands).map((name) => [name, { rpc: [], tsc: [] }]),
);
const names = Object.keys(commands);
for (let round = 0; round < 6; round++) {
  for (const name of names) {
    const [bin, ...args] = commands[name];
    manifest.typescript.contentMapper.exec = commands[name];
    writeFileSync(pkg + "/package.json", JSON.stringify(manifest));
    const start = performance.now();
    const reply = execFileSync(bin === "node" ? process.execPath : resolve(pkg, bin), args, {
      cwd: pkg,
      input,
      encoding: "utf8",
    });
    const end = performance.now();
    assert.ok(reply.includes("getPet"), name);
    const before = performance.now();
    try {
      execFileSync(
        process.execPath,
        [resolve("node_modules/typescript/bin/tsc"), "--runExternalCode", "--pretty", "false"],
        { cwd, encoding: "utf8" },
      );
    } catch (e) {
      console.error(name, e.stdout);
      throw e;
    }
    if (round > 0) {
      results[name].rpc.push(end - start);
      results[name].tsc.push(performance.now() - before);
    }
  }
  names.push(names.shift());
}
for (const [name, { rpc, tsc }] of Object.entries(results)) {
  console.log(
    name,
    ...[rpc, tsc].map((values) => values.sort((a, b) => a - b).map((v) => v.toFixed(1))),
  );
}
