///|
priv struct ResolvedSpanLabel {
  style : @diagnostics.LabelStyle
  start_line : Int32
  start_u16_col : Int32
  end_line : Int32
  end_u16_col : Int32
  message : String?
}

///|
fn repeat_char(ch : Char, count : Int32) -> String {
  if count <= 0 {
    return ""
  }
  let buf = StringBuilder()
  for _ in 0..<count {
    buf.write_char(ch)
  }
  buf.to_string()
}

///|
fn pad_left(text : String, width : Int32) -> String {
  if text.length() >= width {
    text
  } else {
    repeat_char(' ', width - text.length()) + text
  }
}

///|
fn digits_width(n : Int32) -> Int32 {
  let mut v = if n < 1 { 1 } else { n }
  let mut count : Int32 = 0
  while v > 0 {
    count = count + 1
    v = v / 10
  }
  count
}

///|
fn expand_tabs(line : StringView, tab_width : @span.TabWidth) -> String {
  let tw = tab_width.value()
  let buf = StringBuilder()
  let mut col : Int32 = 0
  for ch in line {
    if ch == '\t' {
      let spaces = tw - col % tw
      for _ in 0..<spaces {
        buf.write_char(' ')
      }
      col = col + spaces
    } else {
      buf.write_char(ch)
      col = col + @span.char_display_width(ch)
    }
  }
  buf.to_string()
}

///|
fn resolve_source_label(
  src_loc : @location.SourceLocation,
  src_text : @span.SourceText,
  style : @diagnostics.LabelStyle,
  message : String?,
) -> ResolvedSpanLabel {
  let max_line = src_text.line_count()
  match src_loc.span() {
    @location.Bytes(span) => {
      let range = src_text.byte_span_to_line_col_range(span, @span.Utf16)
      {
        style,
        start_line: range.start().line().value(),
        start_u16_col: range.start().column().zero_based(),
        end_line: range.end().line().value(),
        end_u16_col: range.end().column().zero_based(),
        message,
      }
    }
    @location.Utf16(span) => {
      let range = src_text.utf16_span_to_line_col_range(span, @span.Utf16)
      {
        style,
        start_line: range.start().line().value(),
        start_u16_col: range.start().column().zero_based(),
        end_line: range.end().line().value(),
        end_u16_col: range.end().column().zero_based(),
        message,
      }
    }
    @location.LineCol(range) => {
      let u16_span = src_text.line_col_range_to_utf16(range)
      let resolved = src_text.utf16_span_to_line_col_range(
        u16_span,
        @span.Utf16,
      )
      {
        style,
        start_line: resolved.start().line().value(),
        start_u16_col: resolved.start().column().zero_based(),
        end_line: resolved.end().line().value(),
        end_u16_col: resolved.end().column().zero_based(),
        message,
      }
    }
    @location.LineOnly(line) => {
      let clamped_line = if line.value() > max_line {
        max_line
      } else {
        line.value()
      }
      let line_len = match
        src_text.line_text(
          @span.Line::parse(clamped_line) catch {
            _ => @span.Line::first()
          },
        ) {
        Some(text) => text.length()
        None => 0
      }
      {
        style,
        start_line: clamped_line,
        start_u16_col: 0,
        end_line: clamped_line,
        end_u16_col: line_len,
        message,
      }
    }
    @location.WholeSource => {
      let first_len = match src_text.line_text(@span.Line::first()) {
        Some(text) => text.length()
        None => 0
      }
      {
        style,
        start_line: 1,
        start_u16_col: 0,
        end_line: 1,
        end_u16_col: first_len,
        message,
      }
    }
  }
}

///|
fn effective_labels(
  diagnostic : @diagnostics.Diagnostic,
) -> Array[@diagnostics.Label] {
  let result : Array[@diagnostics.Label] = []
  let has_primary_label = diagnostic
    .labels()
    .iter()
    .any(l => l.style() is @diagnostics.Primary)
  if !has_primary_label {
    if diagnostic.primary() is Some(loc) {
      result.push(@diagnostics.Label::primary(loc))
    }
  }
  for label in diagnostic.labels() {
    result.push(label)
  }
  result
}

///|
priv struct VisualLabel {
  style : @diagnostics.LabelStyle
  start_col : Int32
  end_col : Int32
  message : String?
}

///|
fn visual_span_on_line(
  line_text : StringView,
  label : ResolvedSpanLabel,
  tab_width : @span.TabWidth,
) -> VisualLabel {
  let start_col = @span.visual_column_of_utf16(
    line_text,
    label.start_u16_col,
    tab_width~,
  )
  let raw_end = @span.visual_column_of_utf16(
    line_text,
    label.end_u16_col,
    tab_width~,
  )
  let end_col = if raw_end <= start_col { start_col + 1 } else { raw_end }
  { style: label.style, start_col, end_col, message: label.message, }
}

