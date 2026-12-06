///|
/// The program checks the elapsed host time itself: the line must show 20 ms
/// or more after the start, and the program must then end.
fn main {
  let start = @bench.monotonic_clock_start()
  let clock = @driver.run_blocking(() => {
    @runtime.sleep(20)
    @runtime.now()
  }) catch {
    _ => {
      println("❌ the blocking run failed")
      panic()
    }
  }
  let elapsed = @bench.monotonic_clock_end(start) / 1000.0
  guard clock >= 20L && elapsed >= 20.0 else {
    println("❌ the blocking run ended after \{elapsed} ms")
    panic()
  }
  println(
    "✅ blocking driver slept \{clock} ms on the engine clock, \{elapsed.to_int()} ms on the host",
  )
}
