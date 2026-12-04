///|
fn config_from_toml(text : String) -> @lander_config.Config raise {
  let value = @lander_config.parse_file([@toml.format()], "acme.toml", text)
  @lander_config.build([
    @lander_config.ConfigSource::parsed_file("acme.toml", value),
  ])
}

///|
fn posix_base() -> @lander_core.AbsolutePath raise {
  @lander_core.AbsolutePath::parse("/srv/acme")
}

///|
fn bind_error(
  run : () -> @sinks.SessionSettings raise @lander_config.ConfigError,
) -> @lander_config.ConfigError? {
  try {
    ignore(run())
    None
  } catch {
    error => Some(error)
  }
}

///|
test "absent logging section yields standard defaults" {
  let cfg = @lander_config.build([])
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
  )
  guard settings.console() is Some(console) else { fail("expected console") }
  assert_eq(console.stream(), StandardError)
  assert_eq(console.minimum(), Information)
  assert_eq(console.color(), Auto)
  assert_eq(console.theme(), Literate)
  assert_false(console.include_context())
  assert_eq(settings.files().length(), 0)
  assert_eq(settings.drain_limit().to_millis(), 5000)
}

///|
test "layered config and overrides compose default level, categories, and console" {
  let base_value = @lander_config.parse_file(
    [@toml.format()],
    "base.toml",
    (
      #|[logging]
      #|level = "Information"
      #|include_context = true
      #|
      #|[logging.categories]
      #|"morphir.build" = "debug"
      #|"noisy.dep" = "OFF"
      #|
      #|[logging.console]
      #|stream = "stdout"
      #|color = "always"
      #|theme = "plain"
    ),
  )
  let cfg = @lander_config.build([
    @lander_config.ConfigSource::parsed_file(
      "base.toml",
      base_value,
      priority=100,
    ),
    @lander_config.ConfigSource::overrides(
      [("logging.level", @lander_config.string("Warning"))],
      priority=700,
    ),
  ])
  let rules = @logging_config.bind_filter_rules(cfg)
  assert_eq(rules.resolve(None), AtLeast(Warning))
  assert_eq(rules.resolve(Some("morphir.build.ir")), AtLeast(Debug))
  assert_eq(rules.resolve(Some("noisy.dep.worker")), Off)

  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
  )
  guard settings.console() is Some(console) else { fail("expected console") }
  assert_eq(console.stream(), StandardOutput)
  assert_eq(console.color(), Always)
  assert_eq(console.theme(), Plain)
  assert_true(console.include_context())
  assert_false(settings.console_allows(None, Information))
  assert_true(settings.console_allows(Some("morphir.build"), Debug))
  assert_false(settings.console_allows(Some("noisy.dep"), Critical))
}

///|
test "console can be disabled declaratively" {
  let cfg = config_from_toml(
    (
      #|[logging.console]
      #|enabled = false
    ),
  )
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
  )
  assert_eq(settings.console(), None)
}

///|
test "named file sinks merge across overlays, resolve relative paths, and disable individually" {
  let base_val = @lander_config.parse_file(
    [@toml.format()],
    "base.toml",
    (
      #|[logging.files.main]
      #|directory = "logs"
      #|format = "jsonl"
      #|json_properties = "named_object"
      #|rolling = "daily_and_size"
      #|max_bytes = 2048
      #|retain_files = 7
      #|
      #|[logging.files.trace]
      #|directory = "/var/log/acme"
      #|stem = "traces"
      #|format = "text"
      #|rolling = "daily"
      #|retain_files = "all"
      #|include_context = true
    ),
  )
  let prod_val = @lander_config.parse_file(
    [@toml.format()],
    "prod.toml",
    (
      #|[logging.files.main]
      #|level = "Warning"
      #|
      #|[logging.files.trace]
      #|enabled = false
    ),
  )
  let cfg = @lander_config.build([
    @lander_config.ConfigSource::parsed_file(
      "base.toml",
      base_val,
      priority=100,
    ),
    @lander_config.ConfigSource::parsed_file(
      "prod.toml",
      prod_val,
      priority=200,
    ),
  ])
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
  )
  let files = settings.files()
  assert_eq(files.length(), 1)
  let main_file = files[0]
  assert_eq(main_file.directory().to_string(), "/srv/acme/logs")
  assert_eq(main_file.files().stem().to_string(), "main")
  assert_eq(main_file.files().format(), JsonLines)
  assert_eq(main_file.json_properties(), NamedObject)
  assert_eq(
    main_file.files().policy(),
    DailyAndSize(@rolling.FileByteLimit::bytes(2048L)),
  )
  assert_eq(
    main_file.retention(),
    KeepNewest(@rolling.RetainedFileCount::count(7)),
  )
  assert_eq(main_file.minimum(), Warning)
}

