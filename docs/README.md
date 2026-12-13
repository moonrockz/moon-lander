---
title: Overview
summary: What Moon-Lander is, what it gives a MoonBit program, and where to start.
order: 1
---
# Moon-Lander documentation

Moon-Lander is an application framework for MoonBit. It gives a MoonBit program what
.NET hosting and configuration give a .NET program: configuration from files,
environment variables and the command line, typed binding, structured logging, and a
host that runs commands and services with clear exit codes. It has no user interface.

## Start here

| I want to | Page |
| --- | --- |
| Add Moon-Lander to a project | [Install](getting-started/install.md) |
| Write and run a first program in five minutes | [Your first application](getting-started/first-app.md) |
| See what the latest release added | [What's new](whats-new.md) |
| Decide who can read a report in one project | [Authorization guides](guides/authorization/index.md) |
| Run code from Wasm, C, Zig or other programs as services | [Plugin guides](guides/plugins/index.md) |
| Run one async contract on wasm, wasm-gc, js and native | [Runtime guide](guides/runtime/index.md) |
| Connect event sourcing deciders, projections and reactors to Moon-Lander | [Eventing bridges](guides/eventing/index.md) |
| Let browsers and programs call my server while they are connected | [SignalR guides](guides/signalr/index.md) |
| Understand how a run works from start to end | [Design overview](design/overview.md) |

## What you get

| Need | Module | Guide |
| --- | --- | --- |
| A program with good defaults in one pipeline | `moonrockz/moon-lander` | [Moon-Lander](../pkgs/lander/README.mbt.md) |
| Layered configuration and typed binding | `moonrockz/moon-lander-config` | [Configuration](../pkgs/config/README.mbt.md) |
| Commands, services, lifetime and exit codes | `moonrockz/moon-lander-hosting` | [Hosting](../pkgs/hosting/README.mbt.md) |
| Access checks for people, services and agents | `moonrockz/moon-lander-core` | [Authorization](../pkgs/core/authorization/README.mbt.md) |
| Structured logs with any backend | `moonrockz/moon-lander-logging` | [Logging](../pkgs/logging/README.mbt.md) |
| Requests, events and middleware between parts | `moonrockz/moon-lander-mediator` | [Mediator](../pkgs/mediator/README.mbt.md) |
| Typed actors with timers | `moonrockz/moon-lander-actors` | [Actors](../pkgs/actors/README.mbt.md) |
| Real-time hubs that speak the SignalR protocol | `moonrockz/moon-lander-hubs` | [Hubs](../pkgs/hubs/README.mbt.md) |
| Services from plugins in MoonBit, Wasm, C, Zig or worker processes | `moonrockz/moon-lander-plugins` | [Plugins](../pkgs/plugins/README.mbt.md) |
| Event sourcing bridges for mediator, actors and hosting | `moonrockz/moon-lander-eventing` | [Eventing](../pkgs/eventing/README.mbt.md) |

## The layer stack

A run moves down this stack. Each layer uses only the layers below it.

```layers
Umbrella | @lander: one pipeline with good defaults
Hosting | Builder, services, lifetime, drivers and exit codes
Binding | Typed values with errors that name their source
Conventions | Discovery, environments, workspaces and profiles
Configuration core | Sources, file tree, pure load, merge and provenance
Formats | TOML, YAML, JSON5 and Ion, selected when you build
```

## Targets

The pure parts, such as the configuration core, binding, logging and the mediator, build
for `wasm`, `wasm-gc`, `js` and `native`. A host runs on `native` and `js`, and on `wasm`
under Moonrun. Some features need one target, for example plugins in C or in worker
processes need `native`. The guide of each package names its targets.
