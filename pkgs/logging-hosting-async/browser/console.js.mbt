///|
#external
priv type BrowserConsoleAdapter

///|
let adapter : BrowserConsoleAdapter = browser_console_adapter()

///|
extern "js" fn BrowserConsoleAdapter::emit(
  self : BrowserConsoleAdapter,
  level : Int32,
  text : String,
  data_json : String,
) -> Unit =
  #|(adapter, level, text, dataJson) => adapter.emit(level, text, dataJson)

///|
extern "js" fn BrowserConsoleAdapter::now_ms(
  self : BrowserConsoleAdapter,
) -> Double =
  #|(adapter) => adapter.nowMs()

///|
fn emit_browser_console(
  level : Int32,
  text : String,
  data_json : String?,
) -> Unit {
  adapter.emit(level, text, data_json.unwrap_or(""))
}

///|
fn host_now_millis() -> Int64 {
  adapter.now_ms().to_int64()
}
