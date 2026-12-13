///|
/// A standalone driver consumer: a long wait takes no real time under the
/// virtual-time driver.
fn main raise {
  let end = @library.run_virtual(() => {
    @runtime.sleep(3_600_000)
    @runtime.now()
  })
  assert_eq(end, 3_600_000L)
  println("ok")
}
