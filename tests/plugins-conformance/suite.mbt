///|
/// One call of the suite, with the reply and the log entries that each heartbeat
/// plugin must give.
pub struct Exchange {
  request : @plugins.Request
  reply : @plugins.Reply
  logs : ReadOnlyArray[(@logging.Level, String)]
}

///|
/// One run of a new plugin instance.
pub struct Scenario {
  name : String
  exchanges : ReadOnlyArray[Exchange]
}

///|
/// The log entries that a plugin wrote.
pub struct LogRecorder {
  priv entries : Array[(@logging.Level, String)]
}

///|
/// Make a recorder with no entries.
pub fn LogRecorder::new() -> LogRecorder {
  { entries: [], }
}

///|
/// The log that a transport gives its entries to.
pub fn LogRecorder::log(self : LogRecorder) -> @plugins.PluginLog {
  @plugins.PluginLog::new((level, text) => self.entries.push((level, text)))
}

///|
/// Take the entries since the last call of this function.
fn LogRecorder::take(self : LogRecorder) -> Array[(@logging.Level, String)] {
  let entries = self.entries.copy()
  self.entries.clear()
  entries
}

///|
fn exchange(
  request : @plugins.Request,
  reply : @plugins.Reply,
  logs~ : Array[(@logging.Level, String)] = [],
) -> Exchange {
  { request, reply, logs: ReadOnlyArray::from_array(logs), }
}

///|
fn scenario(name : String, exchanges : Array[Exchange]) -> Scenario {
  { name, exchanges: ReadOnlyArray::from_array(exchanges), }
}

///|
/// The scenarios that each transport and each heartbeat plugin must pass.
pub fn scenarios() -> Array[Scenario] raise {
  let second = @lander_core.TimeLimit::seconds(1)
  let wake = @plugins.NextStep::Wake(second)
  let event = count_event()
  let description = heartbeat().description()
  let describe = exchange(Describe, Described(description))
  let start = exchange(Start(settings(second)), Next(wake))
  let tick = millis => {
    exchange(Tick(@plugins.Uptime::millis(millis)), Next(wake))
  }
  [
    scenario("three ticks and a count", [
      describe,
      start,
      tick(1000),
      tick(2000),
      tick(0x100000001),
      exchange(Handle(event, b""), Handled(wake, b"3")),
      exchange(Stop(Signal), Stopped, logs=[
        (Information, "stopped after 3 beats"),
      ]),
    ]),
    scenario("a rejected event", [
      describe,
      start,
      tick(1000),
      exchange(Handle(event, b"x\x00y"), Rejected("bad payload"), logs=[
        (Warning, "bad payload"),
      ]),
      exchange(Handle(event, b""), Handled(wake, b"1")),
      exchange(Stop(Completed), Stopped, logs=[
        (Information, "stopped after 1 beats"),
      ]),
    ]),
    scenario("a failed start", [
      describe,
      exchange(Start(b""), Failed("no interval")),
    ]),
    scenario("an interval of zero", [
      describe,
      exchange(Start(b"\x00\x00\x00\x00"), Failed("no interval")),
    ]),
  ]
}

///|
/// Check one response of the plugin, and the log entries before it.
fn Exchange::check(
  self : Exchange,
  scenario : Scenario,
  response : @plugins.Response,
  logs : Array[(@logging.Level, String)],
) -> Unit raise {
  let operation = self.request.operation()
  let msg = "\{scenario.name}: \{operation}"
  assert_eq(@plugins.Reply::decode(operation, response), self.reply, msg~)
  assert_eq(logs, Array::from_iter(self.logs.iter()), msg~)
}

///|
/// Run a scenario against a function, with no event loop.
pub fn Scenario::check_calls(
  self : Scenario,
  recorder : LogRecorder,
  call : (@plugins.Operation, Bytes) -> @plugins.Response raise,
) -> Unit raise {
  for exchange in self.exchanges {
    let request = exchange.request
    let response = call(request.operation(), request.encode())
    exchange.check(self, response, recorder.take())
  }
}

///|
/// Run a scenario against a new instance of a plugin.
pub async fn Scenario::check_plugin(
  self : Scenario,
  plugin : &@plugins.Plugin,
) -> Unit {
  let recorder = LogRecorder::new()
  let mut connected = false
  plugin.connect(recorder.log(), transport => {
    connected = true
    let limit = @lander_core.TimeLimit::seconds(5)
    for exchange in self.exchanges {
      let request = exchange.request
      let response = transport.call(
        request.operation(),
        request.encode(),
        limit,
      )
      exchange.check(self, response, recorder.take())
    }
  })
  assert_true(connected)
}
