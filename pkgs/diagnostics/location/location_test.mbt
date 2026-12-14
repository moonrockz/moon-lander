///|
test "location smart constructors enforce boundary rules" {
  assert_eq(@location.Occurrence::parse(1).value(), 1)
  try @location.Occurrence::parse(0) catch {
    @location.InvalidLocation(rule=@location.NonPositiveOccurrence(0), ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NonPositiveOccurrence")
  }

  assert_eq(@location.PathIndex::parse(0).value(), 0)
  try @location.PathIndex::parse(-1) catch {
    @location.InvalidLocation(rule=@location.NegativePathIndex(-1), ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NegativePathIndex")
  }

  assert_eq(@location.EntryIndex::parse(0).value(), 0)
  try @location.EntryIndex::parse(-1) catch {
    @location.InvalidLocation(rule=@location.NegativeEntryIndex(-1), ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected NegativeEntryIndex")
  }

  let peer = @location.PeerName::parse("client-1")
  assert_eq(peer.as_str(), "client-1")
  try @location.PeerName::parse("") catch {
    @location.InvalidLocation(rule=@location.EmptyPeerName, ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected EmptyPeerName")
  }
  try @location.PeerName::parse("bad\npeer") catch {
    @location.InvalidLocation(
      rule=@location.ControlCharacterInPeerName('\n'),
      ..
    ) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected ControlCharacterInPeerName")
  }

  let scheme = @location.LocationScheme::parse("morphir-ir")
  assert_eq(scheme.as_str(), "morphir-ir")
  try @location.LocationScheme::parse("") catch {
    @location.InvalidLocation(rule=@location.EmptyScheme, ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected EmptyScheme")
  }
  try @location.LocationScheme::parse("9bad") catch {
    @location.InvalidLocation(rule=@location.SchemeMustStartWithLetter('9'), ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected SchemeMustStartWithLetter")
  }
  try @location.LocationScheme::parse("bad/scheme") catch {
    @location.InvalidLocation(rule=@location.InvalidSchemeCharacter('/'), ..) =>
      ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected InvalidSchemeCharacter")
  }
  try @location.LogicalLocation::new(scheme, []) catch {
    @location.InvalidLocation(rule=@location.EmptyLogicalPath, ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected EmptyLogicalPath")
  }
  try @location.LogicalLocation::new(scheme, ["pkg", ""]) catch {
    @location.InvalidLocation(rule=@location.EmptyLogicalSegment, ..) => ()
    err => fail("unexpected: \{err.message()}")
  } noraise {
    _ => fail("expected EmptyLogicalSegment")
  }
}

///|
test "DocumentLocation projects RFC 6901 JSON Pointer and keeps physical steps" {
  let doc = @location.DocumentLocation::new(
    [
      @location.Field(name="a/b", occurrence=None),
      @location.Field(
        name="c~d",
        occurrence=Some(@location.Occurrence::parse(2)),
      ),
      @location.Index(@location.PathIndex::parse(3)),
      @location.MapKey("k~0/1"),
      @location.FieldPosition(@location.PathIndex::parse(1)),
      @location.FieldNamePosition(@location.PathIndex::parse(0)),
    ],
    complete=false,
  )
  assert_eq(doc.to_json_pointer(), "/a~1b/c~0d/3/k~00~11/1/0")
  assert_eq(doc.complete(), false)
  assert_eq(doc.steps().length(), 6)
  assert_eq(doc.summary(), "/a~1b/c~0d/3/k~00~11/1/0 (partial)")

  let root_doc = @location.DocumentLocation::new([])
  assert_eq(root_doc.to_json_pointer(), "")
  assert_eq(root_doc.summary(), "/")
}

///|
test "EntryLocation, LogicalLocation, and Composite preserve full nested structure" {
  let id = @span.SourceId::parse("session.jsonl")
  let src = @location.SourceLocation::new(
    id,
    span=@location.LineOnly(@span.Line::parse(42)),
    origin=@span.User,
  )
  let payload = @location.DocumentLocation::new([
    @location.Field(name="params", occurrence=None),
    @location.Field(
      name="items",
      occurrence=Some(@location.Occurrence::parse(2)),
    ),
  ])
  let entry = @location.EntryLocation::new(
    @location.EntryIndex::parse(3),
    role=@location.PeerName::parse("client"),
    source=src,
    nested=@location.DocumentPath(payload),
  )
  assert_eq(entry.index().value(), 3)
  assert_eq(entry.role().map(r => r.as_str()), Some("client"))
  let entry_loc = @location.Entry(entry)
  assert_eq(entry_loc.primary_source(), Some(src))
  assert_eq(
    entry_loc.summary(),
    "entry #3 (client) at session.jsonl:42 -> /params/items",
  )

  let logical = @location.LogicalLocation::new(
    @location.LocationScheme::parse("morphir-ir"),
    ["Acme", "Orders", "total"],
  )
  assert_eq(logical.summary(), "morphir-ir:Acme/Orders/total")
  assert_eq(@location.Logical(logical).primary_source(), None)

  let composite = @location.Composite(
    primary=@location.Logical(logical),
    context=entry_loc,
  )
  assert_eq(composite.primary_source(), Some(src))
}

///|
test "SourceLocation resolves byte spans into requested column units" {
  let id = @span.SourceId::parse("unicode.mbt")
  let map = @span.SourceMap::empty().with_text(id, "a😀b")
  let span = @span.ByteSpan::new(
    @span.ByteOffset::parse(1),
    @span.ByteOffset::parse(5),
  )
  let loc = @location.SourceLocation::new(id, span=@location.Bytes(span))
  let utf16_range = loc.resolve_line_col_range(map, @span.Utf16).unwrap()
  assert_eq(utf16_range.start().column().value(), 2)
  assert_eq(utf16_range.end().column().value(), 4)
  let scalar_range = loc.resolve_line_col_range(map, @span.Scalar).unwrap()
  assert_eq(scalar_range.start().column().value(), 2)
  assert_eq(scalar_range.end().column().value(), 3)
}
