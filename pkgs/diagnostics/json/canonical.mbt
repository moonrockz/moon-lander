///|
/// The current canonical JSON/JSONL schema version.
pub const CANONICAL_SCHEMA_VERSION : Int32 = 1

///|
fn int_json(n : Int32) -> Json {
  Json::number(n.to_double())
}

///|
fn expect_object(
  value : Json,
  field : String,
) -> Map[String, Json] raise CodecError {
  match value {
    Object(map) => map
    _ => raise InvalidPayload(field~, rule=ExpectedObject)
  }
}

///|
fn expect_array(value : Json, field : String) -> Array[Json] raise CodecError {
  match value {
    Array(items) => items
    _ => raise InvalidPayload(field~, rule=ExpectedArray)
  }
}

///|
fn expect_string(value : Json, field : String) -> String raise CodecError {
  match value {
    String(text) => text
    _ => raise InvalidPayload(field~, rule=ExpectedString)
  }
}

///|
fn expect_bool(value : Json, field : String) -> Bool raise CodecError {
  match value {
    True => true
    False => false
    _ => raise InvalidPayload(field~, rule=ExpectedBoolean)
  }
}

///|
fn expect_int(value : Json, field : String) -> Int32 raise CodecError {
  match value {
    Number(n, ..) => {
      let i = n.to_int()
      if i.to_double() != n {
        raise InvalidPayload(field~, rule=ExpectedInteger)
      }
      i
    }
    _ => raise InvalidPayload(field~, rule=ExpectedInteger)
  }
}

///|
fn require_field(
  obj : Map[String, Json],
  key : String,
  path : String,
) -> Json raise CodecError {
  match obj.get(key) {
    Some(v) => v
    None => raise InvalidPayload(field="\{path}.\{key}", rule=MissingField)
  }
}

///|
fn optional_string(
  obj : Map[String, Json],
  key : String,
  path : String,
) -> String? raise CodecError {
  match obj.get(key) {
    None | Some(Null) => None
    Some(v) => Some(expect_string(v, "\{path}.\{key}"))
  }
}

///|
fn column_unit_to_str(unit : @span.ColumnUnit) -> String {
  match unit {
    @span.Utf16 => "utf16"
    @span.Scalar => "scalar"
    @span.Utf8Byte => "utf8-byte"
  }
}

///|
fn column_unit_from_str(
  text : String,
  field : String,
) -> @span.ColumnUnit raise CodecError {
  match text {
    "utf16" => @span.Utf16
    "scalar" => @span.Scalar
    "utf8-byte" => @span.Utf8Byte
    _ => raise InvalidPayload(field~, rule=UnknownVariant(text))
  }
}

///|
fn origin_to_str(origin : @span.SourceOrigin) -> String {
  match origin {
    @span.User => "user"
    @span.BuiltIn => "built-in"
    @span.Generated => "generated"
    @span.Synthetic => "synthetic"
  }
}

///|
fn origin_from_str(
  text : String,
  field : String,
) -> @span.SourceOrigin raise CodecError {
  match text {
    "user" => @span.User
    "built-in" => @span.BuiltIn
    "generated" => @span.Generated
    "synthetic" => @span.Synthetic
    _ => raise InvalidPayload(field~, rule=UnknownVariant(text))
  }
}

///|
fn span_ref_to_json(span : @location.SpanRef) -> Json {
  match span {
    @location.Utf16(s) =>
      Json::object({
        "kind": Json::string("utf16"),
        "start": int_json(s.start().value()),
        "end": int_json(s.end().value()),
      })
    @location.Bytes(s) =>
      Json::object({
        "kind": Json::string("bytes"),
        "start": int_json(s.start().value()),
        "end": int_json(s.end().value()),
      })
    @location.LineCol(range) =>
      Json::object({
        "kind": Json::string("line_col"),
        "unit": Json::string(column_unit_to_str(range.unit())),
        "start_line": int_json(range.start().line().value()),
        "start_column": int_json(range.start().column().value()),
        "end_line": int_json(range.end().line().value()),
        "end_column": int_json(range.end().column().value()),
      })
    @location.LineOnly(line) =>
      Json::object({
        "kind": Json::string("line_only"),
        "line": int_json(line.value()),
      })
    @location.WholeSource =>
      Json::object({ "kind": Json::string("whole_source") })
  }
}

