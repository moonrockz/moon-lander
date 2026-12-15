///|
pub impl @device.CredentialStore for PlatformStore with fn contains(_, key) {
  match access(Probe, key) {
    Ok(Present) => Ok(true)
    Ok(Missing) => Ok(false)
    Ok(_) => Err(Failed)
    Err(err) => Err(err)
  }
}

///|
pub impl @device.CredentialStore for PlatformStore with fn read(_, key) {
  match access(Read, key) {
    Ok(Value(token)) => Ok(Some(token))
    Ok(Missing) => Ok(None)
    Ok(_) => Err(Failed)
    Err(err) => Err(err)
  }
}

///|
pub impl @device.CredentialStore for PlatformStore with fn save(_, key, value) {
  match access(Save(value), key) {
    Ok(Changed) => Ok(())
    Ok(_) => Err(Failed)
    Err(err) => Err(err)
  }
}

///|
pub impl @device.CredentialStore for PlatformStore with fn remove(_, key) {
  match access(Remove, key) {
    Ok(Changed | Missing) => Ok(())
    Ok(_) => Err(Failed)
    Err(err) => Err(err)
  }
}

///|
priv enum Action {
  Probe
  Read
  Save(@device.Credential)
  Remove
}

///|
priv enum Response {
  Present
  Missing
  Value(@device.Credential)
  Changed
}

///|
#borrow(name, input, output)
extern "C" fn platform_call(
  action : Int32,
  name : Bytes,
  input : Bytes,
  size : Int32,
  output : FixedArray[Byte],
  capacity : Int32,
) -> Int32 = "moonlander_device_store"

///|
/// The smallest supported platform limit is 2560 bytes. The returned
/// length excludes the terminating zero. Never return a truncated value.
fn access(
  action : Action,
  key : @device.StoreKey,
) -> Result[Response, @device.StoreError] {
  let name = @utf8.encode(key.name() + "\u0000")
  let (op, input) = match action {
    Probe => (0, b"")
    Read => (1, b"")
    Save(value) => {
      guard value.expose().length() <= 2560 else { return Err(Failed) }
      (2, @utf8.encode(value.expose() + "\u0000"))
    }
    Remove => (3, b"")
  }
  let output = FixedArray::make(2560, b'\x00')
  let size = if op == 2 { input.length() - 1 } else { 0 }
  let result = platform_call(op, name, input, size, output, output.length())
  match result {
    -2 => Err(Unavailable)
    -1 => Ok(Missing)
    0 if action is Probe => Ok(Present)
    0 if action is (Save(_) | Remove) => Ok(Changed)
    n if n > 0 && n <= output.length() && action is Read => {
      let bytes = Bytes::makei(n, i => output[i])
      output.fill(b'\x00')
      let text = @utf8.decode(bytes) catch { _ => return Err(Failed) }
      let token = @device.Credential::parse(text) catch {
        _ => return Err(Failed)
      }
      Ok(Value(token))
    }
    _ => Err(Failed)
  }
}
