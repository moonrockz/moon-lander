///|
test "only the next unconsumed offer of a live slot generation may dispatch" {
  let id = Slot::from_int(1)
  let credit : ReadyCredit = { slot: id, generation: 4L, order: 10L, }
  assert_true(credit.valid(id, 4L, 9L))
  assert_false(credit.valid(id, 4L, 10L))
  assert_false(credit.valid(id, 4L, 11L))
  assert_false(credit.valid(id, 5L, 9L))
  assert_false(credit.valid(Slot::from_int(0), 4L, 9L))
}

///|
test "expiry at the dispatch boundary releases the permit without starting work" {
  let gate = AdmissionGate(QueueLimits(pending=1, waiters=1))
  gate.used = 1
  let recipient : Recipient[Unit] = {
    permit: { gate, released: false, },
    deadline: Some({ at: 100L, }),
    done: @runtime.Cond(),
    result: None,
  }
  let item : WorkItem[Unit, Unit] = {
    priority: Batch,
    request: (),
    owner: None,
    reserved: true,
    submitted: 10L,
    recipients: [recipient],
    dispatched: _ => (),
    finished: false,
    started: None,
    expire_shared: None,
  }
  assert_eq(item.begin(500, now=100L), None)
  assert_eq(item.started, None)
  assert_true(recipient.result is Some(Err(Expired(Queued))))
  assert_eq(gate.pending(), 0)
}
