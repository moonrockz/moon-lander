///|
/// A text that is not a bind address.
#derive(Eq, Debug)
pub suberror BindAddressError {
  /// The text `text` is not an IP address and a port.
  InvalidBindAddress(text~ : String)
}

///|
pub extend BindAddressError with Eq::{equal, not_equal}

///|
pub extend BindAddressError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the fault.
pub fn BindAddressError::message(self : BindAddressError) -> String {
  let InvalidBindAddress(text~) = self
  "Invalid bind address \{text.escape()}: use an IP address and a port, for example 127.0.0.1:5000"
}

///|
pub impl Show for BindAddressError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend BindAddressError with Show::{output, to_string}

///|
/// The IP address and the port that a server binds, for example
/// `127.0.0.1:5000` or `[::1]:5000`. Port 0 binds a free port.
pub struct BindAddress {
  priv addr : @socket.Addr
}

///|
/// Parse a bind address.
pub fn BindAddress::parse(text : String) -> BindAddress raise BindAddressError {
  {
    addr: @socket.Addr::parse(text) catch {
      _ => raise InvalidBindAddress(text~)
    },
  }
}

///|
pub impl Show for BindAddress with fn output(self, logger) {
  logger.write_string(self.addr.to_string())
}

///|
pub extend BindAddress with Show::{output, to_string}
