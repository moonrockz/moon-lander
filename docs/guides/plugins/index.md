---
title: Plugin guides
summary: Run services from plugins in MoonBit, WebAssembly, C, Zig or worker processes, and pick the right kind.
order: 1
---
# Plugin guides

A plugin is a hosted service with one fixed contract. The host starts it, gives it ticks
and events, and stops it. Your application talks to every plugin in the same way, so it
does not depend on how the plugin is made.

```mermaid
flowchart LR
  App[Your application] -->|send event| Host[Host]
  Host -->|describe, start, tick, handle, stop| Plugin[Plugin]
  Plugin -->|reply, next step, log entries| Host
```

## Start here

[Write a plugin](quickstart.md) takes about ten minutes. You write a heartbeat plugin in
MoonBit, run it in a host and ask it for a count.

## Pick a plugin kind

The same contract works for each kind. Write the plugin one time in MoonBit, and you can
run it in the program, as a wasm module or in a worker process.

| Kind | Use it when | Call limit | Guide |
| --- | --- | --- | --- |
| MoonBit code in the program | You write the plugin and trust it | Not enforced | [Write a plugin](quickstart.md) |
| WebAssembly module | The plugin comes from someone else, or from another language with an Extism PDK | Enforced on native | [Run a wasm plugin](wasm.md) |
| Native library in C or Zig | You must call C code, or a library has only a C API | Not enforced | [Link a native plugin](native.md) |
| Worker process | A plugin can crash or hang, and the host must continue | Enforced | [Run a plugin in a worker](workers.md) |

"Enforced" means that the host ends a call at its time limit, and the plugin fails. When
the limit is not enforced, nothing can end a call, so a call that never returns blocks the
host.

## Then pick your task

| I want to | Guide |
| --- | --- |
| Test a plugin with no host and no clock | [Test a plugin](testing.md) |
| Find out why a plugin does not start or fails | [Troubleshooting](troubleshooting.md) |

## Five words

| Word | Meaning |
| --- | --- |
| Contract | The five operations: `describe`, `start`, `tick`, `handle` and `stop` |
| Settings | The bytes that the application gives to `start`. Their form belongs to the plugin |
| Event | A named request of the application, with a payload. The plugin gives reply bytes |
| Next step | What the plugin wants after a call: no tick (`Idle`), a tick after a time (`Wake`), or no more calls (`Finished`) |
| Call limit | The time limit of one call, 5 seconds by default |

## What you need

- MoonBit `1.0.0-rc1` or later, and Moon-Lander `0.18.0` or later.
- A host on `native` or `js`, or on `wasm` under Moonrun. Native plugins and workers need
  `native`.

For the contract in full, read [the plugins module guide](../../../pkgs/plugins/README.mbt.md).
