///|
/// The numeric level code sent across the browser console boundary:
/// 0=Trace, 1=Debug, 2=Information, 3=Warning, 4=Error, 5=Critical.
fn level_code(level : @logging.Level) -> Int32 {
  match level {
    Trace => 0
    Debug => 1
    Information => 2
    Warning => 3
    Error => 4
    Critical => 5
  }
}

///|
/// Format `record` as plain escaped text for browser DevTools without a
/// trailing newline and without ANSI escape sequences.
fn format_browser_line(record : @formatting.LogRecord) -> String {
  let rendered = @formatting.format_text_with(record, include_context=false)
  match rendered.strip_suffix("\n") {
    Some(trimmed) => trimmed.to_owned()
    None => rendered
  }
}

///|
/// Write `value` as compact JSON, turning non-finite numbers into `null`.
fn write_safe_json(out : StringBuilder, value : Json) -> Unit {
  match value {
    Number(number, repr~) =>
      match repr {
        Some(text) if !text.is_empty() && !number.is_nan() && !number.is_inf() =>
          out.write_string(text)
        _ =>
          if number.is_nan() || number.is_inf() {
            out.write_string("null")
          } else {
            out.write_string(Json::number(number).stringify())
          }
      }
    Array(items) => {
      out.write_char('[')
      for index, item in items {
        if index > 0 {
          out.write_char(',')
        }
        write_safe_json(out, item)
      }
      out.write_char(']')
    }
    Object(fields) => {
      out.write_char('{')
      let mut first = true
      for name, field in fields {
        if !first {
          out.write_char(',')
        }
        first = false
        out.write_string(Json::string(name).stringify())
        out.write_char(':')
        write_safe_json(out, field)
      }
      out.write_char('}')
    }
    _ => out.write_string(value.stringify())
  }
}

///|
/// Encode structured metadata of `record` as a JSON object string when any
/// property is emitted, or `None` when there are no emitted properties.
///
/// When `include_context` is true, outer-to-inner context properties appear
/// before template-bound properties. When every emitted property name is unique,
/// the object holds those fields directly. When any name repeats, user fields
/// are separated under `properties` (last-wins) alongside `duplicateProperties`
/// (all occurrences in order) so user property names such as
/// `duplicateProperties` are never overwritten.
fn format_browser_metadata(
  record : @formatting.LogRecord,
  include_context~ : Bool,
) -> String? {
  let combined : Array[(String, Json)] = []
  if include_context {
    for entry in record.context() {
      combined.push(entry)
    }
  }
  for entry in record.properties() {
    combined.push(entry)
  }
  guard !combined.is_empty() else { return None }
  let values : Map[String, Json] = Map([])
  let occurrences : Map[String, Array[Json]] = Map([])
  for entry in combined {
    let (name, value) = entry
    values[name] = value
    match occurrences.get(name) {
      Some(items) => items.push(value)
      None => occurrences[name] = [value]
    }
  }
  let duplicates : Map[String, Json] = Map([])
  for name, items in occurrences {
    if items.length() > 1 {
      duplicates[name] = Json::array(items)
    }
  }
  let out = StringBuilder()
  if duplicates.is_empty() {
    write_safe_json(out, Json::object(values))
  } else {
    out.write_string("{\"properties\":")
    write_safe_json(out, Json::object(values))
    out.write_string(",\"duplicateProperties\":")
    write_safe_json(out, Json::object(duplicates))
    out.write_char('}')
  }
  Some(out.to_string())
}

///|
/// Encode both the rendered console line and optional JSON metadata into one
/// payload string at admission time so `record_limit` and `byte_limit` account
/// for the complete emitted bytes.
///
/// `format_browser_line` escapes NUL to `\x00` and compact JSON escapes NUL to
/// `\u0000`, so a literal NUL unambiguously separates text from metadata.
fn encode_browser_payload(
  record : @formatting.LogRecord,
  include_context~ : Bool,
) -> String {
  let line = format_browser_line(record)
  match format_browser_metadata(record, include_context~) {
    Some(metadata) => "\{line}\u{0000}\{metadata}"
    None => line
  }
}

///|
/// Split a payload produced by `encode_browser_payload` back into the console
/// line and optional JSON metadata string.
fn decode_browser_payload(payload : String) -> (String, String?) {
  match payload.find("\u{0000}") {
    Some(index) =>
      (payload[:index].to_owned(), Some(payload[index + 1:].to_owned()))
    None => (payload, None)
  }
}

