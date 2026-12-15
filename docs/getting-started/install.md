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
moon add moonrockz/moon-lander@0.25.0
moon add moonrockz/moon-lander-config@0.25.0
```

Add `moonrockz/moon-lander-config` too when your code reads configuration values, as
most programs do. Give the exact version. All Moon-Lander modules share one version number, so use the
same version for each module that you add.

Add the optional modules when you need them:

| Module | Add it for |
| --- | --- |
| `moonrockz/moon-lander-diagnostics` | Zero-dependency diagnostics, spans, locations, terminal rendering and JSON/LSP/SARIF codecs |
| `moonrockz/moon-lander-actors` | Typed actors with timers and schedules |
| `moonrockz/moon-lander-eventing` | Event sourcing and decider bridges for mediator, actors and hosting |
| `moonrockz/moon-lander-hubs` | SignalR hubs in a host |
| `moonrockz/signalr` | A SignalR client or server without a host |
| `moonrockz/moon-lander-plugins` | Services from plugins in MoonBit, Wasm, C, Zig or worker processes |
| `moonrockz/moon-lander-logging-hosting-async` | Console, browser and rolling-file log sinks |

For example:

```shell
moon add moonrockz/moon-lander-plugins@0.25.0
```

## Import the packages

A package of your project imports the packages that it uses in its `moon.pkg`:

```text
import {
  "moonrockz/moon-lander" @lander,
  "moonrockz/moon-lander-config" @config,
}
```

## Use device authorization

Add Core for the device grant. Add Config if you want to offer native
credential storage.

```shell
moon add moonrockz/moon-lander-core@0.25.0
moon add moonrockz/moon-lander-config@0.25.0
```

Import the packages you use in your application's `moon.pkg`.

```text
import {
  "moonrockz/moon-lander-core/device" @device,
  "moonrockz/moon-lander-config/credentials" @credentials,
}
```

Your application supplies the HTTP client and the clock. Show the prompt to
the user who started the sign-in. Keep the device code in the polling request.

## Use authorization on its own

For a command or a worker that only needs access checks, add the core module.

```shell
moon add moonrockz/moon-lander-core@0.25.0
```

Import the authorization package in the caller's `moon.pkg`.

```text
import {
  "moonrockz/moon-lander-core/authorization" @auth,
}
```

The host supplies verified access facts and the current policy. For queued
work, check the policy again at dispatch so that revocation takes effect.
Try [your first access check](../guides/authorization/first-check.md) with
two projects and a local test identity.

## Next

Write [your first application](first-app.md).
