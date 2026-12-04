///|
fn assert_origin_kind(
  config : @config.Config,
  key : String,
  expected_kind : @config.SourceKind,
) -> Unit raise {
  let explained = @config.explain(config, key)
  assert_eq(explained.length(), 1)
  let origins = explained[0].1
  guard origins.last() is Some(origin) else {
    fail("expected at least one origin for \{key}")
  }
  assert_eq(origin.kind, expected_kind)
}
