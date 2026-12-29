import { execFileSync } from "node:child_process";
import { chmodSync, copyFileSync, mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

mkdirSync("dist", { recursive: true });
const ext = process.platform === "win32" ? ".exe" : "";
const native = "dist/" + process.platform + "-" + process.arch + ext;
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
copyFileSync(build("wasm-gc"), "dist/binding.wasm");
const core = join(process.env.MOON_HOME || join(homedir(), ".moon"), "lib", "core");
for (const name of ["LICENSE", "NOTICE"]) {
  copyFileSync(join(core, name), "dist/moonbit-core-" + name);
}
copyFileSync(".mooncakes/moonbitstack/moonyaml/LICENSE", "dist/moonbitstack-LICENSE");
if (!process.argv.includes("--wasm-only")) {
  copyFileSync(build("native"), native);
  chmodSync(native, 0o755);
}
