# Single-package distribution

The pnpm workspace publishes only `openapi-ts-hono`. The private mapper project supplies a shared Wasm GC module for the Node API and CLI.

## Consumer API

```json
{
  "contentMappers": [
    { "package": "openapi-ts-hono", "include": ["openapi.yml"] }
  ]
}
```

```ts
import { defineApp } from "openapi-ts-hono";
import type { paths } from "./openapi.yml";
```

Use `npx tsc --runExternalCode` in trusted projects. For programmatic use, import `transform` from `openapi-ts-hono/mapper`. Keep `hono` an optional peer so mapper-only consumers can skip it. Users of the Hono entry point still install Hono.

## Build and release

- Keep packages/hono as the public package. Preserve the existing root exports and avoid importing mapper code from the Hono runtime. Add the typescript.contentMapper manifest at the package root and point it at a Node stdio entry point.
- The private packages/mapper project builds first via a workspace development dependency. After the Hono build cleans dist, copy the Wasm GC module, Node adapters, declarations and licenses into dist/mapper. The CLI and the mapper subpath load the same Wasm GC file.
- The single tarball needs no platform downloads or install script. Hono-only users pay the additional download cost. The root entry point does not load Wasm.
