///|
/// A caller-supplied async destination for a logging session.
///
/// The session calls `render` synchronously on the logging thread so queue and
/// record byte limits count exact UTF-8 payload bytes before admission. The one
/// writer task then calls `write` in record order with both the captured
/// `LogRecord` and its rendered `String`, and calls `close` one time at the end.
pub struct Destination {
  priv target : @sinks.SinkTarget
  priv filter : @sinks.SinkFilter
  priv render : (@formatting.LogRecord) -> String
  priv write : async (
    @formatting.LogRecord,
    String,
    (@sinks.SinkFailure) -> Unit,
  ) -> @sinks.SinkFailure?
  priv close : async () -> Array[@sinks.SinkFailure]
}

///|
/// Create a destination with a write callback that receives both the captured
/// record and its rendered text. Returning `Some(failure)` stops this
/// destination for the rest of the session; other destinations continue.
pub fn Destination::new(
  target : @sinks.SinkTarget,
  render : (@formatting.LogRecord) -> String,
  write : async (@formatting.LogRecord, String) -> @sinks.SinkFailure?,
  filter~ : @sinks.SinkFilter = Inherit,
  close~ : async () -> Array[@sinks.SinkFailure] = fn() { [] },
) -> Destination {
  {
    target,
    filter,
    render,
    write: async fn(record, text, _warn) { write(record, text) },
    close,
  }
}

///|
/// Create a destination whose write callback can also report non-stopping
/// retention failures (such as deleting an old rolled file) without halting
/// delivery for the destination.
pub fn Destination::with_warnings(
  target : @sinks.SinkTarget,
  render : (@formatting.LogRecord) -> String,
  write : async (@formatting.LogRecord, String, (@sinks.SinkFailure) -> Unit) -> @sinks.SinkFailure?,
  filter~ : @sinks.SinkFilter = Inherit,
  close~ : async () -> Array[@sinks.SinkFailure] = fn() { [] },
) -> Destination {
  { target, filter, render, write, close, }
}

///|
/// The target of this destination in reports and failure messages.
pub fn Destination::target(self : Destination) -> @sinks.SinkTarget {
  self.target
}

///|
/// The filter policy of this destination.
pub fn Destination::filter(self : Destination) -> @sinks.SinkFilter {
  self.filter
}

///|
fn sink_acceptor(
  settings : @sinks.SessionSettings,
  filter : @sinks.SinkFilter,
) -> (String?, @logging.Level) -> Bool {
  match filter {
    Rules(rules) => (category, level) => rules.allows(category, level)
    Inherit =>
      match settings.filter_switch() {
        Some(switch) => (category, level) => switch.allows(category, level)
        None => {
          let rules = settings.filter()
          (category, level) => rules.allows(category, level)
        }
      }
  }
}

///|
/// One active destination of a session, with its counts.
priv struct Sink {
  target : @sinks.SinkTarget
  accepts : (String?, @logging.Level) -> Bool
  render : (@formatting.LogRecord) -> String
  write : async (@formatting.LogRecord, String, (@sinks.SinkFailure) -> Unit) -> @sinks.SinkFailure?
  close : async () -> Array[@sinks.SinkFailure]
  mut failure : @sinks.SinkFailure?
  mut retention_failure : @sinks.SinkFailure?
  mut written : Int64
  mut undelivered : Int64
}

///|
fn Sink::from_destination(
  settings : @sinks.SessionSettings,
  destination : Destination,
) -> Sink {
  {
    target: destination.target,
    accepts: sink_acceptor(settings, destination.filter),
    render: destination.render,
    write: destination.write,
    close: destination.close,
    failure: None,
    retention_failure: None,
    written: 0L,
    undelivered: 0L,
  }
}

///|
/// Whether the destination takes events with `category` at `level`.
fn Sink::takes(self : Sink, category : String?, level : @logging.Level) -> Bool {
  self.failure is None && (self.accepts)(category, level)
}

///|
/// One accepted record: its sequence, the captured record, the payload of each
/// destination (`None` for a destination that does not take it), and its
/// encoded UTF-8 size.
priv struct Pending {
  sequence : Int64
  record : @formatting.LogRecord
  payloads : Array[String?]
  bytes : Int64
}

