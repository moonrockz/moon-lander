///|
/// Real-browser logging fixture for `wasm-gc`.
fn fixed_clock() -> @formatting.LogTimestamp {
  @formatting.LogTimestamp::from_epoch_millis(1_700_000_000_000L) catch {
    _ => @formatting.LogTimestamp::earliest()
  }
}

///|
/// Active session pump started by `start_session`.
let session_pump : Ref[@driver.Pump[Int32]?] = Ref(None)

///|
/// Synchronous logging directly through `BrowserConsoleLogger` without any
/// async driver or `Pump`. Returns 1 when `browser_clock()` returns a valid
/// modern timestamp from `moonlander_browser_console.now_ms`, else 0.
#export_name("run_sync_levels")
pub fn run_sync_levels() -> Int32 {
  let plain = @browser.BrowserConsoleLogger::new(
    clock=fixed_clock,
    filter=@logging.FilterRules::from_level(Trace),
  )
  let plain_logger : &@logging.Logger = plain
  plain_logger.trace("gc-trace-plain", [])
  plain_logger.debug("gc-debug-plain", [])
  plain_logger.info("gc-info {user} {emoji} {raw} retries={retries}", [
    "bob", "🌙🚀", "\u{001b}[31mred\r\ninjected", 4,
  ])
  plain_logger.warn("gc-warn-plain", [])
  let with_ctx = @browser.BrowserConsoleLogger::new(
    clock=fixed_clock,
    filter=@logging.FilterRules::from_level(Trace),
    include_context=true,
  )
  let ctx_logger = (with_ctx : &@logging.Logger)
    |> @logging.with_property("req", "gc-outer")
  ctx_logger.error("gc-error-ctx {req} {duplicateProperties}", [
    "gc-inner", "gc-payload",
  ])
  plain_logger.critical("gc-critical-plain", [])
  let now = @browser.browser_clock().epoch_millis()
  if now > 1_700_000_000_000L {
    1
  } else {
    0
  }
}

///|
/// Start a `@driver.Pump` driving `@session.with_outputs` with
/// `browser_console_destination(include_context=true)`.
#export_name("start_session")
pub fn start_session() -> Unit {
  session_pump.val = Some(
    @driver.Pump::start(() => {
      let report = @session.with_outputs(
        @sinks.SessionSettings::new(),
        [@browser.browser_console_destination(include_context=true)],
        clock=fixed_clock,
        session => {
          let logger : &@logging.Logger = session.logger()
          logger.info("gc-session-plain", [])
          let enriched = logger |> @logging.with_property("traceId", "gc-t-1")
          enriched.warn("gc-session-structured {emoji} {count}", ["🚀", 5])
          session.close()
        },
      )
      guard !report.delivery_failed() else { return -10 }
      guard report.destinations().length() == 1 else { return -11 }
      let sink = report.destinations()[0]
      guard sink.target() is Custom(custom) &&
        custom.to_string() == "browser-console" else {
        return -12
      }
      report.accepted().to_int() * 100 + sink.written().to_int()
    }),
  )
}

///|
/// Advance the session pump at `millis`: -1 Ready, -2 Idle, >=0 WaitUntil,
/// -3 not started.
#export_name("step_session")
pub fn step_session(millis : Int32) -> Int32 {
  guard session_pump.val is Some(pump) else { return -3 }
  match pump.step(millis.to_int64()) {
    Ready => -1
    WaitUntil(due) => due.to_millis().to_int()
    Idle(waiting=_) => -2
  }
}

///|
/// Read the session pump result: -1 running, >=0 result code (202 on success),
/// -3 not started, -4 failed.
#export_name("session_result")
pub fn session_result() -> Int32 {
  guard session_pump.val is Some(pump) else { return -3 }
  let outcome = pump.result() catch { _ => return -4 }
  match outcome {
    Some(value) => value
    None => -1
  }
}
