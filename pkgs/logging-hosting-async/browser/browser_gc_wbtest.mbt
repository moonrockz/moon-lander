///|
test "browser_console_destination works in a session on wasm-gc" {
  @driver.run_virtual(() => case_browser_destination_in_session())
}
