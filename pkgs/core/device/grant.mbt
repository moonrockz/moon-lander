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
  address : VerificationAddress
  user_code : UserCode
  expires_at : Instant
}

///|
/// One request. Return this ticket with the provider reply.
struct Poll {
  grant : Ref[Unit]
  sequence : Int64
  code : DeviceCode
}

///|
/// The adapter sends this value only to its configured token endpoint.
pub fn Poll::device_code(self : Poll) -> DeviceCode {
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
  hidden : DeviceCode
  view : Prompt
  interval : PollInterval
  due : Instant
  last : Instant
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
  let address = VerificationAddress::parse(trusted_address, verification_uri)
  let user = UserCode::parse(user_code)
  let hidden = DeviceCode::parse(device_code, user)
  let now = Instant::parse(now_ms)
  let interval = PollInterval::seconds(interval)
  let expires_at = now.expiry(expires_in)
  {
    key: Ref(()),
    hidden,
    view: { address, user_code: user, expires_at, },
    interval,
    due: now.next_poll(interval, expires_at),
    last: now,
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
  let now = Instant::parse(now_ms) catch {
    _ => return (Ended(ClockError), None)
  }
  guard now >= g.last else { return (Ended(ClockError), None) }
  guard now < g.view.expires_at && g.due < g.view.expires_at else {
    return (Ended(Expired), None)
  }
  let checked = { ..g, last: now, }
  guard !g.waiting && now >= g.due else { return (Active(checked), None) }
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
  let now = Instant::parse(now_ms) catch {
    _ => return (Ended(ClockError), None)
  }
  guard now >= g.last else { return (Ended(ClockError), None) }
  guard now < g.view.expires_at else { return (Ended(Expired), None) }
  match reply {
    Refused => (Ended(Denied), None)
    Approved(value) => (Ended(Completed), Some(value))
    Pending | SlowDown => {
      let interval = if reply is SlowDown {
        g.interval.slow_down()
      } else {
        g.interval
      }
      let due = now.next_poll(interval, g.view.expires_at)
      guard due < g.view.expires_at else { return (Ended(Expired), None) }
      (Active({ ..g, waiting: false, last: now, interval, due, }), None)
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
