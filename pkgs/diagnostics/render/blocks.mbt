///|
/// One semantically styled text run inside a structured `Block`.
#derive(Eq, Debug)
pub struct StyledChunk {
  priv style : Style
  priv text : String
}

///|
/// Construct a styled text chunk.
pub fn StyledChunk::new(style : Style, text : String) -> StyledChunk {
  { style, text, }
}

///|
/// Construct a plain unstyled text chunk.
pub fn StyledChunk::plain(text : String) -> StyledChunk {
  { style: Plain, text, }
}

///|
/// Return the semantic style.
pub fn StyledChunk::style(self : StyledChunk) -> Style {
  self.style
}

///|
/// Return the text content.
pub fn StyledChunk::text(self : StyledChunk) -> String {
  self.text
}

///|
/// One line inside a structured `Block::Excerpt`.
#derive(Eq, Debug)
pub struct ExcerptLine {
  priv line_number : @span.Line?
  priv chunks : ReadOnlyArray[StyledChunk]
  priv highlighted : Bool
}

///|
/// Construct an excerpt line.
pub fn ExcerptLine::new(
  chunks : ReadOnlyArray[StyledChunk],
  line_number? : @span.Line,
  highlighted~ : Bool = false,
) -> ExcerptLine {
  { line_number, chunks, highlighted, }
}

///|
/// Return the optional 1-based line number.
pub fn ExcerptLine::line_number(self : ExcerptLine) -> @span.Line? {
  self.line_number
}

///|
/// Return the styled text chunks of this line.
pub fn ExcerptLine::chunks(self : ExcerptLine) -> ReadOnlyArray[StyledChunk] {
  self.chunks
}

///|
/// Return true when this excerpt line is highlighted.
pub fn ExcerptLine::is_highlighted(self : ExcerptLine) -> Bool {
  self.highlighted
}

///|
/// Elm-style structured diagnostic document block (suitable for `krueger` or
/// custom terminal, HTML, or JSON-block frontends).
#derive(Eq, Debug)
pub(all) enum Block {
  /// Top diagnostic heading (`severity[code]: title`).
  Heading(ReadOnlyArray[StyledChunk])
  /// Explanatory paragraph text.
  Text(ReadOnlyArray[StyledChunk])
  /// Source code excerpt with optional line numbers and highlights.
  Excerpt(source~ : String, lines~ : ReadOnlyArray[ExcerptLine])
  /// Additional context note.
  Note(ReadOnlyArray[StyledChunk])
  /// Remediation help or hint.
  Help(ReadOnlyArray[StyledChunk])
  /// Code example block.
  Example(String)
  /// Structured fix suggestion.
  Suggestion(
    message~ : String,
    applicability~ : @diagnostics.Applicability,
    snippet~ : String?,
  )
}

