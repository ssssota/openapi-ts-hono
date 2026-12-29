# openapi-content-mapper

Import OpenAPI 3 YAML as types with TypeScript 7.1 and Node.js 22+. Hono is optional.

```sh
npm install -D typescript openapi-content-mapper
```

Configure [TypeScript content mappers](https://www.typescriptlang.org/docs/handbook/content-mappers/introduction.html) at the top level of tsconfig.json. Limit matching to contracts so unrelated YAML stays untouched.

```json
{
  "compilerOptions": { "strict": true, "noEmit": true },
  "contentMappers": [
    { "package": "openapi-content-mapper", "include": ["openapi.yml", "specs/**/*.yaml"] }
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
import { transform } from "openapi-content-mapper";

const { text, diagnostics } = transform(readFileSync("openapi.yml", "utf8"));
if (diagnostics?.length) throw new Error(diagnostics[0].messageText);
console.log(text);
```

The command `openapi-content-mapper` serves the [TypeScript JSON-RPC protocol](https://www.typescriptlang.org/docs/handbook/content-mappers/implementation.html) on stdio. Each build bundles a native executable for its build host and a Wasm GC module for the Node API and other platforms. The Linux x64 release job therefore provides native Linux x64 and Wasm GC elsewhere.

## Scope

- Supports .yml and .yaml, including JSON syntax. The Node API accepts either syntax. The compiler retains ownership of .json.
- Supports local references to named components, operation IDs, path and operation parameters, request bodies, multiple media types, response codes, objects, arrays, primitives, nullable types, enums, const, additionalProperties, oneOf, anyOf and allOf.
- Use numeric keys for explicit statuses and string keys for ranges and default. Hono checks explicit statuses. Optional request bodies are optional keys and do not impose a required Hono validator.
- This is a structural projection. It does not validate the full OpenAPI document, enforce formats, bounds, exclusive unions, or distinguish readOnly and writeOnly views. Unsupported or unspecified schema shapes can produce unknown. With mixed named and additional properties, TypeScript index signatures also constrain named keys.
- External references are rejected. Bundle multi-file contracts first. Errors are reported at the start of the document. The generated interfaces have no source span mappings.
