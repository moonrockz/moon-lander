---
title: Write a plugin
summary: Write a heartbeat plugin in MoonBit, run it as a service of a host, and send it an event.
order: 2
---
# Write a plugin

You write a heartbeat plugin in four steps. It counts one beat each second, and it tells
the count when the application asks.

```text
pulse/
  heartbeat/   the plugin
  host/        the program that runs it
```

## 1. Make the project

```shell
moon new pulse --user acme
cd pulse
moon add moonrockz/moon-lander-core@0.19.0
moon add moonrockz/moon-lander-hosting@0.19.0
moon add moonrockz/moon-lander-logging@0.19.0
moon add moonrockz/moon-lander-plugins@0.19.0
mkdir heartbeat host
```

Replace `acme` with your name on mooncakes.io.

## 2. Write the plugin

The host drives a plugin with short calls. The plugin has no loop and no task: it keeps
its state in local variables, and each call gives the next step.

`heartbeat/moon.pkg`:

```text
import {
  "moonrockz/moon-lander-core" @lander_core,
  "moonrockz/moon-lander-plugins" @plugins,
  "moonbitlang/core/encoding/utf8",
}
```

`heartbeat/heartbeat.mbt`:

```moonbit notest
pub fn count_event() -> @plugins.EventName raise {
  @plugins.EventName::parse("heartbeat.count")
}

pub fn heartbeat() -> @plugins.Service raise {
  let description = @plugins.Description::new(
    @plugins.PluginName::parse("heartbeat"),
    @plugins.PluginVersion::parse("0.1.0"),
    [count_event()],
  )
  @plugins.Service::new(description, (settings, log) => {
    let interval = @lander_core.TimeLimit::parse(@utf8.decode(settings)) catch {
      _ =>
        raise @plugins.ServiceFailed("the settings are not a time such as 1s")
    }
    log.write(Information, "one beat each \{interval}")
    let mut beats = 0
    @plugins.RunningService::new(
      Wake(interval),
      tick=_ => {
        beats += 1
        Wake(interval)
      },
      handle=(_, payload) => {
        guard payload.length() == 0 else {
          raise @plugins.EventRejected("heartbeat.count takes no payload")
        }
        (Wake(interval), @utf8.encode(beats.to_string()))
      },
      stop=_ => log.write(Information, "stopped after \{beats} beats"),
    )
  })
}
```

| Part | What it does |
| --- | --- |
| `Description` | The name, the version and the events of the plugin. The host sends no other event |
| The function of `Service::new` | Runs at `start` with the settings bytes. It gives the first next step and the handlers |
| `Wake(interval)` | Asks for one tick after the interval |
| `tick` | Counts one beat and asks for the next tick |
| `handle` | Gives the count as the reply. `EventRejected` refuses one event, and the plugin continues |
| `stop` | Runs when the host stops |

## 3. Write the host

The host runs the plugin as a service with the name `heartbeat`. The command waits a
little, then sends the event `heartbeat.count`.

`host/moon.pkg`:

```text
import {
  "moonrockz/moon-lander-core" @lander_core,
  "moonrockz/moon-lander-hosting" @hosting,
  "moonrockz/moon-lander-hosting/console" @hosting_console,
  "moonrockz/moon-lander-logging" @logging,
  "moonrockz/moon-lander-plugins/hosting" @plugins_hosting,
  "acme/pulse/heartbeat",
  "moonbitlang/core/async",
  "moonbitlang/core/encoding/utf8",
}

supported_targets = "native+js"

pkgtype(kind: "executable")
```

`host/main.mbt`:

```moonbit notest
priv struct Console {}

impl @logging.Logger for Console with fn log(_self, event) {
  println(event.to_line())
}

async fn main {
  @plugins_hosting.with_plugins(plugins => {
    let running : Ref[@plugins_hosting.RunningPlugin?] = Ref(None)
    let host = @hosting.builder(@lander_core.AppName::parse("pulse"), [])
      |> @plugins_hosting.plugin_service(
        plugins,
        "heartbeat",
        @heartbeat.heartbeat(),
        settings=_ => b"1s",
        logger=Console::{ },
        started=plugin => running.val = Some(plugin),
      )
      |> @hosting.build(_ => ())
    @hosting_console.run(host, _ => {
      @async.sleep(3500)
      let beats = running.val.unwrap().send(@heartbeat.count_event(), b"")
      println("The plugin counted \{@utf8.decode(beats)} beats")
    })
  })
}
```

| Part | What it does |
| --- | --- |
| `with_plugins` | Owns the task that calls the plugins. The host runs inside it |
| `plugin_service` | Adds the plugin as a service. `settings` gives the bytes for `start` |
| `started` | Gets the running plugin after `start`, so the command can send events |
| `send` | Sends one event and waits for the reply bytes |

## 4. Run it

```shell
moon run host --target native
```

```text
[INF] heartbeat: one beat each 1s
[INF] heartbeat runs the plugin heartbeat 0.1.0
The plugin counted 3 beats
[INF] heartbeat: stopped after 3 beats
```

The plugin starts before the command and stops after it, as each hosted service does.
The log entries of the plugin have the service name in front.

## What happens when something goes wrong

| Problem | Result |
| --- | --- |
| The settings are not a time | `start` fails, and the host does not start |
| The application sends a payload | The sender gets `RejectedEvent`, and the plugin continues |
| The plugin raises another error | The plugin fails, and the host stops with exit code 1 |

## Next

- [Test a plugin](testing.md) with no host.
- Run the same plugin [as a wasm module](wasm.md) or [in a worker](workers.md).
