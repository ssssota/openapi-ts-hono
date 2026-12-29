# Type projection and binding selection

## Criteria

1. Preserve route, method, status and media correlations. A consumer should be able to index one operation directly without importing a framework or distributing a conditional over every endpoint.
2. Bound repeated work. Resolve path-level parameter overrides by (in, name) once during generation. Emit schema references as indexed accesses into schemas, so recursive object graphs remain finite. The operations index references paths and does not copy operation bodies.
3. Keep missing keys absent. Consumers can use keyof directly. Extra indexes such as webhooks can be added independently without widening existing method unions.
4. Keep existing Hono and openapi-typescript consumers working. The nested paths projection fits the existing adapter. A flattened endpoint union would duplicate shared input types across statuses and need filtering for lookups. A Hono-specific projection would discard the original media types.
5. Compare binding size, first transformation latency and repeated latency with equivalent outputs.

## Measurements

Run `pnpm build` then `pnpm --filter openapi-content-mapper bench`. One local run used Windows x64, Node 24.22.3, MoonBit 0.1.20261218 and TypeScript 7.1.2. Numbers vary with host, compiler, JIT warm-up and workload.

The type benchmark extracts supported verbs for 100 single-GET paths with the same mapped type. It changes only the presence of seven optional never keys per path. This isolates padding cost and does not measure a specific third-party generator or an entire Hono application.

| Shape | Declaration bytes | TS types | Instantiations |
| --- | ---: | ---: | ---: |
| Sparse | 9,579 | 1,165 | 2,202 |
| Padded | 19,979 | 1,173 | 7,102 |

The binding benchmark checks byte-identical serialized transform results on the E2E fixture and a 100-route expansion. Times include string transfer. Each warm value is the median of 31 runs after 10 warm-ups. Cold measures module loading and the first transform in a shared Node process with file bytes already read. JS uses dynamic import and Wasm uses synchronous instantiation. The table reports medians across five fresh Node processes. Sizes cover the binding module alone, excluding wrappers and the native executable. Only the minified row runs Rolldown 1.0.0-rc.15 with ESM output and minify enabled before Node's default gzip.

| Target | Bytes | Gzip bytes | Cold ms | 1 route ms | 100 routes ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| JS | 607854 | 83513 | 41.19 | 0.544 | 5.262 |
| JS minified | 170343 | 48170 | 27.00 | 0.393 | 5.481 |
| Wasm | 132866 | 61753 | 14.30 | 0.401 | 7.189 |
| Wasm GC | 143531 | 63541 | 11.07 | 0.300 | 4.568 |

Minified JS has the smallest compressed footprint and avoids a separate Wasm asset and string bridge. Wasm GC costs 15,371 extra compressed bytes and had roughly 16 ms lower first-call latency in this test. Warm 100-route medians ranged from 5.038 to 7.060 ms for minified JS and 4.012 to 5.080 ms for Wasm GC. We currently ship Wasm GC for the Node binding. This choice affects the Node API and fallback server. The native CLI shares the projection and JSON-RPC dispatcher and uses a C stub for binary stdio framing only.
