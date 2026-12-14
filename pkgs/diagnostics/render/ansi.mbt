///|
/// Semantic 16-color terminal style categories used across renderers and blocks.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum Style {
  Plain
  Bold
  Dim
  Error
  Danger
  Warning
  Info
  Hint
  PrimaryLabel
  SecondaryLabel
  Gutter
  SourceHeader
  Note
  Help
  Example
  Suggestion
}

///|
fn severity_style(severity : @diagnostics.Severity) -> Style {
  match severity {
    @diagnostics.Error => Error
    @diagnostics.Danger => Danger
    @diagnostics.Warning => Warning
    @diagnostics.Info => Info
    @diagnostics.Hint => Hint
  }
}

///|
fn ansi_code(style : Style) -> String {
  match style {
    Plain => ""
    Bold => "\u001b[1m"
    Dim => "\u001b[2m"
    Error => "\u001b[1;31m"
    Danger => "\u001b[1;35m"
    Warning => "\u001b[1;33m"
    Info => "\u001b[1;36m"
    Hint => "\u001b[1;32m"
    PrimaryLabel => "\u001b[1;31m"
    SecondaryLabel => "\u001b[34m"
    Gutter => "\u001b[34m"
    SourceHeader => "\u001b[1;34m"
    Note => "\u001b[1;36m"
    Help => "\u001b[1;32m"
    Example => "\u001b[36m"
    Suggestion => "\u001b[1;32m"
  }
}

///|
let ansi_reset : String = "\u001b[0m"

///|
fn write_styled_segment(
  logger : &Logger,
  style : Style,
  text : String,
  color : ColorMode,
) -> Unit {
  if text.is_empty() {
    return
  }
  match color {
    Never => logger.write_string(text)
    Always => {
      let code = ansi_code(style)
      if code.is_empty() {
        logger.write_string(text)
        return
      }
      let len = text.length()
      let mut seg_start = 0
      let mut i = 0
      while i < len {
        let cu = text.code_unit_at(i)
        if cu == '\n'.to_int().to_uint16() || cu == '\r'.to_int().to_uint16() {
          if i > seg_start {
            logger.write_string(code)
            logger.write_substring(text, seg_start, i - seg_start)
            logger.write_string(ansi_reset)
          }
          if cu == '\r'.to_int().to_uint16() &&
            i + 1 < len &&
            text.code_unit_at(i + 1) == '\n'.to_int().to_uint16() {
            logger.write_string("\r\n")
            i = i + 2
          } else {
            logger.write_char(
              if cu == '\n'.to_int().to_uint16() {
                '\n'
              } else {
                '\r'
              },
            )
            i = i + 1
          }
          seg_start = i
        } else {
          i = i + 1
        }
      }
      if seg_start < len {
        logger.write_string(code)
        logger.write_substring(text, seg_start, len - seg_start)
        logger.write_string(ansi_reset)
      }
    }
  }
}

///|
/// Write a single styled line to `logger`, guaranteeing that any ANSI escape
/// sequence is reset before the trailing newline (per-line ANSI painting).
fn write_styled_line(
  logger : &Logger,
  parts : Array[(Style, String)],
  color : ColorMode,
) -> Unit {
  for part in parts {
    write_styled_segment(logger, part.0, part.1, color)
  }
  logger.write_char('\n')
}