///|
fn label_style_color(style : @diagnostics.LabelStyle) -> Style {
  match style {
    @diagnostics.Primary => PrimaryLabel
    @diagnostics.Secondary => SecondaryLabel
  }
}

///|
fn underline_char(style : @diagnostics.LabelStyle) -> Char {
  match style {
    @diagnostics.Primary => '^'
    @diagnostics.Secondary => '-'
  }
}

///|
fn render_source_group(
  logger : &Logger,
  source_id : @span.SourceId,
  src_text : @span.SourceText,
  labels : Array[ResolvedSpanLabel],
  config : RenderConfig,
) -> Unit {
  if labels.is_empty() {
    return
  }
  let vbar = if config.unicode() { "│" } else { "|" }
  let top_corner = if config.unicode() { "┌─" } else { "-->" }
  let multi_start = if config.unicode() { "╭─" } else { "/-" }
  let multi_end = if config.unicode() { "╰─" } else { "\\-" }
  let ellipsis = if config.unicode() { "·" } else { "." }

  // Compute displayed line set with context
  let mut max_line_no : Int32 = 1
  let mut header_line : Int32 = labels[0].start_line
  let mut header_col : Int32 = labels[0].start_u16_col + 1
  for label in labels {
    if label.style is @diagnostics.Primary {
      header_line = label.start_line
      header_col = label.start_u16_col + 1
      break
    }
  }
  let shown_lines : Map[Int32, Bool] = Map([])
  let multi_labels : Array[ResolvedSpanLabel] = []
  let single_labels : Array[ResolvedSpanLabel] = []
  for label in labels {
    if label.start_line < label.end_line {
      multi_labels.push(label)
    } else {
      single_labels.push(label)
    }
    let lo = if label.start_line - config.context_lines() < 1 {
      1
    } else {
      label.start_line - config.context_lines()
    }
    let hi = if label.end_line + config.context_lines() > src_text.line_count() {
      src_text.line_count()
    } else {
      label.end_line + config.context_lines()
    }
    if hi > max_line_no {
      max_line_no = hi
    }
    for ln in lo..<=hi {
      shown_lines[ln] = true
    }
  }
  let line_nums : Array[Int32] = []
  for ln, _ in shown_lines {
    line_nums.push(ln)
  }
  line_nums.sort()

  let gutter_w = digits_width(max_line_no)
  let blank_gutter = repeat_char(' ', gutter_w)

  // File header
  write_styled_line(
    logger,
    [
      (Gutter, "\{blank_gutter} \{top_corner} "),
      (SourceHeader, "\{source_id.as_str()}:\{header_line}:\{header_col}"),
    ],
    config.color(),
  )
  write_styled_line(
    logger,
    [(Gutter, "\{blank_gutter} \{vbar}")],
    config.color(),
  )

  let mut prev_line : Int32? = None
  for ln in line_nums {
    if prev_line is Some(prev) && ln > prev + 1 {
      write_styled_line(
        logger,
        [(Gutter, "\{blank_gutter} \{ellipsis}")],
        config.color(),
      )
    }
    prev_line = Some(ln)
    let line_obj = @span.Line::parse(ln) catch { _ => @span.Line::first() }
    let raw_line = match src_text.line_text(line_obj) {
      Some(sv) => sv
      None => ""
    }
    let display_line = expand_tabs(raw_line, config.tab_width())

    // Build multi-line gutter prefix for this line
    let lane_parts : Array[(Style, String)] = []
    if !multi_labels.is_empty() {
      for m in multi_labels {
        let m_style = label_style_color(m.style)
        if ln == m.start_line {
          lane_parts.push((m_style, "\{multi_start} "))
        } else if ln > m.start_line && ln < m.end_line {
          lane_parts.push((m_style, "\{vbar}  "))
        } else if ln == m.end_line {
          lane_parts.push((m_style, "\{vbar}  "))
        } else {
          lane_parts.push((Plain, "   "))
        }
      }
    }

    let line_parts : Array[(Style, String)] = [
      (Gutter, "\{pad_left(ln.to_string(), gutter_w)} \{vbar} "),
    ]
    for lp in lane_parts {
      line_parts.push(lp)
    }
    line_parts.push((Plain, display_line))
    write_styled_line(logger, line_parts, config.color())

    // Multi-line continuation prefix for annotation rows under this line
    let multi_annot_prefix : Array[(Style, String)] = []
    for m in multi_labels {
      let m_style = label_style_color(m.style)
      if ln >= m.start_line && ln < m.end_line {
        multi_annot_prefix.push((m_style, "\{vbar}  "))
      } else if ln == m.end_line {
        multi_annot_prefix.push((m_style, "\{vbar}  "))
      } else {
        multi_annot_prefix.push((Plain, "   "))
      }
    }

    // Collect single-line labels on `ln`, sorted by start_col then Primary first
    let line_vlabels : Array[VisualLabel] = []
    for sl in single_labels {
      if sl.start_line == ln {
        line_vlabels.push(visual_span_on_line(raw_line, sl, config.tab_width()))
      }
    }
    line_vlabels.sort_by((a, b) => {
      let c = a.start_col.compare(b.start_col)
      if c != 0 {
        return c
      }
      match (a.style, b.style) {
        (@diagnostics.Primary, @diagnostics.Secondary) => -1
        (@diagnostics.Secondary, @diagnostics.Primary) => 1
        _ => a.end_col.compare(b.end_col)
      }
    })

    // Partition single-line labels into non-overlapping rows so overlapping
    // or hanging labels stack cleanly without overwriting each other.
    let rows : Array[Array[VisualLabel]] = []
    for vl in line_vlabels {
      let mut placed = false
      for row in rows {
        let last = row[row.length() - 1]
        // Leave room if previous label has an inline message or overlaps in column
        if last.message is None && vl.start_col > last.end_col {
          row.push(vl)
          placed = true
          break
        }
      }
      if !placed {
        rows.push([vl])
      }
    }

    for row in rows {
      let row_parts : Array[(Style, String)] = [
        (Gutter, "\{blank_gutter} \{vbar} "),
      ]
      for mp in multi_annot_prefix {
        row_parts.push(mp)
      }
      let mut cursor : Int32 = 0
      for vl in row {
        if vl.start_col > cursor {
          row_parts.push((Plain, repeat_char(' ', vl.start_col - cursor)))
          cursor = vl.start_col
        }
        let width = if vl.end_col > vl.start_col {
          vl.end_col - vl.start_col
        } else {
          1
        }
        let u_style = label_style_color(vl.style)
        row_parts.push((u_style, repeat_char(underline_char(vl.style), width)))
        cursor = cursor + width
        if vl.message is Some(msg) {
          row_parts.push((u_style, " \{msg}"))
          cursor = cursor + 1 + @span.display_width(msg)
        }
      }
      write_styled_line(logger, row_parts, config.color())
    }

    // Close any multi-line labels ending on `ln`
    for m_idx, m in multi_labels {
      if ln == m.end_line {
        let m_style = label_style_color(m.style)
        let end_vis = @span.visual_column_of_utf16(
          raw_line,
          m.end_u16_col,
          tab_width=config.tab_width(),
        )
        let carets = if end_vis <= 0 { 1 } else { end_vis }
        let close_parts : Array[(Style, String)] = [
          (Gutter, "\{blank_gutter} \{vbar} "),
        ]
        for j in 0..<multi_labels.length() {
          if j == m_idx {
            close_parts.push((m_style, "\{multi_end}"))
          } else if j < m_idx &&
            ln >= multi_labels[j].start_line &&
            ln < multi_labels[j].end_line {
            close_parts.push(
              (label_style_color(multi_labels[j].style), "\{vbar}  "),
            )
          } else {
            close_parts.push((Plain, "   "))
          }
        }
        let dash = if config.unicode() { '─' } else { '-' }
        close_parts.push(
          (
            m_style,
            repeat_char(dash, carets) + underline_char(m.style).to_string(),
          ),
        )
        if m.message is Some(msg) {
          close_parts.push((m_style, " \{msg}"))
        }
        write_styled_line(logger, close_parts, config.color())
      }
    }
  }
}

