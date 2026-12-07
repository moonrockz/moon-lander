///|
/// 2026-10-27T14:23:07.024Z.
fn sample_time() -> @formatting.LogTimestamp {
  @formatting.LogTimestamp::from_epoch_millis(1793110987024L) catch {
    _ => abort("a valid sample time")
  }
}

///|
test "level_code maps all six levels in order" {
  assert_eq(level_code(Trace), 0)
  assert_eq(level_code(Debug), 1)
  assert_eq(level_code(Information), 2)
  assert_eq(level_code(Warning), 3)
  assert_eq(level_code(Error), 4)
  assert_eq(level_code(Critical), 5)
}

///|
test "BrowserConsoleLogger maps all six levels, omits empty metadata, and escapes controls" {
  let emitted : Array[(Int32, String, String?)] = []
  let logger = BrowserConsoleLogger::with_emitter(
    (code, text, data) => emitted.push((code, text, data)),
    clock=sample_time,
    filter=@logging.FilterRules::from_level(Trace),
  )
  let log : &@logging.Logger = logger
  log.trace("t", [])
  log.debug("d", [])
  log.info("Loaded {Count} files from {Path}", [3, "src"])
  log.warn("Escape {Seq}", ["\u{1b}[2J\r"])
  log.error("Failed", [])
  log.critical("Panic", [])
  assert_eq(emitted.length(), 6)
  assert_eq(emitted.map(e => e.0), [0, 1, 2, 3, 4, 5])
  assert_eq(emitted[0].2, None)
  assert_eq(emitted[4].2, None)
  assert_eq(emitted[5].2, None)
  // No trailing newline and no raw ANSI escape sequences.
  for entry in emitted {
    assert_false(entry.1.has_suffix("\n"))
    assert_false(entry.1.contains("\u{1b}"))
    assert_false(entry.1.contains("\r"))
  }
  assert_true(emitted[3].1.contains("\\x1b[2J\\x0d"))
  guard emitted[2].2 is Some(json_text) else { fail("expected metadata JSON") }
  let parsed = @json.parse(json_text)
  guard parsed is { "Count": Number(3.0, ..), "Path": String("src"), .. } else {
    fail("unexpected metadata JSON: \{json_text}")
  }
}

///|
test "structured metadata preserves JSON types, include_context, and duplicateProperties" {
  let without_ctx : Array[(Int32, String, String?)] = []
  let with_ctx : Array[(Int32, String, String?)] = []
  let logger_no_ctx = BrowserConsoleLogger::with_emitter(
    (code, text, data) => without_ctx.push((code, text, data)),
    clock=sample_time,
    include_context=false,
  )
  let logger_with_ctx = BrowserConsoleLogger::with_emitter(
    (code, text, data) => with_ctx.push((code, text, data)),
    clock=sample_time,
    include_context=true,
  )
  for
    target in [
      (logger_no_ctx : &@logging.Logger),
      (logger_with_ctx : &@logging.Logger),
    ] {
    let enriched = target
      |> @logging.with_property("Target", "browser")
      |> @logging.with_property("RequestId", "req-9")
    enriched.info("Built {Target} with {Flag} {Empty}", [
      "wasm-gc",
      Json::boolean(true),
      Json::null(),
    ])
  }
  guard without_ctx[0].2 is Some(no_ctx_json) else { fail("expected metadata") }
  let parsed_no_ctx = @json.parse(no_ctx_json)
  guard parsed_no_ctx
    is { "Target": String("wasm-gc"), "Flag": True, "Empty": Null, .. } else {
    fail("unexpected no-context metadata: \{no_ctx_json}")
  }
  assert_false(no_ctx_json.contains("RequestId"))
  assert_false(no_ctx_json.contains("duplicateProperties"))
  guard with_ctx[0].2 is Some(ctx_json) else { fail("expected metadata") }
  let parsed_ctx = @json.parse(ctx_json)
  guard parsed_ctx
    is {
      "properties": {
        "Target": String("wasm-gc"),
        "RequestId": String("req-9"),
        ..
      },
      "duplicateProperties": {
        "Target": [String("browser"), String("wasm-gc")],
        ..
      },
      ..
    } else {
    fail("unexpected with-context metadata: \{ctx_json}")
  }
}

