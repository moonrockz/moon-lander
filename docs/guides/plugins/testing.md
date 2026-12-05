---
title: Test a plugin
summary: Test a MoonBit plugin with direct calls, with no host, no event loop and no clock.
order: 3
---
# Test a plugin

A plugin is a set of short calls, so a test can make the calls itself. The test needs no
host, no event loop and no real time: it gives the time of each tick as a value.

## Make the calls

`Service::instance` gives a plugin that answers calls at once. A small helper encodes a
request and decodes the reply, as the host does.

`heartbeat/heartbeat_wbtest.mbt`:

```moonbit notest
fn call(
  plugin : @plugins.ServiceInstance,
  request : @plugins.Request,
) -> @plugins.Reply raise {
  let operation = request.operation()
  @plugins.Reply::decode(operation, plugin.respond(operation, request.encode()))
}

test "the heartbeat counts one beat at each tick" {
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  let wake = @plugins.NextStep::Wake(@lander_core.TimeLimit::seconds(1))
  assert_eq(call(plugin, Start(b"1s")), Next(wake))
  assert_eq(call(plugin, Tick(@plugins.Uptime::millis(1000))), Next(wake))
  assert_eq(call(plugin, Tick(@plugins.Uptime::millis(2000))), Next(wake))
  assert_eq(call(plugin, Handle(count_event(), b"")), Handled(wake, b"2"))
}
```

The file name ends in `_wbtest.mbt`, so the test sees `heartbeat` and `count_event`
without a package prefix.

## Check each reply

| Reply | Meaning |
| --- | --- |
| `Next(step)` | `start` or `tick` succeeded, with the next step |
| `Handled(step, bytes)` | An event succeeded, with the next step and the reply bytes |
| `Rejected(message)` | `handle` refused the event. The plugin continues |
| `Failed(message)` | The call failed. A host stops a plugin that fails |

Test the refusals and the failures too:

```moonbit notest
test "the heartbeat rejects a payload and keeps running" {
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  ignore(call(plugin, Start(b"1s")))
  assert_eq(
    call(plugin, Handle(count_event(), b"x")),
    Rejected("heartbeat.count takes no payload"),
  )
  assert_eq(
    call(plugin, Handle(count_event(), b"")),
    Handled(Wake(@lander_core.TimeLimit::seconds(1)), b"0"),
  )
}

test "the heartbeat fails to start without a time" {
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  assert_eq(
    call(plugin, Start(b"soon")),
    Failed("the settings are not a time such as 1s"),
  )
}
```

## Check the log entries

`PluginLog::new` takes a function that gets each entry, so a test can keep them:

```moonbit notest
test "the heartbeat writes its log entries" {
  let entries : Array[String] = []
  let plugin = heartbeat().instance(
    @plugins.PluginLog::new((_, text) => entries.push(text)),
  )
  ignore(call(plugin, Start(b"1s")))
  ignore(call(plugin, Tick(@plugins.Uptime::millis(1000))))
  ignore(call(plugin, Stop(Requested)))
  assert_eq(entries, ["one beat each 1s", "stopped after 1 beats"])
}
```

## Run the tests

```shell
moon test heartbeat
```

The same tests run on each target, because the plugin uses no I/O.

## Test the host rules

`Launch` and `Session` hold the rules of the host as values: the call order, the waiting
events and the time of the next tick. A test can check them with given times. See
[Test a plugin](../../../pkgs/plugins/README.mbt.md#test-a-plugin) in the module guide.
