// The conformance scenarios of the async runtime. Each one uses only the
// contract and returns its record of events. The core engine is the
// reference: a scenario must pass on wasm, js and native before the kernel
// engine is changed to match (spec async-runtime, "The two engines give the
// same results").

///|
/// Scenario "Tasks overlap": task A yields between `a1` and `a2`, and task B
/// sleeps between `b1` and `b2`. The record is `a1`, `b1`, `a2`, `b2` on each
/// engine.
pub async fn tasks_overlap() -> Array[String] {
  let log = []
  @runtime.with_task_group(group => {
    group.spawn_bg(() => {
      log.push("a1")
      @runtime.pause()
      log.push("a2")
    })
    group.spawn_bg(() => {
      log.push("b1")
      @runtime.sleep(5)
      log.push("b2")
    })
  })
  log
}
