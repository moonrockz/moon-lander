// Scalar WebAssembly host import contract for browser DevTools console output
// on wasm-gc (design add-wasm-gc-and-browser-logging, FFI-1). Uses only i32
// and i64 values so it runs on Safari 18.2+, Chrome 119+, and Firefox 120+
// without requiring `wasm:js-string` builtins or shared linear memory.

///|
fn ffi_begin(level : Int32) -> Unit = "moonlander_browser_console" "begin"

///|
fn ffi_push_text_unit(unit : Int32) -> Unit = "moonlander_browser_console" "push_text_unit"

///|
fn ffi_push_data_unit(unit : Int32) -> Unit = "moonlander_browser_console" "push_data_unit"

///|
fn ffi_flush() -> Unit = "moonlander_browser_console" "flush"

///|
fn ffi_now_ms() -> Int64 = "moonlander_browser_console" "now_ms"

///|
fn emit_browser_console(
  level : Int32,
  text : String,
  data_json : String?,
) -> Unit {
  ffi_begin(level)
  for unit in text.code_units() {
    ffi_push_text_unit(unit.to_int())
  }
  if data_json is Some(json) {
    for unit in json.code_units() {
      ffi_push_data_unit(unit.to_int())
    }
  }
  ffi_flush()
}

///|
fn host_now_millis() -> Int64 {
  ffi_now_ms()
}
