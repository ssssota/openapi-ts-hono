# openapi-ts-hono

Check Hono routes against an OpenAPI contract, or use the contract types on their own.

| Entry point | Purpose |
| --- | --- |
| [openapi-ts-hono](packages/hono) | Check a Hono app against a paths type. Existing openapi-typescript definitions are supported. |
| [openapi-ts-hono/mapper](packages/mapper) | Import OpenAPI 3 YAML as TypeScript types with a MoonBit content mapper. |

## Direct YAML imports

Install `openapi-ts-hono` with TypeScript 7.1 and Node 22+. Add `hono` for the example below. The mapper also works on its own. Add this to tsconfig.json.

```json
{
  "compilerOptions": { "strict": true, "noEmit": true, "module": "NodeNext" },
  "contentMappers": [{ "package": "openapi-ts-hono", "include": ["openapi.yml"] }]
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

Install pnpm, Node.js with npm and MoonBit. Run `moon update` for a fresh MoonBit installation.

```sh
pnpm install
pnpm check
pnpm test
pnpm e2e
```

The E2E command installs one local npm tarball, tests the standalone mapper API, and checks YAML imports against Hono routes.

Only `openapi-ts-hono` is published. The CLI and `openapi-ts-hono/mapper` share one portable Wasm GC module built by the private MoonBit workspace package. Importing the root Hono API does not load Wasm.
