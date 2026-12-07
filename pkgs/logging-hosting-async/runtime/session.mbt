///|
pub using @session {type Session, type SessionLogger}

///|
/// The text of an adapter error. A cancellation passes out instead, so a
/// cancelled writer stops at once and never reports a healthy destination as
/// failed.
fn failure_text(error : Error) -> String raise {
  if @async.is_being_cancelled() {
    raise error
  }
  error_text(error)
}

///|
/// The text of an error from an adapter.
fn error_text(error : Error) -> String {
  let text = error.to_string()
  if text.is_empty() {
    "unknown error"
  } else {
    text
  }
}

///|
/// Run `body` with a new session, then close the session and wait for its
/// writer. The session closes also when `body` raises; the error then passes
/// out after the close. `observer` gets each sink failure outside the logging
/// pipeline; a log call from it is dropped and counted as reentrant.
///
/// `clock` gives the UTC time. The session reads it once for each accepted
/// event, and the file writer reads it to select the rolling period. The
/// default reads `@async.now()`; a test can give a fixed or stepped clock.
pub async fn[X] with_session(
  settings : @sinks.SessionSettings,
  body : async (Session) -> X,
  observer? : (@sinks.SinkFailure) -> Unit,
  clock~ : () -> @formatting.LogTimestamp = system_clock,
) -> X {
  @session.with_outputs(
    settings,
    production_destinations(settings, clock),
    body,
    clock~,
    observer?,
  )
}

///|
/// The UTC time now, from `@async.now()`. A time outside the supported range
/// gives the nearest limit.
fn system_clock() -> @formatting.LogTimestamp {
  let millis = @async.now()
  @formatting.LogTimestamp::from_epoch_millis(millis) catch {
    TimestampOutOfRange(..) =>
      if millis < 0L {
        @formatting.LogTimestamp::earliest()
      } else {
        @formatting.LogTimestamp::latest()
      }
  }
}

///|
/// Write one line to the console stream directly, outside every session. Use
/// it for a final report of sink failures, which must not go through the failed
/// logger. It gives the error text when the write fails.
pub async fn write_diagnostic(
  text : String,
  stream~ : @sinks.ConsoleStream = StandardError,
) -> String? {
  write_console(stream, text + "\n")
}

///|
/// A directory entry from an adapter. The size is parsed once here; an entry
/// with a size that is not valid is not regular, so the plan never appends to
/// it and retention never deletes it.
fn listed_file(
  name : String,
  size : Int64,
  regular : Bool,
) -> @rolling.ListedFile {
  match (Some(@rolling.ByteCount::of(size)) catch { _ => None }) {
    Some(count) => { name, size: count, regular, }
    None => { name, size: @rolling.ByteCount::zero(), regular: false, }
  }
}
