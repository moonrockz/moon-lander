///|
pub impl @device.CredentialStore for PlatformStore with fn contains(_, _) {
  Err(Unavailable)
}

///|
pub impl @device.CredentialStore for PlatformStore with fn read(_, _) {
  Err(Unavailable)
}

///|
pub impl @device.CredentialStore for PlatformStore with fn save(_, _, _) {
  Err(Unavailable)
}

///|
pub impl @device.CredentialStore for PlatformStore with fn remove(_, _) {
  Err(Unavailable)
}
