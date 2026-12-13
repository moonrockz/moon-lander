///|
/// A standalone kernel consumer: tasks and timers under a virtual clock, on
/// each target, without an event loop.
fn main raise {
  let s = @library.Scheduler::new()
  let log = []
  s.spawn(() => {
    s.sleep(30L)
    log.push("slow")
  })
  s.spawn(() => {
    s.sleep(10L)
    log.push("fast")
  })
  let end = s.run_virtual()
  assert_eq(log, ["fast", "slow"])
  assert_eq(end.to_millis(), 30L)
  println("ok")
}
