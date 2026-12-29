export async function serve(respond) {
  let buffer = Buffer.alloc(0);
  for await (const chunk of process.stdin) {
    buffer = Buffer.concat([buffer, chunk]);
    while (true) {
      const end = buffer.indexOf("\r\n\r\n");
      if (end < 0) break;
      const size = Number(/^Content-Length: *(\d+)/im.exec(buffer.toString("ascii", 0, end))?.[1]);
      if (!Number.isSafeInteger(size)) throw new Error("Invalid Content-Length");
      const next = end + 4 + size;
      if (buffer.length < next) break;
      const response = respond(buffer.toString("utf8", end + 4, next), true);
      buffer = buffer.subarray(next);
      if (response)
        process.stdout.write(
          "Content-Length: " + Buffer.byteLength(response) + "\r\n\r\n" + response,
        );
    }
  }
}
