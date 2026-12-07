# moonrockz/moon-lander-logging-hosting-async

Console and rolling file delivery for
[Moon-Lander logging](../logging/README.mbt.md). A session owns one logger, one
bounded queue and one writer task. The logger keeps the synchronous `Logger` trait:
a log call captures the record and returns at once, and the writer task writes it
later to a Literate console, readable text files and JSON Lines files.

The module is optional. A library that only writes events depends on
`moonrockz/moon-lander-logging` and on nothing else. This module imports core,
logging, runtime and `moonbitlang/core/async`, and never configuration, mediator or
hosting, so an application can use sessions and sinks without the application host.

| Package | What it holds | Targets |
| --- | --- | --- |
| `moonrockz/moon-lander-logging-hosting-async` | Typed settings, `CustomSinkName`, report values, the color decision | `wasm`, `wasm-gc`, `js`, `native` |
| `moonrockz/moon-lander-logging-hosting-async/session` | Four-target bounded async `Session`, `SessionLogger`, and record-aware `Destination` ([guide](session/README.mbt.md)) | `wasm`, `wasm-gc`, `js`, `native` |
| `moonrockz/moon-lander-logging-hosting-async/runtime` | OS console streams and rolling files, re-exporting `Session` and `SessionLogger` ([guide](runtime/README.mbt.md)) | `native`, `wasm` (Moonrun), `js` (Node.js and Bun) |
| `moonrockz/moon-lander-logging-hosting-async/browser` | Opt-in browser DevTools console logger and session destination ([guide](browser/README.mbt.md)) | `js`, `wasm-gc` |
| `moonrockz/moon-lander-hosting/logging` | The opt-in host bridge that drains before the process ends ([guide](../hosting/logging/README.mbt.md)) | `native`, `js` |

The pure layouts and rolling rules are in
[`logging/formatting`](../logging/formatting/README.mbt.md) and
[`logging/rolling`](../logging/rolling/README.mbt.md). The OS `runtime` package does
not build on `wasm-gc`: an import of `runtime` there fails at build time, and it
never drops records silently. Use `session` for four-target bounded sessions over
caller-supplied outputs.

## Settings

Each value with a rule has a smart constructor and a typed `SettingsError`. Parse a
relative directory against an explicit base at your boundary first; `LogDirectory`
takes an already parsed `AbsolutePath`.

```mbt check
///|
test "settings for a console and two file formats" {
  let logs = "/var/log/acme"
    |> @lander_core.AbsolutePath::parse
    |> @sinks.LogDirectory::from_absolute
  let stem = @rolling.LogFileStem::parse("acme")
  let settings = @sinks.SessionSettings::new(
    console=@sinks.ConsoleSink::new(minimum=Debug),
    files=[
      @sinks.FileSink::new(logs, stem),
      @sinks.FileSink::new(logs, stem, format=JsonLines, retention=KeepAll),
    ],
    event_limit=@sinks.QueueEventLimit::count(4096),
  )
  inspect(
    settings.files()[1].marker_path(),
    content="/var/log/acme/acme.jsonl.lock",
  )
}
```

| Setting | Default | Rule |
| --- | --- | --- |
| `ConsoleSink` stream | `StandardError` | `StandardOutput` by explicit selection |
| `ConsoleSink` minimum, filter, color, theme, include_context | inherits session (`Information`), `Auto`, `Literate`, `false` | Typed cases; `filter` or `minimum` overrides session rules |
| `FileSink` format, policy, retention, filter, include_context | `Text`, `DailyAndSize(10 MiB)`, `KeepNewest(31)`, inherits session, `false` | Typed cases; `include_context` affects `Text` only; JSON Lines always emits context |
| `FileSink` json_properties | `OrderedArray` | `NamedObject` selects schema version 2; applies only to `JsonLines` |
| `SessionSettings` filter / filter_switch | `FilterRules::new()` (`Information`) | Inheriting sinks evaluate the live `FilterSwitch` when set |
| `QueueEventLimit` | 1024 records | 1 or more |
| `QueueByteLimit` | 8 MiB | 1 or more |
| `RecordByteLimit` | 1 MiB | 1 or more, and not more than `QueueByteLimit` |
| Drain limit | 5 seconds | A `TimeLimit` |
| File sets | | Two `FileSink` values cannot share a directory, stem and format |

The queue limits count each record that is accepted and not yet written, including
the record that the writer writes now, and the payload bytes of all its
destinations. A single large input can still need temporary memory to encode
before the session rejects it.

## Named JSON file properties

