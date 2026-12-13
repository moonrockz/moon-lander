///|
/// One source on four targets: the contract needs no target condition.
async fn demo() -> Array[String] {
  let log = []
  @library.with_task_group(group => {
    group.spawn_bg(() => {
      log.push("a1")
      @library.pause()
      log.push("a2")
    })
    group.spawn_bg(() => {
      log.push("b1")
      @library.sleep(5)
      log.push("b2")
    })
  })
  log
}
