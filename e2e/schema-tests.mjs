import assert from "node:assert/strict";
import { writeFileSync } from "node:fs";
import { transform } from "openapi-ts-hono/mapper";

// Compile the actual emitted source as .mts so skipLibCheck and synthetic
// source mappings cannot hide invalid declarations (e.g. TS2411).
const string = { type: "string" };
const number = { type: "number" };
const obj = (properties, required = Object.keys(properties)) => ({
  type: "object",
  properties,
  required,
});
const schemas = {
  Always: true,
  Impossible: false,
  Choice: { anyOf: [{ enum: [1, 2] }, { enum: [2, 3] }] },
  Exclusive: { oneOf: [{ enum: [1, 2] }, { enum: [2, 3] }] },
  Duplicate: { oneOf: [{ const: false }, { const: false }] },
  AnyTrue: { anyOf: [true, false] },
  AllFalse: { allOf: [string, false] },
  ItemsOnly: { items: { type: "boolean" } },
  MissingType: { properties: { key: number }, required: ["key"] },
  Open: obj({ id: string }),
  Restricted: { type: "string", anyOf: [{ const: "yes" }, number] },
  Both: { allOf: [obj({ a: string }), obj({ b: number })] },
  Nested: { allOf: [{ anyOf: [string, number] }, { enum: [1, false, "ok"] }] },
  Tagged: {
    oneOf: [
      obj({ kind: { const: "a" }, value: number }),
      obj({ kind: { const: "b" }, value: string }),
    ],
  },
  Literal: { const: { key: [null, false, 0, 'a"b'] } },
  MixedEnum: { enum: [null, false, 3, "3", { key: "v" }, [1, 2]] },
  NullOnly: { const: null },
  EmptyEnum: { enum: [] },
  Contradiction: { type: "string", const: 42 },
  Maybe: { type: ["string", "null"] },
  Modern: { type: "string", nullable: true },
  List: { type: "array", items: { anyOf: [{ const: false }, number] } },
  Conditional: { properties: { id: string } },
  MustExist: { type: "object", required: ["id"] },
  Closed: { type: "object", required: ["missing"], additionalProperties: false },
  Mixed: { ...obj({ id: string, label: string }, ["id"]), additionalProperties: number },
  Dictionary: { type: "object", additionalProperties: number },
  Base: { enum: ["a", "b"] },
  Narrow: { $ref: "#/components/schemas/Base", const: "a" },
  Tree: obj({ children: { type: "array", items: { $ref: "#/components/schemas/Tree" } } }, []),
};
const cases = [
  ["Always", [false, {}, null], []],
  ["Impossible", [], [null, 0]],
  ["Choice", [1, 2, 3], [0, "2"]],
  ["Exclusive", [1, 3], [2, 4]],
  ["Duplicate", [], [false, true]],
  ["AnyTrue", [1, null, {}], []],
  ["AllFalse", [], ["x", 0]],
  ["ItemsOnly", [1, null, {}, [true]], [[1]]],
  ["MissingType", [false, null, { key: 1, other: true }], [{}, { key: false }]],
  ["Open", [{ id: "1", extra: 2 }], [{ id: false }]],
  ["Restricted", ["yes"], [1, "no"]],
  ["Both", [{ a: "a", b: 1 }], [{ a: "a" }, { b: 1 }]],
  ["Nested", [1, "ok"], [false, 2, "no"]],
  [
    "Tagged",
    [
      { kind: "a", value: 1 },
      { kind: "b", value: "x" },
    ],
    [{ kind: "b", value: 1 }],
  ],
  ["Literal", [{ key: [null, false, 0, 'a"b'] }], [{ key: [] }, { key: [null, true, 0, 'a"b'] }]],
  ["MixedEnum", schemas.MixedEnum.enum, [true, "4", [2, 1], { key: "x" }]],
  ["NullOnly", [null], [false]],
  ["EmptyEnum", [], [null, 1]],
  ["Contradiction", [], [42, "42"]],
  ["Maybe", [null, "ok"], [1]],
  ["Modern", ["ok"], [null]],
  ["List", [[false, 1], []], [[true], [null]]],
  ["Conditional", [false, 0, "x", null, [], {}, { id: "x" }], [{ id: 1 }]],
  ["MustExist", [{ id: null }, { id: 1 }], [{}]],
  ["Closed", [], [{}, { missing: 1 }]],
  [
    "Mixed",
    [
      { id: "a", count: 1 },
      { id: "a", label: "x" },
    ],
    [{ id: 1 }, { id: "a", count: true }],
  ],
  ["Dictionary", [{ a: 1 }], [{ a: "1" }]],
  ["Narrow", ["a"], ["b"]],
  ["Tree", [{ children: [{}] }], [{ children: [1] }]],
];
function compile(name, version, schemas, cases) {
  const result = transform(JSON.stringify({ openapi: version, components: { schemas } }));
  assert.equal(result.diagnostics, undefined, JSON.stringify(result.diagnostics));
  const lines = [result.text];
  for (const [key, accepted, rejected] of cases) {
    for (const values of [accepted, rejected])
      for (const value of values) {
        if (values === rejected) lines.push("// @ts-expect-error rejected by " + key);
        lines.push(
          "(" + JSON.stringify(value) + ") satisfies schemas[" + JSON.stringify(key) + "];",
        );
      }
  }
  writeFileSync(name + ".mts", lines.join("\n"));
}
compile("modern", "3.1.0", schemas, cases);
compile(
  "legacy",
  "3.0.3",
  {
    Nullable: { ...string, nullable: true },
    Limited: { ...string, nullable: true, enum: ["x"] },
    Explicit: { ...string, nullable: true, enum: ["x", null] },
    Alias: { $ref: "#/components/schemas/Limited", nullable: true },
  },
  [
    ["Nullable", ["x", null], [1]],
    ["Limited", ["x"], [null, "y"]],
    ["Explicit", ["x", null], ["y"]],
    ["Alias", ["x"], [null]],
  ],
);
