///|
fn rich_sample_bag() -> @diagnostics.DiagnosticBag raise {
  let sid = @span.SourceId::parse("session.jsonl")
  let src_loc = @location.SourceLocation::new(
    sid,
    span=@location.Bytes(
      @span.ByteSpan::new(
        @span.ByteOffset::parse(1),
        @span.ByteOffset::parse(5),
      ),
    ),
    origin=@span.User,
  )
  let doc_loc = @location.DocumentLocation::new(
    [
      @location.Field(name="params", occurrence=None),
      @location.Field(
        name="a/b~c",
        occurrence=Some(@location.Occurrence::parse(2)),
      ),
      @location.Index(@location.PathIndex::parse(0)),
      @location.MapKey("k"),
      @location.FieldPosition(@location.PathIndex::parse(3)),
      @location.FieldNamePosition(@location.PathIndex::parse(2)),
    ],
    source_id=sid,
    complete=false,
    span=@location.LineOnly(@span.Line::parse(1)),
  )
  let entry_loc = @location.EntryLocation::new(
    @location.EntryIndex::parse(3),
    role=@location.PeerName::parse("client"),
    source=src_loc,
    nested=@location.DocumentPath(doc_loc),
  )
  let logical_loc = @location.LogicalLocation::new(
    @location.LocationScheme::parse("morphir-ir"),
    ["Acme", "Orders", "total"],
    source=src_loc,
  )
  let comp_loc = @location.Composite(
    primary=@location.Logical(logical_loc),
    context=@location.Entry(entry_loc),
  )

  let edit = @diagnostics.TextEdit::new(src_loc, replacement="ok")
  let sug = @diagnostics.Suggestion::new(
    message="replace emoji",
    applicability=@diagnostics.MachineApplicable,
    edits=[edit],
    snippet="ok",
  )
  let sup = @diagnostics.Suppression::new(
    @diagnostics.SuppressionRule::parse("SM-RPC.*"),
    origin=@diagnostics.Inline,
    reason="expected test fixture",
  )

  let d1 = @diagnostics.Diagnostic::new(
      code=@diagnostics.Code::parse("SM-RPC.Duplicate"),
      severity=@diagnostics.Danger,
      title="Duplicate payload field",
      message="Field appears twice",
      stage=@diagnostics.Stage::parse("smithy-rpc"),
      primary=comp_loc,
    )
    .with_label(
      @diagnostics.Label::secondary(
        @location.Source(src_loc),
        message="first occurrence",
      ),
    )
    .with_note("JSON-RPC forbids duplicate keys")
    .with_help("Remove the duplicate field")
    .with_example("{\"params\": {}}")
    .with_suggestion(sug)
    .with_suppression(sup)
    .with_data(Json::object({ "count": Json::number(2.0) }))

  let d2 = @diagnostics.Diagnostic::new(
    code=@diagnostics.Code::parse("KR-AST-001"),
    severity=@diagnostics.Info,
    message="Unprintable node",
    primary=@location.Logical(
      @location.LogicalLocation::new(
        @location.LocationScheme::parse("krueger-ast"),
        ["Module", "Expr"],
      ),
    ),
  )

  @diagnostics.DiagnosticBag::from_array([d1, d2])
}

///|
test "canonical JSON and JSONL round-trip every location variant and metadata field" {
  let bag = rich_sample_bag()
  let encoded = @diag_json.bag_to_json(bag)
  let decoded = @diag_json.bag_from_json(encoded)
  assert_eq(decoded, bag)

  let jsonl = @diag_json.bag_to_jsonl(bag)
  let from_lines = @diag_json.diagnostics_from_jsonl(jsonl)
  assert_eq(from_lines, bag.diagnostics())

  let single = bag.diagnostics()[0]
  assert_eq(
    @diag_json.diagnostic_from_json(@diag_json.diagnostic_to_json(single)),
    single,
  )
}