///|
test "user property named duplicateProperties is preserved alongside repeated names" {
  let emitted : Array[(Int32, String, String?)] = []
  let logger = BrowserConsoleLogger::with_emitter(
    (code, text, data) => emitted.push((code, text, data)),
    clock=sample_time,
    include_context=true,
  )
  let enriched = (logger : &@logging.Logger)
    |> @logging.with_property("RequestId", "outer")
  enriched.info("Req {RequestId} meta={duplicateProperties}", [
    "inner", "payload",
  ])
  guard emitted[0].2 is Some(json_text) else { fail("expected metadata") }
  let parsed = @json.parse(json_text)
  guard parsed
    is {
      "properties": {
        "RequestId": String("inner"),
        "duplicateProperties": String("payload"),
        ..
      },
      "duplicateProperties": {
        "RequestId": [String("outer"), String("inner")],
        ..
      },
      ..
    } else {
    fail("user duplicateProperties key was lost: \{json_text}")
  }
}

///|
test "BrowserConsoleLogger honors FilterRules and live FilterSwitch" {
  let emitted : Array[(Int32, String, String?)] = []
  let switch = @logging.FilterSwitch::new(
    initial=@logging.FilterRules::from_level(Warning),
  )
  let logger = BrowserConsoleLogger::with_emitter(
    (code, text, data) => emitted.push((code, text, data)),
    clock=sample_time,
    filter_switch=switch,
  )
  let build = @logging.with_category(logger, "morphir.build")
  assert_false(logger.enabled_for(Some("morphir.build"), Debug))
  build.debug("dropped", [])
  switch.set(
    @logging.FilterRules::from_level(Warning).with_rule(
      @logging.CategoryPrefix::parse("morphir.build"),
      AtLeast(Debug),
    ),
  )
  assert_true(logger.enabled_for(Some("morphir.build"), Debug))
  build.debug("kept", [])
  assert_eq(emitted.length(), 1)
  assert_eq(emitted[0].0, 1)
  assert_true(emitted[0].1.contains("morphir.build: kept"))
}

///|
async fn case_browser_destination_in_session() -> Unit {
  let emitted : Array[(Int32, String, String?)] = []
  let dest = browser_console_destination_with(
    (code, text, data) => emitted.push((code, text, data)),
    include_context=true,
  )
  let report = @session.with_outputs(
    @sinks.SessionSettings::new(),
    [dest],
    clock=sample_time,
    session => {
      let logger = session.logger() |> @logging.with_property("Env", "browser")
      logger.info("Ready {Count}", [2])
      logger.warn("Low quota", [])
      session.close()
    },
  )
  assert_eq(report.accepted(), 2L)
  assert_eq(report.destinations()[0].written(), 2L)
  assert_eq(
    report.destinations()[0].target().to_string(),
    "custom browser-console",
  )
  assert_false(report.delivery_failed())
  assert_eq(emitted.length(), 2)
  assert_eq(emitted[0].0, 2)
  assert_eq(emitted[1].0, 3)
  assert_true(emitted[0].2.unwrap().contains("\"Env\":\"browser\""))
  assert_true(emitted[1].2.unwrap().contains("\"Env\":\"browser\""))
}

///|
async fn case_browser_destination_accounts_metadata_bytes() -> Unit {
  let emitted : Array[(Int32, String, String?)] = []
  let dest = browser_console_destination_with(
    (code, text, data) => emitted.push((code, text, data)),
    include_context=true,
  )
  let settings = @sinks.SessionSettings::new(
    record_limit=@sinks.RecordByteLimit::bytes(128L),
    byte_limit=@sinks.QueueByteLimit::bytes(256L),
  )
  let huge = "x".repeat(512)
  let report = @session.with_outputs(settings, [dest], clock=sample_time, session => {
    let base : &@logging.Logger = session.logger()
    let oversized = base |> @logging.with_property("Blob", Json::string(huge))
    // Short message text, but structured context exceeds RecordByteLimit.
    oversized.info("Ready", [])
    base.info("Small", [])
    session.close()
  })
  assert_eq(report.accepted(), 1L)
  assert_eq(report.dropped().oversized(), 1L)
  assert_eq(report.destinations()[0].written(), 1L)
  assert_eq(emitted.length(), 1)
  assert_true(emitted[0].1.contains("Small"))
  assert_eq(emitted[0].2, None)
}
