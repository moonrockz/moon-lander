# Plugins

Package: `moonrockz/moon-lander-plugins`

Service plugins for Moon-Lander. A plugin is a hosted service with one fixed
contract, so the application does not depend on how the plugin is made. This
release has plugins in MoonBit code, in WebAssembly modules and in linked native
libraries, and a native host can run a plugin of each kind in a worker process.

```text
host start hook   --> describe, start(settings)      next step: wake after 1 s
1 s later         --> tick(time since start)         next step: wake after 1 s
application event --> handle("heartbeat.count")      reply "1"
host stop hook    --> stop(reason), then the release
```

| Package | Targets | Contents |
| --- | --- | --- |
| `moonrockz/moon-lander-plugins` | wasm, wasm-gc, js, native | The contract types, the message encoding, the pure session, `Service`, and the `Plugin` and `Transport` traits |
| `moonrockz/moon-lander-plugins/hosting` | native, js, wasm | [`plugin_service`](hosting/README.mbt.md): a plugin as a service of a host |
| `moonrockz/moon-lander-plugins/wasm` | native, js | [`WasmPlugin`](wasm/README.mbt.md): a plugin in a WebAssembly module, with limits and no authority by default |
| `moonrockz/moon-lander-plugins/guest` | wasm | [`Guest`](guest/README.mbt.md): a MoonBit `Service` as a wasm plugin |
| `moonrockz/moon-lander-plugins/abi` | native | [`NativePlugin`](abi/README.mbt.md): a linked plugin in Zig, C or another language with a C ABI, the C header and the Zig build package |
| `moonrockz/moon-lander-plugins/process` | native | [`WorkerPlugin`](process/README.mbt.md): a plugin of any kind in its own worker process, with an enforced call limit |
| `moonrockz/moon-lander-plugins/worker` | native | [`serve`](worker/README.mbt.md): the serve loop of a worker program |

## Write a plugin

The host drives the plugin with short calls. The plugin has no loop and no task.
This plugin counts one beat at each tick and gives the count for an event:

```mbt check
///|
fn heartbeat() -> @plugins.Service raise {
  let count_event = @plugins.EventName::parse("heartbeat.count")
  let description = @plugins.Description::new(
    @plugins.PluginName::parse("heartbeat"),
    @plugins.PluginVersion::parse("0.1.0"),
    [count_event],
  )
  @plugins.Service::new(description, (settings, log) => {
    // The application chose the bytes of the settings: here, text such as "1s".
    let interval = @lander_core.TimeLimit::parse(@utf8.decode(settings)) catch {
      _ => raise @plugins.ServiceFailed("no interval")
    }
    let mut beats = 0
    @plugins.RunningService::new(
      Wake(interval),
      tick=_ => {
        beats += 1
        Wake(interval)
      },
      handle=(_, payload) => {
        guard payload.length() == 0 else {
          raise @plugins.EventRejected("bad payload")
        }
        (Wake(interval), @utf8.encode(beats.to_string()))
      },
      stop=_ => log.write(Information, "stopped after \{beats} beats"),
    )
  })
}
```

The function of `Service::new` runs at `start`. The state is in its local
variables, so each start has its own state.

A call runs on the event loop of the host. While it runs, the host does no other
work, and nothing can end it. Keep each call short.

## The contract

| Operation | When | The plugin gets | The plugin gives |
| --- | --- | --- | --- |
| `describe` | First, one time | Nothing | Contract version, name, version and the names of its events |
| `start` | After a valid description | The settings bytes of the application | The next step |
| `tick` | At the wake time | The time since the start | The next step |
| `handle` | When the application sends an event | The event name and the payload bytes | The next step and the reply bytes |
| `stop` | When the host stops | The stop reason | Nothing |

The next step says what the host does next:

| Next step | Meaning |
| --- | --- |
| `Idle` | No tick. The plugin only waits for events |
| `Wake(time)` | One tick, this long after the end of the call |
| `Finished` | No more calls. The host releases the plugin and continues to run |

