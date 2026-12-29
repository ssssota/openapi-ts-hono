import type { paths, schemas, operations } from "./openapi.yml";
import type { transform } from "openapi-ts-hono/mapper";
import { Hono } from "hono";
import { defineApp } from "openapi-ts-hono";

type Response = operations["getPet"]["responses"][200]["content"]["application/json"];
type MapperOutput = ReturnType<typeof transform>;
const ext: MapperOutput["extension"] = ".ts";
const pet: schemas["Pet"] = { id: "🐈", name: "タマ", breed: "cat" };
const response: Response = pet;
// @ts-expect-error Unknown enum member
const invalid: Response = { id: "1", name: "Spot", breed: "wolf" };
// @ts-expect-error Absent methods are not keys
type Absent = paths["/pets/{id}"]["post"];
defineApp<paths>()(new Hono().get("/pets/:id", (c) => c.json(response)));
// @ts-expect-error Missing name
defineApp<paths>()(new Hono().get("/pets/:id", (c) => c.json({ id: "1" })));
