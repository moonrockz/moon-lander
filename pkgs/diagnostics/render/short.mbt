///|
fn format_location_with_provider(
  location : @location.Location,
  provider : &@span.SourceProvider,
) -> String {
  match location {
    @location.Source(src) =>
      match src.resolve_line_col_range(provider, @span.Utf16) {
        Some(range) =>
          "\{src.source_id().as_str()}:\{range.start().line().value()}:\{range.start().column().value()}"
        None => src.summary()
      }
    _ => location.summary()
  }
}

///|
/// Write a compact single-line representation of `diagnostic` to `logger`.
/// Suppressed diagnostics are omitted unless `config.show_suppressed()` is true.
pub fn write_short(
  logger : &Logger,
  diagnostic : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> Unit {
  if diagnostic.is_suppressed() && !config.show_suppressed() {
    return
  }
  let parts : Array[(Style, String)] = []
  if diagnostic.effective_primary() is Some(loc) {
    parts.push((Bold, format_location_with_provider(loc, provider)))
    parts.push((Plain, ": "))
  }
  let sev_style = severity_style(diagnostic.severity())
  parts.push(
    (sev_style, "\{diagnostic.severity()}[\{diagnostic.code().as_str()}]"),
  )
  if diagnostic.is_suppressed() {
    parts.push((Dim, " [suppressed]"))
  }
  parts.push((Plain, ": "))
  let headline = if !diagnostic.title().is_empty() &&
    diagnostic.title() != diagnostic.message() {
    "\{diagnostic.title()} - \{diagnostic.message()}"
  } else {
    diagnostic.message()
  }
  parts.push((Plain, headline))
  write_styled_line(logger, parts, config.color())
}

///|
/// Render one diagnostic into a compact single-line string.
pub fn render_short(
  diagnostic : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> String {
  let buf = StringBuilder()
  write_short(buf, diagnostic, provider, config~)
  buf.to_string()
}

///|
/// Render every diagnostic in `bag` in compact single-line form.
pub fn render_bag_short(
  bag : @diagnostics.DiagnosticBag,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> String {
  let buf = StringBuilder()
  for diag in bag.diagnostics() {
    write_short(buf, diag, provider, config~)
  }
  if !bag.is_complete() {
    write_styled_line(
      buf,
      [
        (
          Dim,
          "... \{bag.dropped_count()} additional diagnostic(s) omitted (limit reached)",
        ),
      ],
      config.color(),
    )
  }
  buf.to_string()
}
