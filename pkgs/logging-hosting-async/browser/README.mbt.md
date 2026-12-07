# moonrockz/moon-lander-logging-hosting-async/browser

Opt-in browser DevTools console logging for `js` and `wasm-gc`.

Events map directly to DevTools severity methods (`Trace` and `Debug` to
`console.debug`, `Information` to `console.info`, `Warning` to `console.warn`,
`Error` and `Critical` to `console.error`), with plain escaped text (no ANSI
escape codes) and a plain JavaScript metadata object as the second argument when
structured properties are present.

```moonbit nocheck
///|
/// A synchronous browser console logger and a bounded session destination.
let logger = @browser.BrowserConsoleLogger::new(include_context=true)

///|
let destination = @browser.browser_console_destination(include_context=true)
```

## Targets

- **`js`:** Calls `globalThis.console` and `Date.now()` through the bundled
  browser adapter with no `node:*` imports.
- **`wasm-gc`:** Calls the scalar WebAssembly host import module
  `moonlander_browser_console` (`begin`, `push_text_unit`, `push_data_unit`,
  `flush`, `now_ms`). Supply it from the page using
  `createBrowserConsoleImports` from
  `pkgs/logging-hosting-async/adapters/browser/wasm_host.generated.mjs`:

```js
import { createBrowserConsoleImports } from "./wasm_host.generated.mjs";

const { instance } = await WebAssembly.instantiate(
  bytes,
  createBrowserConsoleImports(),
);
```

- **`native` and `wasm`:** Not supported. Importing this package there fails at
  build time with a target diagnostic. Use [`runtime`](../runtime/README.mbt.md)
  for OS console streams and rolling files.
