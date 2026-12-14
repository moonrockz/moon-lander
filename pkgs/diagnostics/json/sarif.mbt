///|
/// Official SARIF 2.1.0 schema URI.
pub const SARIF_SCHEMA_URI : String = "https://json.schemastore.org/sarif-2.1.0.json"

///|
/// SARIF specification version emitted by this package.
pub const SARIF_VERSION : String = "2.1.0"

///|
/// Checked metadata describing the tool producing a SARIF 2.1.0 log.
#derive(Eq, Debug)
pub struct ToolInfo {
  priv name : String
  priv version : String?
  priv information_uri : String?
}

///|
/// Construct checked SARIF tool metadata, rejecting an empty `name`.
pub fn ToolInfo::new(
  name~ : String,
  version? : String,
  information_uri? : String,
) -> ToolInfo raise CodecError {
  if name.is_empty() {
    raise InvalidPayload(field="tool.name", rule=EmptyToolName)
  }
  { name, version, information_uri, }
}

///|
/// Return the tool driver name.
pub fn ToolInfo::name(self : ToolInfo) -> String {
  self.name
}

///|
/// Return the optional tool version.
pub fn ToolInfo::version(self : ToolInfo) -> String? {
  self.version
}

///|
/// Return the optional tool information URI.
pub fn ToolInfo::information_uri(self : ToolInfo) -> String? {
  self.information_uri
}

///|
fn sarif_level(severity : @diagnostics.Severity) -> String {
  match severity {
    @diagnostics.Error | @diagnostics.Danger => "error"
    @diagnostics.Warning => "warning"
    @diagnostics.Info | @diagnostics.Hint => "note"
  }
}

///|
fn source_to_sarif_physical(
  src : @location.SourceLocation,
  provider : &@span.SourceProvider,
) -> Json {
  let m : Map[String, Json] = {
    "artifactLocation": Json::object({
      "uri": Json::string(src.source_id().as_str()),
    }),
  }
  if src.resolve_line_col_range(provider, @span.Utf16) is Some(range) {
    m["region"] = Json::object({
      "startLine": int_json(range.start().line().value()),
      "startColumn": int_json(range.start().column().value()),
      "endLine": int_json(range.end().line().value()),
      "endColumn": int_json(range.end().column().value()),
    })
  }
  Json::object(m)
}

///|
fn collect_sarif_logicals(loc : @location.Location, out : Array[Json]) -> Unit {
  match loc {
    @location.Source(_) => ()
    @location.DocumentPath(doc) => {
      let ptr = doc.to_json_pointer()
      let name = if ptr.is_empty() { "/" } else { ptr }
      out.push(
        Json::object({
          "name": Json::string(name),
          "fullyQualifiedName": Json::string(doc.summary()),
          "kind": Json::string("documentPath"),
        }),
      )
    }
    @location.Logical(logical) => {
      let last = logical.path()[logical.path().length() - 1]
      out.push(
        Json::object({
          "name": Json::string(last),
          "fullyQualifiedName": Json::string(logical.summary()),
          "kind": Json::string(logical.scheme().as_str()),
        }),
      )
    }
    @location.Entry(entry) => {
      out.push(
        Json::object({
          "name": Json::string("entry#\{entry.index().value()}"),
          "fullyQualifiedName": Json::string(entry.summary()),
          "kind": Json::string("transcriptEntry"),
        }),
      )
      if entry.nested() is Some(nested) {
        collect_sarif_logicals(nested, out)
      }
    }
    @location.Composite(primary~, context~) => {
      collect_sarif_logicals(primary, out)
      collect_sarif_logicals(context, out)
    }
  }
}

///|
fn sarif_rule_from_descriptor(desc : @diagnostics.CodeDescriptor) -> Json {
  let m : Map[String, Json] = {
    "id": Json::string(desc.code().as_str()),
    "shortDescription": Json::object({ "text": Json::string(desc.title()) }),
    "defaultConfiguration": Json::object({
      "level": Json::string(sarif_level(desc.default_severity())),
    }),
  }
  if desc.description() is Some(full) {
    m["fullDescription"] = Json::object({ "text": Json::string(full) })
  }
  if desc.documentation_uri() is Some(uri) {
    m["helpUri"] = Json::string(uri)
  }
  Json::object(m)
}

///|
fn sarif_fixes_for_diagnostic(
  diag : @diagnostics.Diagnostic,
  provider : &@span.SourceProvider,
) -> Array[Json] {
  let fixes : Array[Json] = []
  for sug in diag.suggestions() {
    if sug.edits().is_empty() {
      continue
    }
    let changes_by_uri : Map[String, Array[Json]] = Map([])
    let uri_order : Array[String] = []
    for edit in sug.edits() {
      let uri = edit.location().source_id().as_str()
      let region = match
        edit.location().resolve_line_col_range(provider, @span.Utf16) {
        Some(range) =>
          Json::object({
            "startLine": int_json(range.start().line().value()),
            "startColumn": int_json(range.start().column().value()),
            "endLine": int_json(range.end().line().value()),
            "endColumn": int_json(range.end().column().value()),
          })
        None =>
          Json::object({ "startLine": int_json(1), "startColumn": int_json(1) })
      }
      let replacement = Json::object({
        "deletedRegion": region,
        "insertedContent": Json::object({
          "text": Json::string(edit.replacement()),
        }),
      })
      match changes_by_uri.get(uri) {
        Some(arr) => arr.push(replacement)
        None => {
          uri_order.push(uri)
          changes_by_uri[uri] = [replacement]
        }
      }
    }
    let artifact_changes : Array[Json] = []
    for uri in uri_order {
      if changes_by_uri.get(uri) is Some(repls) {
        artifact_changes.push(
          Json::object({
            "artifactLocation": Json::object({ "uri": Json::string(uri) }),
            "replacements": Json::array(repls),
          }),
        )
      }
    }
    fixes.push(
      Json::object({
        "description": Json::object({ "text": Json::string(sug.message()) }),
        "artifactChanges": Json::array(artifact_changes),
      }),
    )
  }
  fixes
}

