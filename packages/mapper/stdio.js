export async function serve(respond, input = process.stdin, output = process.stdout) {
  let header = "";
  let remaining = 0;
  const body = [];
  for await (const chunk of input) {
    let offset = 0;
    while (offset < chunk.length) {
      if (!remaining) {
        header += String.fromCharCode(chunk[offset++]);
        if (header.length > 8192) throw new Error("Oversized RPC header");
        if (!header.endsWith("\r\n\r\n")) continue;
        remaining = Number(/^Content-Length:[ \t]*(\d+)[ \t]*\r$/im.exec(header)?.[1]);
        if (!Number.isSafeInteger(remaining) || !remaining)
          throw new Error("Invalid Content-Length");
        header = "";
      }
      const count = Math.min(remaining, chunk.length - offset);
      body.push(chunk.subarray(offset, offset + count));
      offset += count;
      remaining -= count;
      if (remaining) continue;
      const response = respond(Buffer.concat(body).toString("utf8"), true);
      body.length = 0;
      if (response)
        output.write("Content-Length: " + Buffer.byteLength(response) + "\r\n\r\n" + response);
    }
  }
}
