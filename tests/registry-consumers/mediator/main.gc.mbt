///|
/// The wasm-gc entry runs the embedded composition, and then a concurrent
/// publish whose handlers wait, under the virtual-time driver of the
/// runtime module.
fn main raise {
  check_sync()
  embedded_composition()
  let log = []
  let topic = @composition.topic((_ : Unit, _ : Int32) => {
    log.push("one start")
    @runtime.sleep(10)
    log.push("one end")
  }).add((_, _) => {
    log.push("two start")
    @runtime.sleep(10)
    log.push("two end")
  })
  let end = @driver.run_virtual(() => {
    topic.publish_concurrent((), 7)
    @runtime.now()
  })
  assert_eq(log, ["one start", "two start", "one end", "two end"])
  assert_eq(end, 10L)
  println("ok")
}
