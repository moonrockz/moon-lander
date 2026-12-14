///|
test "positive pending and producer limits are independent" {
  for n in [-1, 0] {
    assert_true(
      (Ok(@workers.QueueLimits(pending=n, waiters=1)) catch { err => Err(err) })
      is Err(NonPositivePending(value)) &&
      value == n,
    )
    assert_true(
      (Ok(@workers.QueueLimits(pending=1, waiters=n)) catch { err => Err(err) })
      is Err(NonPositiveWaiters(value)) &&
      value == n,
    )
  }
  for n in [1, 2, 2147483647] {
    assert_eq(@workers.QueueLimits(pending=n, waiters=1).pending(), n)
    assert_eq(@workers.QueueLimits(pending=1, waiters=n).waiters(), n)
  }
}