///|
/// The UTC time from the browser host (`Date.now()` on `js`,
/// `moonlander_browser_console.now_ms` on `wasm-gc`). Out-of-range values clamp
/// to the nearest supported `LogTimestamp`.
pub fn browser_clock() -> @formatting.LogTimestamp {
  let millis = host_now_millis()
  @formatting.LogTimestamp::from_epoch_millis(millis) catch {
    TimestampOutOfRange(..) =>
      if millis < 0L {
        @formatting.LogTimestamp::earliest()
      } else {
        @formatting.LogTimestamp::latest()
      }
  }
}

///|
/// Default parsed custom sink name for browser DevTools console output.
fn default_browser_sink_name() -> @sinks.CustomSinkName {
  @sinks.CustomSinkName::parse("browser-console") catch {
    _ => abort("browser-console is a valid custom sink name")
  }
}

///|
/// A synchronous Moon-Lander `Logger` that writes directly to browser DevTools
/// (`console.debug`, `console.info`, `console.warn`, `console.error`) without
/// requiring an async runtime or driver.
pub struct BrowserConsoleLogger {
  priv clock : () -> @formatting.LogTimestamp
  priv filter : @logging.FilterRules
  priv filter_switch : @logging.FilterSwitch?
  priv include_context : Bool
  priv emit : (Int32, String, String?) -> Unit
}

///|
/// Create a browser console logger. Defaults to `browser_clock`, `Information`
/// minimum filter, and `include_context=false`.
pub fn BrowserConsoleLogger::new(
  clock~ : () -> @formatting.LogTimestamp = browser_clock,
  filter~ : @logging.FilterRules = @logging.FilterRules::new(),
  filter_switch? : @logging.FilterSwitch,
  include_context~ : Bool = false,
) -> BrowserConsoleLogger {
  BrowserConsoleLogger::with_emitter(
    emit_browser_console,
    clock~,
    filter~,
    filter_switch?,
    include_context~,
  )
}

///|
/// Internal constructor with an injectable emitter for deterministic tests.
fn BrowserConsoleLogger::with_emitter(
  emit : (Int32, String, String?) -> Unit,
  clock~ : () -> @formatting.LogTimestamp,
  filter~ : @logging.FilterRules = @logging.FilterRules::new(),
  filter_switch? : @logging.FilterSwitch,
  include_context~ : Bool = false,
) -> BrowserConsoleLogger {
  { clock, filter, filter_switch, include_context, emit, }
}

///|
fn BrowserConsoleLogger::allows(
  self : BrowserConsoleLogger,
  category : String?,
  level : @logging.Level,
) -> Bool {
  match self.filter_switch {
    Some(switch) => switch.allows(category, level)
    None => self.filter.allows(category, level)
  }
}

///|
pub impl @logging.Logger for BrowserConsoleLogger with fn enabled(self, level) {
  self.allows(None, level)
}

///|
pub impl @logging.Logger for BrowserConsoleLogger with fn enabled_for(
  self,
  category,
  level,
) {
  self.allows(category, level)
}

///|
pub impl @logging.Logger for BrowserConsoleLogger with fn log(self, event) {
  guard self.allows(event.category, event.level) else { return }
  let record = @formatting.LogRecord::capture(event, (self.clock)())
  let line = format_browser_line(record)
  let metadata = format_browser_metadata(
    record,
    include_context=self.include_context,
  )
  (self.emit)(level_code(record.level()), line, metadata)
}

///|
pub extend BrowserConsoleLogger with @logging.Logger::{
  enabled,
  enabled_for,
  log,
}

///|
/// Create a `@session.Destination` that writes records to browser DevTools
/// (`console.debug`, `console.info`, `console.warn`, `console.error`) with
/// structured metadata objects when properties are present.
pub fn browser_console_destination(
  name? : @sinks.CustomSinkName,
  filter~ : @sinks.SinkFilter = Inherit,
  include_context~ : Bool = false,
) -> @session.Destination {
  browser_console_destination_with(
    emit_browser_console,
    name?,
    filter~,
    include_context~,
  )
}

///|
/// Internal destination builder with an injectable emitter for tests.
fn browser_console_destination_with(
  emit : (Int32, String, String?) -> Unit,
  name? : @sinks.CustomSinkName,
  filter~ : @sinks.SinkFilter = Inherit,
  include_context~ : Bool = false,
) -> @session.Destination {
  let sink_name = name.unwrap_or(default_browser_sink_name())
  let target : @sinks.SinkTarget = Custom(sink_name)
  @session.Destination::new(
    target,
    record => encode_browser_payload(record, include_context~),
    fn(record, payload) {
      let (text, metadata) = decode_browser_payload(payload)
      emit(level_code(record.level()), text, metadata)
      None
    },
    filter~,
  )
}
