///|
/// A fault of the server.
#derive(Debug)
pub suberror ServerError {
  /// The platform gave no random bytes, so the server cannot make
  /// unpredictable connection IDs and tokens.
  NoEntropy
  /// The server cannot bind the address, for example because a Moonrun policy
  /// does not permit it or because the port is in use.
  BindFailed(address~ : String, detail~ : String)
  /// The server got no new connection for a minute, because each accept failed.
  AcceptFailed(detail~ : String)
}

///|
pub extend ServerError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the fault.
pub fn ServerError::message(self : ServerError) -> String {
  match self {
    NoEntropy =>
      "The platform gave no random bytes for connection IDs and tokens."
    AcceptFailed(detail~) => "The server cannot accept connections: \{detail}"
    BindFailed(address~, detail~) =>
      "Cannot bind the address \{address}: \{detail}"
  }
}

///|
pub impl Show for ServerError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend ServerError with Show::{output, to_string}

///|
/// The source of random bytes for connection IDs and tokens (design SRV-2).
pub struct Entropy {
  priv bytes : (Int32) -> Bytes?
}

///|
/// The cryptographically secure random source of the platform.
pub fn Entropy::platform() -> Entropy {
  { bytes: count => @env.rand(count), }
}

///|
/// A source that gives `values` in turn, and then no bytes. For tests only.
pub fn Entropy::fixed(values : Array[Bytes]) -> Entropy {
  let next = Ref(0)
  {
    bytes: _ => {
      guard next.val < values.length() else { return None }
      let value = values[next.val]
      next.val += 1
      Some(value)
    },
  }
}

///|
/// The number of random bytes in a connection ID or a token: 128 bits.
let id_bytes : Int32 = 16

///|
/// A new identifier text: 16 random bytes as Base64url with no padding, as
/// ASP.NET Core writes connection IDs.
fn Entropy::identifier(self : Entropy) -> String raise ServerError {
  guard (self.bytes)(id_bytes) is Some(bytes) else { raise NoEntropy }
  @base64.encode(bytes, padding=false, url_safe=true)
}

///|
/// A new connection: an ID, and a separate token for negotiate version 1.
fn Entropy::connection(
  self : Entropy,
  version : @signalr.NegotiateVersion,
) -> @signalr.NegotiatedConnection raise ServerError {
  let id = self.identifier()
  let connection_id = @signalr.ConnectionId::parse(id) catch {
    _ => raise NoEntropy
  }
  let token : @signalr.NegotiatedToken = match version {
    Version0 => Version0
    Version1 =>
      Version1(
        @signalr.ConnectionToken::parse(self.identifier()) catch {
          _ => raise NoEntropy
        },
      )
  }
  {
    connection_id,
    token,
    transports: ReadOnlyArray::from_array([
      @signalr.AvailableTransport::websockets(),
    ]),
  }
}
