///|
fn secs(count : Int32) -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::seconds(count) catch {
    _ => abort("a valid count of seconds")
  }
}

///|
fn times(count : Int32) -> @policy.MessageCount {
  @policy.MessageCount::from_int(count) catch {
    _ => abort("a valid message count")
  }
}

///|
/// The first `count` delays in milliseconds.
fn first_millis(schedule : @policy.Schedule, count : Int32) -> Array[Int32] {
  schedule.delays().take(count).map(delay => delay.to_millis()).to_array()
}

///|
test "an exponential schedule doubles up to its maximum" {
  let schedule = @policy.Schedule::exponential(first=secs(1), maximum=secs(5)).up_to(
    times(5),
  )
  assert_eq(schedule.delays().to_array(), [
    secs(1),
    secs(2),
    secs(4),
    secs(5),
    secs(5),
  ])
}

///|
test "a schedule without up_to keeps repeating" {
  let schedule = @policy.Schedule::fixed_delay(secs(1))
  let delays = schedule.delays()
  for _ in 0..<1000 {
    assert_eq(delays.next(), Some(secs(1)))
  }
  assert_eq(delays.next(), Some(secs(1)))
}

///|
test "up_to limits the count, and the smaller limit stays" {
  let schedule = @policy.Schedule::fixed_delay(secs(1))
  assert_eq(schedule.up_to(times(1)).delays().to_array(), [secs(1)])
  assert_eq(schedule.up_to(times(3)).delays().count(), 3)
  assert_eq(schedule.up_to(times(3)).up_to(times(2)).delays().count(), 2)
  assert_eq(schedule.up_to(times(2)).up_to(times(3)).delays().count(), 2)
  // The original schedule does not change.
  assert_eq(schedule.delays().take(10).count(), 10)
}

///|
test "each call of delays starts again" {
  let schedule = @policy.Schedule::exponential(first=secs(1), maximum=secs(8))
  let delays = schedule.delays()
  assert_eq(delays.next(), Some(secs(1)))
  assert_eq(delays.next(), Some(secs(2)))
  assert_eq(schedule.delays().next(), Some(secs(1)))
  assert_eq(delays.next(), Some(secs(4)))
}

///|
test "the maximum is a limit on each side of a doubling" {
  let schedule = (first, maximum) => {
    @policy.Schedule::exponential(
      first=@lander_core.TimeLimit::millis(first) catch { _ => abort("valid") },
      maximum=@lander_core.TimeLimit::millis(maximum) catch {
        _ => abort("valid")
      },
    )
  }
  assert_eq(first_millis(schedule(100, 199), 3), [100, 199, 199])
  assert_eq(first_millis(schedule(100, 200), 3), [100, 200, 200])
  assert_eq(first_millis(schedule(100, 201), 3), [100, 200, 201])
  assert_eq(first_millis(schedule(100, 100), 2), [100, 100])
  // A first delay above the maximum is the maximum.
  assert_eq(first_millis(schedule(101, 100), 2), [100, 100])
  // The largest time limit has no overflow.
  let largest = 2147483647
  assert_eq(first_millis(schedule(1073741823, largest), 3), [
    1073741823, 2147483646, largest,
  ])
  assert_eq(first_millis(schedule(1073741824, largest), 2), [
    1073741824, largest,
  ])
  assert_eq(first_millis(schedule(largest, largest), 2), [largest, largest])
}

///|
test "schedules with equal rules are equal" {
  let fixed = @policy.Schedule::fixed_delay(secs(1))
  assert_eq(fixed, @policy.Schedule::fixed_delay(secs(1)))
  assert_not_eq(fixed, @policy.Schedule::fixed_delay(secs(2)))
  assert_not_eq(fixed, fixed.up_to(times(1)))
  assert_not_eq(
    fixed,
    @policy.Schedule::exponential(first=secs(1), maximum=secs(1)),
  )
}
