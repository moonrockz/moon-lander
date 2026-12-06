///|
/// The wasm-gc entry runs the same counter under the virtual-time driver.
fn main raise {
  @driver.run_virtual(() => demo())
  println("ok")
}
