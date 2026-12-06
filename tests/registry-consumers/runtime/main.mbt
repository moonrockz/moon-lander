///|
/// One source on four targets: the contract needs no target condition.
async fn demo() -> Array[String] {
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