///|
/// Write a multi-file codespan report of `diagnostic` to `logger`.
/// Suppressed diagnostics are omitted unless `config.show_suppressed()` is true.
pub fn write_codespan(
  logger : &Logger,
  diagnostic : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> Unit {
  if diagnostic.is_suppressed() && !config.show_suppressed() {
    return
  }
  let sev_style = severity_style(diagnostic.severity())
  let header_text = if !diagnostic.title().is_empty() {
    diagnostic.title()
  } else {
    diagnostic.message()
  }
  let header_parts : Array[(Style, String)] = [
    (sev_style, "\{diagnostic.severity()}[\{diagnostic.code().as_str()}]"),
  ]
  if diagnostic.is_suppressed() {
    header_parts.push((Dim, " [suppressed]"))
  }
  header_parts.push((Bold, ": \{header_text}"))
  write_styled_line(logger, header_parts, config.color())
  if !diagnostic.title().is_empty() &&
    diagnostic.title() != diagnostic.message() {
    write_styled_line(
      logger,
      [(Plain, "  \{diagnostic.message()}")],
      config.color(),
    )
  }
  if diagnostic.stage() is Some(stage) {
    write_styled_line(
      logger,
      [(Dim, "  = stage: \{stage.as_str()}")],
      config.color(),
    )
  }
  if diagnostic.suppression() is Some(sup) {
    let reason_text = match sup.reason() {
      Some(r) => " (\{r})"
      None => ""
    }
    write_styled_line(
      logger,
      [
        (
          Dim,
          "  = suppressed by \{sup.rule().pattern()} [\{sup.origin()}]\{reason_text}",
        ),
      ],
      config.color(),
    )
  }

  // Group source-backed labels by SourceId preserving first-appearance order;
  // collect non-source or missing-source labels separately so they degrade cleanly.
  let labels = effective_labels(diagnostic)
  let source_order : Array[@span.SourceId] = []
  let source_groups : Map[@span.SourceId, Array[ResolvedSpanLabel]] = Map([])
  let fallback_labels : Array[@diagnostics.Label] = []

  for label in labels {
    match label.location().primary_source() {
      Some(src_loc) =>
        match provider.get_source(src_loc.source_id()) {
          Some(src_text) => {
            let sid = src_loc.source_id()
            let resolved = resolve_source_label(
              src_loc,
              src_text,
              label.style(),
              label.message(),
            )
            match source_groups.get(sid) {
              Some(arr) => arr.push(resolved)
              None => {
                source_order.push(sid)
                source_groups[sid] = [resolved]
              }
            }
            // If this label is an Entry/Logical/DocumentPath with extra context
            // beyond its backing source, also preserve its structured summary.
            match label.location() {
              @location.Source(_) => ()
              _ => fallback_labels.push(label)
            }
          }
          None => fallback_labels.push(label)
        }
      None => fallback_labels.push(label)
    }
  }

  for sid in source_order {
    if provider.get_source(sid) is Some(src_text) {
      if source_groups.get(sid) is Some(group) {
        render_source_group(logger, sid, src_text, group, config)
      }
    }
  }

  let arrow = if config.unicode() { "▸" } else { "-->" }
  for fl in fallback_labels {
    let l_style = label_style_color(fl.style())
    let parts : Array[(Style, String)] = [
      (Gutter, "  \{arrow} "),
      (SourceHeader, fl.location().summary()),
    ]
    if fl.message() is Some(msg) {
      parts.push((l_style, ": \{msg}"))
    }
    write_styled_line(logger, parts, config.color())
  }

  for note in diagnostic.notes() {
    write_styled_line(
      logger,
      [(Note, "  = note: "), (Plain, note)],
      config.color(),
    )
  }
  for h in diagnostic.help() {
    write_styled_line(
      logger,
      [(Help, "  = help: "), (Plain, h)],
      config.color(),
    )
  }
  for ex in diagnostic.examples() {
    write_styled_line(logger, [(Example, "  = example:")], config.color())
    for line in ex.split("\n") {
      write_styled_line(
        logger,
        [(Example, "    \{line.to_owned()}")],
        config.color(),
      )
    }
  }
  for sug in diagnostic.suggestions() {
    write_styled_line(
      logger,
      [
        (Suggestion, "  = suggestion (\{sug.applicability()}): "),
        (Plain, sug.message()),
      ],
      config.color(),
    )
    if sug.snippet() is Some(snippet) {
      for line in snippet.split("\n") {
        write_styled_line(
          logger,
          [(Suggestion, "    \{line.to_owned()}")],
          config.color(),
        )
      }
    }
  }
}

///|
/// Render one diagnostic into a multi-file codespan string.
pub fn render_codespan(
  diagnostic : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> String {
  let buf = StringBuilder()
  write_codespan(buf, diagnostic, provider, config~)
  buf.to_string()
}

///|
/// Render every diagnostic in `bag` into a multi-file codespan report.
pub fn render_bag_codespan(
  bag : @diagnostics.DiagnosticBag,
  provider : &@span.SourceProvider,
  config~ : RenderConfig = RenderConfig::default(),
) -> String {
  let buf = StringBuilder()
  let mut emitted : Int32 = 0
  for diag in bag.diagnostics() {
    if diag.is_suppressed() && !config.show_suppressed() {
      continue
    }
    if emitted > 0 {
      buf.write_char('\n')
    }
    write_codespan(buf, diag, provider, config~)
    emitted = emitted + 1
  }
  if !bag.is_complete() {
    if emitted > 0 {
      buf.write_char('\n')
    }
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
