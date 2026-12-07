---
title: Install
summary: What you need, and how to add Moon-Lander to a MoonBit project.
order: 1
---
# Install

Moon-Lander is a set of MoonBit modules on [mooncakes.io](https://mooncakes.io). You add
the modules that you need to your project with `moon add`.

## What you need

| Tool | Version | Why |
| --- | --- | --- |
| [MoonBit](https://www.moonbitlang.com/download/) | `1.0.0-rc1` or later | The compiler and `moon` |
| A C compiler | The one that MoonBit uses for `native` | Only for the `native` target |
| Node.js or Bun | A current version | Only to run programs for the `js` target |

You do not need Zig. Only an author of a plugin in Zig needs it.

## Make a project

```shell
moon new hello --user acme
cd hello
```

Replace `acme` with your name on mooncakes.io.

## Add the modules

The umbrella module `moonrockz/moon-lander` has the host, configuration and logging,
with good defaults. Most programs start with it:

```shell
moon add moonrockz/moon-lander@0.20.0
moon add moonrockz/moon-lander-config@0.20.0
```

Add `moonrockz/moon-lander-config` too when your code reads configuration values, as
most programs do. Give the exact version. All Moon-Lander modules share one version number, so use the
same version for each module that you add.

Add the optional modules when you need them:

| Module | Add it for |
| --- | --- |
| `moonrockz/moon-lander-actors` | Typed actors with timers and schedules |
| `moonrockz/moon-lander-eventing` | Event sourcing and decider bridges for mediator, actors and hosting |
| `moonrockz/moon-lander-hubs` | SignalR hubs in a host |
| `moonrockz/signalr` | A SignalR client or server without a host |
| `moonrockz/moon-lander-plugins` | Services from plugins in MoonBit, Wasm, C, Zig or worker processes |
| `moonrockz/moon-lander-logging-hosting-async` | Console, browser and rolling-file log sinks |

For example:

```shell
moon add moonrockz/moon-lander-plugins@0.20.0
```

## Import the packages

A package of your project imports the packages that it uses in its `moon.pkg`:

```text
import {
  "moonrockz/moon-lander" @lander,
  "moonrockz/moon-lander-config" @config,
}
```
## Next

Write [your first application](first-app.md).
