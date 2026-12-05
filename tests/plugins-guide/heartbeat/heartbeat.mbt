///|
/// The event that asks the plugin for its number of beats.
pub fn count_event() -> @plugins.EventName raise {
  @plugins.EventName::parse("heartbeat.count")
}

///|
/// The heartbeat plugin: one beat at each tick, and the number of beats as the reply to
/// the event `heartbeat.count`. The settings are a time such as `1s`.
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
