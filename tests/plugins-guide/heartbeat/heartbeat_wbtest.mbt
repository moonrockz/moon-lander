///|
/// Send one request to the plugin and decode its reply.
fn call(
  plugin : @plugins.ServiceInstance,
  request : @plugins.Request,
) -> @plugins.Reply raise {
  let operation = request.operation()
  @plugins.Reply::decode(operation, plugin.respond(operation, request.encode()))
}

///|
test "the heartbeat counts one beat at each tick" {
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  let wake = @plugins.NextStep::Wake(@lander_core.TimeLimit::seconds(1))
  assert_eq(call(plugin, Start(b"1s")), Next(wake))
  assert_eq(call(plugin, Tick(@plugins.Uptime::millis(1000))), Next(wake))
  assert_eq(call(plugin, Tick(@plugins.Uptime::millis(2000))), Next(wake))
  assert_eq(call(plugin, Handle(count_event(), b"")), Handled(wake, b"2"))
}

///|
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

///|
test "the heartbeat fails to start without a time" {
  let plugin = heartbeat().instance(@plugins.PluginLog::new((_, _) => ()))
  assert_eq(
    call(plugin, Start(b"soon")),
    Failed("the settings are not a time such as 1s"),
  )
}

///|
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
