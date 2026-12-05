# Moon-Lander

Moon-Lander is an application framework for MoonBit with no user interface. It
gives a MoonBit program what .NET hosting and configuration give a .NET program:
layered configuration from files, environment variables, and the command line,
typed binding, structured logging, typed actors, SignalR hubs, and a host that
runs commands and services with clear exit codes.

The umbrella module is `moonrockz/moon-lander`, imported as `@lander`.
The configuration packages are in [`moonrockz/moon-lander-config`](../config/README.mbt.md):
its pure core and formats run on `wasm`, `wasm-gc`, `js`, and `native`, its file
host adapters support `native` and `js`, and its browser adapter supports `js`.

## The layer stack

A run moves down this stack. Each layer uses only the layers below it. The
configuration core is pure: hosts give it files and environment values, so the
same inputs give the same configuration on every target.

```layers
Umbrella | @lander: batteries-included CLI entry with sane defaults
Hosting | @hosting: bare builder, services, lifecycle, drivers, exit codes
Binding | @config.bind: typed values with source-aware errors and validation
Conventions | @conventions: discovery, workspaces, environments, profiles
Configuration core | @config: sources, file tree, pure load, merge, provenance
Formats | TOML, YAML, JSON5 and Ion; linked set selected by a virtual package
```

Host adapters sit beside the core. On `native` and `js` they read the files that
a load asks for. A `wasm` or `wasm-gc` host gives the files through a `FileTree`.

The mediator sits beside the stack. It is pure and uses no other layer: the
parts of an application send requests and publish events through typed values,
and middleware holds the cross-cutting steps. The async mediator adds handlers
that wait, on `wasm`, `js` and `native`.

Logging sits at the bottom, beside core. Each part writes structured events
through one `Logger` trait, and the application brings the backend that gets them.
It uses only the MoonBit core library, so each module above can take a `&Logger`.

## What exists today

| Layer | Package | Status |
| --- | --- | --- |
| Core | [`moonrockz/moon-lander-core`](../core/README.mbt.md) | `AppName`, `EnvPrefix`, `AbsolutePath`, `TimeLimit`, and shared typed errors on all four targets |
| Configuration core | [`moonrockz/moon-lander-config`](../config/README.mbt.md) | Value tree, key paths, typed file-tree paths, sources (defaults, files, environment, overrides), file tree and pure load, merge with null rules, provenance, merge policies, lazy secrets, redaction, display helpers (`show`, `explain`, `path_text`) and typed errors |
| Formats | [`formats`](../config/formats/README.mbt.md), `parsers/*` in `moonrockz/moon-lander-config` | TOML, YAML with default/strict profiles, JSON/JSON5 and Ion; default and TOML-only linked sets through a virtual package |
| Host adapters | [`host`](../config/host/README.mbt.md) in `moonrockz/moon-lander-config` | `native` and `js` read files and fill missing variables and the working directory |
| Browser adapter | [`browser`](../config/browser/README.mbt.md) in `moonrockz/moon-lander-config` | js browser URL mounts with explicit manifests, run inputs, limits, cancellation, and typed boundary errors |
| Conventions & profiles | [`conventions`](../config/conventions/README.mbt.md), `profiles` in `moonrockz/moon-lander-config` | Walk-up discovery in three layouts, system and global user directories on every platform, workspaces and member selection, environment files, configuration profiles, local and user overrides, explicit project file, ambiguity, legacy fallback, stop boundary, and isolated mode |
| Binding | [`moonrockz/moon-lander-config`](../config/README.mbt.md) | `bind`, `bind_root`, `bind_or`, `bind_with` (`FromConfig`), `Sourced[T]`, `Options[T]`, `NamedOptions[T]`, and `Validate` with source-aware decode and validation errors |
| Mediator | [`moonrockz/moon-lander-mediator`](../mediator/README.mbt.md) | Typed senders, publish topics that run every handler and report every failure in one `PublishFailed`, a middleware pipeline with fixed order and short-circuit, an explicit context value and `MediatorError` on all four targets |
| Async mediator | [`moonrockz/moon-lander-mediator/async`](../mediator/async/README.mbt.md) | Async senders and topics with sequential and concurrent publish, caller cancellation, the `timeout` middleware, async middleware with a sync `finally_`, and `from_sync` on `wasm`, `js` and `native` |
| Logging | [`moonrockz/moon-lander-logging`](../logging/README.mbt.md), [`logging-hosting-async`](../logging-hosting-async/README.mbt.md) | Bring-your-own `Logger` trait, six levels, structured events with Serilog-style message templates, category routing, context enrichment, configuration binding, console and rolling-file sinks, and hosted lifecycle integration |
| Hosting | [`moonrockz/moon-lander-hosting`](../hosting/README.mbt.md) (`@hosting`), `console`, `argparse`, `moonrun` | Bare builder, six-hook lifecycle engine, `Lifetime`, cancellation checks, exit codes and reports, shutdown timeout, `moonbitlang/core/argparse` integration with priority-700 overrides, native C signal stub and Node/Bun console drivers, embedded wasm/wasm-gc driver, explicit wasm Moonrun driver, enclosing host controls, and `Program` trait |
| Umbrella | `moonrockz/moon-lander` (`@lander`) | Batteries-included `@lander.cli` with linked formats, `app_dirs`, standard flags, environment-file discovery, `@lander.command`, `@lander.build`, target-selecting `@lander.run` and `@lander.run_app`, and `pub using` re-exports |
| Actors & SignalR hubs | [`moonrockz/moon-lander-actors`](../actors/README.mbt.md), [`moonrockz/signalr`](../signalr/README.mbt.md), [`moonrockz/moon-lander-hubs`](../hubs/README.mbt.md) | Typed actors with runtime events, standalone SignalR protocol/client/server, and hosted SignalR hubs |
| Service plugins | [`moonrockz/moon-lander-plugins`](../plugins/README.mbt.md) | One contract for a hosted service, with a pure session, plugins in MoonBit code and `plugin_service` for a host |