///|
/// The mutable state of a session. Only this package changes it. All tasks of
/// one session run in one async runtime, so the state needs no lock.
priv struct Core {
  sinks : Array[Sink]
  event_limit : Int32
  byte_limit : Int64
  record_limit : Int64
  drain_limit : Int32
  clock : () -> @formatting.LogTimestamp
  observer : ((@sinks.SinkFailure) -> Unit)?
  queue : @deque.Deque[Pending]
  wake : @lander_runtime.Cond
  progress : @lander_runtime.Cond
  mut queued_bytes : Int64
  mut accepted : Int64
  mut completed : Int64
  mut closed : Bool
  mut stopping : Bool
  mut busy : Bool
  mut writer_done : Bool
  mut drain_timed_out : Bool
  mut queue_full : Int64
  mut oversized : Int64
  mut closed_drops : Int64
  mut reentrant : Int64
  mut cursor : Int32
  mut cancel_writer : () -> Unit
  mut final_report : @sinks.SessionReport?
}

///|
fn Core::new(
  settings : @sinks.SessionSettings,
  sinks : Array[Sink],
  clock : () -> @formatting.LogTimestamp,
  observer : ((@sinks.SinkFailure) -> Unit)?,
) -> Core {
  {
    sinks,
    event_limit: settings.event_limit().to_int(),
    byte_limit: settings.byte_limit().to_int64(),
    record_limit: settings.record_limit().to_int64(),
    drain_limit: settings.drain_limit().to_millis(),
    clock,
    observer,
    queue: @deque.Deque([]),
    wake: @lander_runtime.Cond(),
    progress: @lander_runtime.Cond(),
    queued_bytes: 0L,
    accepted: 0L,
    completed: 0L,
    closed: false,
    stopping: false,
    busy: false,
    writer_done: false,
    drain_timed_out: false,
    queue_full: 0L,
    oversized: 0L,
    closed_drops: 0L,
    reentrant: 0L,
    cursor: 0,
    cancel_writer: () => (),
    final_report: None,
  }
}

///|
/// Whether an uncategorized event at `level` can enter the session.
fn Core::enabled(self : Core, level : @logging.Level) -> Bool {
  self.enabled_for(None, level)
}

///|
/// Whether an event with `category` at `level` can enter the session.
fn Core::enabled_for(
  self : Core,
  category : String?,
  level : @logging.Level,
) -> Bool {
  !self.closed && self.sinks.iter().any(sink => sink.takes(category, level))
}

///|
/// Receive one event. It never waits and never raises: it captures the record,
/// renders the payloads, and accepts the record or counts the reason it drops it.
fn Core::receive(self : Core, event : @logging.LogEvent) -> Unit {
  if self.busy {
    self.reentrant += 1L
    return
  }
  if self.closed {
    self.closed_drops += 1L
    return
  }
  self.busy = true
  defer {
    self.busy = false
  }
  let level = event.level
  let category = event.category
  let selected = self.sinks.map(sink => sink.takes(category, level))
  guard selected.iter().any(flag => flag) else { return }
  let record = @formatting.LogRecord::capture(event, (self.clock)())
  let payloads = self.sinks.mapi((index, sink) => {
    if selected[index] {
      Some((sink.render)(record))
    } else {
      None
    }
  })
  let bytes = payloads.fold(init=0L, (sum, payload) => {
    match payload {
      Some(text) => sum + @formatting.utf8_length(text)
      None => sum
    }
  })
  if bytes > self.record_limit {
    self.oversized += 1L
    return
  }
  if self.queue.length() >= self.event_limit ||
    self.queued_bytes + bytes > self.byte_limit {
    self.queue_full += 1L
    return
  }
  self.accepted += 1L
  self.queue.push_back({ sequence: self.accepted, record, payloads, bytes, })
  self.queued_bytes += bytes
  self.wake.signal()
}

///|
/// Give `failure` to the observer. A log call from the observer counts as
/// reentrant and is dropped, so a failure is never logged through the session.
fn Core::notify(self : Core, failure : @sinks.SinkFailure) -> Unit {
  guard self.observer is Some(observer) else { return }
  guard !self.busy else { return }
  self.busy = true
  defer {
    self.busy = false
  }
  observer(failure)
}

///|
/// Record a failure that does not stop the destination at `index`.
fn Core::warn(self : Core, index : Int32, failure : @sinks.SinkFailure) -> Unit {
  self.sinks[index].retention_failure = Some(failure)
  self.notify(failure)
}

