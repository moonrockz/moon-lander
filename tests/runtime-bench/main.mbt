///|
/// Local benchmark of the scheduler kernel: task switches and timers under a
/// virtual clock. Run it only through `mise run bench:runtime`. It is not a
/// test, and `mise run check`, CI and the release workflow never run it.
///
/// The program times each shape with the monotonic clock of
/// `moonbitlang/core/bench` and prints nanoseconds for each operation. Use
/// the numbers for ratios only.

///|
/// The count of task switches of the switch shape.
const SWITCHES : Int32 = 1_000_000

///|
/// The count of timers of the timer shape.
const TIMERS : Int32 = 100_000

///|
/// The count of rounds of each shape. The report gives the fastest round.
const ROUNDS : Int32 = 5

///|
/// Run `shape` `ROUNDS` times and print the fastest round in nanoseconds for
/// each of `count` operations.
fn measure(name : String, count : Int32, shape : () -> Unit) -> Unit {
  let mut best = 0.0
  for round in 0..<ROUNDS {
    let start = @bench.monotonic_clock_start()
    shape()
    let elapsed = @bench.monotonic_clock_end(start)
    if round == 0 || elapsed < best {
      best = elapsed
    }
  }
  // The clock gives microseconds.
  let nanoseconds = best * 1000.0 / count.to_double()
  println(
    "\{name}: \{nanoseconds.to_int()} ns for each operation (fastest of \{ROUNDS})",
  )
}

///|
fn switches() -> Unit {
  let s = @kernel.Scheduler::new()
  let each = SWITCHES / 2
  for _ in 0..<2 {
    s.spawn(() => {
      for _ in 0..<each {
        s.pause()
      }
    })
  }
  ignore(s.run_virtual())
}

///|
fn timers() -> Unit {
  let s = @kernel.Scheduler::new()
  s.spawn(() => {
    for _ in 0..<TIMERS {
      s.sleep(1L)
    }
  })
  ignore(s.run_virtual())
}

///|
fn main {
  measure("task switch", SWITCHES, switches)
  measure("timer", TIMERS, timers)
}
