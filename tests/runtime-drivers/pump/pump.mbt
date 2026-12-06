// The fixture program of the host pump. The main task sleeps 20 ms on the
// engine clock and then waits for one event from the queue. The host drives
// the run through the exports below.

///|
/// The queue that carries the event of the host.
let events : @runtime.Queue[Int32] = @runtime.Queue(kind=Unbounded)

///|
/// The pump of the run, after `start`.
let pump : Ref[@driver.Pump[Int32]?] = Ref(None)

///|
/// Start the main task: sleep 20 ms, then add 100 to the first event.
#export_name("start")
pub fn start() -> Unit {
  pump.val = Some(
    @driver.Pump::start(() => {
      @runtime.sleep(20)
      events.get() + 100
    }),
  )
}

///|
/// Run one step at `millis`. The result encodes the report: -1 run again,
/// -2 idle, and a number at or above zero is the due time of the earliest
/// timer. -3 means `start` did not run.
#export_name("step")
pub fn step(millis : Int32) -> Int32 {
  guard pump.val is Some(run) else { return -3 }
  match run.step(millis.to_int64()) {
    Ready => -1
    WaitUntil(due) => due.to_millis().to_int()
    Idle(waiting=_) => -2
  }
}

///|
/// Put one event into the queue from sync host code. The result is 1 when
/// the queue took the value.
#export_name("put_event")
pub fn put_event(value : Int32) -> Int32 {
  let taken = events.try_put(value) catch { _ => false }
  if taken {
    1
  } else {
    0
  }
}

///|
/// The result of the main task: -1 while it runs, the value after it ends,
/// -3 before `start`, -4 after a failure.
#export_name("result_code")
pub fn result_code() -> Int32 {
  guard pump.val is Some(run) else { return -3 }
  let outcome = run.result() catch { _ => return -4 }
  match outcome {
    Some(value) => value
    None => -1
  }
}
