///|
/// The settings of the heartbeat plugin: the interval in milliseconds as a `u32`
/// in little-endian order. Each fixture of the plugin reads these bytes.
pub fn settings(interval : @lander_core.TimeLimit) -> Bytes {
  let millis = interval.to_millis().reinterpret_as_uint()
  [0, 8, 16, 24].map(shift => (millis >> shift).to_byte()) |> Bytes::from_array
}

///|
fn read_interval(settings : Bytes) -> @lander_core.TimeLimit raise {
  guard settings is [a, b, c, d] else {
    raise @plugins.ServiceFailed("no interval")
  }
  let millis = a.to_int() |
    (b.to_int() << 8) |
    (c.to_int() << 16) |
    (d.to_int() << 24)
  @lander_core.TimeLimit::millis(millis) catch {
    _ => raise @plugins.ServiceFailed("no interval")
  }
}

///|
/// The event that the heartbeat plugin answers with its count.
pub fn count_event() -> @plugins.EventName raise {
  @plugins.EventName::parse("heartbeat.count")
}

///|
/// The heartbeat plugin in MoonBit. It counts one beat at each tick. The event
/// `heartbeat.count` has no payload, and gives the count as decimal text. The
/// plugin rejects the event with a payload, and then it also writes a warning.
pub fn heartbeat() -> @plugins.Service raise {
  let description = @plugins.Description::new(
    @plugins.PluginName::parse("heartbeat"),
    @plugins.PluginVersion::parse("0.1.0"),
    [count_event()],
  )
  @plugins.Service::new(description, (settings, log) => {
    let interval = read_interval(settings)
    let mut count = 0
    @plugins.RunningService::new(
      Wake(interval),
      tick=_ => {
        count += 1
        Wake(interval)
      },
      handle=(_, payload) => {
        guard payload.length() == 0 else {
          log.write(Warning, "bad payload")
          raise @plugins.EventRejected("bad payload")
        }
        (Wake(interval), @utf8.encode(count.to_string()))
      },
      stop=_ => log.write(Information, "stopped after \{count} beats"),
    )
  })
}
