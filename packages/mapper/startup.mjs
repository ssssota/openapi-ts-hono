import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";
import { gzipSync } from "node:zlib";
import assert from "node:assert/strict";

const sample = readFileSync("../../e2e/openapi.yml", "utf8");
if (process.argv[2]) {
  const start = performance.now();
  const { transform } = await import(process.argv[2]);
  const loaded = performance.now();
  const output = transform(sample);
  const end = performance.now();
  console.log(
    JSON.stringify({ load: loaded - start, first: end - loaded, total: end - start, output }),
  );
} else {
  const { build } = await import("rolldown");
  const { minifySync } = await import("rolldown/experimental");
  execFileSync("moon", ["build", "--release", "--target", "js"], { stdio: "inherit" });
  const dir = "./_build/js/release/build/binding/";
  const input = dir + "binding.js";
  const source = readFileSync(input, "utf8");
  const files = { release: input };
  for (const mangle of [false, true]) {
    for (const codegen of [false, true]) {
      // Hold compression off and compare to the same printer's baseline.
      const name = (mangle ? "short" : "original") + (codegen ? "-compact" : "-pretty");
      const { code, errors } = minifySync(input, source, {
        module: true,
        compress: false,
        mangle,
        codegen,
      });
      assert.deepEqual(errors, []);
      files[name] = dir + name + ".js";
      writeFileSync(files[name], code);
    }
  }
  files.minified = dir + "binding.min.js";
  await build({ input, output: { file: files.minified, format: "esm", minify: true } });
  const expected = (await import(input)).transform(sample);
  const names = Object.keys(files);
  const runs = Object.fromEntries(names.map((name) => [name, []]));
  for (let i = 0; i < 12; i++) {
    for (const name of names) {
      const result = JSON.parse(
        execFileSync(process.execPath, [process.argv[1], files[name]], { encoding: "utf8" }),
      );
      assert.equal(result.output, expected);
      runs[name].push(result);
    }
    names.push(names.shift());
  }
  console.table(
    Object.entries(files).map(([name, file]) => {
      const bytes = readFileSync(file);
      function median(key) {
        const values = runs[name].map((r) => r[key]).sort((a, b) => a - b);
        return ((values[5] + values[6]) / 2).toFixed(2);
      }
      return {
        name,
        bytes: bytes.length,
        gzip: gzipSync(bytes).length,
        load: median("load"),
        first: median("first"),
        total: median("total"),
      };
    }),
  );
}