///|
test "canonical JSON decoder rejects unsupported schema version, bad code, and invalid coordinates" {
  try
    @diag_json.diagnostic_from_json(
      Json::object({
        "schema_version": Json::number(99.0),
        "code": Json::string("E-1"),
        "severity": Json::string("error"),
        "message": Json::string("x"),
      }),
    )
  catch {
    @diag_json.InvalidPayload(
      field="$.schema_version",
      rule=@diag_json.UnsupportedSchemaVersion(99),
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected UnsupportedSchemaVersion")
  }

  try
    @diag_json.diagnostic_from_json(
      Json::object({
        "schema_version": Json::number(1.0),
        "code": Json::string("bad code"),
        "severity": Json::string("error"),
        "message": Json::string("x"),
      }),
    )
  catch {
    @diag_json.InvalidPayload(
      field="$.code",
      rule=@diag_json.InvalidDomainValue(_),
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected InvalidDomainValue for code")
  }

  try
    @diag_json.diagnostic_from_json(
      Json::object({
        "schema_version": Json::number(1.0),
        "code": Json::string("E-1"),
        "severity": Json::string("error"),
        "message": Json::string("x"),
        "primary": Json::object({
          "kind": Json::string("source"),
          "source": Json::object({
            "source_id": Json::string("a.mbt"),
            "span": Json::object({
              "kind": Json::string("bytes"),
              "start": Json::number(-1.0),
              "end": Json::number(2.0),
            }),
          }),
        }),
      }),
    )
  catch {
    @diag_json.InvalidPayload(
      field="$.primary.source.span.start",
      rule=@diag_json.InvalidDomainValue(_),
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected InvalidDomainValue for negative byte offset")
  }
}

///|
test "LSP 3.17 converts non-BMP UTF-16 ranges and round-trips lossless MEP metadata" {
  let sid = @span.SourceId::parse("file:///workspace/a.mbt")
  // "a😀b" => 'a' byte 0..1 (u16 0..1), '😀' byte 1..5 (u16 1..3), 'b' byte 5..6 (u16 3..4)
  let sources = @span.SourceMap::empty().with_text(sid, "a😀b")
  let span = @span.ByteSpan::new(
    @span.ByteOffset::parse(1),
    @span.ByteOffset::parse(5),
  )
  let code = @diagnostics.Code::parse("morphir.naming.collision")
  let reg = @diagnostics.CodeRegistry::empty().register(
    @diagnostics.CodeDescriptor::new(
      code~,
      default_severity=@diagnostics.Danger,
      title="Naming collision",
      documentation_uri="https://morphir.finos.org/rules/naming",
    ),
  )
  let diag = @diagnostics.Diagnostic::new(
      code~,
      severity=@diagnostics.Danger,
      title="Collision",
      message="Duplicate name",
      stage=@diagnostics.Stage::parse("morphir-ir"),
      primary=@location.Source(
        @location.SourceLocation::new(sid, span=@location.Bytes(span)),
      ),
    )
    .with_suppression(
      @diagnostics.Suppression::new(
        @diagnostics.SuppressionRule::parse("morphir.naming.*"),
        reason="allowed",
      ),
    )
    .with_data(Json::object({ "owner": Json::string("Acme") }))

  let lsp = @diag_json.to_lsp_json(diag, sources, registry=reg)
  guard lsp
    is {
      "range": {
        "start": { "line": 0, "character": 1, .. },
        "end": { "line": 0, "character": 3, .. },
        ..
      },
      "severity": 1,
      "code": "morphir.naming.collision",
      "codeDescription": {
        "href": "https://morphir.finos.org/rules/naming",
        ..
      },
      "source": "morphir-ir",
      ..
    } else {
    fail("unexpected LSP JSON: \{lsp.stringify()}")
  }

  let round_tripped = @diag_json.from_lsp_json(lsp)
  assert_eq(round_tripped, diag)
  assert_eq(round_tripped.severity(), @diagnostics.Danger)
  assert_true(round_tripped.is_suppressed())

  // Plain LSP without MEP envelope decodes standard fields cleanly
  let plain_lsp = @diag_json.to_lsp_json(
    diag.clear_suppression().with_severity(@diagnostics.Warning),
    sources,
    options=@diag_json.LspOptions::plain(),
  )
  let decoded_plain = @diag_json.from_lsp_json(plain_lsp, source_id=sid)
  assert_eq(decoded_plain.severity(), @diagnostics.Warning)
  assert_eq(decoded_plain.code(), code)
}

///|
test "SARIF 2.1.0 emits schema, tool rules, physical/logical locations, suppressions, and fixes" {
  try @diag_json.ToolInfo::new(name="") catch {
    @diag_json.InvalidPayload(field="tool.name", rule=@diag_json.EmptyToolName) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected EmptyToolName")
  }

  let sid = @span.SourceId::parse("session.jsonl")
  let sources = @span.SourceMap::empty().with_text(sid, "a😀b\n")
  let bag = rich_sample_bag()
  let reg = @diagnostics.CodeRegistry::empty().register(
    @diagnostics.CodeDescriptor::new(
      code=@diagnostics.Code::parse("SM-RPC.Duplicate"),
      default_severity=@diagnostics.Danger,
      title="Duplicate payload field",
      documentation_uri="https://example.invalid/SM-RPC.Duplicate",
    ),
  )
  let tool = @diag_json.ToolInfo::new(
    name="smithy-validator",
    version="0.23.0",
    information_uri="https://github.com/moonrockz/smithy",
  )
  let sarif = @diag_json.to_sarif_json(tool, bag, sources, registry=reg)
  guard sarif
    is {
      "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
      "version": "2.1.0",
      "runs": [
        {
          "tool": {
            "driver": {
              "name": "smithy-validator",
              "version": "0.23.0",
              "rules": Array(rules),
              ..
            },
            ..
          },
          "results": [
            {
              "ruleId": "SM-RPC.Duplicate",
              "ruleIndex": 0,
              "level": "error",
              "locations": [
                {
                  "physicalLocation": {
                    "artifactLocation": { "uri": "session.jsonl", .. },
                    "region": {
                      "startLine": 1,
                      "startColumn": 2,
                      "endLine": 1,
                      "endColumn": 4,
                      ..
                    },
                    ..
                  },
                  "logicalLocations": Array(logicals),
                  ..
                },
              ],
              "suppressions": [{ "kind": "inSource", "status": "accepted", .. }],
              "fixes": [
                {
                  "description": { "text": "replace emoji", .. },
                  "artifactChanges": Array(changes),
                  ..
                },
              ],
              "properties": { "originalSeverity": "danger", .. },
              ..
            },
            {
              "ruleId": "KR-AST-001",
              "ruleIndex": 1,
              "level": "note",
              "locations": [{ "logicalLocations": Array(_), .. }],
              ..
            },
          ],
          ..
        },
      ],
      ..
    } else {
    fail("unexpected SARIF JSON: \{sarif.stringify()}")
  }
  assert_eq(rules.length(), 2)
  assert_true(logicals.length() >= 2)
  assert_eq(changes.length(), 1)
}