///|
/// Project a `Diagnostic` into a sequence of immutable structured `Block` values.
pub fn to_blocks(
  diagnostic : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> ReadOnlyArray[Block] {
  if diagnostic.is_suppressed() && !config.show_suppressed() {
    return []
  }
  let blocks : Array[Block] = []
  let sev_style = severity_style(diagnostic.severity())
  let heading_text = if !diagnostic.title().is_empty() {
    diagnostic.title()
  } else {
    diagnostic.message()
  }
  let heading_chunks : Array[StyledChunk] = [
    StyledChunk::new(
      sev_style,
      "\{diagnostic.severity()}[\{diagnostic.code().as_str()}]",
    ),
  ]
  if diagnostic.is_suppressed() {
    heading_chunks.push(StyledChunk::new(Dim, " [suppressed]"))
  }
  heading_chunks.push(StyledChunk::new(Bold, ": \{heading_text}"))
  blocks.push(Heading(ReadOnlyArray::from_array(heading_chunks)))

  if !diagnostic.title().is_empty() &&
    diagnostic.title() != diagnostic.message() {
    blocks.push(Text([StyledChunk::plain(diagnostic.message())]))
  }

  let labels = effective_labels(diagnostic)
  for label in labels {
    match label.location().primary_source() {
      Some(src_loc) =>
        match provider.get_source(src_loc.source_id()) {
          Some(src_text) => {
            let resolved = resolve_source_label(
              src_loc,
              src_text,
              label.style(),
              label.message(),
            )
            let lo = if resolved.start_line - config.context_lines() < 1 {
              1
            } else {
              resolved.start_line - config.context_lines()
            }
            let hi = if resolved.end_line + config.context_lines() >
              src_text.line_count() {
              src_text.line_count()
            } else {
              resolved.end_line + config.context_lines()
            }
            let lines : Array[ExcerptLine] = []
            for ln in lo..<=hi {
              let line_obj = @span.Line::parse(ln) catch {
                _ => @span.Line::first()
              }
              let raw = match src_text.line_text(line_obj) {
                Some(sv) => expand_tabs(sv, config.tab_width())
                None => ""
              }
              let highlighted = ln >= resolved.start_line &&
                ln <= resolved.end_line
              let style = if highlighted {
                label_style_color(resolved.style)
              } else {
                Plain
              }
              lines.push(
                ExcerptLine::new(
                  [StyledChunk::new(style, raw)],
                  line_number=line_obj,
                  highlighted~,
                ),
              )
            }
            if resolved.message is Some(msg) {
              lines.push(
                ExcerptLine::new(
                  [StyledChunk::new(label_style_color(resolved.style), msg)],
                  highlighted=true,
                ),
              )
            }
            blocks.push(
              Excerpt(
                source=src_loc.source_id().as_str(),
                lines=ReadOnlyArray::from_array(lines),
              ),
            )
          }
          None => {
            let text = match label.message() {
              Some(msg) => "\{label.location().summary()}: \{msg}"
              None => label.location().summary()
            }
            blocks.push(Text([StyledChunk::new(SourceHeader, text)]))
          }
        }
      None => {
        let text = match label.message() {
          Some(msg) => "\{label.location().summary()}: \{msg}"
          None => label.location().summary()
        }
        blocks.push(Text([StyledChunk::new(SourceHeader, text)]))
      }
    }
  }

  for note in diagnostic.notes() {
    blocks.push(
      Note([StyledChunk::new(Note, "note: "), StyledChunk::plain(note)]),
    )
  }
  for h in diagnostic.help() {
    blocks.push(Help([StyledChunk::new(Help, "help: "), StyledChunk::plain(h)]))
  }
  for ex in diagnostic.examples() {
    blocks.push(Example(ex))
  }
  for sug in diagnostic.suggestions() {
    blocks.push(
      Suggestion(
        message=sug.message(),
        applicability=sug.applicability(),
        snippet=sug.snippet(),
      ),
    )
  }
  ReadOnlyArray::from_array(blocks)
}

///|
/// Write structured `Block` values to `logger` with per-line ANSI painting.
pub fn write_blocks(
  logger : &Logger,
  blocks : ReadOnlyArray[Block],
  color~ : ColorMode = Never,
) -> Unit {
  for block in blocks {
    match block {
      Heading(chunks) =>
        write_styled_line(
          logger,
          chunks.iter().map(c => (c.style(), c.text())).collect(),
          color,
        )
      Text(chunks) =>
        write_styled_line(
          logger,
          chunks.iter().map(c => (c.style(), c.text())).collect(),
          color,
        )
      Excerpt(source~, lines~) => {
        write_styled_line(logger, [(SourceHeader, "-- \{source} --")], color)
        for line in lines {
          let parts : Array[(Style, String)] = []
          match line.line_number() {
            Some(ln) => {
              let marker = if line.is_highlighted() { ">" } else { " " }
              parts.push((Gutter, "\{marker} \{ln.value()} | "))
            }
            None => parts.push((Gutter, "    | "))
          }
          for chunk in line.chunks() {
            parts.push((chunk.style(), chunk.text()))
          }
          write_styled_line(logger, parts, color)
        }
      }
      Note(chunks) =>
        write_styled_line(
          logger,
          chunks.iter().map(c => (c.style(), c.text())).collect(),
          color,
        )
      Help(chunks) =>
        write_styled_line(
          logger,
          chunks.iter().map(c => (c.style(), c.text())).collect(),
          color,
        )
      Example(ex) => {
        write_styled_line(logger, [(Example, "example:")], color)
        for line in ex.split("\n") {
          write_styled_line(logger, [(Example, "  \{line.to_owned()}")], color)
        }
      }
      Suggestion(message~, applicability~, snippet~) => {
        write_styled_line(
          logger,
          [(Suggestion, "suggestion (\{applicability}): "), (Plain, message)],
          color,
        )
        if snippet is Some(s) {
          for line in s.split("\n") {
            write_styled_line(
              logger,
              [(Suggestion, "  \{line.to_owned()}")],
              color,
            )
          }
        }
      }
    }
  }
}

///|
/// Render structured `Block` values into a string.
pub fn render_blocks(
  blocks : ReadOnlyArray[Block],
  color~ : ColorMode = Never,
) -> String {
  let buf = StringBuilder()
  write_blocks(buf, blocks, color~)
  buf.to_string()
}
