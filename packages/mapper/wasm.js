import { readFileSync } from "node:fs";

export function bind(bytes) {
  const module = new WebAssembly.Module(bytes);
  const { put, run, get } = new WebAssembly.Instance(module).exports;
  return (source, rpc = false) => {
    for (const ch of source) put(ch.codePointAt(0));
    const result = new Uint16Array(run(Number(rpc)));
    for (let i = 0; i < result.length; i++) result[i] = get(i);
    return Buffer.from(result.buffer).toString("utf16le");
  };
}

export function load() {
  return bind(readFileSync(new URL("./dist/binding.wasm", import.meta.url)));
}
