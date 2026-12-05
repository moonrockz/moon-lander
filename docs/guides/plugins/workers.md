---
title: Run a plugin in a worker
summary: Run a plugin in its own process, so a crash or a call that does not return ends only the worker.
order: 6
---
# Run a plugin in a worker

A worker is a separate process that serves one plugin. The host talks to it through its
standard input and output. When the plugin crashes, only the worker ends. When a call does
not return, the host ends the worker at the call limit. The plugin can be of any kind:
MoonBit code, a wasm module or a native library.

```text
host process                              worker process
session -> stdin/stdout frames ---------> serve loop -> plugin
           stderr <---------------------- log lines of the plugin
```

You run the heartbeat of [Write a plugin](quickstart.md) in a worker. The worker is the
same program, started again with the argument `worker`.

## 1. Write the program

`worker-host/moon.pkg`:

```text
import {
  "moonrockz/moon-lander-core" @lander_core,
  "moonrockz/moon-lander-hosting" @hosting,
  "moonrockz/moon-lander-hosting/console" @hosting_console,
  "moonrockz/moon-lander-logging" @logging,
  "moonrockz/moon-lander-plugins/hosting" @plugins_hosting,
  "moonrockz/moon-lander-plugins/process" @plugins_process,
  "moonrockz/moon-lander-plugins/worker" @plugins_worker,
  "acme/pulse/heartbeat",
  "moonbitlang/core/async",
  "moonbitlang/core/encoding/utf8",
  "moonbitlang/core/env",
}

supported_targets = "native"

pkgtype(kind: "executable")
```

`worker-host/main.mbt`, with the `Console` logger of the quickstart. The worker gets only
the variables that you give:

```moonbit notest
fn worker_environment() -> @plugins_process.WorkerEnvironment raise {
  @plugins_process.WorkerEnvironment::empty().set("PULSE_REGION", "eu-west")
}
```

The program:

```moonbit notest
async fn main {
  let args = @env.args()
  // The worker mode: the host starts this program again with the argument `worker`.
  if args.get(1) is Some("worker") {
    @plugins_worker.serve(@heartbeat.heartbeat())
    return
  }
  guard args.get(1) is Some(path) else {
    println("usage: pulse <the absolute path of this program>")
    return
  }
  let worker = @plugins_process.WorkerPlugin::new(
    @lander_core.AbsolutePath::parse(path),
    args=["worker"],
    environment=worker_environment(),
  )
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        worker,
        settings=_ => b"1s",
        call_limit=@lander_core.TimeLimit::millis(500),
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let plugin = running.val.unwrap()
      let beats = plugin.send(@heartbeat.count_event(), b"")
      println("The worker counted \{@utf8.decode(beats)} beats")
      if plugin.enforcement() is Enforced {
        println("The host ends a call at the call limit")
      }
    })
  })
}
```

| Part | What it does |
| --- | --- |
| `serve` | The worker mode. It serves one plugin on standard input and output until the host closes its input |
| `WorkerPlugin::new` | Names the program, its arguments and its environment. The library does not guess the path of the running program |
| `call_limit` | The time limit of one call. At the limit the host ends the worker, and the plugin fails |

## 2. Run it

Give the absolute path of the program:

```shell
moon build --target native
"$PWD/_build/native/debug/build/worker-host/worker-host.exe" \
  "$PWD/_build/native/debug/build/worker-host/worker-host.exe"
```

The MoonBit native build names the file `.exe` on every system.

```text
[INF] heartbeat: one beat each 1s
[INF] heartbeat runs the plugin heartbeat 0.1.0
The worker counted 3 beats
The host ends a call at the call limit
[INF] heartbeat: stopped after 3 beats
[DBG] heartbeat: the worker ended with exit code 0
```

## What the worker gets

| Item | Rule |
| --- | --- |
| Environment variables | Only the variables of a `WorkerEnvironment` that you give, and `SystemRoot` on Windows |
| Standard output | Belongs to the frames. Plain text there breaks the contract, and the plugin fails |
| Standard error | Free. The host writes each line to the log at the warning level |
| Ctrl-C and SIGTERM | The worker ignores them, so it gets its `stop` call from the host |
| The end of the host | When the host ends without a stop, the input of the worker closes, and it ends after its current call |

A variable name must not be empty or have `=` or a NUL character, and a value must not
have a NUL character. `WorkerEnvironment::set` raises `WorkerError` otherwise.

## Before you use a worker

- A worker is not a sandbox. It has the file and network access of the user. To limit
  what plugin code can do, use a [wasm plugin](wasm.md).
- The host owns the worker process, but not the processes that the worker starts.
- Workers need a `native` host.

The details are in [the process package guide](../../../pkgs/plugins/process/README.mbt.md).
