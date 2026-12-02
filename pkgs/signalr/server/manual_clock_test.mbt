///|
/// A clock that a test moves. A sleep ends when the clock reached its time.
struct ManualClock {
  mut time : Int64
  sleepers : Array[(Int64, @async.Queue[Unit])]
}

///|
fn ManualClock::new() -> ManualClock {
  { time: 1000L, sleepers: [], }
}

///|
fn ManualClock::clock(self : ManualClock) -> @signalr.Clock {
  @signalr.Clock::new(now=() => self.time, sleep=milliseconds => {
    let wake : @async.Queue[Unit] = @async.Queue(kind=Unbounded)
    self.sleepers.push((self.time + milliseconds.to_int64(), wake))
    wake.get()
  })
}

///|
/// Move the clock by `milliseconds` in small steps, so that each timer runs at its
/// time.
async fn ManualClock::advance(self : ManualClock, milliseconds : Int64) -> Unit {
  let end = self.time + milliseconds
  while self.time < end {
    self.time = if self.time + 250L < end { self.time + 250L } else { end }
    let due = self.sleepers.filter(entry => entry.0 <= self.time)
    self.sleepers.retain(entry => entry.0 > self.time)
    for entry in due {
      ignore(entry.1.try_put(()))
    }
    // Let the woken tasks run until they sleep again.
    for _ in 0..<20 {
      @async.pause()
    }
  }
}

///|
/// Move the clock in small steps until `work` ends. The test needs no knowledge of
/// when the server starts its timers.
async fn[X] ManualClock::advance_until(
  self : ManualClock,
  work : async () -> X,
) -> X {
  let result : Ref[X?] = Ref(None)
  @async.with_task_group(group => {
    group.spawn_bg(() => result.val = Some(work()))
    while result.val is None {
      self.advance(250L)
    }
  })
  result.val.unwrap()
}
