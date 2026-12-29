import { execFileSync } from "node:child_process";
import { chmodSync, copyFileSync, mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

mkdirSync("dist/mapper", { recursive: true });
function build(target) {
  const output = execFileSync("moon", ["build", "--release", "--target", target, "--output-json"], {
    encoding: "utf8",
    stdio: ["ignore", "pipe", "inherit"],
  });
  const artifact = output
    .trim()
    .split("\n")
    .map((line) => JSON.parse(line))
    .find((item) => item.$message_type === "artifact" && item.target_backend === target);
  if (!artifact) throw new Error("Missing MoonBit output for " + target);
  return artifact.path;
}
if (process.argv.includes("--native")) {
  const ext = process.platform === "win32" ? ".exe" : "";
  const native = "dist/" + process.platform + "-" + process.arch + ext;
  copyFileSync(build("native"), native);
  chmodSync(native, 0o755);
  process.exit(0);
}
copyFileSync(build("wasm-gc"), "dist/mapper/binding.wasm");
for (const file of ["index.js", "index.d.ts", "server.js", "stdio.js", "wasm.js"]) {
  copyFileSync(file, "dist/mapper/" + file);
}
chmodSync("dist/mapper/server.js", 0o755);
const core = join(process.env.MOON_HOME || join(homedir(), ".moon"), "lib", "core");
for (const name of ["LICENSE", "NOTICE"]) {
  copyFileSync(join(core, name), "dist/mapper/moonbit-core-" + name);
}
copyFileSync(".mooncakes/moonbitstack/moonyaml/LICENSE", "dist/mapper/moonbitstack-LICENSE");
