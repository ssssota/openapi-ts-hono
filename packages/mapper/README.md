# openapi-ts-hono/mapper

Import OpenAPI 3 YAML as types with TypeScript 7.1 and Node.js 22+. Hono is optional.

```sh
npm install -D typescript openapi-ts-hono
```

Configure [TypeScript content mappers](https://www.typescriptlang.org/docs/handbook/content-mappers/introduction.html) at the top level of tsconfig.json. Limit matching to contracts so unrelated YAML stays untouched.

```json
{
  "compilerOptions": { "strict": true, "noEmit": true },
  "contentMappers": [
    { "package": "openapi-ts-hono", "include": ["openapi.yml", "specs/**/*.yaml"] }
  ]
}
```

```ts
import type { schemas, paths, operations } from "./openapi.yml";

type Pet = schemas["Pet"];
type GetPet = paths["/pets/{id}"]["get"];
type Params = GetPet["parameters"]["path"];
type Result = operations["getPet"]["responses"][200]["content"]["application/json"];
```

Run `npx tsc --runExternalCode` in trusted projects. The mapper runs as a compiler subprocess. Use type-only imports. No YAML runtime loader or generated files are needed. With openapi-ts-hono, pass `paths` directly to `defineApp<paths>()`.

## Node API

```js
import { readFileSync } from "node:fs";
import { transform } from "openapi-ts-hono/mapper";

const { text, diagnostics } = transform(readFileSync("openapi.yml", "utf8"));
if (diagnostics?.length) throw new Error(diagnostics[0].messageText);
console.log(text);
```

The command `openapi-content-mapper` serves the [TypeScript JSON-RPC protocol](https://www.typescriptlang.org/docs/handbook/content-mappers/implementation.html) on stdio. The CLI and Node API use the same Wasm GC module shipped in openapi-ts-hono. This workspace package is private.

## Scope

The mapper emits only declared methods, so `keyof` gives the supported verbs for each path. It merges path and operation parameters during generation. Operations reference `paths`. The exported `schemas` interface and local references share internal type aliases so recursive objects and arrays can refer to themselves.

- Supports .yml and .yaml, including JSON syntax. The Node API accepts either syntax. The compiler retains ownership of .json.
- Supports local references to named components, operation IDs, path and operation parameters, request bodies, multiple media types, response codes, objects, arrays, primitives, nullable types, enums, const, additionalProperties, oneOf, anyOf and allOf.
- Use numeric keys for explicit statuses and string keys for ranges and default. Hono checks explicit statuses. Optional request bodies are optional keys and do not impose a required Hono validator.
- OpenAPI 3.0 nullable widens an explicit type. An enum can still exclude null. In 3.1 use an explicit null type. Without a type, object and array keywords apply only to their respective instance kinds.
- `anyOf` permits overlap. When `const` or `enum` bounds the possible values, the mapper evaluates supported combinations of `allOf`, `anyOf`, `oneOf` and local schema references. A value must match exactly one `oneOf` branch. Unsupported constraints and deeply nested compositions fall back to structural types, which may admit overlapping values.
- Object intersections check required keys against each branch's own `additionalProperties` rules. Impossible required keys make the object branch `never`. An impossible optional key can still be omitted. TypeScript does not enforce exact object shapes for arbitrary variables.
- This is a structural projection. It does not validate the full OpenAPI document, enforce formats or bounds, or distinguish readOnly and writeOnly views. Unsupported or unspecified schema shapes can produce unknown. For mixed named and additional properties, the index signature also admits the named value types because TypeScript cannot exclude individual names from a string index.
- External references are rejected. Bundle multi-file contracts first. Errors are reported at the start of the document. The generated interfaces have no source span mappings.
