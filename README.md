# openapi-ts-hono

Check Hono routes against an OpenAPI contract, or use the contract types on their own.

| Package | Purpose |
| --- | --- |
| [openapi-ts-hono](packages/hono) | Check a Hono app against a paths type. Existing openapi-typescript definitions are supported. |
| [openapi-content-mapper](packages/mapper) | Import OpenAPI 3 YAML as TypeScript types with a MoonBit content mapper. |

## Direct YAML imports

With TypeScript 7.1 and Node 22+, install hono, openapi-ts-hono and the openapi-content-mapper dev dependency. Add the mapper to tsconfig.json.

```json
{
  "compilerOptions": { "strict": true, "noEmit": true, "module": "NodeNext" },
  "contentMappers": [{ "package": "openapi-content-mapper", "include": ["openapi.yml"] }]
}
```

```ts
import type { paths, schemas } from "./openapi.yml";
import { Hono } from "hono";
import { defineApp } from "openapi-ts-hono";

const app = defineApp<paths>()(
  new Hono().get("/pets/:id", (c) => {
    const pet: schemas["Pet"] = { id: c.req.param("id"), name: "Mochi" };
    return c.json(pet);
  }),
);
```

Run `npx tsc --runExternalCode` in a trusted project. See the [sample contract](e2e/openapi.yml), [Hono guide](packages/hono/README.md) and [mapper scope](packages/mapper/README.md).

## Development

Install pnpm, Node.js with npm, MoonBit and a native C toolchain supported by MoonBit. Run `moon update` for a fresh MoonBit installation.

```sh
pnpm install
pnpm check
pnpm test
pnpm e2e
pnpm --filter openapi-content-mapper bench
```

The E2E command builds both packages, installs local npm tarballs into a temporary consumer, and runs TypeScript against both the native and Wasm GC implementations. For a binding-only build, run `node build.mjs --wasm-only` in packages/mapper. See [design and benchmark results](packages/mapper/DESIGN.md).
