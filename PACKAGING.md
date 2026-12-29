# Proposal for a single npm package

Keep the pnpm workspace. Publish only `openapi-ts-hono` and build the mapper as a private workspace dependency. This proposal is separate from the current two-package release configuration.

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
- Keep packages/mapper as a private MoonBit project. Generate one minified ESM module shared by the stdio server and the mapper subpath. Copy it, both adapters, declarations and licenses into the public dist directory after the Hono build cleans dist. Use a workspace devDependency for build ordering.
- Publish a single tarball with no platform downloads or postinstall script. Check both entry points in a packed E2E consumer. Preserve native and Wasm builds for benchmarks and users building from source. Consider an optional direct native distribution only if compiler startup becomes a priority.
- A second public mapper package would allow an independent version and a framework-neutral name. A runtime dependency on that package would need a launcher in the public package and potentially install two packages. Bundling the mapper keeps one release and avoids relying on transitive package resolution. Existing Hono-only users pay the additional download cost even if they never run the mapper.

A local npm prototype with standalone minified JS, both entry points, licenses and a type-only YAML consumer packed to 61,762 bytes. It installed offline with one package added. The consumer used the workspace's TypeScript and Hono. Type checking and the JS transform both passed. This was a staging experiment, not a published version.

## Measurements

Windows x64, Node 24.22.3, TypeScript 7.1.2, MSVC 14.52. Run `pnpm build`, `pnpm --filter openapi-content-mapper bench`, then `node e2e/compare.mjs`. On Windows run the native build in an x64 Developer Command Prompt. The comparison stages a temporary single-package manifest, rotating launch order across five measured rounds after one warm-up. Each measurement starts a fresh child process. The RPC column covers process startup, initialize, openProject, one transform, closeProject and exit. The tsc column includes the full project check. Both columns show medians in ms for the sample contract. Windows process creation and local machine load can dominate the result.

| Launch command | RPC | tsc |
| --- | ---: | ---: |
| Direct MSVC binary | 62.4 | 563.7 |
| Node spawning the same binary | 240.8 | 763.0 |
| Node with minified JS | 223.3 | 738.3 |
| Node with Wasm | 204.0 | 794.0 |
| Node with Wasm GC | 197.0 | 710.6 |

Direct native launch saved about 175 ms over minified JS in this check. A static exec path for a Windows binary does not cover other platforms. The Node-based tsc ranges overlap. Minified JS is the simplest portable default and avoids maintaining a second runtime and a character-by-character Wasm bridge. Large contracts and long-lived editor sessions need separate measurements.

## Identifier experiment

Run `pnpm --filter openapi-content-mapper bench:startup`. The test rotates six variants over 12 fresh Node processes per variant and checks identical transformation output. Load covers dynamic import. First covers the first call. Total is the median of per-process sums. Timings exclude Node startup. The four controlled rows use the same Oxc printer via Rolldown with compression disabled. Release and full minification are separate end points.

| Variant | Bytes | Load ms | First ms | Total ms |
| --- | ---: | ---: | ---: | ---: |
| MoonBit release | 607854 | 33.12 | 20.26 | 53.12 |
| Original names, formatted | 540388 | 34.63 | 23.13 | 57.49 |
| Original names, compact | 416805 | 33.17 | 19.48 | 52.63 |
| Short names, formatted | 323981 | 29.47 | 19.84 | 50.17 |
| Short names, compact | 200389 | 28.32 | 21.88 | 51.15 |
| Full minification | 170343 | 27.36 | 18.19 | 46.77 |

Shortening identifiers reduced median import time by about 5 ms at both whitespace settings. Removing whitespace saved roughly 1–1.5 ms on import. The first-call results varied. Shorter names plausibly reduce work reading and parsing the generated source. This experiment cannot isolate V8 internals or establish a general execution speedup.
