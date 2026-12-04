///|
/// The style of console output.
#derive(Eq, Debug)
pub(all) enum Theme {
  /// ANSI colors: muted time, brackets and category, a style for each level,
  /// muted literal text, a style for each JSON type of a bound value, and a
  /// style for error text.
  Literate
  /// No ANSI escape codes.
  Plain
}

///|
pub extend Theme with Eq::{equal, not_equal}

///|
pub extend Theme with @debug.Debug::{to_repr}

///|
/// The indent at the start of each continuation line of a message and each line
/// of error text.
const INDENT : String = "    "

///|
/// The ANSI code that removes all styles.
const RESET : String = "\u{1b}[0m"

///|
/// Time, brackets and category: bright black (gray).
const META_STYLE : String = "\u{1b}[90m"

///|
/// Literal message text: white, which is less bright than bound values.
const LITERAL_STYLE : String = "\u{1b}[37m"

///|
/// Error text: bright red.
const ERROR_STYLE : String = "\u{1b}[91m"

///|
/// The style of the level code of `level`.
fn level_style(level : @logging.Level) -> String {
  match level {
    Trace => "\u{1b}[90m"
    Debug => "\u{1b}[37m"
    Information => "\u{1b}[97m"
    Warning => "\u{1b}[93m"
    Error => "\u{1b}[97;41m"
    Critical => "\u{1b}[1;97;41m"
  }
}

///|
/// The style of a bound value, from its JSON type.
fn value_style(value : Json) -> String {
  match value {
    Number(_, ..) => "\u{1b}[95m"
    String(_) => "\u{1b}[96m"
    True | False => "\u{1b}[94m"
    Null => "\u{1b}[34m"
    Array(_) | Object(_) => "\u{1b}[92m"
  }
}

///|
/// The three-letter code of `level`, as in `LogEvent::to_line`.
fn level_code(level : @logging.Level) -> String {
  match level {
    Trace => "TRC"
    Debug => "DBG"
    Information => "INF"
    Warning => "WRN"
    Error => "ERR"
    Critical => "CRT"
  }
}

///|
const HEX_DIGITS : String = "0123456789abcdef"

///|
/// True for a character that `escape_controls` replaces: a C0 control except
/// LF and TAB, DEL, and a C1 control (U+0080 to U+009F).
fn is_unsafe_control(code : Int32) -> Bool {
  (code < 0x20 && code != 0x0A && code != 0x09) ||
  code == 0x7F ||
  (code >= 0x80 && code <= 0x9F)
}

///|
/// `text` with each unsafe control character replaced by the visible text
/// `\xNN`, with two lower-case hex digits. For example ESC is `\x1b` and CR is
/// `\x0d`. So caller text cannot send a command to a terminal. LF and TAB stay.
fn escape_controls(text : String) -> String {
  guard text.iter().any(char => is_unsafe_control(char.to_int())) else {
    return text
  }
  let out = StringBuilder()
  for char in text {
    let code = char.to_int()
    if is_unsafe_control(code) {
      out.write_string("\\x")
      out.write_char(HEX_DIGITS.get_char(code / 16).unwrap())
      out.write_char(HEX_DIGITS.get_char(code % 16).unwrap())
    } else {
      out.write_char(char)
    }
  }
  out.to_string()
}

///|
/// A builder of one rendered event that applies the styles of one theme.
priv struct Painter {
  out : StringBuilder
  styled : Bool
}

///|
/// Write `text`, which has no unsafe control characters, in `style`. Each LF
/// starts a continuation line with `INDENT`. Each nonempty piece of a line gets
/// its own style and reset, so no style continues past a line end.
fn Painter::span(self : Painter, style : String, text : String) -> Unit {
  let mut first = true
  for piece in text.split("\n") {
    if !first {
      self.out.write_char('\n')
      self.out.write_string(INDENT)
    }
    first = false
    if piece.is_empty() {
      continue
    }
    if self.styled {
      self.out.write_string(style)
    }
    self.out.write_view(piece)
    if self.styled {
      self.out.write_string(RESET)
    }
  }
}

///|
/// Write `text` with no style.
fn Painter::plain(self : Painter, text : String) -> Unit {
  self.out.write_string(text)
}

///|
fn render_context_value(value : Json) -> String {
  match value {
    String(text) => text
    other => other.stringify()
  }
}

///|
/// Escape unsafe controls AND line breaks (`\n`) so context keys and values
/// always stay on the first event line.
fn escape_context_text(text : String) -> String {
  let escaped = escape_controls(text)
  guard escaped.contains_char('\n') else { return escaped }
  let out = StringBuilder()
  for char in escaped {
    if char == '\n' {
      out.write_string("\\x0a")
    } else {
      out.write_char(char)
    }
  }
  out.to_string()
}

