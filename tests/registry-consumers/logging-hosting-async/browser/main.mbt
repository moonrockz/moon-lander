///|
/// Standalone browser console logging consumer for `js` and `wasm-gc`.
fn main {
  let logger = @log_browser.BrowserConsoleLogger::new(include_context=true)
  let log : &@logging.Logger = logger
  // Warning writes to stderr under Node so stdout stays strictly "ok".
  log.warn("registry browser probe {target}", ["browser"])
  let now = @log_browser.browser_clock().epoch_millis()
  guard now >= 0L else { abort("invalid browser clock") }
  ignore(@log_browser.browser_console_destination(include_context=true))
  println("ok")
}
