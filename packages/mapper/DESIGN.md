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

The binding benchmark checks byte-identical serialized transform results on the E2E fixture and a 100-route expansion. Times include string transfer. Each warm value is the median of 31 runs after 10 warm-ups. Cold measures module loading and the first transform in a shared Node process with file bytes already read. JS uses dynamic import and Wasm uses synchronous instantiation. The table shows one run. Sizes cover the binding module alone. Only the minified row uses Rolldown 1.6.0 with ESM output and minification before Node's default gzip.

| Target | Bytes | Gzip bytes | Cold ms | 1 route ms | 100 routes ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| JS | 607854 | 83513 | 49.42 | 0.621 | 7.402 |
| JS minified | 159996 | 46497 | 30.16 | 0.641 | 7.184 |
| Wasm | 132866 | 61753 | 16.27 | 0.561 | 9.313 |
| Wasm GC | 143531 | 63541 | 13.47 | 0.331 | 6.495 |

Minified JS has the smallest compressed footprint. Wasm GC had the lowest first-call latency in this run. The CLI and Node API share one Wasm GC module across platforms. The JS and plain Wasm targets are only used for comparison.