///|
fn span_ref_from_json(
  value : Json,
  path : String,
) -> @location.SpanRef raise CodecError {
  let obj = expect_object(value, path)
  let kind = expect_string(require_field(obj, "kind", path), "\{path}.kind")
  match kind {
    "utf16" => {
      let s = expect_int(require_field(obj, "start", path), "\{path}.start")
      let e = expect_int(require_field(obj, "end", path), "\{path}.end")
      let start = @span.Utf16Offset::parse(s) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.start",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let end = @span.Utf16Offset::parse(e) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.end",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let span = @span.Utf16Span::new(start, end) catch {
        err =>
          raise InvalidPayload(
            field=path,
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.Utf16(span)
    }
    "bytes" => {
      let s = expect_int(require_field(obj, "start", path), "\{path}.start")
      let e = expect_int(require_field(obj, "end", path), "\{path}.end")
      let start = @span.ByteOffset::parse(s) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.start",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let end = @span.ByteOffset::parse(e) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.end",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let span = @span.ByteSpan::new(start, end) catch {
        err =>
          raise InvalidPayload(
            field=path,
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.Bytes(span)
    }
    "line_col" => {
      let unit = column_unit_from_str(
        expect_string(require_field(obj, "unit", path), "\{path}.unit"),
        "\{path}.unit",
      )
      let sl = expect_int(
        require_field(obj, "start_line", path),
        "\{path}.start_line",
      )
      let sc = expect_int(
        require_field(obj, "start_column", path),
        "\{path}.start_column",
      )
      let el = expect_int(
        require_field(obj, "end_line", path),
        "\{path}.end_line",
      )
      let ec = expect_int(
        require_field(obj, "end_column", path),
        "\{path}.end_column",
      )
      let start_line = @span.Line::parse(sl) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.start_line",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let start_col = @span.Column::parse(sc) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.start_column",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let end_line = @span.Line::parse(el) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.end_line",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let end_col = @span.Column::parse(ec) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.end_column",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let range = @span.LineColRange::new(
        @span.LineCol::new(start_line, start_col, unit~),
        @span.LineCol::new(end_line, end_col, unit~),
      ) catch {
        err =>
          raise InvalidPayload(
            field=path,
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.LineCol(range)
    }
    "line_only" => {
      let ln = expect_int(require_field(obj, "line", path), "\{path}.line")
      let line = @span.Line::parse(ln) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.line",
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.LineOnly(line)
    }
    "whole_source" => @location.WholeSource
    _ => raise InvalidPayload(field="\{path}.kind", rule=UnknownVariant(kind))
  }
}

///|
fn source_location_to_json(src : @location.SourceLocation) -> Json {
  Json::object({
    "source_id": Json::string(src.source_id().as_str()),
    "origin": Json::string(origin_to_str(src.origin())),
    "span": span_ref_to_json(src.span()),
  })
}

///|
fn source_location_from_json(
  value : Json,
  path : String,
) -> @location.SourceLocation raise CodecError {
  let obj = expect_object(value, path)
  let id_str = expect_string(
    require_field(obj, "source_id", path),
    "\{path}.source_id",
  )
  let source_id = @span.SourceId::parse(id_str) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.source_id",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let origin = match obj.get("origin") {
    None | Some(Null) => @span.User
    Some(v) =>
      origin_from_str(expect_string(v, "\{path}.origin"), "\{path}.origin")
  }
  let span = span_ref_from_json(
    require_field(obj, "span", path),
    "\{path}.span",
  )
  @location.SourceLocation::new(source_id, span~, origin~)
}

///|
fn path_step_to_json(step : @location.PathStep) -> Json {
  match step {
    @location.Field(name~, occurrence~) => {
      let m : Map[String, Json] = {
        "kind": Json::string("field"),
        "name": Json::string(name),
      }
      if occurrence is Some(occ) {
        m["occurrence"] = int_json(occ.value())
      }
      Json::object(m)
    }
    @location.Index(idx) =>
      Json::object({
        "kind": Json::string("index"),
        "index": int_json(idx.value()),
      })
    @location.MapKey(key) =>
      Json::object({ "kind": Json::string("map_key"), "key": Json::string(key) })
    @location.FieldPosition(idx) =>
      Json::object({
        "kind": Json::string("field_position"),
        "index": int_json(idx.value()),
      })
    @location.FieldNamePosition(idx) =>
      Json::object({
        "kind": Json::string("field_name_position"),
        "index": int_json(idx.value()),
      })
  }
}

///|
fn path_step_from_json(
  value : Json,
  path : String,
) -> @location.PathStep raise CodecError {
  let obj = expect_object(value, path)
  let kind = expect_string(require_field(obj, "kind", path), "\{path}.kind")
  match kind {
    "field" => {
      let name = expect_string(require_field(obj, "name", path), "\{path}.name")
      let occurrence : @location.Occurrence? = match obj.get("occurrence") {
        None | Some(Null) => None
        Some(v) => {
          let n = expect_int(v, "\{path}.occurrence")
          let occ = @location.Occurrence::parse(n) catch {
            err =>
              raise InvalidPayload(
                field="\{path}.occurrence",
                rule=InvalidDomainValue(err.message()),
              )
          }
          Some(occ)
        }
      }
      @location.Field(name~, occurrence~)
    }
    "index" => {
      let n = expect_int(require_field(obj, "index", path), "\{path}.index")
      let idx = @location.PathIndex::parse(n) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.index",
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.Index(idx)
    }
    "map_key" =>
      @location.MapKey(
        expect_string(require_field(obj, "key", path), "\{path}.key"),
      )
    "field_position" => {
      let n = expect_int(require_field(obj, "index", path), "\{path}.index")
      let idx = @location.PathIndex::parse(n) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.index",
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.FieldPosition(idx)
    }
    "field_name_position" => {
      let n = expect_int(require_field(obj, "index", path), "\{path}.index")
      let idx = @location.PathIndex::parse(n) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.index",
            rule=InvalidDomainValue(err.message()),
          )
      }
      @location.FieldNamePosition(idx)
    }
    _ => raise InvalidPayload(field="\{path}.kind", rule=UnknownVariant(kind))
  }
}

///|
fn location_to_json(loc : @location.Location) -> Json {
  match loc {
    @location.Source(src) =>
      Json::object({
        "kind": Json::string("source"),
        "source": source_location_to_json(src),
      })
    @location.DocumentPath(doc) => {
      let m : Map[String, Json] = {
        "kind": Json::string("document_path"),
        "steps": Json::array(
          doc.steps().iter().map(path_step_to_json).collect(),
        ),
        "json_pointer": Json::string(doc.to_json_pointer()),
        "complete": Json::boolean(doc.complete()),
      }
      if doc.source_id() is Some(sid) {
        m["source_id"] = Json::string(sid.as_str())
      }
      if doc.span() is Some(sp) {
        m["span"] = span_ref_to_json(sp)
      }
      Json::object(m)
    }
    @location.Logical(logical) => {
      let m : Map[String, Json] = {
        "kind": Json::string("logical"),
        "scheme": Json::string(logical.scheme().as_str()),
        "path": Json::array(
          logical.path().iter().map(s => Json::string(s)).collect(),
        ),
      }
      if logical.source() is Some(src) {
        m["source"] = source_location_to_json(src)
      }
      Json::object(m)
    }
    @location.Entry(entry) => {
      let m : Map[String, Json] = {
        "kind": Json::string("entry"),
        "index": int_json(entry.index().value()),
      }
      if entry.role() is Some(role) {
        m["role"] = Json::string(role.as_str())
      }
      if entry.source() is Some(src) {
        m["source"] = source_location_to_json(src)
      }
      if entry.nested() is Some(nested) {
        m["nested"] = location_to_json(nested)
      }
      Json::object(m)
    }
    @location.Composite(primary~, context~) =>
      Json::object({
        "kind": Json::string("composite"),
        "primary": location_to_json(primary),
        "context": location_to_json(context),
      })
  }
}

///|
fn location_from_json(
  value : Json,
  path : String,
) -> @location.Location raise CodecError {
  let obj = expect_object(value, path)
  let kind = expect_string(require_field(obj, "kind", path), "\{path}.kind")
  match kind {
    "source" =>
      @location.Source(
        source_location_from_json(
          require_field(obj, "source", path),
          "\{path}.source",
        ),
      )
    "document_path" => {
      let step_arr = expect_array(
        require_field(obj, "steps", path),
        "\{path}.steps",
      )
      let steps : Array[@location.PathStep] = []
      for i, item in step_arr {
        steps.push(path_step_from_json(item, "\{path}.steps[\{i}]"))
      }
      let complete = match obj.get("complete") {
        None | Some(Null) => true
        Some(v) => expect_bool(v, "\{path}.complete")
      }
      let source_id : @span.SourceId? = match
        optional_string(obj, "source_id", path) {
        Some(s) =>
          Some(
            @span.SourceId::parse(s) catch {
              err =>
                raise InvalidPayload(
                  field="\{path}.source_id",
                  rule=InvalidDomainValue(err.message()),
                )
            },
          )
        None => None
      }
      let span : @location.SpanRef? = match obj.get("span") {
        None | Some(Null) => None
        Some(v) => Some(span_ref_from_json(v, "\{path}.span"))
      }
      let doc = match (source_id, span) {
        (Some(sid), Some(sp)) =>
          @location.DocumentLocation::new(
            ReadOnlyArray::from_array(steps),
            source_id=sid,
            complete~,
            span=sp,
          )
        (Some(sid), None) =>
          @location.DocumentLocation::new(
            ReadOnlyArray::from_array(steps),
            source_id=sid,
            complete~,
          )
        (None, Some(sp)) =>
          @location.DocumentLocation::new(
            ReadOnlyArray::from_array(steps),
            complete~,
            span=sp,
          )
        (None, None) =>
          @location.DocumentLocation::new(
            ReadOnlyArray::from_array(steps),
            complete~,
          )
      }
      @location.DocumentPath(doc)
    }
    "logical" => {
      let scheme_str = expect_string(
        require_field(obj, "scheme", path),
        "\{path}.scheme",
      )
      let scheme = @location.LocationScheme::parse(scheme_str) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.scheme",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let path_arr = expect_array(
        require_field(obj, "path", path),
        "\{path}.path",
      )
      let segs : Array[String] = []
      for i, item in path_arr {
        segs.push(expect_string(item, "\{path}.path[\{i}]"))
      }
      let source : @location.SourceLocation? = match obj.get("source") {
        None | Some(Null) => None
        Some(v) => Some(source_location_from_json(v, "\{path}.source"))
      }
      let logical = match source {
        Some(src) =>
          @location.LogicalLocation::new(
            scheme,
            ReadOnlyArray::from_array(segs),
            source=src,
          ) catch {
            err =>
              raise InvalidPayload(
                field=path,
                rule=InvalidDomainValue(err.message()),
              )
          }
        None =>
          @location.LogicalLocation::new(
            scheme,
            ReadOnlyArray::from_array(segs),
          ) catch {
            err =>
              raise InvalidPayload(
                field=path,
                rule=InvalidDomainValue(err.message()),
              )
          }
      }
      @location.Logical(logical)
    }
    "entry" => {
      let idx_raw = expect_int(
        require_field(obj, "index", path),
        "\{path}.index",
      )
      let index = @location.EntryIndex::parse(idx_raw) catch {
        err =>
          raise InvalidPayload(
            field="\{path}.index",
            rule=InvalidDomainValue(err.message()),
          )
      }
      let role : @location.PeerName? = match
        optional_string(obj, "role", path) {
        Some(r) =>
          Some(
            @location.PeerName::parse(r) catch {
              err =>
                raise InvalidPayload(
                  field="\{path}.role",
                  rule=InvalidDomainValue(err.message()),
                )
            },
          )
        None => None
      }
      let source : @location.SourceLocation? = match obj.get("source") {
        None | Some(Null) => None
        Some(v) => Some(source_location_from_json(v, "\{path}.source"))
      }
      let nested : @location.Location? = match obj.get("nested") {
        None | Some(Null) => None
        Some(v) => Some(location_from_json(v, "\{path}.nested"))
      }
      let entry = match (role, source, nested) {
        (Some(r), Some(s), Some(n)) =>
          @location.EntryLocation::new(index, role=r, source=s, nested=n)
        (Some(r), Some(s), None) =>
          @location.EntryLocation::new(index, role=r, source=s)
        (Some(r), None, Some(n)) =>
          @location.EntryLocation::new(index, role=r, nested=n)
        (Some(r), None, None) => @location.EntryLocation::new(index, role=r)
        (None, Some(s), Some(n)) =>
          @location.EntryLocation::new(index, source=s, nested=n)
        (None, Some(s), None) => @location.EntryLocation::new(index, source=s)
        (None, None, Some(n)) => @location.EntryLocation::new(index, nested=n)
        (None, None, None) => @location.EntryLocation::new(index)
      }
      @location.Entry(entry)
    }
    "composite" => {
      let primary = location_from_json(
        require_field(obj, "primary", path),
        "\{path}.primary",
      )
      let context = location_from_json(
        require_field(obj, "context", path),
        "\{path}.context",
      )
      @location.Composite(primary~, context~)
    }
    _ => raise InvalidPayload(field="\{path}.kind", rule=UnknownVariant(kind))
  }
}

///|
fn severity_from_str(
  text : String,
  field : String,
) -> @diagnostics.Severity raise CodecError {
  match text {
    "error" => @diagnostics.Error
    "danger" => @diagnostics.Danger
    "warning" => @diagnostics.Warning
    "info" => @diagnostics.Info
    "hint" => @diagnostics.Hint
    _ => raise InvalidPayload(field~, rule=UnknownVariant(text))
  }
}

///|
fn suppression_origin_from_str(
  text : String,
  field : String,
) -> @diagnostics.SuppressionOrigin raise CodecError {
  match text {
    "inline" => @diagnostics.Inline
    "config" => @diagnostics.Config
    "policy" => @diagnostics.Policy
    _ => raise InvalidPayload(field~, rule=UnknownVariant(text))
  }
}

///|
fn applicability_to_str(app : @diagnostics.Applicability) -> String {
  match app {
    @diagnostics.MachineApplicable => "machine-applicable"
    @diagnostics.MaybeIncorrect => "maybe-incorrect"
    @diagnostics.HasPlaceholders => "has-placeholders"
    @diagnostics.Unspecified => "unspecified"
  }
}

///|
fn applicability_from_str(
  text : String,
  field : String,
) -> @diagnostics.Applicability raise CodecError {
  match text {
    "machine-applicable" => @diagnostics.MachineApplicable
    "maybe-incorrect" => @diagnostics.MaybeIncorrect
    "has-placeholders" => @diagnostics.HasPlaceholders
    "unspecified" => @diagnostics.Unspecified
    _ => raise InvalidPayload(field~, rule=UnknownVariant(text))
  }
}

///|
fn suppression_to_json(sup : @diagnostics.Suppression) -> Json {
  let m : Map[String, Json] = {
    "rule": Json::string(sup.rule().pattern()),
    "origin": Json::string(sup.origin().to_string()),
  }
  if sup.reason() is Some(r) {
    m["reason"] = Json::string(r)
  }
  Json::object(m)
}

///|
fn suppression_from_json(
  value : Json,
  path : String,
) -> @diagnostics.Suppression raise CodecError {
  let obj = expect_object(value, path)
  let rule_str = expect_string(require_field(obj, "rule", path), "\{path}.rule")
  let rule = @diagnostics.SuppressionRule::parse(rule_str) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.rule",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let origin = suppression_origin_from_str(
    expect_string(require_field(obj, "origin", path), "\{path}.origin"),
    "\{path}.origin",
  )
  match optional_string(obj, "reason", path) {
    Some(reason) => @diagnostics.Suppression::new(rule, origin~, reason~)
    None => @diagnostics.Suppression::new(rule, origin~)
  }
}

///|
fn label_to_json(label : @diagnostics.Label) -> Json {
  let style_str = match label.style() {
    @diagnostics.Primary => "primary"
    @diagnostics.Secondary => "secondary"
  }
  let m : Map[String, Json] = {
    "style": Json::string(style_str),
    "location": location_to_json(label.location()),
  }
  if label.message() is Some(msg) {
    m["message"] = Json::string(msg)
  }
  Json::object(m)
}

///|
fn label_from_json(
  value : Json,
  path : String,
) -> @diagnostics.Label raise CodecError {
  let obj = expect_object(value, path)
  let style_str = expect_string(
    require_field(obj, "style", path),
    "\{path}.style",
  )
  let style = match style_str {
    "primary" => @diagnostics.Primary
    "secondary" => @diagnostics.Secondary
    _ =>
      raise InvalidPayload(
        field="\{path}.style",
        rule=UnknownVariant(style_str),
      )
  }
  let location = location_from_json(
    require_field(obj, "location", path),
    "\{path}.location",
  )
  match optional_string(obj, "message", path) {
    Some(message) => @diagnostics.Label::new(style~, location~, message~)
    None => @diagnostics.Label::new(style~, location~)
  }
}

///|
fn suggestion_to_json(sug : @diagnostics.Suggestion) -> Json {
  let edits : Array[Json] = []
  for edit in sug.edits() {
    edits.push(
      Json::object({
        "location": source_location_to_json(edit.location()),
        "replacement": Json::string(edit.replacement()),
      }),
    )
  }
  let m : Map[String, Json] = {
    "message": Json::string(sug.message()),
    "applicability": Json::string(applicability_to_str(sug.applicability())),
    "edits": Json::array(edits),
  }
  if sug.snippet() is Some(s) {
    m["snippet"] = Json::string(s)
  }
  Json::object(m)
}

///|
fn suggestion_from_json(
  value : Json,
  path : String,
) -> @diagnostics.Suggestion raise CodecError {
  let obj = expect_object(value, path)
  let message = expect_string(
    require_field(obj, "message", path),
    "\{path}.message",
  )
  let applicability = match obj.get("applicability") {
    None | Some(Null) => @diagnostics.Unspecified
    Some(v) =>
      applicability_from_str(
        expect_string(v, "\{path}.applicability"),
        "\{path}.applicability",
      )
  }
  let edits : Array[@diagnostics.TextEdit] = []
  if obj.get("edits") is Some(edits_val) {
    for i, item in expect_array(edits_val, "\{path}.edits") {
      let eobj = expect_object(item, "\{path}.edits[\{i}]")
      let loc = source_location_from_json(
        require_field(eobj, "location", "\{path}.edits[\{i}]"),
        "\{path}.edits[\{i}].location",
      )
      let replacement = expect_string(
        require_field(eobj, "replacement", "\{path}.edits[\{i}]"),
        "\{path}.edits[\{i}].replacement",
      )
      edits.push(@diagnostics.TextEdit::new(loc, replacement~))
    }
  }
  match optional_string(obj, "snippet", path) {
    Some(snippet) =>
      @diagnostics.Suggestion::new(
        message~,
        applicability~,
        edits=ReadOnlyArray::from_array(edits),
        snippet~,
      )
    None =>
      @diagnostics.Suggestion::new(
        message~,
        applicability~,
        edits=ReadOnlyArray::from_array(edits),
      )
  }
}

///|
fn diagnostic_body_to_map(diag : @diagnostics.Diagnostic) -> Map[String, Json] {
  let m : Map[String, Json] = {
    "code": Json::string(diag.code().as_str()),
    "severity": Json::string(diag.severity().to_string()),
    "message": Json::string(diag.message()),
  }
  if !diag.title().is_empty() {
    m["title"] = Json::string(diag.title())
  }
  if diag.stage() is Some(st) {
    m["stage"] = Json::string(st.as_str())
  }
  if diag.primary() is Some(loc) {
    m["primary"] = location_to_json(loc)
  }
  if !diag.labels().is_empty() {
    m["labels"] = Json::array(diag.labels().iter().map(label_to_json).collect())
  }
  if !diag.notes().is_empty() {
    m["notes"] = Json::array(
      diag.notes().iter().map(n => Json::string(n)).collect(),
    )
  }
  if !diag.help().is_empty() {
    m["help"] = Json::array(
      diag.help().iter().map(h => Json::string(h)).collect(),
    )
  }
  if !diag.examples().is_empty() {
    m["examples"] = Json::array(
      diag.examples().iter().map(e => Json::string(e)).collect(),
    )
  }
  if !diag.suggestions().is_empty() {
    m["suggestions"] = Json::array(
      diag.suggestions().iter().map(suggestion_to_json).collect(),
    )
  }
  if diag.suppression() is Some(sup) {
    m["suppression"] = suppression_to_json(sup)
  }
  if diag.data() is Some(d) {
    m["data"] = d
  }
  m
}

///|
fn diagnostic_body_from_object(
  obj : Map[String, Json],
  path : String,
) -> @diagnostics.Diagnostic raise CodecError {
  let code_str = expect_string(require_field(obj, "code", path), "\{path}.code")
  let code = @diagnostics.Code::parse(code_str) catch {
    err =>
      raise InvalidPayload(
        field="\{path}.code",
        rule=InvalidDomainValue(err.message()),
      )
  }
  let severity = severity_from_str(
    expect_string(require_field(obj, "severity", path), "\{path}.severity"),
    "\{path}.severity",
  )
  let message = expect_string(
    require_field(obj, "message", path),
    "\{path}.message",
  )
  let mut diag = @diagnostics.Diagnostic::new(code~, severity~, message~)
  if optional_string(obj, "title", path) is Some(title) {
    diag = diag.with_title(title)
  }
  if optional_string(obj, "stage", path) is Some(stage_str) {
    let stage = @diagnostics.Stage::parse(stage_str) catch {
      err =>
        raise InvalidPayload(
          field="\{path}.stage",
          rule=InvalidDomainValue(err.message()),
        )
    }
    diag = diag.with_stage(stage)
  }
  if obj.get("primary") is Some(p_val) && !(p_val is Null) {
    diag = diag.with_primary(location_from_json(p_val, "\{path}.primary"))
  }
  if obj.get("labels") is Some(l_val) && !(l_val is Null) {
    for i, item in expect_array(l_val, "\{path}.labels") {
      diag = diag.with_label(label_from_json(item, "\{path}.labels[\{i}]"))
    }
  }
  if obj.get("notes") is Some(n_val) && !(n_val is Null) {
    for i, item in expect_array(n_val, "\{path}.notes") {
      diag = diag.with_note(expect_string(item, "\{path}.notes[\{i}]"))
    }
  }
  if obj.get("help") is Some(h_val) && !(h_val is Null) {
    for i, item in expect_array(h_val, "\{path}.help") {
      diag = diag.with_help(expect_string(item, "\{path}.help[\{i}]"))
    }
  }
  if obj.get("examples") is Some(e_val) && !(e_val is Null) {
    for i, item in expect_array(e_val, "\{path}.examples") {
      diag = diag.with_example(expect_string(item, "\{path}.examples[\{i}]"))
    }
  }
  if obj.get("suggestions") is Some(s_val) && !(s_val is Null) {
    for i, item in expect_array(s_val, "\{path}.suggestions") {
      diag = diag.with_suggestion(
        suggestion_from_json(item, "\{path}.suggestions[\{i}]"),
      )
    }
  }
  if obj.get("suppression") is Some(sup_val) && !(sup_val is Null) {
    diag = diag.with_suppression(
      suppression_from_json(sup_val, "\{path}.suppression"),
    )
  }
  if obj.get("data") is Some(d_val) {
    diag = diag.with_data(d_val)
  }
  diag
}

///|
fn check_schema_version(
  obj : Map[String, Json],
  path : String,
) -> Unit raise CodecError {
  let version = expect_int(
    require_field(obj, "schema_version", path),
    "\{path}.schema_version",
  )
  if version != CANONICAL_SCHEMA_VERSION {
    raise InvalidPayload(
      field="\{path}.schema_version",
      rule=UnsupportedSchemaVersion(version),
    )
  }
}

///|
/// Encode one `Diagnostic` to versioned canonical JSON (`schema_version: 1`).
pub fn diagnostic_to_json(diagnostic : @diagnostics.Diagnostic) -> Json {
  let m = diagnostic_body_to_map(diagnostic)
  m["schema_version"] = int_json(CANONICAL_SCHEMA_VERSION)
  Json::object(m)
}

///|
/// Decode one `Diagnostic` from versioned canonical JSON (`schema_version: 1`).
pub fn diagnostic_from_json(
  value : Json,
) -> @diagnostics.Diagnostic raise CodecError {
  let obj = expect_object(value, "$")
  check_schema_version(obj, "$")
  diagnostic_body_from_object(obj, "$")
}

///|
/// Encode a `DiagnosticBag` to versioned canonical JSON (`schema_version: 1`).
pub fn bag_to_json(bag : @diagnostics.DiagnosticBag) -> Json {
  let items : Array[Json] = []
  for diag in bag.diagnostics() {
    items.push(Json::object(diagnostic_body_to_map(diag)))
  }
  let m : Map[String, Json] = {
    "schema_version": int_json(CANONICAL_SCHEMA_VERSION),
    "complete": Json::boolean(bag.is_complete()),
    "dropped_count": int_json(bag.dropped_count()),
    "has_errors": Json::boolean(bag.has_errors()),
    "dropped_errors": Json::boolean(bag.has_dropped_errors()),
    "diagnostics": Json::array(items),
  }
  if bag.limit().limit() is Some(cap) {
    m["limit"] = int_json(cap)
  }
  Json::object(m)
}

///|
/// Decode a `DiagnosticBag` from versioned canonical JSON (`schema_version: 1`).
pub fn bag_from_json(
  value : Json,
) -> @diagnostics.DiagnosticBag raise CodecError {
  let obj = expect_object(value, "$")
  check_schema_version(obj, "$")
  let limit = match obj.get("limit") {
    None | Some(Null) => @diagnostics.BagLimit::unlimited()
    Some(v) => {
      let n = expect_int(v, "$.limit")
      @diagnostics.BagLimit::max_count(n) catch {
        err =>
          raise InvalidPayload(
            field="$.limit",
            rule=InvalidDomainValue(err.message()),
          )
      }
    }
  }
  let arr = expect_array(
    require_field(obj, "diagnostics", "$"),
    "$.diagnostics",
  )
  let diags : Array[@diagnostics.Diagnostic] = []
  let mut retained_has_errors = false
  for i, item in arr {
    let dobj = expect_object(item, "$.diagnostics[\{i}]")
    let diag = diagnostic_body_from_object(dobj, "$.diagnostics[\{i}]")
    if diag.is_active_error() {
      retained_has_errors = true
    }
    diags.push(diag)
  }
  let dropped_count = match obj.get("dropped_count") {
    None | Some(Null) => 0
    Some(v) => expect_int(v, "$.dropped_count")
  }
  if obj.get("complete") is Some(v) && !(v is Null) {
    let complete = expect_bool(v, "$.complete")
    if complete != (dropped_count == 0) {
      raise InvalidPayload(
        field="$.complete",
        rule=InvalidDomainValue(
          "complete (\{complete}) disagrees with dropped_count (\{dropped_count})",
        ),
      )
    }
  }
  let has_errors_opt : Bool? = match obj.get("has_errors") {
    None | Some(Null) => None
    Some(v) => Some(expect_bool(v, "$.has_errors"))
  }
  let dropped_errors_opt : Bool? = match obj.get("dropped_errors") {
    None | Some(Null) => None
    Some(v) => Some(expect_bool(v, "$.dropped_errors"))
  }
  let dropped_errors = match dropped_errors_opt {
    Some(de) => {
      if has_errors_opt is Some(he) && he != (retained_has_errors || de) {
        raise InvalidPayload(
          field="$.has_errors",
          rule=InvalidDomainValue(
            "has_errors (\{he}) disagrees with diagnostics and dropped_errors (\{de})",
          ),
        )
      }
      de
    }
    None =>
      match has_errors_opt {
        Some(false) => {
          if retained_has_errors {
            raise InvalidPayload(
              field="$.has_errors",
              rule=InvalidDomainValue(
                "has_errors is false despite active failing diagnostics",
              ),
            )
          }
          false
        }
        Some(true) => !retained_has_errors
        None => false
      }
  }
  @diagnostics.DiagnosticBag::from_parts(
    ReadOnlyArray::from_array(diags),
    limit~,
    dropped_count~,
    dropped_errors~,
  ) catch {
    err => {
      let @diagnostics.InvalidDiagnostic(rule~, ..) = err
      let field = match rule {
        @diagnostics.NegativeDroppedCount(_)
        | @diagnostics.DroppedWithoutLimit(_) => "$.dropped_count"
        @diagnostics.ItemsExceedBagLimit(..) => "$.diagnostics"
        @diagnostics.DroppedErrorsWithoutDrops =>
          match dropped_errors_opt {
            Some(_) => "$.dropped_errors"
            None => "$.has_errors"
          }
        _ => "$"
      }
      raise InvalidPayload(field~, rule=InvalidDomainValue(err.message()))
    }
  }
}

///|
/// Encode one `Diagnostic` as a single compact canonical JSONL line.
pub fn diagnostic_to_jsonl_line(diagnostic : @diagnostics.Diagnostic) -> String {
  diagnostic_to_json(diagnostic).stringify()
}

///|
/// Encode all retained diagnostics in `bag` as line-delimited canonical JSONL.
pub fn bag_to_jsonl(bag : @diagnostics.DiagnosticBag) -> String {
  let buf = StringBuilder()
  for diag in bag.diagnostics() {
    buf.write_string(diagnostic_to_jsonl_line(diag))
    buf.write_char('\n')
  }
  buf.to_string()
}

///|
/// Decode line-delimited canonical JSONL into diagnostics, skipping empty lines.
pub fn diagnostics_from_jsonl(
  text : String,
) -> ReadOnlyArray[@diagnostics.Diagnostic] raise CodecError {
  let out : Array[@diagnostics.Diagnostic] = []
  let mut line_no : Int32 = 0
  for raw_line in text.split("\n") {
    line_no = line_no + 1
    let trimmed = raw_line.trim(chars=" \t\r")
    if trimmed.is_empty() {
      continue
    }
    let parsed = @core_json.parse(trimmed) catch {
      err =>
        raise InvalidPayload(
          field="line \{line_no}",
          rule=InvalidJsonSyntax(err.to_string()),
        )
    }
    let obj = expect_object(parsed, "line \{line_no}")
    check_schema_version(obj, "line \{line_no}")
    out.push(diagnostic_body_from_object(obj, "line \{line_no}"))
  }
  ReadOnlyArray::from_array(out)
}
