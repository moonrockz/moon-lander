# Logging configuration

Package: `moonrockz/moon-lander-hosting/logging/config`

Pure, portable binding from a Moon-Lander `Config` section into typed logging
`FilterRules` and `SessionSettings`. This package does no I/O and compiles and
tests identically on `wasm`, `wasm-gc`, `js`, and `native`.

```moonbit notest
///|
import {
  "moonrockz/moon-lander-hosting/logging/config" @logging_config,
}
```

## Bind a layered logging section

Named `[logging.files.<name>]` tables merge field-by-field across base files,
profiles, environment variables, and CLI overrides. Relative `directory` paths
resolve against the explicit `base_dir`:

```mbt check
///|
test "bind layered TOML and override into SessionSettings" {
  let base = @lander_config.parse_file(
    [@toml.format()],
    "acme.toml",
    (
      #|[logging]
      #|level = "Information"
      #|
      #|[logging.categories]
      #|"morphir.build" = "Debug"
      #|
      #|[logging.files.main]
      #|directory = "logs"
      #|format = "jsonl"
      #|json_properties = "named_object"
    ),
  )
  let cfg = @lander_config.build([
    @lander_config.ConfigSource::parsed_file("acme.toml", base, priority=100),
    @lander_config.ConfigSource::overrides(
      [("logging.level", @lander_config.string("Warning"))],
      priority=700,
    ),
  ])
  let base_dir = @lander_core.AbsolutePath::parse("/srv/acme")
  let settings = @logging_config.bind_session_settings(cfg, base_dir~)
  assert_false(settings.console_allows(None, Information))
  assert_true(settings.console_allows(Some("morphir.build"), Debug))
  assert_eq(settings.files()[0].directory().to_string(), "/srv/acme/logs")
}
```
