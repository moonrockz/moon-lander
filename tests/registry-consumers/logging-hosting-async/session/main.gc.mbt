///|
/// The wasm-gc entry runs the same session under the virtual-time driver.
fn main raise {
  @driver.run_virtual(() => demo())
  println("ok")
}
