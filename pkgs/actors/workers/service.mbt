///|
/// The rule of a service name that an input breaks.
#derive(Eq, Debug)
pub enum ServiceNameRule {
  /// The text is empty.
  Empty
  /// The text has more than 128 characters.
  TooLong
  /// The first character is not an ASCII letter.
  FirstNotLetter(Char)
  /// A later character is not an ASCII letter, digit, `_`, `-` or `.`.
  InvalidCharacter(Char)
}

///|
/// Errors raised when parsing a service name or building/querying a
/// `ServiceDirectory`.
#derive(Eq, Debug)
pub(all) suberror ServiceError {
  /// `input` is not a valid service name because of `rule`.
  InvalidServiceName(input~ : String, rule~ : ServiceNameRule)
  /// Two entries in a directory used the same service name.
  DuplicateService(ServiceName)
  /// No pool is registered under this service name.
  UnknownService(ServiceName)
}

///|
/// Errors raised when calling a service through `ServiceDirectory::call`.
#derive(Eq, Debug)
pub(all) suberror ServiceCallError {
  /// No pool is registered under this service name.
  UnknownService(ServiceName)
  /// The target service pool rejected or failed the call.
  Pool(WorkerPoolError)
}

///|
/// A checked service identifier: 1 to 128 ASCII characters, a letter first,
/// then letters, digits, `_`, `-` or `.`. Case sensitive.
#derive(Eq, Compare, Hash, Debug)
pub struct ServiceName {
  priv text : String
}

///|
const MAX_SERVICE_NAME_LENGTH : Int32 = 128

///|
fn is_service_ascii_letter(c : Char) -> Bool {
  (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

///|
/// Parse `text` as a `ServiceName`.
pub fn ServiceName::parse(text : String) -> ServiceName raise ServiceError {
  let chars = text.to_array()
  guard chars.length() > 0 else {
    raise InvalidServiceName(input=text, rule=Empty)
  }
  guard chars.length() <= MAX_SERVICE_NAME_LENGTH else {
    raise InvalidServiceName(input=text, rule=TooLong)
  }
  guard is_service_ascii_letter(chars[0]) else {
    raise InvalidServiceName(input=text, rule=FirstNotLetter(chars[0]))
  }
  for c in chars[1:] {
    guard is_service_ascii_letter(c) ||
      (c >= '0' && c <= '9') ||
      c is ('_' | '-' | '.') else {
      raise InvalidServiceName(input=text, rule=InvalidCharacter(c))
    }
  }
  { text, }
}

///|
/// The service name text as parsed.
pub fn ServiceName::to_string(self : ServiceName) -> String {
  self.text
}

///|
/// Immutable directory that routes calls by `ServiceName` to independent
/// `ManagedPool` instances without sharing admission limits or queues across
/// services.
pub struct ServiceDirectory[Q, R] {
  priv order : ReadOnlyArray[ServiceName]
  priv pools : Map[ServiceName, ManagedPool[Q, R]]
}

///|
/// Build an immutable `ServiceDirectory` from named pools, rejecting duplicate
/// service names.
pub fn[Q, R] ServiceDirectory::new(
  entries : ReadOnlyArray[(ServiceName, ManagedPool[Q, R])],
) -> ServiceDirectory[Q, R] raise ServiceError {
  let order : Array[ServiceName] = []
  let pools : Map[ServiceName, ManagedPool[Q, R]] = Map([])
  for entry in entries {
    let (name, pool) = entry
    guard !pools.contains(name) else { raise DuplicateService(name) }
    order.push(name)
    pools[name] = pool
  }
  { order: ReadOnlyArray::from_array(order), pools, }
}

///|
/// Registered service names in registration order.
pub fn[Q, R] ServiceDirectory::services(
  self : ServiceDirectory[Q, R],
) -> ReadOnlyArray[ServiceName] {
  self.order
}

///|
/// Look up the pool registered for `name`.
pub fn[Q, R] ServiceDirectory::lookup(
  self : ServiceDirectory[Q, R],
  name : ServiceName,
) -> ManagedPool[Q, R] raise ServiceError {
  match self.pools.get(name) {
    Some(pool) => pool
    None => raise UnknownService(name)
  }
}

///|
/// Dispatch one call to the pool registered under `name`. Fails immediately
/// with `UnknownService` when `name` is not registered.
pub async fn[Q, R] ServiceDirectory::call(
  self : ServiceDirectory[Q, R],
  name : ServiceName,
  priority : CallPriority,
  request : Q,
  admission~ : AdmissionPolicy = Reject,
  deadline? : Deadline,
  retry~ : RetryPolicy = NoRetry,
) -> R raise ServiceCallError {
  guard self.pools.get(name) is Some(pool) else { raise UnknownService(name) }
  pool.call(priority, request, admission~, deadline?, retry~) catch {
    err => raise Pool(err)
  }
}

///|
/// Shut down every registered service pool cleanly.
pub async fn[Q, R] ServiceDirectory::shutdown(
  self : ServiceDirectory[Q, R],
) -> Unit noraise {
  for name in self.order {
    if self.pools.get(name) is Some(pool) {
      pool.shutdown()
    }
  }
}
