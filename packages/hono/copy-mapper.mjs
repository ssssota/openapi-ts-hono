import { cpSync } from "node:fs";

cpSync("../mapper/dist/mapper", "dist/mapper", { recursive: true });