///|
/// Write the context block `{Key=Value ...}` on the current line.
fn Painter::context_block(
  self : Painter,
  context : Array[(String, Json)],
) -> Unit {
  guard !context.is_empty() else { return }
  self.plain(" ")
  self.span(META_STYLE, "{")
  for index, entry in context {
    if index > 0 {
      self.plain(" ")
    }
    self.span(META_STYLE, escape_context_text(entry.0) + "=")
    self.span(
      value_style(entry.1),
      escape_context_text(render_context_value(entry.1)),
    )
  }
  self.span(META_STYLE, "}")
}

///|
/// Write `text`, emitting `context` (when non-empty and not yet emitted) right
/// before the first LF so context always stays on the event header line.
fn Painter::span_with_header_context(
  self : Painter,
  style : String,
  text : String,
  context : Array[(String, Json)],
  context_emitted : Ref[Bool],
) -> Unit {
  let mut first = true
  for piece in text.split("\n") {
    if !first {
      if !context_emitted.val && !context.is_empty() {
        self.context_block(context)
        context_emitted.val = true
      }
      self.out.write_char('\n')
      self.out.write_string(INDENT)
    }
    first = false
    if piece.is_empty() {
      continue
    }
    if self.styled {
      self.out.write_string(style)
    }
    self.out.write_view(piece)
    if self.styled {
      self.out.write_string(RESET)
    }
  }
}

///|
/// Write the category and the message of `record`, optional context properties
/// on the first event line, then each line of its error text, then the final LF.
fn Painter::body(
  self : Painter,
  record : LogRecord,
  include_context : Bool,
) -> Unit {
  let context = if include_context { record.context } else { [] }
  let context_emitted = Ref(false)
  if record.category is Some(category) {
    self.span_with_header_context(
      META_STYLE,
      escape_controls(category) + ":",
      context,
      context_emitted,
    )
    self.plain(" ")
  }
  for segment in record.segments {
    match segment {
      Text(text) =>
        self.span_with_header_context(
          LITERAL_STYLE,
          escape_controls(text),
          context,
          context_emitted,
        )
      Value(value~, ..) =>
        self.span_with_header_context(
          value_style(value),
          escape_controls(segment.text()),
          context,
          context_emitted,
        )
    }
  }
  if !context_emitted.val && !context.is_empty() {
    self.context_block(context)
  }
  if record.error_text is Some(error) {
    self.plain("\n" + INDENT)
    self.span(ERROR_STYLE, escape_controls(error))
  }
  self.plain("\n")
}

///|
/// Render `record` as one console event in `theme`, for example
/// `[14:23:07.012Z INF] workspace.loader: Loaded 3 files from src`, with a final
/// LF. Context properties are omitted; use `format_console_with` to opt in.
pub fn format_console(record : LogRecord, theme : Theme) -> String {
  format_console_with(record, theme, include_context=false)
}

///|
/// Render `record` as one console event in `theme`, optionally appending
/// context properties in outer-to-inner order when `include_context` is `true`.
/// Control characters in keys and values are escaped and all ANSI styles reset
/// before LF.
pub fn format_console_with(
  record : LogRecord,
  theme : Theme,
  include_context~ : Bool = false,
) -> String {
  let painter = { out: StringBuilder(), styled: theme == Literate, }
  painter.span(META_STYLE, "[" + record.timestamp.time_of_day() + " ")
  painter.span(level_style(record.level), level_code(record.level))
  painter.span(META_STYLE, "]")
  painter.plain(" ")
  painter.body(record, include_context)
  painter.out.to_string()
}

///|
/// Render `record` as one event of a readable log file, for example
/// `2026-10-27T14:23:07.024Z [INF] workspace.loader: Loaded 3 files from src`,
/// with a final LF. Context properties are omitted; use `format_text_with` to
/// opt in.
pub fn format_text(record : LogRecord) -> String {
  format_text_with(record, include_context=false)
}

///|
/// Render `record` as one event of a readable log file, optionally appending
/// context properties in outer-to-inner order when `include_context` is `true`.
pub fn format_text_with(
  record : LogRecord,
  include_context~ : Bool = false,
) -> String {
  let painter = { out: StringBuilder(), styled: false, }
  painter.plain(record.timestamp.to_iso8601())
  painter.plain(" [" + level_code(record.level) + "] ")
  painter.body(record, include_context)
  painter.out.to_string()
}
