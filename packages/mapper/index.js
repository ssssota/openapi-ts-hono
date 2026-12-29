import { load } from "./wasm.js";
const generate = load();

export function transform(source) {
  return JSON.parse(generate(source));
}