///|
/// The one writer task: write the records in order until the session stops and
/// the queue is empty. A record stays in the queue, and in the queue limits,
/// until each of its destinations wrote it or failed.
async fn Core::run_writer(self : Core) -> Unit {
  // Also a cancelled writer is done, so no drain waits for it.
  defer {
    self.writer_done = true
    self.progress.broadcast()
  }
  while true {
    while self.queue.is_empty() && !self.stopping {
      self.wake.wait()
    }
    guard self.queue.front() is Some(item) else { break }
    for index, sink in self.sinks {
      // The next destination of the front record, for `abandon_queue`.
      self.cursor = index
      guard item.payloads[index] is Some(text) else { continue }
      if sink.failure is Some(_) {
        sink.undelivered += 1L
        continue
      }
      match
        (sink.write)(item.record, text, failure => self.warn(index, failure)) {
        None => sink.written += 1L
        Some(failure) => {
          sink.failure = Some(failure)
          sink.undelivered += 1L
          self.notify(failure)
        }
      }
    }
    ignore(self.queue.pop_front())
    self.cursor = 0
    self.queued_bytes -= item.bytes
    self.completed = item.sequence
    self.progress.broadcast()
  }
}

///|
/// Wait until the writer completed each record that the session accepted
/// before the call. Later records do not make the wait longer. It gives `false`
/// when the writer stopped first.
async fn Core::wait_barrier(self : Core) -> Bool {
  let barrier = self.accepted
  while self.completed < barrier &&
        !self.writer_done &&
        self.final_report is None {
    self.progress.wait()
  }
  self.completed >= barrier
}

///|
/// Count each record that is still in the queue as undelivered for each of its
/// destinations, then empty the queue. The front record counts only from the
/// destination that the stopped writer had not finished.
fn Core::abandon_queue(self : Core) -> Unit {
  let mut first = self.cursor
  while self.queue.pop_front() is Some(item) {
    for index, sink in self.sinks {
      if index >= first && item.payloads[index] is Some(_) {
        sink.undelivered += 1L
      }
    }
    first = 0
    self.queued_bytes -= item.bytes
  }
  self.cursor = 0
}

///|
/// Close the output of each destination one time.
async fn Core::close_outputs(self : Core) -> Unit {
  for index, sink in self.sinks {
    for failure in (sink.close)() {
      if failure.operation() is CloseFile && sink.failure is None {
        sink.failure = Some(failure)
        self.notify(failure)
      } else {
        self.warn(index, failure)
      }
    }
  }
}

///|
/// An immutable snapshot of the counts and failures.
fn Core::snapshot(self : Core) -> @sinks.SessionReport {
  self.snapshot_of() catch {
    error => abort("the session keeps its counts valid: \{error.message()}")
  }
}

///|
fn Core::snapshot_of(
  self : Core,
) -> @sinks.SessionReport raise @sinks.ReportError {
  let destinations = []
  for sink in self.sinks {
    destinations.push(
      @sinks.DestinationReport::new(
        sink.target,
        written=sink.written,
        undelivered=sink.undelivered,
        failure?=sink.failure,
        retention_failure?=sink.retention_failure,
      ),
    )
  }
  @sinks.SessionReport::new(
    accepted=self.accepted,
    dropped=@sinks.DropCounts::new(
      queue_full=self.queue_full,
      oversized=self.oversized,
      closed=self.closed_drops,
      reentrant=self.reentrant,
    ),
    destinations~,
    drain_timed_out=self.drain_timed_out,
    closed=self.closed,
  )
}

///|
/// The time that closing gives the cancelled writer to stop, and then the
/// outputs to close, after a drain timeout: 500 ms each, 1 second together.
let close_after_timeout : Int32 = 500

///|
/// Stop admission, drain within the drain limit, stop the writer and close the
/// outputs. Only the first call does the work; a later call waits for it and
/// gives the same report.
async fn Core::close(self : Core) -> @sinks.SessionReport {
  if self.final_report is Some(report) {
    return report
  }
  if self.closed {
    while self.final_report is None {
      self.progress.wait()
    }
    return self.final_report.unwrap()
  }
  self.closed = true
  @lander_runtime.protect_from_cancel(() => {
    let finished = @lander_runtime.with_timeout_opt(self.drain_limit, () => {
      ignore(self.wait_barrier())
      self.stopping = true
      self.wake.broadcast()
      while !self.writer_done {
        self.progress.wait()
      }
      self.close_outputs()
    })
    if finished is None {
      self.drain_timed_out = true
      (self.cancel_writer)()
      // Close the outputs only after the writer stopped using them.
      ignore(
        @lander_runtime.with_timeout_opt(close_after_timeout, () => {
          while !self.writer_done {
            self.progress.wait()
          }
        }),
      )
      self.abandon_queue()
      ignore(
        @lander_runtime.with_timeout_opt(close_after_timeout, () => {
          self.close_outputs()
        }),
      )
    }
  })
  let report = self.snapshot()
  self.final_report = Some(report)
  self.progress.broadcast()
  report
}