Select `json_properties=NamedObject` on a `JsonLines` sink for schema version 2.
The last occurrence wins under `properties`. `duplicateProperties` holds all
occurrences of repeated names in original per-name order, including the winner,
and is absent without repeats. Nulls, arrays and objects keep their JSON types.
Event names cannot overwrite record metadata. See the
[formatter contract](../logging/formatting/README.mbt.md#named-json-properties).

```mbt check
///|
test "select named properties for a rolling JSON file" {
  let logs = "/var/log/acme"
    |> @lander_core.AbsolutePath::parse
    |> @sinks.LogDirectory::from_absolute
  let file = @sinks.FileSink::new(
    logs,
    @rolling.LogFileStem::parse("diagnostics"),
    format=JsonLines,
    json_properties=NamedObject,
  )
  assert_true(file.json_properties() is NamedObject)
  assert_true(file.files().format() is JsonLines)
}
```

The default remains schema version 1 with an ordered array. The option does not
change readable text output, file names, ownership, rolling or retention.
Use distinct stems for simultaneous sinks with different JSON policies. A
change of policy for an existing file set can mix schema versions in that file,
so select a new stem when readers require one schema per file.

## Category routing and live switches

Attach `FilterRules` or a live `FilterSwitch` to `SessionSettings`, and override
rules on individual sinks with `filter=` or `minimum=`:

```mbt check
///|
test "route categories per sink and update via FilterSwitch" {
  let build = @logging.CategoryPrefix::parse("morphir.build")
  let switch = @logging.FilterSwitch::new(
    initial=@logging.FilterRules::from_level(Warning),
  )
  let settings = @sinks.SessionSettings::new(
    console=@sinks.ConsoleSink::new(),
    filter_switch=switch,
  )
  assert_false(settings.console_allows(Some("morphir.build"), Debug))
  switch.set(
    @logging.FilterRules::from_level(Warning).with_rule(build, AtLeast(Debug)),
  )
  assert_true(settings.console_allows(Some("morphir.build"), Debug))
}
```

Pass `include_context=true` on `ConsoleSink` or a `Text` `FileSink` to display
context properties attached with `@logging.with_property`:

```mbt check
///|
test "opt in to context rendering on console and text file sinks" {
  let console = @sinks.ConsoleSink::new(include_context=true)
  assert_true(console.include_context())
}
```

## Colors

`ColorMode::Auto` writes styles only when the runtime reports a color terminal, the
stream is not redirected, `TERM` is not `dumb`, and `NO_COLOR` is empty or not set.
`Always` forces the `Literate` theme; `Never` writes plain text.

| Runtime | What Auto knows |
| --- | --- |
| Node.js, Bun | `isTTY` and `hasColors()` of the selected stream |
| native, Moonrun | Nothing: `moonbitlang/core/async` has no public terminal check, so Auto stays plain. Use `Always` to force colors |

```mbt check
///|
test "Auto colors are off for an unknown terminal and with NO_COLOR" {
  let console = @sinks.ConsoleSink::new()
  let hints = @sinks.ColorHints::from_env(no_color=Some("1"), term=None)
  let none = @sinks.ColorHints::none()
  assert_true(console.render_theme(ColorTerminal, none) is Literate)
  assert_true(console.render_theme(Unknown, none) is Plain)
  assert_true(console.render_theme(ColorTerminal, hints) is Plain)
}
```

## Reports

`Session::status()` and `Session::close()` give an immutable `SessionReport`: the
accepted records, the drops by reason (`queue_full`, `oversized`, `closed`,
`reentrant`), and for each destination the written and undelivered counts, the
failure that stopped it and the latest retention failure. `delivery_failed()` is
true when a destination failed, a record stayed undelivered or a drain used its
full limit. A drop at admission is visible in the counts, but it is not a delivery
failure.

## Limits

- This is not an audit sink. A full queue drops the newest record, and a log call
  never waits.
- Completion means that the OS or the Node.js stream callback accepted the bytes.
  There is no `fsync`, and a crash or a forced end can lose records.
- One file set has one writer. The file `<stem>.<extension>.lock` in the log
  directory guards it, and a second writer reports `AcquireOwnership` and writes
  nothing to that set.
  - On native and Moonrun, the writer has a lock of the operating system on the file.
    The lock ends with the process, also after a crash. The file stays and is empty.
  - On Node.js and Bun, the file itself is the marker, and the close deletes it. A
    marker that a crash left stops the next session. Make sure that no writer is
    active, then delete the marker by hand.
  - Write one file set with one kind of runtime. A js session, or a session of version
    0.15 or older, reports an owner when it sees the file that a native or wasm session
    left.
- A failed write can leave a partial line at the end of a file. The writer reports
  it, stops that destination and does not write the record again.
- One session runs in one async runtime. Do not share it across threads.