The [Configuration](../config/README.mbt.md), [Hosting](../hosting/README.mbt.md),
[Mediator](../mediator/README.mbt.md), [Async mediator](../mediator/async/README.mbt.md)
and [Logging](../logging/README.mbt.md) guides show each module's API with compiled
examples.

## Batteries-included entry

`@lander.cli(name, args)` starts a host builder with sane defaults enabled:

| Default | Enabled by `@lander.cli` | Change or turn off |
| --- | --- | --- |
| Formats | Linked set from `moonrockz/moon-lander-config/formats` (`TOML`, `YAML`, `JSON5`, `Ion`) | `\|> @lander.formats(["toml", "yaml"])` |
| Conventions | `app_dirs(name, prefix~)` | `\|> @lander.conventions(c => ...)` |
| Standard flags | `--environment`, `--config`, `--isolated`, `--project` | `\|> @lander.no_standard_flags()` |
| Environment files | Discovery on; loads only when a name is set | `\|> @lander.no_environments()` |
| Environment variables | `<PREFIX>_*` at priority 600 | `\|> @lander.env_prefix(...)`, `\|> @lander.skip_env_source()` |
| Services record | `Unit` until `build` | `\|> @lander.build(factory)` |
| Driver | Console on `native`/`js`; embedded on `wasm`/`wasm-gc` | `\|> @lander.run(command)` or `\|> @lander.run_app(factory)` |
| Shutdown timeout | 30 seconds | `\|> @lander.shutdown_timeout(limit)` |

The smallest program builds from one source on all four targets:

```mbt check
///|
fn smallest_program(args : Array[String]) -> Unit raise {
  "acme" |> @lander.AppName::parse |> @lander.cli(args) |> @lander.run(_ => ())
}

///|
test "smallest program compiles on all four targets" {
  ignore(smallest_program)
}
```

A larger application writes its full pipeline in the one `@lander` style:

