///|
fn start(expires~ : Int32 = 60, now~ : Int64 = 0L) -> @device.State raise {
  let grant = @device.Grant::start(
    trusted_address="https://example.org/device",
    verification_uri="https://example.org/device",
    user_code="USER-CODE",
    device_code="synthetic-grant",
    expires_in=expires,
    now_ms=now,
  )
  assert_eq(grant.prompt().user_code.display(), "USER-CODE")
  Active(grant)
}

///|
test "one approval releases a credential only once on the current state" {
  let (early, none) = start().poll(now_ms=4999L)
  assert_true(none is None)
  let (in_flight, ticket) = early.poll(now_ms=5000L)
  let ticket = ticket.unwrap()
  assert_eq(ticket.device_code().expose(), "synthetic-grant")
  assert_true(in_flight.poll(now_ms=5001L).1 is None)
  let approved = @device.Reply::Approved(@device.Credential::parse("synthetic"))
  let (done, token) = in_flight.receive(ticket, approved, now_ms=5100L)
  assert_true(done is Ended(Completed))
  assert_eq(token.unwrap().expose(), "synthetic")
  assert_true(done.receive(ticket, approved, now_ms=5101L).1 is None)
}

///|
test "every millisecond offset preserves the full interval and repeated slow down" {
  for offset in 0..<1000 {
    let at = 5000L + offset.to_int64()
    let (waiting, poll) = start().poll(now_ms=5000L)
    let (pending, _) = waiting.receive(poll.unwrap(), Pending, now_ms=at)
    assert_true(pending.poll(now_ms=at + 4999L).1 is None)
    let (second, next) = pending.poll(now_ms=at + 5000L)
    let (slow, _) = second.receive(next.unwrap(), SlowDown, now_ms=at + 5000L)
    assert_true(slow.poll(now_ms=at + 14999L).1 is None)
    let (third, last) = slow.poll(now_ms=at + 15000L)
    let (slower, _) = third.receive(last.unwrap(), SlowDown, now_ms=at + 15000L)
    assert_true(slower.poll(now_ms=at + 29999L).1 is None)
    assert_true(slower.poll(now_ms=at + 30000L).1 is Some(_))
  }
}

///|
test "expired, cancelled, denied and replaced grants cannot release a late result" {
  let (old, ticket) = start().poll(now_ms=5000L)
  let (current, new_ticket) = start().poll(now_ms=5000L)
  let token = @device.Reply::Approved(@device.Credential::parse("synthetic"))
  let ticket = ticket.unwrap()
  let (same, stale) = current.receive(ticket, token, now_ms=6000L)
  assert_true(stale is None)
  assert_true(
    same.receive(new_ticket.unwrap(), token, now_ms=6100L).1 is Some(_),
  )
  assert_true(old.cancel().receive(ticket, token, now_ms=7000L).1 is None)
  assert_true(old.receive(ticket, token, now_ms=60000L).0 is Ended(Expired))
  assert_true(old.receive(ticket, token, now_ms=4999L).0 is Ended(ClockError))
  assert_true(old.receive(ticket, Refused, now_ms=5000L).0 is Ended(Denied))
  assert_true(start(expires=5).poll(now_ms=0L).0 is Ended(Expired))
  assert_true(start(expires=1).poll(now_ms=1000L).1 is None)
  assert_true(old.receive(ticket, Pending, now_ms=55000L).0 is Ended(Expired))
}

///|
test "near the clock limit polling stops at expiry without wrapping" {
  let limit = 9223372036854775807L
  let state = start(expires=10, now=limit - 10000L)
  guard state is Active(grant) else { fail("expected an active grant") }
  assert_eq(grant.prompt().expires_at.to_millis(), limit)
  let (waiting, ticket) = state.poll(now_ms=limit - 5000L)
  assert_true(
    waiting.receive(ticket.unwrap(), SlowDown, now_ms=limit - 5000L).0
    is Ended(Expired),
  )
  assert_true(
    start(expires=1, now=limit - 1000L).poll(now_ms=limit - 1000L).0
    is Ended(Expired),
  )
}

///|
fn accepts(
  address : String,
  actual~ : String,
  user~ : String = "USER-CODE",
  device~ : String = "synthetic-grant",
  interval~ : Int32 = 5,
) -> Bool {
  ignore(
    @device.Grant::start(
      trusted_address=address,
      verification_uri=actual,
      user_code=user,
      device_code=device,
      interval~,
      expires_in=60,
      now_ms=0L,
    ),
  ) catch {
    _ => return false
  }
  true
}

///|
test "refuse unexpected addresses and invalid prompt data before polling" {
  let trusted = "https://example.org/device"
  assert_true(accepts(trusted, actual=trusted))
  assert_false(accepts(trusted, actual=trusted + "/another"))
  for
    bad in [
      "https://", "https://?device", "https:///device", "http://example.org", "https://a@b",
      "https://example.org/\n",
    ] {
    assert_false(accepts(bad, actual=bad))
  }
  for code in ["", "a b", "a\nb"] {
    assert_false(accepts(trusted, actual=trusted, user=code))
    assert_false(accepts(trusted, actual=trusted, device=code))
  }
  assert_false(accepts(trusted, actual=trusted, device="USER-CODE"))
  assert_false(accepts(trusted, actual=trusted, interval=0))
}

///|
test "invalid time or credential data fails without an exchange" {
  assert_true((Some(start(now=-1L)) catch { _ => None }) is None)
  assert_true(start().poll(now_ms=-1L).0 is Ended(ClockError))
  for seconds in [-1, 0] {
    assert_true((Some(start(expires=seconds)) catch { _ => None }) is None)
  }
  assert_true(
    (Some(start(now=9223372036854775807L)) catch { _ => None }) is None,
  )
  for text in ["", " ", "x\ny"] {
    assert_true(
      (Some(@device.Credential::parse(text)) catch { _ => None }) is None,
    )
  }
}