The latest next step replaces the earlier one. In the example, an event moves the
next tick to one interval after that event. A plugin that must keep its rhythm
calculates the time that remains.

## Order

- The plugin gets one call at a time.
- Events and ticks that arrive during a call wait, and run in the order of arrival.
- A sender that is cancelled while it waits does not reach the plugin.
- When the host stops, the waiting events fail with `PluginStopped`, the call in
  progress ends, and then the plugin gets `stop`.

## Failures

| What happens | Result |
| --- | --- |
| The application sends an event that the description does not have | The sender gets `UnknownEvent`. The plugin gets no call |
| `handle` raises `EventRejected` | The sender gets `RejectedEvent` with the message. The plugin continues, and its planned tick stays |
| Another error, a trap, a lost connection or a message that breaks the contract | The plugin failed. The sender and the waiting senders get `PluginFailed` |
| `describe` or `start` fails | The host does not start |

A failed plugin gets no more calls, also no `stop`. The host stops with the exit
code 1. There is no automatic restart. In a MoonBit plugin, `panic` and `abort` are
not errors: they end the program.

## Test a plugin

`Service::instance` answers calls with no host, no event loop and no clock:

```mbt check
///|
test "the plugin counts its ticks" {
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  let call = (request : @plugins.Request) => {
    let operation = request.operation()
    @plugins.Reply::decode(
      operation,
      plugin.respond(operation, request.encode()),
    )
  }
  let wake = @plugins.NextStep::Wake(@lander_core.TimeLimit::seconds(1))
  let count = @plugins.EventName::parse("heartbeat.count")
  assert_eq(call(Start(b"1s")), Next(wake))
  assert_eq(call(Tick(@plugins.Uptime::millis(1000))), Next(wake))
  assert_eq(call(Handle(count, b"")), Handled(wake, b"1"))
  assert_eq(call(Handle(count, b"x")), Rejected("bad payload"))
}
```

`Launch` and `Session` hold the rules of the host side as values. They have no clock and
no I/O, so a test gives the time:

```mbt check
///|
test "the host makes one tick after one second" {
  let at = millis => @plugins.Instant::millis(millis)
  let limit : @plugins.CallLimit = {
    limit: @lander_core.TimeLimit::seconds(5),
    enforcement: NotEnforced,
  }
  let (launch, _) = @plugins.Launch::new(at(0), limit, b"1s")
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  guard launch.answered(at(0), plugin.respond(Describe, b""))
    is Call(launch, start, _) else {
    fail("expected the start call")
  }
  guard launch.answered(at(0), plugin.respond(Start, start.encode()))
    is Started(session, _) else {
    fail("expected a session")
  }
  assert_eq(session.next_time(), Some(at(1000)))
  assert_eq(session.next_call(at(999)).1, None)
  assert_eq(
    session.next_call(at(1000)).1,
    Some(Tick(@plugins.Uptime::millis(1000))),
  )
}
```

## The message encoding

A transport carries an operation and request bytes to the plugin, and a status and
response bytes back. `Request` and `Reply` encode and decode the bytes. Integers are
little-endian, with no padding.

| Operation | Request | Response with status 0 |
| --- | --- | --- |
| `describe` | Empty | JSON in UTF-8: `contract`, `name`, `version`, `events` |
| `start` | The settings bytes | Next step |
| `handle` | `u32` length of the name, the name in UTF-8, the payload | Next step, then the reply bytes |
| `tick` | `u64` milliseconds since the start | Next step |
| `stop` | `u32` reason: 0 completed, 1 requested, 2 signal, 3 embedder, 4 start failed, 5 failed | Empty |

The next step is two `u32` values: the kind (0 idle, 1 wake, 2 finished), and the wake
time in milliseconds, which is 0 for idle and finished. Status 1 is a rejected event,
and status 2 is a failure. Then the response is a message in UTF-8.

A name of a plugin or an event starts with an ASCII letter, has only ASCII letters,
digits, `.`, `-` and `_`, and has at most 128 characters. A plugin version has 1 to 64
printable ASCII characters and no space.
