///|
fn strip_ansi(text : String) -> String {
  let chars = text.to_array()
  let out = StringBuilder()
  let mut i = 0
  while i < chars.length() {
    if chars[i] == '\u{1b}' && i + 1 < chars.length() && chars[i + 1] == '[' {
      i += 2
      while i < chars.length() && chars[i] != 'm' {
        i += 1
      }
      i += 1
    } else {
      out.write_char(chars[i])
      i += 1
    }
  }
  out.to_string()
}

///|
test "LogRecord captures context separately and returns defensive copies" {
  let memory = @logging.MemoryLogger::new()
  let logger = memory
    |> @logging.with_property("Tags", ["a", "b"])
    |> @logging.with_property("Step", 1)
  logger.info("Loaded {Count}", [3])
  let record = @formatting.LogRecord::capture(
    memory.events()[0],
    @formatting.LogTimestamp::earliest(),
  )
  let ctx = record.context()
  guard ctx[0].1 is Array(items) else { fail("expected array") }
  items.push("mutated")
  ctx.clear()

  assert_eq(record.context(), [("Tags", ["a", "b"]), ("Step", 1)])
  assert_eq(record.properties(), [("Count", 3)])
  assert_eq(record.all_properties(), [
    ("Tags", ["a", "b"]),
    ("Step", 1),
    ("Count", 3),
  ])
}

///|
test "format_json_line emits context outer-to-inner before event properties" {
  let memory = @logging.MemoryLogger::new()
  @logging.with_property(memory, "RequestId", "req-42").info("Loaded {Count}", [
    3,
  ])
  let record = @formatting.LogRecord::capture(
    memory.events()[0],
    @formatting.LogTimestamp::from_epoch_millis(1793110987024L),
  )
  let line = @formatting.format_json_line(record)
  guard @json.parse(line)
    is {
      "schemaVersion": 1,
      "properties": [
        { "name": "RequestId", "value": "req-42", .. },
        { "name": "Count", "value": 3, .. },
      ],
      ..
    } else {
    fail(line)
  }
}

///|
test "format_json_object_line applies event > inner > outer precedence and metadata isolation" {
  let memory = @logging.MemoryLogger::new()
  let logger = memory
    |> @logging.with_property("Target", "native")
    |> @logging.with_property("level", "custom")
    |> @logging.with_property("Target", "js")
  logger.info("Building {Target}", ["wasm"])
  let record = @formatting.LogRecord::capture(
    memory.events()[0],
    @formatting.LogTimestamp::earliest(),
  )
  let line = @formatting.format_json_object_line(record)
  guard @json.parse(line)
    is {
      "schemaVersion": 2,
      "level": "Information",
      "properties": { "Target": "wasm", "level": "custom", .. },
      "duplicateProperties": { "Target": ["native", "js", "wasm"], .. },
      ..
    } else {
    fail(line)
  }
}

///|
test "format_json_object_line omits duplicateProperties when context and event names are unique" {
  let memory = @logging.MemoryLogger::new()
  @logging.with_property(memory, "RequestId", "req-42").info("Loaded {Count}", [
    3,
  ])
  let record = @formatting.LogRecord::capture(
    memory.events()[0],
    @formatting.LogTimestamp::earliest(),
  )
  let line = @formatting.format_json_object_line(record)
  guard @json.parse(line) is Object(fields) else { fail(line) }
  assert_eq(fields.get("duplicateProperties"), None)
  guard fields.get("properties")
    is Some({ "RequestId": "req-42", "Count": 3, .. }) else {
    fail(line)
  }
}

///|
test "console and text formatting omit context by default and render escaped context on opt-in" {
  let memory = @logging.MemoryLogger::new()
  let logger = memory
    |> @logging.with_category("morphir.build")
    |> @logging.with_property("RequestId", "req-42")
    |> @logging.with_property("Note", "\u{1b}[2J\r")
  logger.info("Loaded {Count} files", [3])
  let record = @formatting.LogRecord::capture(
    memory.events()[0],
    @formatting.LogTimestamp::from_epoch_millis(1793110987024L),
  )

  // Defaults stay unchanged
  assert_eq(
    @formatting.format_console(record, Plain),
    "[14:23:07.024Z INF] morphir.build: Loaded 3 files\n",
  )
  assert_eq(
    @formatting.format_text(record),
    "2026-10-27T14:23:07.024Z [INF] morphir.build: Loaded 3 files\n",
  )

  // Opt-in Plain console and text
  let plain_console = @formatting.format_console_with(
    record,
    Plain,
    include_context=true,
  )
  assert_eq(
    plain_console, "[14:23:07.024Z INF] morphir.build: Loaded 3 files {RequestId=req-42 Note=\\x1b[2J\\x0d}\n",
  )
  assert_false(plain_console.contains("\u{1b}"))

  let text_with_ctx = @formatting.format_text_with(record, include_context=true)
  assert_eq(
    text_with_ctx, "2026-10-27T14:23:07.024Z [INF] morphir.build: Loaded 3 files {RequestId=req-42 Note=\\x1b[2J\\x0d}\n",
  )

  // Opt-in Literate console resets before LF and strips back to Plain
  let literate_console = @formatting.format_console_with(
    record,
    Literate,
    include_context=true,
  )
  assert_true(literate_console.has_suffix("\u{1b}[0m\n"))
  assert_eq(strip_ansi(literate_console), plain_console)
}

///|
test "context block stays on first event line and escapes LF in context values" {
  let memory = @logging.MemoryLogger::new()
  let logger = memory
    |> @logging.with_property("Note", "first\nsecond")
    |> @logging.with_property("RequestId", "req-7")
  logger.info("Line 1\nLine 2", [])
  let record = @formatting.LogRecord::capture(
    memory.events()[0],
    @formatting.LogTimestamp::from_epoch_millis(1793110987024L),
  )
  let plain = @formatting.format_console_with(
    record,
    Plain,
    include_context=true,
  )
  assert_eq(
    plain, "[14:23:07.024Z INF] Line 1 {Note=first\\x0asecond RequestId=req-7}\n    Line 2\n",
  )
  let literate = @formatting.format_console_with(
    record,
    Literate,
    include_context=true,
  )
  assert_eq(strip_ansi(literate), plain)
  let text = @formatting.format_text_with(record, include_context=true)
  assert_eq(
    text, "2026-10-27T14:23:07.024Z [INF] Line 1 {Note=first\\x0asecond RequestId=req-7}\n    Line 2\n",
  )
}
