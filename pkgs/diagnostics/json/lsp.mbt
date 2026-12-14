///|
/// Immutable options controlling LSP 3.17 / MEP JSON conversion.
#derive(Eq, Debug)
pub struct LspOptions {
  priv preserve_mep_metadata : Bool
  priv default_uri : String?
}

///|
/// Return the default LSP options (lossless MEP metadata preservation enabled).
pub fn LspOptions::default() -> LspOptions {
  { preserve_mep_metadata: true, default_uri: None, }
}

///|
/// Return lean LSP 3.17 options that do not wrap `data` with MEP metadata.
pub fn LspOptions::plain() -> LspOptions {
  { preserve_mep_metadata: false, default_uri: None, }
}

///|
/// Return a copy setting whether lossless MEP metadata is embedded in `data`.
pub fn LspOptions::with_preserve_mep_metadata(
  self : LspOptions,
  preserve : Bool,
) -> LspOptions {
  { ..self, preserve_mep_metadata: preserve, }
}

///|
/// Return a copy setting a fallback document URI when a related label lacks one.
pub fn LspOptions::with_default_uri(
  self : LspOptions,
  uri : String?,
) -> LspOptions {
  { ..self, default_uri: uri, }
}

///|
/// Return whether lossless MEP metadata preservation is enabled.
pub fn LspOptions::preserve_mep_metadata(self : LspOptions) -> Bool {
  self.preserve_mep_metadata
}

///|
fn lsp_severity_code(severity : @diagnostics.Severity) -> Int32 {
  match severity {
    @diagnostics.Error | @diagnostics.Danger => 1
    @diagnostics.Warning => 2
    @diagnostics.Info => 3
    @diagnostics.Hint => 4
  }
}

///|
fn severity_from_lsp_code(
  code : Int32,
  field : String,
) -> @diagnostics.Severity raise CodecError {
  match code {
    1 => @diagnostics.Error
    2 => @diagnostics.Warning
    3 => @diagnostics.Info
    4 => @diagnostics.Hint
    _ => raise InvalidPayload(field~, rule=UnknownVariant(code.to_string()))
  }
}

///|
fn zero_lsp_range() -> Json {
  Json::object({
    "start": Json::object({ "line": int_json(0), "character": int_json(0) }),
    "end": Json::object({ "line": int_json(0), "character": int_json(0) }),
  })
}

///|
fn source_to_lsp_range(
  src : @location.SourceLocation,
  provider : &@span.SourceProvider,
) -> Json {
  match src.resolve_line_col_range(provider, @span.Utf16) {
    Some(range) =>
      Json::object({
        "start": Json::object({
          "line": int_json(range.start().line().zero_based()),
          "character": int_json(range.start().column().zero_based()),
        }),
        "end": Json::object({
          "line": int_json(range.end().line().zero_based()),
          "character": int_json(range.end().column().zero_based()),
        }),
      })
    None => zero_lsp_range()
  }
}

///|
fn lsp_range_to_line_col_range(
  value : Json,
  path : String,
) -> @span.LineColRange raise CodecError {
  let obj = expect_object(value, path)
  let start_obj = expect_object(
    require_field(obj, "start", path),
    "\{path}.start",
  )
  let end_obj = expect_object(require_field(obj, "end", path), "\{path}.end")
  let sl = expect_int(
    require_field(start_obj, "line", "\{path}.start"),
    "\{path}.start.line",
  )
  let sc = expect_int(
    require_field(start_obj, "character", "\{path}.start"),
    "\{path}.start.character",
  )
  let el = expect_int(
    require_field(end_obj, "line", "\{path}.end"),
    "\{path}.end.line",
  )
  let ec = expect_int(
    require_field(end_obj, "character", "\{path}.end"),
    "\{path}.end.character",
  )
  let start_line = @span.Line::parse(sl + 1) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.start.line",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let start_col = @span.Column::parse(sc + 1) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.start.character",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let end_line = @span.Line::parse(el + 1) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.end.line",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let end_col = @span.Column::parse(ec + 1) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.end.character",
        rule=InvalidDomainValue(err.message()),
      )
  }
  @span.LineColRange::new(
    @span.LineCol::new(start_line, start_col, unit=@span.Utf16),
    @span.LineCol::new(end_line, end_col, unit=@span.Utf16),
  ) catch {
    err =>
      raise InvalidPayload(field=path, rule=InvalidDomainValue(err.message()))
  }
}

