# Device approval

Use one state per attempt. Pass monotonic milliseconds to every operation.
Keep the latest state in the host and serialize changes to it. Give only
the prompt to the initiating view. The host owns HTTP, time limits and cancellation.

This example uses a synthetic provider reply. Poll once after the default
five-second interval. A pending result starts a new interval when it arrives.

```mbt check
///|
test "the host advances the active grant" {
  let grant = @device.Grant::start(
    trusted_address="https://example.org/device",
    verification_uri="https://example.org/device",
    user_code="EXAMPLE",
    device_code="synthetic-grant",
    expires_in=30,
    now_ms=0L,
  )
  let state = @device.State::Active(grant)
  let (waiting, ticket) = state.poll(now_ms=5000L)
  let (next, token) = waiting.receive(ticket.unwrap(), Pending, now_ms=5999L)
  assert_true(token is None)
  assert_true(next.poll(now_ms=10998L).1 is None)
  assert_true(next.poll(now_ms=10999L).1 is Some(_))
}
```

An approved result supplies a temporary credential. Keep it out of logs
and verify the provider subject before saving a link. Cancellation stops
the attempt. The host must also cancel any pending HTTP request.
