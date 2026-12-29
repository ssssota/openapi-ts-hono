import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { transform } from "./dist/mapper/index.js";

// Isolate the cost of inserting optional never methods on otherwise equal paths.
const paths = {};
for (let i = 0; i < 100; i++) {
  paths["/users/" + i] = {
    get: {
      responses: {
        200: { content: { "application/json": { schema: { type: "string" } } } },
      },
    },
  };
}
const { text } = transform(JSON.stringify({ openapi: "3.1.0", paths }));
const dir = "_build/types";
mkdirSync(dir, { recursive: true });
const padding = ["head", "post", "put", "delete", "options", "patch", "trace"]
  .map((m) => m + "?: never; ")
  .join("");
for (const dense of [false, true]) {
  const types = dense ? text.replaceAll('"get": ', padding + '"get": ') : text;
  const source =
    types +
    `
type Methods = {
  [P in keyof paths]: {
    [M in keyof paths[P]]-?: NonNullable<paths[P][M]> extends never ? never : M
  }[keyof paths[P]]
}[keyof paths];
const verb: Methods = "get";
`;
  writeFileSync(dir + "/schema.mts", source);
  const report = execFileSync(
    process.execPath,
    [
      "../../node_modules/typescript/bin/tsc",
      "--ignoreConfig",
      "--noEmit",
      "--strict",
      "--skipLibCheck",
      "--extendedDiagnostics",
      dir + "/schema.mts",
    ],
    { encoding: "utf8" },
  );
  console.log(
    dense ? "padded" : "sparse",
    Buffer.byteLength(types),
    report.split("\n").filter((s) => /Types:|Instantiations:/.test(s)),
  );
}
