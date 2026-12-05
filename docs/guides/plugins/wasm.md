---
title: Run a wasm plugin
summary: Build a plugin as a WebAssembly module, and run it in a host with limits and no authority.
order: 4
---
# Run a wasm plugin

A wasm plugin is a WebAssembly module that follows the Extism plugin ABI. It can come from
MoonBit or from another language with an Extism PDK. By default it has no file, network,
environment or process access, so a host can run code that it does not fully trust.

You build the heartbeat of [Write a plugin](quickstart.md) as a module, and load it in a
native host.

```text
pulse/
  heartbeat/    the plugin, from the quickstart
  wasm-guest/   the plugin as a wasm module
  wasm-host/    the program that loads the module
```

## 1. Build the module

A module exports one function for each operation. `Guest` makes the service at its first
call and answers each call.

`wasm-guest/moon.pkg`:

```text
import {
  "moonrockz/moon-lander-plugins/guest" @plugins_guest,
  "acme/pulse/heartbeat",
}

supported_targets = "wasm"

pkgtype(kind: "foreign_library")
```

`wasm-guest/guest.mbt`:

```moonbit notest
let guest : @plugins_guest.Guest = @plugins_guest.Guest::new(
  @heartbeat.heartbeat,
)

#export_name("moonlander_describe")
pub fn moonlander_describe() -> Int32 {
  guest.serve(Describe)
}

#export_name("moonlander_start")
pub fn moonlander_start() -> Int32 {
  guest.serve(Start)
}

#export_name("moonlander_handle")
pub fn moonlander_handle() -> Int32 {
  guest.serve(Handle)
}

#export_name("moonlander_tick")
pub fn moonlander_tick() -> Int32 {
  guest.serve(Tick)
}

#export_name("moonlander_stop")
pub fn moonlander_stop() -> Int32 {
  guest.serve(Stop)
}
```

Build it:

```shell
moon build --target wasm --release
```

The module is `_build/wasm/release/build/wasm-guest/wasm-guest.wasm`, about 55 KB.

## 2. Load the module

The host reads the module file and gives the bytes to `WasmPlugin`. The library reads no
file itself.

`wasm-host/moon.pkg`:

```text
import {
  "moonrockz/moon-lander-core" @lander_core,
  "moonrockz/moon-lander-hosting" @hosting,
  "moonrockz/moon-lander-hosting/console" @hosting_console,
  "moonrockz/moon-lander-logging" @logging,
  "moonrockz/moon-lander-plugins/hosting" @plugins_hosting,
  "moonrockz/moon-lander-plugins/wasm" @plugins_wasm,
  "acme/pulse/heartbeat",
  "moonbitlang/core/async",
  "moonbitlang/core/async/fs",
  "moonbitlang/core/encoding/utf8",
  "moonbitlang/core/env",
}

supported_targets = "native"

pkgtype(kind: "executable")
```

`wasm-host/main.mbt`, with the `Console` logger of the quickstart:

```moonbit notest
fn heartbeat_plugin(module_ : Bytes) -> @plugins_wasm.WasmPlugin raise {
  @plugins_wasm.WasmPlugin::new(module_).memory(
    @plugins_wasm.MemoryLimit::pages(64),
  )
}

async fn main {
  guard @env.args().get(1) is Some(path) else {
    println("usage: pulse <path of heartbeat.wasm>")
    return
  }
  let module_ = @fs.read_binary(path)
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        heartbeat_plugin(module_),
        settings=_ => b"1s",
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let beats = running.val.unwrap().send(@heartbeat.count_event(), b"")
      println("The module counted \{@utf8.decode(beats)} beats")
    })
  })
}
```

A memory page has 64 KiB, so this module can use at most 4 MiB.

## 3. Run it

```shell
moon run wasm-host --target native -- _build/wasm/release/build/wasm-guest/wasm-guest.wasm
```

```text
[INF] heartbeat: one beat each 1s
[INF] heartbeat runs the plugin heartbeat 0.1.0
The module counted 3 beats
[INF] heartbeat: stopped after 3 beats
```

## Limits and authority

| Setting | Default | How to change it |
| --- | --- | --- |
| Memory | 64 MiB | `memory(MemoryLimit::pages(n))` of `WasmPlugin` |
| Time of one call | 5 seconds | `call_limit` of `plugin_service` |
| HTTP requests | Denied | `http(handler)`: your handler makes or refuses each request |
| Configuration values for `config_get` | None | `config(values)` |
| Functions of the application | None | `permit(function)`, one time for each function |
| Clock and random source | None | `clock(clock)` and `random(source)` |
| Files, arguments and environment | None | Not available |

Output of the module and its Extism log entries go to the log of the service. The full
list of limits and load errors is in
[the wasm package guide](../../../pkgs/plugins/wasm/README.mbt.md).

## Where it runs

| Host | Call limit |
| --- | --- |
| `native` | Enforced: the host ends a call at the limit |
| `js` under Node.js | Not enforced |
| `wasm` or `wasm-gc` | Not supported: the Extism engine has native and js backends only |
