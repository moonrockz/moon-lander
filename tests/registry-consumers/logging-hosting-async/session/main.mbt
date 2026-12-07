///|
fn fixed_clock() -> @formatting.LogTimestamp {
  @formatting.LogTimestamp::from_epoch_millis(1_700_000_000_000L) catch {
    _ => @formatting.LogTimestamp::earliest()
  }
}

///|
/// One source on four targets: a bounded logging session with a custom sink.
async fn demo() -> Unit {
  let sink_name = @sinks.CustomSinkName::parse("registry-consumer")
  let written : Array[String] = []
  let destination = @log_session.Destination::new(
    Custom(sink_name),
    record => @formatting.format_text_with(record, include_context=false),
    fn(_, text) {
      written.push(text)
      None
    },
  )
  let report = @log_session.with_outputs(
    @sinks.SessionSettings::new(),
    [destination],
    clock=fixed_clock,
    session => {
      let logger : &@logging.Logger = session.logger()
      logger.info("ready {step}", [1])
      logger.warn("done", [])
      session.close()
    },
  )
  guard report.accepted() == 2L else { abort("wrong accepted count") }
  guard !report.delivery_failed() else { abort("unexpected delivery failure") }
  guard written.length() == 2 else { abort("wrong written count") }
  guard report.destinations().length() == 1 &&
    report.destinations()[0].written() == 2L else {
    abort("wrong destination report")
  }
}
