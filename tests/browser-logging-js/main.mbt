///|
/// Real-browser logging fixture for the `js` target. Exposes helpers on
/// `globalThis` that exercise `BrowserConsoleLogger`, `browser_clock`, and
/// `@session.with_outputs` with `browser_console_destination`.
fn fixed_clock() -> @formatting.LogTimestamp {
  @formatting.LogTimestamp::from_epoch_millis(1_700_000_000_000L) catch {
    _ => @formatting.LogTimestamp::earliest()
  }
}

///|
/// Emit one record per level, including plain text without metadata, control
/// character escaping, Unicode surrogate pairs, structured properties, and
/// `include_context` with duplicate keys. Returns true when `browser_clock()`
/// returns a plausible current timestamp.
fn run_sync_levels() -> Bool {
  let plain = @browser.BrowserConsoleLogger::new(
    clock=fixed_clock,
    filter=@logging.FilterRules::from_level(Trace),
  )
  let plain_logger : &@logging.Logger = plain
  plain_logger.trace("js-trace-plain", [])
  plain_logger.debug("js-debug-plain", [])
  plain_logger.info("js-info {user} {emoji} {raw} retries={retries}", [
    "alice", "🌙🚀", "\u{001b}[31mred\r\ninjected", 2,
  ])
  plain_logger.warn("js-warn-plain", [])
  let with_ctx = @browser.BrowserConsoleLogger::new(
    clock=fixed_clock,
    filter=@logging.FilterRules::from_level(Trace),
    include_context=true,
  )
  let ctx_logger = (with_ctx : &@logging.Logger)
    |> @logging.with_property("req", "outer")
  ctx_logger.error("js-error-ctx {req} {duplicateProperties}", [
    "inner", "payload",
  ])
  plain_logger.critical("js-critical-plain", [])
  let now = @browser.browser_clock().epoch_millis()
  now > 1_700_000_000_000L
}

///|
/// Run a bounded async session on `js` targeting `browser_console_destination`
/// and return a summary string of the delivery report.
async fn run_session() -> String {
  let report = @session.with_outputs(
    @sinks.SessionSettings::new(),
    [@browser.browser_console_destination(include_context=true)],
    clock=fixed_clock,
    session => {
      let logger : &@logging.Logger = session.logger()
      logger.info("js-session-plain", [])
      let enriched = logger |> @logging.with_property("traceId", "t-1")
      enriched.warn("js-session-structured {emoji} {count}", ["🚀", 3])
      session.close()
    },
  )
  let sink = report.destinations()[0]
  let name = match sink.target() {
    Custom(custom) => custom.to_string()
    _ => "unexpected"
  }
  "accepted=\{report.accepted()} written=\{sink.written()} failed=\{report.delivery_failed()} sink=\{name}"
}

///|
extern "js" fn expose(
  run_sync : () -> Bool,
  run_sess : () -> @js_async.Promise[String],
) -> Unit =
  #|(runSync, runSess) => {
  #|  globalThis.landerLoggingJs = {
  #|    runSyncLevels: runSync,
  #|    runSession: runSess,
  #|  };
  #|}

///|
fn main {
  expose(run_sync_levels, () => @js_async.Promise::from_async(run_session))
}
