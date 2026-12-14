# moonrockz/moon-lander-diagnostics/location

Lossless source and non-source locations covering source spans, RFC 6901 document paths,
logical IR/AST addresses, sequence or transcript entries, and composite context pairs.

```mbt check
///|
test "project a nested transcript payload location" {
  let payload = @location.DocumentLocation::new([
    @location.Field(name="params", occurrence=None),
    @location.Field(name="a/b", occurrence=Some(@location.Occurrence::parse(2))),
  ])
  assert_eq(payload.to_json_pointer(), "/params/a~1b")
  let entry = @location.EntryLocation::new(
    @location.EntryIndex::parse(3),
    role=@location.PeerName::parse("client"),
    nested=@location.DocumentPath(payload),
  )
  assert_eq(entry.summary(), "entry #3 (client) -> /params/a~1b")
}
```