///|
/// A logging session: one logger, one bounded queue and one writer task.
/// Only `with_outputs` (or `runtime.with_session`) makes a session.
pub struct Session {
  priv core : Core
}

///|
/// The logger of a session. It implements the synchronous `Logger` trait: a
/// log call captures the record and never waits, raises or writes.
pub struct SessionLogger {
  priv core : Core
}

///|
/// A level is enabled while the session is open and a destination that has not
/// failed takes it. A full queue does not disable a level, so its drops are
/// counted.
pub impl @logging.Logger for SessionLogger with fn enabled(self, level) {
  self.core.enabled(level)
}

///|
/// Whether `category` and `level` are enabled by at least one active
/// destination while the session is open.
pub impl @logging.Logger for SessionLogger with fn enabled_for(
  self,
  category,
  level,
) {
  self.core.enabled_for(category, level)
}

///|
/// Capture the event and accept it, or count the reason it is dropped.
pub impl @logging.Logger for SessionLogger with fn log(self, event) {
  self.core.receive(event)
}

///|
pub extend SessionLogger with @logging.Logger::{enabled, enabled_for, log}

///|
/// The logger of the session.
pub fn Session::logger(self : Session) -> SessionLogger {
  { core: self.core, }
}

///|
/// An immutable snapshot of the counts and failures now.
pub fn Session::status(self : Session) -> @sinks.SessionReport {
  self.core.snapshot()
}

///|
/// Wait until each record accepted before the call is written or accounted for.
/// Records accepted later do not make the wait longer. It gives `true` when
/// the writer reached that point, and `false` when the session closed first.
/// The wait has no time limit of its own; use `@lander_runtime.with_timeout_opt`
/// to bound it.
pub async fn Session::drain(self : Session) -> Bool {
  self.core.wait_barrier()
}

///|
/// Close the session: stop admission, drain the accepted records within the
/// drain limit, close the destinations, and give the final report. When the
/// drain limit ends first, close stops the writer and gives it and the outputs
/// at most 1 more second, so close takes at most the drain limit plus 1 second.
/// It runs protected from cancellation. A second call gives the same report and
/// closes nothing again. After close, the logger counts each event as closed
/// and its levels are disabled.
pub async fn Session::close(self : Session) -> @sinks.SessionReport {
  self.core.close()
}

///|
/// Run `body` with a new session over caller-supplied `destinations`, then
/// close the session and wait for its writer. The session closes also when
/// `body` raises; the error then passes out after the close.
///
/// `clock` gives the UTC time and is explicit so targets without a wall clock
/// (such as `wasm-gc` under virtual time or a host pump) never stamp Unix epoch
/// zero silently.
pub async fn[X] with_outputs(
  settings : @sinks.SessionSettings,
  destinations : Array[Destination],
  body : async (Session) -> X,
  clock~ : () -> @formatting.LogTimestamp,
  observer? : (@sinks.SinkFailure) -> Unit,
) -> X {
  let sinks = destinations.map(destination => {
    Sink::from_destination(settings, destination)
  })
  let core = Core::new(settings, sinks, clock, observer)
  let session : Session = { core, }
  with_group(group => {
    let writer = group.spawn(() => core.run_writer(), allow_failure=true)
    core.cancel_writer = () => writer.cancel()
    // Close drains the writer within the drain limit. Cancellation of the body must not cancel
    // that drain, so the close runs protected.
    errdefer @lander_runtime.protect_from_cancel(() => ignore(core.close()))
    let result = body(session)
    ignore(core.close())
    result
  })
}

///|
/// Run `body` in a new task group and return its result. The task group of
/// `moonrockz/moon-lander-runtime` gives no result, so this keeps the one of `body`.
async fn[X] with_group(body : async (@lander_runtime.TaskGroup) -> X) -> X {
  let result : Ref[X?] = { val: None, }
  @lander_runtime.with_task_group(group => result.val = Some(body(group)))
  result.val.unwrap()
}
