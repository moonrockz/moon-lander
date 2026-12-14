///|
/// Errors raised when constructing a checked `HeartbeatSpec`.
#derive(Eq, Debug)
pub(all) suberror HeartbeatConfigError {
  /// `max_missed` must be at least 1.
  NonPositiveMaxMissed(Int32)
}

///|
/// Checked opt-in liveness probe schedule for remote or long-lived worker
/// sessions. Disabled by default in `WorkerSpec::default()`.
#derive(Eq, Debug)
pub struct HeartbeatSpec {
  priv interval : @lander_core.TimeLimit
  priv max_missed : Int32
}

///|
/// Construct a checked `HeartbeatSpec` with a positive `interval` (`TimeLimit`
/// is positive by construction) and positive `max_missed` consecutive probe
/// failures before supervised recovery triggers.
pub fn HeartbeatSpec::HeartbeatSpec(
  interval~ : @lander_core.TimeLimit,
  max_missed~ : Int32,
) -> HeartbeatSpec raise HeartbeatConfigError {
  guard max_missed > 0 else { raise NonPositiveMaxMissed(max_missed) }
  { interval, max_missed, }
}

///|
/// Probe interval for idle sessions.
pub fn HeartbeatSpec::interval(self : HeartbeatSpec) -> @lander_core.TimeLimit {
  self.interval
}

///|
/// Number of consecutive missed probes required before killing the session.
pub fn HeartbeatSpec::max_missed(self : HeartbeatSpec) -> Int32 {
  self.max_missed
}