///|
test "Windows base_dir resolves relative directory cleanly" {
  let cfg = config_from_toml(
    (
      #|[logging.files.app]
      #|directory = "logs/diag"
      #|retain_files = "all"
    ),
  )
  let win_base = @lander_core.AbsolutePath::parse("C:\\srv\\acme")
  let settings = @logging_config.bind_session_settings(cfg, base_dir=win_base)
  assert_eq(
    settings.files()[0].directory().to_string(),
    "C:/srv/acme/logs/diag",
  )
  assert_eq(settings.files()[0].retention(), KeepAll)
}

///|
test "queue settings bind limits and TimeLimit drain_limit" {
  let cfg = config_from_toml(
    (
      #|[logging.queue]
      #|max_events = 256
      #|max_bytes = 65536
      #|max_record_bytes = 4096
      #|drain_limit = "12s"
    ),
  )
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
  )
  assert_eq(settings.event_limit().to_int(), 256)
  assert_eq(settings.byte_limit().to_int64(), 65536L)
  assert_eq(settings.record_limit().to_int64(), 4096L)
  assert_eq(settings.drain_limit().to_millis(), 12000)
}

///|
test "unknown keys, invalid stems, record/queue limits, and duplicate file sets report exact blame" {
  let base = posix_base()
  // Unknown key
  let unknown_cfg = config_from_toml(
    (
      #|[logging.console]
      #|colour = "always"
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(unknown_cfg, base_dir=base)
    })
    is Some(Decode(failure~)) else {
    fail("expected decode error for unknown key")
  }
  assert_eq(failure.at[0].path.to_string(), "logging.console.colour")

  // Invalid stem (Windows reserved name)
  let bad_stem = config_from_toml(
    (
      #|[logging.files.main]
      #|directory = "logs"
      #|stem = "CON"
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(bad_stem, base_dir=base)
    })
    is Some(Decode(failure=stem_fail)) else {
    fail("expected decode error for reserved stem")
  }
  assert_eq(stem_fail.at[0].path.to_string(), "logging.files.main.stem")

  // Record byte limit above queue byte limit
  let bad_queue = config_from_toml(
    (
      #|[logging.queue]
      #|max_bytes = 100
      #|max_record_bytes = 200
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(bad_queue, base_dir=base)
    })
    is Some(Decode(failure=queue_fail)) else {
    fail("expected decode error for record limit above queue limit")
  }
  assert_eq(queue_fail.at[0].path.to_string(), "logging.queue.max_record_bytes")

  // Duplicate enabled file set
  let dup_files = config_from_toml(
    (
      #|[logging.files.a]
      #|directory = "logs"
      #|stem = "shared"
      #|
      #|[logging.files.b]
      #|directory = "/srv/acme/logs"
      #|stem = "shared"
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(dup_files, base_dir=base)
    })
    is Some(Decode(failure=dup_fail)) else {
    fail("expected decode error for duplicate file set")
  }
  assert_eq(dup_fail.at[0].path.to_string(), "logging.files.b")
}

///|
test "configured level overrides a default FilterSwitch without mutating caller handle" {
  let switch = @logging.FilterSwitch::new(
    initial=@logging.FilterRules::from_level(Debug),
  )
  let defaults = @sinks.SessionSettings::new(
    console=@sinks.ConsoleSink::new(),
    filter_switch=switch,
  )
  let cfg = config_from_toml(
    (
      #|[logging]
      #|level = "Off"
    ),
  )
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
    defaults~,
  )
  assert_false(settings.console_allows(None, Debug))
  assert_false(settings.console_allows(None, Critical))
  assert_true(settings.filter_switch() is None)
  // Caller's switch handle stays untouched
  assert_true(switch.allows(None, Debug))
}

///|
test "equivalent relative and non-normalized absolute directories are caught as duplicates" {
  let base = posix_base()
  let cfg = config_from_toml(
    (
      #|[logging.files.a]
      #|directory = "logs"
      #|stem = "shared"
      #|
      #|[logging.files.b]
      #|directory = "/srv/acme/./logs/"
      #|stem = "shared"
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(cfg, base_dir=base)
    })
    is Some(Decode(failure~)) else {
    fail("expected duplicate file set failure")
  }
  assert_eq(failure.at[0].path.to_string(), "logging.files.b")
}

