import assert from "node:assert/strict";
import test from "node:test";
import { serve } from "./stdio.js";

function frame(text) {
  return "Content-Length: " + Buffer.byteLength(text) + "\r\n\r\n" + text;
}

test("split headers, multibyte UTF-8, and adjacent RPC frames", async () => {
  const large = frame("🐈".repeat(65536));
  const bytes = Buffer.from(large + frame("日本語") + frame("end"));
  const chunks = [bytes.subarray(0, 5)];
  for (let i = 5; i < bytes.length; i += 257) chunks.push(bytes.subarray(i, i + 257));
  const output = [];
  await serve((text) => text, chunks, { write: (text) => output.push(text) });
  assert.equal(output.join(""), bytes.toString());
});

test("reject malformed frame lengths", async () => {
  await assert.rejects(
    serve((text) => text, [Buffer.from("Content-Length: 12x\r\n\r\n")]),
    /Invalid Content-Length/,
  );
});
