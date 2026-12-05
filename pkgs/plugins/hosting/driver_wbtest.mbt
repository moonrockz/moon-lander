///|
test "with a wake flag, the driver waits at most 50 ms, so a tick comes within 100 ms" {
  assert_eq(wake_poll, 50L)
  assert_eq(wait_time(None, true), Some(50L))
  assert_eq(wait_time(Some(60000L), true), Some(50L))
  assert_eq(wait_time(Some(51L), true), Some(50L))
  assert_eq(wait_time(Some(49L), true), Some(49L))
  assert_eq(wait_time(Some(0L), true), Some(0L))
}

///|
test "without a wake flag, the driver waits for the due time or for a change" {
  assert_eq(wait_time(None, false), None)
  assert_eq(wait_time(Some(60000L), false), Some(60000L))
  assert_eq(wait_time(Some(-5L), false), Some(-5L))
}