///|
test "RejectExcept matches section-relative key paths only" {
  let base = posix_base()
  let console_typo = config_from_toml(
    (
      #|[logging.console]
      #|colour = "always"
    ),
  )
  // Section-relative path allows logging.console.colour
  ignore(
    @logging_config.bind_session_settings(
      console_typo,
      base_dir=base,
      unknown=RejectExcept(["console.colour"]),
    ),
  )
  // Bare field name does NOT permit nested console.colour
  guard bind_error(() => {
      @logging_config.bind_session_settings(
        console_typo,
        base_dir=base,
        unknown=RejectExcept(["colour"]),
      )
    })
    is Some(Decode(failure~)) else {
    fail("expected nested colour to be rejected")
  }
  assert_eq(failure.at[0].path.to_string(), "logging.console.colour")

  // Allowing console.colour does NOT allow queue.colour
  let queue_typo = config_from_toml(
    (
      #|[logging.queue]
      #|colour = "always"
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(
        queue_typo,
        base_dir=base,
        unknown=RejectExcept(["console.colour"]),
      )
    })
    is Some(Decode(failure=q_fail)) else {
    fail("expected queue.colour to be rejected")
  }
  assert_eq(q_fail.at[0].path.to_string(), "logging.queue.colour")
}

///|
test "cross-field queue limit error blames only configured key or both keys" {
  let base = posix_base()
  // Only max_bytes configured below default 1 MiB record limit
  let only_queue = config_from_toml(
    (
      #|[logging.queue]
      #|max_bytes = 100
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(only_queue, base_dir=base)
    })
    is Some(Decode(failure=q_fail)) else {
    fail("expected decode error blaming max_bytes")
  }
  assert_eq(q_fail.at.length(), 1)
  assert_eq(q_fail.at[0].path.to_string(), "logging.queue.max_bytes")

  // Both configured: blames both paths
  let both = config_from_toml(
    (
      #|[logging.queue]
      #|max_bytes = 100
      #|max_record_bytes = 200
    ),
  )
  guard bind_error(() => {
      @logging_config.bind_session_settings(both, base_dir=base)
    })
    is Some(Decode(failure=both_fail)) else {
    fail("expected decode error blaming both queue fields")
  }
  assert_eq(both_fail.at.length(), 2)
  assert_eq(both_fail.at[0].path.to_string(), "logging.queue.max_record_bytes")
  assert_eq(both_fail.at[1].path.to_string(), "logging.queue.max_bytes")
}

///|
test "environment source overlays base file with Environment origin" {
  let base_val = @lander_config.parse_file(
    [@toml.format()],
    "base.toml",
    (
      #|[logging]
      #|level = "Information"
      #|
      #|[logging.files.main]
      #|directory = "logs"
      #|level = "Debug"
    ),
  )
  let env_vars : Map[String, String] = Map([
    ("ACME_LOGGING__LEVEL", "Warning"),
    ("ACME_LOGGING__FILES__MAIN__LEVEL", "Error"),
  ])
  let cfg = @lander_config.build([
    @lander_config.ConfigSource::parsed_file(
      "base.toml",
      base_val,
      priority=100,
    ),
    @lander_config.ConfigSource::env(
      prefix="ACME",
      selection=Explicit(env_vars),
      priority=600,
    ),
  ])
  let origins = cfg.origins(@lander_config.KeyPath::parse("logging.level"))
  assert_true(origins.iter().any(origin => origin.kind is Environment))
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
  )
  assert_false(settings.console_allows(None, Information))
  assert_true(settings.console_allows(None, Warning))
  assert_eq(settings.files()[0].minimum(), Error)
}

///|
test "bind APIs accept typed KeyPath including nested quoted segments" {
  assert_eq(
    @logging_config.default_key(),
    @lander_config.KeyPath::parse("logging"),
  )
  let cfg = config_from_toml(
    (
      #|[services."worker.a".logging]
      #|level = "Warning"
      #|
      #|[services."worker.a".logging.categories]
      #|"morphir.worker" = "Debug"
      #|
      #|[services."worker.a".logging.console]
      #|enabled = false
      #|
      #|[services."worker.a".logging.files.worker]
      #|directory = "logs"
    ),
  )
  let key = @lander_config.KeyPath::parse("services.\"worker.a\".logging")
  let rules = @logging_config.bind_filter_rules(cfg, key~)
  assert_eq(rules.default_filter(), AtLeast(Warning))
  assert_true(rules.allows(Some("morphir.worker.job"), Debug))
  let settings = @logging_config.bind_session_settings(
    cfg,
    base_dir=posix_base(),
    key~,
  )
  assert_true(settings.console() is None)
  assert_eq(settings.files().length(), 1)
  assert_eq(settings.files()[0].directory().to_string(), "/srv/acme/logs")
  assert_true(settings.filter().allows(Some("morphir.worker.job"), Debug))
  assert_false(settings.filter().allows(None, Information))
}
