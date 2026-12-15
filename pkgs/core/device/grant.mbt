///|
/// A safe reason for refusing a device challenge. Never include provider input.
pub suberror GrantError {
  InvalidAddress
  InvalidCode
  InvalidClock
  InvalidInterval
  InvalidLifetime
  InvalidCredential
}

///|
/// An opaque, temporary credential. Only the host adapter needs the text.
struct Credential {
  value : String
}

///|
/// Accept a nonempty printable access token without whitespace.
pub fn Credential::parse(value : String) -> Credential raise GrantError {
  guard !value.is_empty() && value.iter().all(c => c is ('!'..<='~')) else {
    raise InvalidCredential
  }
  { value, }
}

///|
/// Expose the token only at the provider or secure storage boundary.
pub fn Credential::expose(self : Credential) -> String {
  self.value
}

///|
/// A prompt for the initiating view. The device secret stays in the grant.
pub struct Prompt {
  address : String
  user_code : String
  expires_ms : Int64
}

///|
/// One request. Return this ticket with the provider reply.
struct Poll {
  grant : Ref[Unit]
  sequence : Int64
  code : String
}

///|
/// The adapter sends this value only to its configured token endpoint.
pub fn Poll::device_code(self : Poll) -> String {
  self.code
}

///|
/// The transport maps unknown errors and failed exchanges to Refused.
pub(all) enum Reply {
  Pending
  SlowDown
  Refused
  Approved(Credential)
}

///|
/// Terminal states hold no device code.
pub(all) enum End {
  Completed
  Denied
  Expired
  Cancelled
  ClockError
}

///|
/// The host keeps one current state per attempt and serializes all updates.
pub(all) enum State {
  Active(Grant)
  Ended(End)
}

///|
/// An immutable grant. A new challenge has a distinct identity even at the same time.
struct Grant {
  key : Ref[Unit]
  hidden : String
  view : Prompt
  interval_ms : Int64
  due_ms : Int64
  last_ms : Int64
  sequence : Int64
  waiting : Bool
}

///|
/// Parse a response against an exact HTTPS address from trusted host configuration.
/// Use monotonic milliseconds for all times. The provider supplies seconds.
pub fn Grant::start(
  trusted_address~ : String,
  verification_uri~ : String,
  user_code~ : String,
  device_code~ : String,
  expires_in~ : Int32,
  interval~ : Int32 = 5,
  now_ms~ : Int64,
) -> Grant raise GrantError {
  guard trusted_address.has_prefix("https://") &&
    trusted_address.length() > 8 &&
    trusted_address == verification_uri &&
    trusted_address.iter().all(c => c is ('!'..<='~')) &&
    !trusted_address.contains("@") &&
    !trusted_address.contains("\\") &&
    trusted_address[8] is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '[') else {
    raise InvalidAddress
  }
  guard !user_code.is_empty() &&
    !device_code.is_empty() &&
    user_code != device_code &&
    user_code.iter().all(c => c is ('!'..<='~')) &&
    device_code.iter().all(c => c is ('!'..<='~')) else {
    raise InvalidCode
  }
  guard now_ms >= 0L else { raise InvalidClock }
  guard interval > 0 else { raise InvalidInterval }
  guard expires_in > 0 else { raise InvalidLifetime }
  let lifetime = expires_in.to_int64() * 1000L
  let delay = interval.to_int64() * 1000L
  guard now_ms <= 9223372036854775807L - lifetime else { raise InvalidLifetime }
  let expires_ms = now_ms + lifetime
  {
    key: Ref(()),
    hidden: device_code,
    view: { address: trusted_address, user_code, expires_ms, },
    interval_ms: delay,
    due_ms: if delay >= lifetime {
      expires_ms
    } else {
      now_ms + delay
    },
    last_ms: now_ms,
    sequence: 0L,
    waiting: false,
  }
}

///|
/// Read the user-facing challenge while this grant is active.
pub fn Grant::prompt(self : Grant) -> Prompt {
  self.view
}

///|
/// Poll from the state returned by the last operation. At most one poll is in flight.
pub fn State::poll(self : State, now_ms~ : Int64) -> (State, Poll?) {
  guard self is Active(g) else { return (self, None) }
  guard now_ms >= g.last_ms else { return (Ended(ClockError), None) }
  guard now_ms < g.view.expires_ms && g.due_ms < g.view.expires_ms else {
    return (Ended(Expired), None)
  }
  let checked = { ..g, last_ms: now_ms, }
  guard !g.waiting && now_ms >= g.due_ms else { return (Active(checked), None) }
  let sequence = g.sequence + 1L
  (
    Active({ ..checked, waiting: true, sequence, }),
    Some({ grant: g.key, sequence, code: g.hidden, }),
  )
}

///|
/// Consume a matching live reply. Stale tickets cannot affect the current attempt.
/// A successful result leaves the state once and only through this return value.
pub fn State::receive(
  self : State,
  ticket : Poll,
  reply : Reply,
  now_ms~ : Int64,
) -> (State, Credential?) {
  guard self is Active(g) &&
    g.waiting &&
    physical_equal(g.key, ticket.grant) &&
    g.sequence == ticket.sequence else {
    return (self, None)
  }
  guard now_ms >= g.last_ms else { return (Ended(ClockError), None) }
  guard now_ms < g.view.expires_ms else { return (Ended(Expired), None) }
  match reply {
    Refused => (Ended(Denied), None)
    Approved(value) => (Ended(Completed), Some(value))
    Pending | SlowDown => {
      let delay = g.interval_ms + (if reply is SlowDown { 5000L } else { 0L })
      guard delay < g.view.expires_ms - now_ms else {
        return (Ended(Expired), None)
      }
      (
        Active({
          ..g,
          waiting: false,
          last_ms: now_ms,
          interval_ms: delay,
          due_ms: now_ms + delay,
        }),
        None,
      )
    }
  }
}

///|
/// Cancel a pending or outstanding exchange. Already terminal grants stay terminal.
pub fn State::cancel(self : State) -> State {
  match self {
    Active(_) => Ended(Cancelled)
    Ended(_) => self
  }
}