///|
/// Emit a valid SARIF 2.1.0 `sarifLog` JSON document from `tool`, `bag`,
/// `provider`, and an optional `CodeRegistry`.
pub fn to_sarif_json(
  tool : ToolInfo,
  bag : @diagnostics.DiagnosticBag,
  provider : &@span.SourceProvider,
  registry? : @diagnostics.CodeRegistry,
) -> Json {
  let rules : Array[Json] = []
  let rule_index_by_code : Map[String, Int32] = Map([])
  if registry is Some(reg) {
    for desc in reg.descriptors() {
      let idx = rules.length()
      rule_index_by_code[desc.code().as_str()] = idx
      rules.push(sarif_rule_from_descriptor(desc))
    }
  }
  for diag in bag.diagnostics() {
    let code_str = diag.code().as_str()
    if !rule_index_by_code.contains(code_str) {
      let idx = rules.length()
      rule_index_by_code[code_str] = idx
      let short_desc = if !diag.title().is_empty() {
        diag.title()
      } else {
        code_str
      }
      rules.push(
        Json::object({
          "id": Json::string(code_str),
          "shortDescription": Json::object({ "text": Json::string(short_desc) }),
          "defaultConfiguration": Json::object({
            "level": Json::string(sarif_level(diag.severity())),
          }),
        }),
      )
    }
  }

  let results : Array[Json] = []
  for diag in bag.diagnostics() {
    let code_str = diag.code().as_str()
    let rule_idx = rule_index_by_code.get(code_str).unwrap_or(0)
    let res : Map[String, Json] = {
      "ruleId": Json::string(code_str),
      "ruleIndex": int_json(rule_idx),
      "level": Json::string(sarif_level(diag.severity())),
      "message": Json::object({ "text": Json::string(diag.message()) }),
    }
    if diag.effective_primary() is Some(loc) {
      let loc_entry : Map[String, Json] = Map([])
      if loc.primary_source() is Some(src) {
        loc_entry["physicalLocation"] = source_to_sarif_physical(src, provider)
      }
      let logicals : Array[Json] = []
      collect_sarif_logicals(loc, logicals)
      if !logicals.is_empty() {
        loc_entry["logicalLocations"] = Json::array(logicals)
      }
      if !loc_entry.is_empty() {
        res["locations"] = Json::array([Json::object(loc_entry)])
      }
    }

    let related : Array[Json] = []
    let mut rel_id : Int32 = 1
    for label in diag.labels() {
      if label.style() is @diagnostics.Secondary {
        let rel : Map[String, Json] = {
          "id": int_json(rel_id),
          "message": Json::object({
            "text": Json::string(
              match label.message() {
                Some(m) => m
                None => label.location().summary()
              },
            ),
          }),
        }
        if label.location().primary_source() is Some(src) {
          rel["physicalLocation"] = source_to_sarif_physical(src, provider)
        }
        let rel_logicals : Array[Json] = []
        collect_sarif_logicals(label.location(), rel_logicals)
        if !rel_logicals.is_empty() {
          rel["logicalLocations"] = Json::array(rel_logicals)
        }
        related.push(Json::object(rel))
        rel_id = rel_id + 1
      }
    }
    if !related.is_empty() {
      res["relatedLocations"] = Json::array(related)
    }

    if diag.suppression() is Some(sup) {
      let kind = match sup.origin() {
        @diagnostics.Inline => "inSource"
        @diagnostics.Config | @diagnostics.Policy => "external"
      }
      let sup_obj : Map[String, Json] = {
        "kind": Json::string(kind),
        "status": Json::string("accepted"),
      }
      let justification = match sup.reason() {
        Some(r) => "\{sup.rule().pattern()}: \{r}"
        None => sup.rule().pattern()
      }
      sup_obj["justification"] = Json::string(justification)
      res["suppressions"] = Json::array([Json::object(sup_obj)])
    }

    let fixes = sarif_fixes_for_diagnostic(diag, provider)
    if !fixes.is_empty() {
      res["fixes"] = Json::array(fixes)
    }

    let props : Map[String, Json] = Map([])
    if diag.severity() is @diagnostics.Danger {
      props["originalSeverity"] = Json::string("danger")
    }
    if diag.stage() is Some(st) {
      props["stage"] = Json::string(st.as_str())
    }
    if !diag.notes().is_empty() {
      props["notes"] = Json::array(
        diag.notes().iter().map(n => Json::string(n)).collect(),
      )
    }
    if !diag.help().is_empty() {
      props["help"] = Json::array(
        diag.help().iter().map(h => Json::string(h)).collect(),
      )
    }
    if diag.data() is Some(d) {
      props["data"] = d
    }
    if !props.is_empty() {
      res["properties"] = Json::object(props)
    }
    results.push(Json::object(res))
  }

  let driver : Map[String, Json] = {
    "name": Json::string(tool.name),
    "rules": Json::array(rules),
  }
  if tool.version is Some(v) {
    driver["version"] = Json::string(v)
  }
  if tool.information_uri is Some(uri) {
    driver["informationUri"] = Json::string(uri)
  }

  Json::object({
    "$schema": Json::string(SARIF_SCHEMA_URI),
    "version": Json::string(SARIF_VERSION),
    "runs": Json::array([
      Json::object({
        "tool": Json::object({ "driver": Json::object(driver) }),
        "results": Json::array(results),
      }),
    ]),
  })
}
