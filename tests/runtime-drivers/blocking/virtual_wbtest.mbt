// The virtual-time example of the runtime guide
// (docs/guides/runtime/index.md). `mise run validate:guides` compares the
// guide block with these lines.

///|
test "a long wait takes no real time" {
  let value = @driver.run_virtual(() => {
    @runtime.sleep(3_600_000)
    42
  })
  assert_eq(value, 42)
}
