///|
/// The exact HTTPS verification address configured by the host.
struct VerificationAddress {
  value : String
}

///|
fn VerificationAddress::parse(
  trusted : String,
  actual : String,
) -> VerificationAddress raise GrantError {
  guard trusted.has_prefix("https://") &&
    trusted.length() > 8 &&
    trusted == actual &&
    trusted.iter().all(c => c is ('!'..<='~')) &&
    !trusted.contains("@") &&
    !trusted.contains("\\") &&
    trusted[8] is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '[') else {
    raise InvalidAddress
  }
  { value: trusted, }
}

///|
/// Render the verified link in the initiating view.
pub fn VerificationAddress::display(self : VerificationAddress) -> String {
  self.value
}

///|
/// The short code for the initiating view.
struct UserCode {
  value : String
}

///|
fn UserCode::parse(value : String) -> UserCode raise GrantError {
  guard !value.is_empty() && value.iter().all(c => c is ('!'..<='~')) else {
    raise InvalidCode
  }
  { value, }
}

///|
/// Render the code for the person completing approval.
pub fn UserCode::display(self : UserCode) -> String {
  self.value
}

///|
/// The secret sent to the provider when polling.
struct DeviceCode {
  value : String
}

///|
fn DeviceCode::parse(
  value : String,
  user : UserCode,
) -> DeviceCode raise GrantError {
  guard !value.is_empty() &&
    value != user.value &&
    value.iter().all(c => c is ('!'..<='~')) else {
    raise InvalidCode
  }
  { value, }
}

///|
/// Expose the device code only when encoding the token request.
pub fn DeviceCode::expose(self : DeviceCode) -> String {
  self.value
}

///|
/// A point on the host's monotonic clock.
#derive(Eq, Compare)
struct Instant {
  ms : Int64
}

///|
fn Instant::parse(ms : Int64) -> Instant raise GrantError {
  guard ms >= 0L else { raise InvalidClock }
  { ms, }
}

///|
/// Read the expiry on the same clock used to start the grant.
pub fn Instant::to_millis(self : Instant) -> Int64 {
  self.ms
}

///|
fn Instant::expiry(self : Instant, seconds : Int32) -> Instant raise GrantError {
  guard seconds > 0 else { raise InvalidLifetime }
  let lifetime = seconds.to_int64() * 1000L
  guard self.ms <= 9223372036854775807L - lifetime else {
    raise InvalidLifetime
  }
  { ms: self.ms + lifetime, }
}

///|
priv struct PollInterval {
  ms : Int64
}

///|
fn PollInterval::seconds(seconds : Int32) -> PollInterval raise GrantError {
  guard seconds > 0 else { raise InvalidInterval }
  { ms: seconds.to_int64() * 1000L, }
}

///|
/// A live interval is bounded by the provider's Int32 lifetime in seconds.
fn PollInterval::slow_down(self : PollInterval) -> PollInterval {
  { ms: self.ms + 5000L, }
}

///|
/// Cap the next poll at expiry before adding, even near the clock limit.
fn Instant::next_poll(
  self : Instant,
  interval : PollInterval,
  expiry : Instant,
) -> Instant {
  if interval.ms >= expiry.ms - self.ms {
    expiry
  } else {
    { ms: self.ms + interval.ms, }
  }
}
