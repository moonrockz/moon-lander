///|
fn main raise {
  let log = @driver.run_virtual(() => demo())
  assert_eq(log, ["a1", "b1", "a2", "b2"])
  println("ok")
}
