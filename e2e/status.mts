import type { paths } from "./status.yaml";
import { Hono } from "hono";
import { defineApp } from "openapi-ts-hono";
type Query = paths["/search"]["get"]["parameters"]["query"];
({ filter: 1 }) satisfies Query;
// @ts-expect-error The content schema requires a number
({ filter: "bad" }) satisfies Query;
const check = defineApp<Pick<paths, "/ping">>();
check(new Hono().get("/ping", (c) => c.body(null, 204)));
// @ts-expect-error A 204 response cannot be replaced by JSON at 200
check(new Hono().get("/ping", (c) => c.json({ ok: true })));
