// The kernel harness: each scenario runs as a sync test under the
// virtual-time driver on wasm-gc.

///|
test "tasks overlap" {
  let log = @driver.run_virtual(() => tasks_overlap())
  assert_eq(log, ["a1", "b1", "a2", "b2"])
}
