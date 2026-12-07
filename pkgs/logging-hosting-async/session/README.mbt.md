# moonrockz/moon-lander-logging-hosting-async/session

Four-target bounded async logging sessions on `wasm`, `wasm-gc`, `js`, and
`native`. `with_outputs` runs one bounded queue and one writer task on
[`moonrockz/moon-lander-runtime`](../../runtime/README.mbt.md) over caller-supplied
`Destination` values.

Each `Destination` receives both the captured `@formatting.LogRecord` (with its
level, UTC timestamp, category, structured properties, context, and error text) and
its rendered `String` (used for UTF-8 queue and record byte-limit accounting).
`clock` is explicit so targets without a wall clock, such as `wasm-gc` under
virtual time or a host pump, never stamp Unix epoch zero silently.

```mbt check
///|
/// Run a session over a caller-supplied destination with an explicit clock.
async fn custom_session_demo() -> @sinks.SessionReport {
  let seen : Array[(@logging.Level, String)] = []
  let target : @sinks.SinkTarget = Custom(
    @sinks.CustomSinkName::parse("collector"),
  )
  let destination = @session.Destination::new(
    target,
    record => "\{record.timestamp()} \{record.message()}",
    fn(record, text) {
      seen.push((record.level(), text))
      None
    },
  )
  let clock = () => {
    @formatting.LogTimestamp::from_epoch_millis(1793110987024L) catch {
      _ => abort("valid time")
    }
  }
  let report = @session.with_outputs(
    @sinks.SessionSettings::new(),
    [destination],
    clock~,
    session => {
      let logger : &@logging.Logger = session.logger()
      logger.info("Loaded {Count} widgets", [4])
      session.close()
    },
  )
  ignore(seen)
  report
}

///|
test "the custom session example compiles" {
  ignore(custom_session_demo)
}
```

## Targets

- On `native`, `js`, and `wasm`, the session runs on `moonbitlang/core/async`
  through `moonrockz/moon-lander-runtime`.
- On `wasm-gc`, the session runs on the scheduler kernel of
  `moonrockz/moon-lander-runtime` under `run_virtual`, `run_blocking`, or `Pump`.
- This package does no OS console, filesystem, Node.js, or browser I/O. Use
  [`runtime`](../runtime/README.mbt.md) for OS console streams and rolling files
  (`native`, `wasm`, `js`), and [`browser`](../browser/README.mbt.md) for browser
  DevTools console output (`js`, `wasm-gc`).