```mbt check
///|
struct DemoServices {
  label : String
  flushes : Ref[Int32]
}

///|
fn demo_pipeline(
  args : Array[String],
  flushes : Ref[Int32],
) -> @lander.HostBuilder[DemoServices] raise {
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(args)
  |> @lander.configure(sources => {
    sources |> @config.defaults({ "app": { "label": "ready" } })
  })
  |> @lander.build(b => {
    label: @config.get_text(b.config, "app.label"),
    flushes,
  })
  |> @lander.service("telemetry", stopping=ctx => {
    ignore(ctx.services.label)
    ctx.services.flushes.val += 1
  })
  |> @lander.shutdown_timeout(@lander.TimeLimit::seconds(5))
}

///|
test "batteries pipeline builds cleanly on all four targets" {
  let flushes = Ref(0)
  ignore(demo_pipeline([], flushes))
  assert_eq(flushes.val, 0)
}
```

Use `@lander.command(fn(name, standard) { ... })` to define a custom argparse
command while keeping the active standard flags. Call `standard.without(...)`
when your command defines its own option with the same id:

```mbt check
///|
test "custom command composes active standard flags" {
  let builder = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(["build", "--environment", "Staging"])
    |> @lander.command((name, standard) => {
      @hosting_argparse.Command(
        name,
        options=standard.options(),
        flags=standard.flags(),
        subcommands=[@hosting_argparse.Command("build")],
      )
    })
  ignore(builder)
}
```

Implement `@lander.Program` on your services record to run it directly with
`@lander.run_app(factory)` instead of a lambda:

```mbt check
///|
struct DemoApp {
  greeting : String
}

///|
impl @lander.Program for DemoApp with fn run(self, ctx) {
  ignore((self.greeting, ctx.environment.application_name))
}

///|
fn run_demo_app(args : Array[String]) -> Unit raise {
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(args)
  |> @lander.run_app(_ => { greeting: "hello", })
}

///|
test "run_app compiles on all four targets" {
  ignore(run_demo_app)
}
```

For full manual control with no defaults enabled, start with
`@hosting.builder` from `moonrockz/moon-lander-hosting`.

## Names, exit codes and starting settings

Names and exit codes are parsed domain types with smart constructors, so
invalid values cannot exist:

| Type | Parse | Rule |
| --- | --- | --- |
| `AppName` | `@lander.AppName::parse("acme")` | Starts with an ASCII letter; then only ASCII letters, digits, `-` and `_` |
| `ServiceName` | `@lander.ServiceName::parse("db")` | Safe as one file path component: starts with `XID_Start`, continues with `XID_Continue`, `-` or `.`, no invisible characters, no trailing `.`, not a Windows device name, at most 128 UTF-8 bytes |
| `ExitCode` | `@lander.ExitCode::from_int(3)`, `ExitCode::success()`, `ExitCode::failure()` | 0 to 255 |

Starting settings can supply the variable set, absolute working directory and
default environment name on any target. Later steps replace them before the run:

```mbt check
///|
test "explicit starting settings in one lander style" {
  let builder = "acme"
    |> @lander.AppName::parse
    |> @lander.cli(
      [],
      env_vars={ "ACME_PORT": "8080" },
      working_dir=@lander.AbsolutePath::parse("/work"),
      environment=@lander.EnvironmentName::parse("Staging"),
    )
    |> @lander.env_vars(({ "ACME_PORT": 9090, "ACME_DEBUG": true } : Json))
    |> @lander.working_dir(@lander.AbsolutePath::parse("/other"))
    |> @lander.formats(["toml"])
    |> @lander.no_environments()
    |> @lander.no_standard_flags()
  ignore(builder)
}
```

## Choose which parsers the executable links

`@lander.cli` registers the formats from `moonrockz/moon-lander-config/formats`.
To trim unused parsers at link time, override that virtual package with
`moonrockz/moon-lander-config/formats/toml` (or a custom implementation) in your
executable's `moon.pkg`. To narrow the active subset at runtime without changing
link-time overrides, add `|> @lander.formats(["toml"])`.

The [format selection guide](../config/formats/README.mbt.md) explains virtual
package overrides and trimming checks.

Configuration profiles are opt-in through `@lander.profiles(@lander.Policy::new())`.
The umbrella re-exports `ProfileName`, `ProfileNames`, `ProfileSelection`,
`ProfileState`, `ProfileResolution` and `Policy`.
