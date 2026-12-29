#!/usr/bin/env node
import { load } from "./wasm.js";
import { serve } from "./stdio.js";

await serve(load());
