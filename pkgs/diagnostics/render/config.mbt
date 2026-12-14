///|
/// Explicit ANSI color output mode supplied by the caller's shell.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum ColorMode {
  /// Emit per-line 16-color ANSI SGR escape sequences.
  Always
  /// Emit plain text with zero ANSI escape sequences.
  Never
}

///|
/// The rule that a render configuration input broke.
#derive(Eq, Debug)
pub enum RenderRule {
  /// Context line count is negative.
  NegativeContextLines(Int32)
  /// Maximum line width is below `1`.
  NonPositiveMaxWidth(Int32)
}

///|
/// A render configuration error.
#derive(Eq, Debug)
pub suberror RenderError {
  /// The input broke the named render configuration rule.
  InvalidRenderConfig(input~ : String, rule~ : RenderRule)
}

///|
/// Describe the broken render configuration rule for people.
pub fn RenderError::message(self : RenderError) -> String {
  let InvalidRenderConfig(input~, rule~) = self
  let reason = match rule {
    NegativeContextLines(n) => "context lines \{n} must be at least 0"
    NonPositiveMaxWidth(n) => "max width \{n} must be at least 1"
  }
  "Invalid render config \{input.escape()}: \{reason}"
}

///|
/// Immutable configuration controlling diagnostic rendering.
#derive(Eq, Debug)
pub struct RenderConfig {
  priv color : ColorMode
  priv tab_width : @span.TabWidth
  priv context_lines : Int32
  priv max_width : Int32?
  priv show_suppressed : Bool
  priv unicode : Bool
}

///|
/// Return the default render configuration (no ANSI color, 4-space tabs,
/// 1 context line, Unicode box drawing, suppressed diagnostics hidden).
pub fn RenderConfig::default() -> RenderConfig {
  {
    color: Never,
    tab_width: @span.TabWidth::default(),
    context_lines: 1,
    max_width: None,
    show_suppressed: false,
    unicode: true,
  }
}

///|
/// Return a copy with the specified `ColorMode`.
pub fn RenderConfig::with_color(
  self : RenderConfig,
  color : ColorMode,
) -> RenderConfig {
  { ..self, color, }
}

///|
/// Return a copy with the specified `TabWidth`.
pub fn RenderConfig::with_tab_width(
  self : RenderConfig,
  tab_width : @span.TabWidth,
) -> RenderConfig {
  { ..self, tab_width, }
}

///|
/// Return a copy with the specified non-negative number of surrounding context lines.
pub fn RenderConfig::with_context_lines(
  self : RenderConfig,
  lines : Int32,
) -> RenderConfig raise RenderError {
  if lines < 0 {
    raise InvalidRenderConfig(
      input=lines.to_string(),
      rule=NegativeContextLines(lines),
    )
  }
  { ..self, context_lines: lines, }
}

///|
/// Return a copy with an optional positive maximum width.
pub fn RenderConfig::with_max_width(
  self : RenderConfig,
  width : Int32?,
) -> RenderConfig raise RenderError {
  if width is Some(w) && w < 1 {
    raise InvalidRenderConfig(input=w.to_string(), rule=NonPositiveMaxWidth(w))
  }
  { ..self, max_width: width, }
}

///|
/// Return a copy controlling whether suppressed diagnostics are rendered.
pub fn RenderConfig::with_show_suppressed(
  self : RenderConfig,
  show : Bool,
) -> RenderConfig {
  { ..self, show_suppressed: show, }
}

///|
/// Return a copy controlling Unicode box-drawing versus ASCII characters.
pub fn RenderConfig::with_unicode(
  self : RenderConfig,
  unicode : Bool,
) -> RenderConfig {
  { ..self, unicode, }
}

///|
/// Return the configured `ColorMode`.
pub fn RenderConfig::color(self : RenderConfig) -> ColorMode {
  self.color
}

///|
/// Return the configured `TabWidth`.
pub fn RenderConfig::tab_width(self : RenderConfig) -> @span.TabWidth {
  self.tab_width
}

///|
/// Return the number of surrounding context lines.
pub fn RenderConfig::context_lines(self : RenderConfig) -> Int32 {
  self.context_lines
}

///|
/// Return the optional maximum display width.
pub fn RenderConfig::max_width(self : RenderConfig) -> Int32? {
  self.max_width
}

///|
/// Return whether suppressed diagnostics are rendered.
pub fn RenderConfig::show_suppressed(self : RenderConfig) -> Bool {
  self.show_suppressed
}

///|
/// Return whether Unicode box-drawing glyphs are enabled.
pub fn RenderConfig::unicode(self : RenderConfig) -> Bool {
  self.unicode
}
