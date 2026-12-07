// The core harness: each scenario runs as an async test on the event loop of
// `moonbitlang/core/async`.

///|
async test "tasks overlap" {
  assert_eq(tasks_overlap(), tasks_overlap_expected())
}

///|
async test "a task fails" {
  assert_eq(group_end_failure(), group_end_failure_expected())
}

///|
async test "a no-wait task" {
  assert_eq(no_wait_task(), no_wait_task_expected())
}

///|
async test "an allowed failure" {
  assert_eq(allowed_failure(), allowed_failure_expected())
}

///|
async test "group cleanup with a protected step" {
  assert_eq(group_cleanup(), group_cleanup_expected())
}

///|
async test "code that does not wait" {
  assert_eq(cancel_before_first_run(), cancel_before_first_run_expected())
}

///|
async test "the result of a task that a cancellation ended" {
  assert_eq(cancelled_task_result(), cancelled_task_result_expected())
}

///|
async test "a queue gives a value to a waiting task" {
  assert_eq(queue_delivery(), queue_delivery_expected())
}

///|
async test "a cancelled waiter leaves the queue" {
  assert_eq(queue_cancelled_waiter(), queue_cancelled_waiter_expected())
}

///|
async test "a closed queue" {
  assert_eq(queue_closed(), queue_closed_expected())
}

///|
async test "time limits follow the clock of the engine" {
  assert_eq(time_limits(clock=RealHost), time_limits_expected())
}

///|
async test "the clock moves with a sleep" {
  assert_eq(clock_sleep(clock=RealHost), clock_sleep_expected())
}

///|
async test "mutex waiters in order" {
  assert_eq(mutex_order(), mutex_order_expected())
}

///|
async test "a semaphore limits the tasks" {
  assert_eq(semaphore_limit(), semaphore_limit_expected())
}

///|
async test "a condition wakes all waiters" {
  assert_eq(cond_broadcast(), cond_broadcast_expected())
}

///|
async test "a cancelled caller joins its timed step" {
  assert_eq(timeout_caller_cancelled(), timeout_caller_cancelled_expected())
}

///|
async test "a protected step ends after its limit" {
  assert_eq(timeout_protected_value(), timeout_protected_value_expected())
}

///|
async test "a zero-capacity queue hands over" {
  assert_eq(queue_rendezvous(), queue_rendezvous_expected())
}

///|
async test "try_put does not discard" {
  assert_eq(queue_try_put_full(), queue_try_put_full_expected())
}
