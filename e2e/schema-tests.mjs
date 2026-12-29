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
  RecursiveArray: { type: "array", items: { $ref: "#/components/schemas/RecursiveArray" } },
  NestedStrings: {
    anyOf: [string, { type: "array", items: { $ref: "#/components/schemas/NestedStrings" } }],
  },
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
  ["RecursiveArray", [[], [[[]]]], [[1], [[], "x"]]],
  ["NestedStrings", ["x", [["x"], "y"]], [1, [["x", 1]]]],
];
function compile(name, version, schemas, cases) {
  const result = transform(JSON.stringify({ openapi: version, components: { schemas } }));
  assert.equal(result.diagnostics, undefined, JSON.stringify(result.diagnostics));
  const lines = [result.text];
  if (name === "composite") lines.push("type Impossible<T extends never> = T;");
  for (const [key, accepted, rejected] of cases) {
    if (name === "composite" && !accepted.length)
      lines.push(`type Check${key} = Impossible<schemas["${key}"]>;`);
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

const ref = (name) => ({ $ref: "#/components/schemas/" + name });
const literal = (value) => ({ const: value });
const all = (...allOf) => ({ allOf });
const any = (...anyOf) => ({ anyOf });
const one = (...oneOf) => ({ oneOf });
const closed = { ...obj({ a: string }, []), additionalProperties: false };
const overlap = all({ enum: ["a", "b", "c"] }, { enum: ["b", "c", "d"] });
compile(
  "composite",
  "3.1.0",
  {
    Overlap: overlap,
    Single: all(overlap, literal("b")),
    Same: all(literal("x"), literal("x")),
    Conflict: all(literal("x"), literal("y")),
    Disjoint: all(overlap, { enum: ["a", "d"] }),
    ObjectConflict: all(literal({ a: 1 }), literal({ a: 1, b: 2 })),
    EqualObjects: all(literal({ a: 1, b: 2 }), literal({ b: 2, a: 1 })),
    BadKey: all(obj({ id: string }), obj({ id: number })),
    ExtraConflict: all(
      { ...obj({ a: string }, []), additionalProperties: number },
      obj({ b: string }),
    ),
    ExtraCompatible: all(
      { ...obj({ a: string }, []), additionalProperties: number },
      obj({ b: number, c: string }, ["b"]),
    ),
    OptionalKey: all(obj({ id: string }, []), obj({ id: number }, [])),
    ClosedBase: closed,
    ClosedConflict: all(closed, { type: "object", required: ["b"] }),
    RefConflict: all(ref("ClosedBase"), all({ required: ["b"] })),
    SiblingConflict: { ...closed, allOf: [obj({ b: number })] },
    ClosedOptional: all(closed, obj({ b: number }, [])),
    ClosedCompatible: all(closed, { required: ["a"] }),
    NonObjects: all({ additionalProperties: false }, { required: ["x"] }),
    LiteralBase: { enum: [1, 2, 3] },
    ExclusiveRef: one(all(ref("LiteralBase"), { enum: [1, 2] }), { enum: [2, 3] }),
    NestedChoice: any(one(any(literal(1), literal(2)), literal(2)), literal(3)),
    ConstrainedChoice: all(ref("LiteralBase"), one(number, literal(2))),
    Integral: all({ enum: [0, 1.5, -2] }, { type: "integer" }),
    MultiRef: one(ref("LiteralBase"), all(ref("LiteralBase"), literal(2))),
    StringId: string,
    RefTypeConflict: all(obj({ id: { ...ref("StringId"), type: "number" } }), obj({ id: string })),
    ClosedValue: all(literal({ a: "x", b: true }), closed),
    Unconstrained: all({}, {}),
    Pet: obj({ id: string }),
    TaggedRef: one(
      all(ref("Pet"), obj({ kind: literal("cat") })),
      all(ref("Pet"), obj({ kind: literal("dog") })),
    ),
  },
  [
    ["Overlap", ["b", "c"], ["a", "d"]],
    ["Single", ["b"], ["c", "a"]],
    ["Same", ["x"], ["y"]],
    ["Conflict", [], ["x", "y"]],
    ["Disjoint", [], ["a", "b", "d"]],
    ["ObjectConflict", [], [{ a: 1 }, { a: 1, b: 2 }]],
    ["EqualObjects", [{ a: 1, b: 2 }], [{ a: 1 }]],
    ["BadKey", [], [{}, { id: "x" }, { id: 2 }]],
    ["ExtraConflict", [], [{ b: "wrong" }, { b: 1 }]],
    ["ExtraCompatible", [{ b: 1, a: "x", other: 2 }], [{ b: 1, c: "x" }, { b: 1, other: true }]],
    ["OptionalKey", [{}], [{ id: "x" }, { id: 2 }]],
    ["ClosedConflict", [], [{ b: 2 }, { a: "x", b: 2 }]],
    ["RefConflict", [], [{ b: null }]],
    ["SiblingConflict", [], [{ b: 2 }]],
    ["ClosedOptional", [{}, { a: "x" }], [{ b: 2 }, { c: 1 }]],
    ["ClosedCompatible", [{ a: "x" }], [{}, { a: 1 }, { a: "x", b: 2 }]],
    ["NonObjects", [null, 1, []], [{}, { x: 2 }]],
    ["ExclusiveRef", [1, 3], [2, 4]],
    ["NestedChoice", [1, 3], [2, 4]],
    ["ConstrainedChoice", [1, 3], [2, 4]],
    ["Integral", [0, -2], [1.5, 3]],
    ["MultiRef", [1, 3], [2]],
    ["RefTypeConflict", [], [{ id: "x" }, { id: 1 }]],
    ["ClosedValue", [], [{ a: "x", b: true }]],
    ["Unconstrained", [null, 0, {}, []], []],
    [
      "TaggedRef",
      [
        { id: "1", kind: "cat" },
        { id: "2", kind: "dog" },
      ],
      [{ kind: "cat" }, { id: "3", kind: "bird" }],
    ],
  ],
);
compile(
  "recursive",
  "3.1.0",
  {
    Node: obj({ id: string, child: all(ref("Node")) }, ["id"]),
    Left: obj({ right: all(ref("Right"), obj({ tag: string })) }, []),
    Right: obj({ left: all(ref("Left")) }, []),
  },
  [
    ["Node", [{ id: "a", child: { id: "b" } }], [{ id: "a", child: {} }]],
    ["Left", [{ right: { tag: "x", left: {} } }], [{ right: { left: {} } }]],
  ],
);
compile(
  "legacy",
  "3.0.3",
  {
    Nullable: { ...string, nullable: true },
    StringId: string,
    RefType: all(obj({ id: { ...ref("StringId"), type: "number" } }), obj({ id: string })),
    RefEnum: one({ ...ref("Limited"), enum: [] }, { enum: ["y"] }),
    ClosedBase: closed,
    RefClosed: all({ ...ref("ClosedBase"), type: "string" }, { required: ["b"] }),
    NullableChoice: all({ ...string, nullable: true }, { enum: [null, "x"] }),
    NullIntersection: all({ ...string, nullable: true }, { enum: [null] }),
    Limited: { ...string, nullable: true, enum: ["x"] },
    Explicit: { ...string, nullable: true, enum: ["x", null] },
    Alias: { $ref: "#/components/schemas/Limited", nullable: true },
    Exclusive: one({ enum: ["a", "b"] }, { enum: ["b", "c"] }),
    Blocked: all(closed, { type: "object", required: ["b"] }),
  },
  [
    ["Nullable", ["x", null], [1]],
    ["RefType", [{ id: "x" }], [{ id: 1 }]],
    ["RefEnum", ["x", "y"], ["z"]],
    ["RefClosed", [], [{ b: 1 }]],
    ["NullableChoice", [null, "x"], ["y"]],
    ["NullIntersection", [null], ["x"]],
    ["Limited", ["x"], [null, "y"]],
    ["Explicit", ["x", null], ["y"]],
    ["Alias", ["x"], [null]],
    ["Exclusive", ["a", "c"], ["b"]],
    ["Blocked", [], [{ b: 2 }]],
  ],
);
