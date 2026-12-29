import { bind } from "./wasm.js";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { gzipSync } from "node:zlib";
import assert from "node:assert/strict";
import { build } from "rolldown";

execFileSync("moon", ["build", "--release", "--target", "js,wasm,wasm-gc"], { stdio: "inherit" });
const js = "./_build/js/release/build/binding/binding.js";
const minified = js.replace(".js", ".min.js");
await build({ input: js, output: { file: minified, format: "esm", minify: true } });
const sample = readFileSync("../../e2e/openapi.yml", "utf8").replaceAll("\r\n", "\n");
const [header, routes] = sample.split("paths:\n");
const [route, components] = routes.split("components:\n");
const large =
  header +
  "paths:\n" +
  Array.from({ length: 100 }, (_, i) =>
    route.replace("/pets/", "/pets" + i + "/").replace("getPet", "getPet" + i),
  ).join("") +
  "components:\n" +
  components;
const expected = new Map();
console.log(process.version, process.platform, process.arch);
for (const [target, file] of Object.entries({
  js,
  minified,
  wasm: "./_build/wasm/release/build/binding/binding.wasm",
  "wasm-gc": "./_build/wasm-gc/release/build/binding/binding.wasm",
})) {
  const bytes = readFileSync(file);
  const start = performance.now();
  let transform;
  if (file.endsWith(".js")) {
    ({ transform } = await import(file));
  } else {
    transform = bind(bytes);
  }
  const first = transform(sample);
  const cold = performance.now() - start;
  console.log(
    target,
    bytes.length,
    gzipSync(bytes).length,
    "cold ms",
    cold.toFixed(2),
  );
  for (const source of [sample, large]) {
    const value = transform(source);
    assert.equal(JSON.parse(value).diagnostics, undefined, value.slice(0, 300));
    if (target === "js") expected.set(source, value);
    assert.equal(value, expected.get(source));
    if (source === sample) assert.equal(value, first);
    for (let i = 0; i < 10; i++) transform(source);
    const times = Array.from({ length: 31 }, () => {
      const t = performance.now();
      transform(source);
      return performance.now() - t;
    }).sort((a, b) => a - b);
    console.log(Buffer.byteLength(source), "bytes, median ms", times[15].toFixed(3));
  }
}
