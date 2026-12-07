// The kernel harness: each scenario runs as a sync test under the
// virtual-time driver on wasm-gc.

///|
test "tasks overlap" {
  assert_eq(
    @driver.run_virtual(() => tasks_overlap()),
    tasks_overlap_expected(),
  )
}

///|
test "a task fails" {
  assert_eq(
    @driver.run_virtual(() => group_end_failure()),
    group_end_failure_expected(),
  )
}

///|
test "a no-wait task" {
  assert_eq(@driver.run_virtual(() => no_wait_task()), no_wait_task_expected())
}

///|
test "an allowed failure" {
  assert_eq(
    @driver.run_virtual(() => allowed_failure()),
    allowed_failure_expected(),
  )
}

///|
test "group cleanup with a protected step" {
  assert_eq(
    @driver.run_virtual(() => group_cleanup()),
    group_cleanup_expected(),
  )
}

///|
test "code that does not wait" {
  assert_eq(
    @driver.run_virtual(() => cancel_before_first_run()),
    cancel_before_first_run_expected(),
  )
}

///|
test "the result of a task that a cancellation ended" {
  assert_eq(
    @driver.run_virtual(() => cancelled_task_result()),
    cancelled_task_result_expected(),
  )
}

///|
test "a queue gives a value to a waiting task" {
  assert_eq(
    @driver.run_virtual(() => queue_delivery()),
    queue_delivery_expected(),
  )
}

///|
test "a cancelled waiter leaves the queue" {
  assert_eq(
    @driver.run_virtual(() => queue_cancelled_waiter()),
    queue_cancelled_waiter_expected(),
  )
}

///|
test "a closed queue" {
  assert_eq(@driver.run_virtual(() => queue_closed()), queue_closed_expected())
}

///|
test "time limits follow the clock of the engine" {
  assert_eq(
    @driver.run_virtual(() => time_limits(clock=Virtual)),
    time_limits_expected(),
  )
}

///|
test "Clock::timed_out_in_window enforces exact virtual time and real host bounds" {
  assert_false(Virtual.timed_out_in_window(49L, 50L, 1000L))
  assert_true(Virtual.timed_out_in_window(50L, 50L, 1000L))
  assert_false(Virtual.timed_out_in_window(51L, 50L, 1000L))
  assert_false(RealHost.timed_out_in_window(48L, 50L, 1000L))
  assert_true(RealHost.timed_out_in_window(49L, 50L, 1000L))
  assert_true(RealHost.timed_out_in_window(50L, 50L, 1000L))
  assert_true(RealHost.timed_out_in_window(100L, 50L, 1000L))
  assert_true(RealHost.timed_out_in_window(999L, 50L, 1000L))
  assert_false(RealHost.timed_out_in_window(1000L, 50L, 1000L))
}

///|
test "the clock moves with a sleep" {
  assert_eq(
    @driver.run_virtual(() => clock_sleep(clock=Virtual)),
    clock_sleep_expected(),
  )
}

///|
test "mutex waiters in order" {
  assert_eq(@driver.run_virtual(() => mutex_order()), mutex_order_expected())
}

///|
test "a semaphore limits the tasks" {
  assert_eq(
    @driver.run_virtual(() => semaphore_limit()),
    semaphore_limit_expected(),
  )
}

///|
test "a condition wakes all waiters" {
  assert_eq(
    @driver.run_virtual(() => cond_broadcast()),
    cond_broadcast_expected(),
  )
}

///|
test "a cancelled caller joins its timed step" {
  assert_eq(
    @driver.run_virtual(() => timeout_caller_cancelled()),
    timeout_caller_cancelled_expected(),
  )
}

///|
test "a protected step ends after its limit" {
  assert_eq(
    @driver.run_virtual(() => timeout_protected_value()),
    timeout_protected_value_expected(),
  )
}

///|
test "a zero-capacity queue hands over" {
  assert_eq(
    @driver.run_virtual(() => queue_rendezvous()),
    queue_rendezvous_expected(),
  )
}

///|
test "try_put does not discard" {
  assert_eq(
    @driver.run_virtual(() => queue_try_put_full()),
    queue_try_put_full_expected(),
  )
}
