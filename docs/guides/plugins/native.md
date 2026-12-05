---
title: Link a native plugin
summary: Write a plugin in C, link it into a native program, and run it as a service.
order: 5
---
# Link a native plugin

A native plugin is a library in C, Zig or another language with a C ABI. You link it into
your program, and it runs in the host process at full speed. It can call any C library.

A native plugin has the authority of your program, and the host cannot end a call that
does not return. Use one for code that you trust. To run it apart from the host, put it
[in a worker](workers.md).

You write the heartbeat in C and link it as a `native-stub` of the program, so the MoonBit
build compiles it. You need no Zig.

```text
pulse/
  native-host/
    heartbeat.c   the plugin in C
    main.mbt      the program
    moon.pkg
```

## 1. Write the plugin in C

The plugin includes `moonlander_plugin.h`, which the `abi` package ships. It fills one
service table with seven functions and gives the table from an entry function.

| Function | When the host calls it |
| --- | --- |
| `create` | One time, before the first call. It makes the state of the plugin |
| `describe`, `start`, `handle`, `tick`, `stop` | For each operation of the contract |
| `destroy` | One time, after the last call. It frees the state |

Each operation gets the request bytes and gives a status and response bytes. The response
memory comes from `alloc` of the host, which frees it after the call. This plugin wants
its interval in milliseconds as text, such as `1000`:

```c
static uint32_t
heartbeat_tick(void *state, const uint8_t *request, uint64_t length, moonlander_buffer *response)
{
  (void)request;
  (void)length;
  Heartbeat *heartbeat = (Heartbeat *)state;
  heartbeat->beats += 1;
  uint8_t next[8];
  put_wake(next, heartbeat->interval);
  return respond(heartbeat->host, response, MOONLANDER_STATUS_SUCCESS, next, sizeof next);
}
```

The table names the ABI version, its own size and the seven functions:

```c
static const moonlander_service heartbeat_service = {
  MOONLANDER_ABI_VERSION, sizeof(moonlander_service), heartbeat_create, heartbeat_describe,
  heartbeat_start,        heartbeat_handle,           heartbeat_tick,   heartbeat_stop,
  heartbeat_destroy,
};
```

The program calls the entry function to get the table:

```c
const moonlander_service *
pulse_heartbeat(void)
{
  return &heartbeat_service;
}
```

The full file is
[`tests/plugins-guide/native-host/heartbeat.c`](https://github.com/moonrockz/moon-lander/blob/main/tests/plugins-guide/native-host/heartbeat.c).
Copy it, and change the `#include` line to the path of `moonlander_plugin.h` in
`.mooncakes/moonrockz/moon-lander-plugins/abi/` of your project.

## 2. Link it

`native-host/moon.pkg` compiles the C file with the program:

```text
import {
  "moonrockz/moon-lander-core" @lander_core,
  "moonrockz/moon-lander-hosting" @hosting,
  "moonrockz/moon-lander-hosting/console" @hosting_console,
  "moonrockz/moon-lander-logging" @logging,
  "moonrockz/moon-lander-plugins" @plugins,
  "moonrockz/moon-lander-plugins/abi" @plugins_abi,
  "moonrockz/moon-lander-plugins/hosting" @plugins_hosting,
  "moonbitlang/core/async",
  "moonbitlang/core/encoding/utf8",
}

supported_targets = "native"

pkgtype(kind: "executable")

options(
  "native-stub": [ "heartbeat.c" ],
)
```

## 3. Load it

The program declares the entry function, and `NativePlugin::load` checks the table. The
rest is the host of the quickstart, with the settings that this plugin wants.

`native-host/main.mbt`, with the `Console` logger of the quickstart:

```moonbit notest
extern "C" fn pulse_heartbeat() -> @plugins_abi.ServiceTable = "pulse_heartbeat"

async fn main {
  let heartbeat = @plugins_abi.NativePlugin::load(pulse_heartbeat())
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        heartbeat,
        settings=_ => b"1000",
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let count = @plugins.EventName::parse("heartbeat.count")
      let beats = running.val.unwrap().send(count, b"")
      println("The C plugin counted \{@utf8.decode(beats)} beats")
    })
  })
}
```

`load` fails with `NativePluginError` when the table has another ABI version, is too
small, or misses a function.

## 4. Run it

```shell
moon run native-host --target native
```

```text
[INF] heartbeat: started
[INF] heartbeat runs the plugin heartbeat 0.1.0
The C plugin counted 3 beats
[INF] heartbeat: stopped after 3 beats
```

## Threads and wake requests

A plugin can start its own threads, with these rules:

- Call `alloc`, `free` and `log` of the host table only during `create` or a call, on the
  thread of that call.
- Call `wake` from any thread to ask for a tick. When no call runs, the host calls `tick`
  within 100 ms. Many requests before that tick give one tick.
- End each thread before `destroy` returns.

## Plugins in Zig

The `abi` package also ships a Zig build package with `addPlugin`, which builds a plugin as
a static library and links it into the program. See
[A plugin in Zig](../../../pkgs/plugins/abi/README.mbt.md#a-plugin-in-zig) in the package
guide, with the rules for memory and threads.
