///|
/// A plugin service that cannot start, or that failed. The host gives this error
/// as the reason of a failed start or as a failure of the stop phase.
pub suberror PluginServiceError {
  /// The application function that makes the settings raised `error`. The plugin
  /// got no call.
  SettingsFailed(service~ : @hosting.ServiceName, error~ : Error)
  /// There is no connection to the plugin, because of `error`. The plugin got no
  /// call.
  ConnectFailed(service~ : @hosting.ServiceName, error~ : Error)
  /// The plugin failed in `describe` or `start`.
  StartFailed(
    service~ : @hosting.ServiceName,
    failure~ : @plugins.PluginFailure,
  )
  /// The plugin failed after its start.
  RunFailed(service~ : @hosting.ServiceName, failure~ : @plugins.PluginFailure)
}

///|
/// Text for people that describes the fault.
pub fn PluginServiceError::message(self : PluginServiceError) -> String {
  match self {
    SettingsFailed(service~, error~) =>
      "The plugin service '\{service}' has no settings: \{error}"
    ConnectFailed(service~, error~) =>
      "The plugin service '\{service}' cannot load its plugin: \{error}"
    StartFailed(service~, failure~) =>
      "The plugin service '\{service}' did not start: \{failure.message()}"
    RunFailed(service~, failure~) =>
      "The plugin service '\{service}' failed: \{failure.message()}"
  }
}

///|
pub impl Show for PluginServiceError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend PluginServiceError with Show::{output, to_string}