///|
/// Convert a `Diagnostic` to an LSP 3.17 `Diagnostic` JSON object using 0-based
/// `(line, utf16 character)` positions. When `options.preserve_mep_metadata()` is
/// true, embeds lossless MEP metadata inside `data._moon_lander` so `Danger`,
/// `Suppression`, non-source locations, and custom `data` round-trip accurately.
pub fn to_lsp_json(
  diagnostic : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
  registry? : @diagnostics.CodeRegistry,
  options~ : LspOptions = LspOptions::default(),
) -> Json {
  let range = match diagnostic.effective_primary() {
    Some(loc) =>
      match loc.primary_source() {
        Some(src) => source_to_lsp_range(src, provider)
        None => zero_lsp_range()
      }
    None => zero_lsp_range()
  }
  let message = if !diagnostic.title().is_empty() &&
    diagnostic.title() != diagnostic.message() {
    "\{diagnostic.title()}: \{diagnostic.message()}"
  } else {
    diagnostic.message()
  }
  let m : Map[String, Json] = {
    "range": range,
    "severity": int_json(lsp_severity_code(diagnostic.severity())),
    "code": Json::string(diagnostic.code().as_str()),
    "message": Json::string(message),
  }
  if registry is Some(reg) {
    if reg.get(diagnostic.code()) is Some(desc) {
      if desc.documentation_uri() is Some(href) {
        m["codeDescription"] = Json::object({ "href": Json::string(href) })
      }
    }
  }
  if diagnostic.stage() is Some(stage) {
    m["source"] = Json::string(stage.as_str())
  }
  let related : Array[Json] = []
  for label in diagnostic.labels() {
    if label.style() is @diagnostics.Secondary {
      let msg = match label.message() {
        Some(text) => text
        None => label.location().summary()
      }
      match label.location().primary_source() {
        Some(src) =>
          related.push(
            Json::object({
              "location": Json::object({
                "uri": Json::string(src.source_id().as_str()),
                "range": source_to_lsp_range(src, provider),
              }),
              "message": Json::string(msg),
            }),
          )
        None =>
          if options.default_uri is Some(uri) {
            related.push(
              Json::object({
                "location": Json::object({
                  "uri": Json::string(uri),
                  "range": zero_lsp_range(),
                }),
                "message": Json::string(msg),
              }),
            )
          }
      }
    }
  }
  if !related.is_empty() {
    m["relatedInformation"] = Json::array(related)
  }
  if options.preserve_mep_metadata {
    let envelope : Map[String, Json] = {
      "_moon_lander": diagnostic_to_json(diagnostic),
    }
    if diagnostic.data() is Some(user_data) {
      envelope["user"] = user_data
    }
    m["data"] = Json::object(envelope)
  } else if diagnostic.data() is Some(user_data) {
    m["data"] = user_data
  }
  Json::object(m)
}

///|
/// Convert an LSP 3.17 / MEP `Diagnostic` JSON object back into a `Diagnostic`.
/// If lossless MEP metadata (`data._moon_lander`) is present, restores the full
/// original diagnostic including `Danger`, `Suppression`, and non-source locations.
pub fn from_lsp_json(
  value : Json,
  source_id? : @span.SourceId,
) -> @diagnostics.Diagnostic raise CodecError {
  let obj = expect_object(value, "$")
  if obj.get("data") is Some(Object(data_obj)) {
    if data_obj.get("_moon_lander") is Some(envelope) {
      return diagnostic_from_json(envelope)
    }
  }
  let range = lsp_range_to_line_col_range(
    require_field(obj, "range", "$"),
    "$.range",
  )
  let severity = match obj.get("severity") {
    None | Some(Null) => @diagnostics.Error
    Some(v) => severity_from_lsp_code(expect_int(v, "$.severity"), "$.severity")
  }
  let code_str = match obj.get("code") {
    Some(String(s)) => s
    Some(Number(n, ..)) => n.to_int().to_string()
    None | Some(Null) => "lsp.diagnostic"
    _ => raise InvalidPayload(field="$.code", rule=ExpectedString)
  }
  let code = @diagnostics.Code::parse(code_str) catch {
    err =>
      raise InvalidPayload(
        field="$.code",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let message = expect_string(require_field(obj, "message", "$"), "$.message")
  let mut diag = @diagnostics.Diagnostic::new(code~, severity~, message~)
  if optional_string(obj, "source", "$") is Some(src_name) {
    let stage = @diagnostics.Stage::parse(src_name) catch {
      err =>
        raise InvalidPayload(
          field="$.source",
          rule=InvalidDomainValue(err.message()),
        )
    }
    diag = diag.with_stage(stage)
  }
  if source_id is Some(sid) {
    diag = diag.with_primary(
      @location.Source(
        @location.SourceLocation::new(sid, span=@location.LineCol(range)),
      ),
    )
  }
  if obj.get("relatedInformation") is Some(rel_val) && !(rel_val is Null) {
    for i, item in expect_array(rel_val, "$.relatedInformation") {
      let item_path = "$.relatedInformation[\{i}]"
      let robj = expect_object(item, item_path)
      let loc_obj = expect_object(
        require_field(robj, "location", item_path),
        "\{item_path}.location",
      )
      let uri = expect_string(
        require_field(loc_obj, "uri", "\{item_path}.location"),
        "\{item_path}.location.uri",
      )
      let rel_sid = @span.SourceId::parse(uri) catch {
        err =>
          raise InvalidPayload(
            field="\{item_path}.location.uri",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let rel_range = lsp_range_to_line_col_range(
        require_field(loc_obj, "range", "\{item_path}.location"),
        "\{item_path}.location.range",
      )
      let rel_msg = expect_string(
        require_field(robj, "message", item_path),
        "\{item_path}.message",
      )
      diag = diag.with_label(
        @diagnostics.Label::secondary(
          @location.Source(
            @location.SourceLocation::new(
              rel_sid,
              span=@location.LineCol(rel_range),
            ),
          ),
          message=rel_msg,
        ),
      )
    }
  }
  if obj.get("data") is Some(data_val) && !(data_val is Null) {
    diag = diag.with_data(data_val)
  }
  diag
}
