///|
/// A helper runs test zero of its own binary. RC2 writes test events to
/// stderr. Remove only its exact start and successful return at the edges.
/// A helper that exits the process directly has no return event.
pub fn application_stderr(stderr : String, file~ : String) -> String {
  let text = stderr.replace_all(old="\r\n", new="\n")
  let start =
    $|----- BEGIN MOON TEST RESULT -----
    $|{"type":"start","file":"\{file}","index":0,"typed_results":true}
    $|----- END MOON TEST RESULT -----
    $|
  let success =
    $|----- BEGIN MOON TEST RESULT -----
    $|{"type":"result","file":"\{file}","index":0,"message":"","outcome":"return"}
    $|----- END MOON TEST RESULT -----
    $|
  guard text.strip_prefix(start) is Some(body) else { return text }
  match body.strip_suffix(success) {
    Some(output) => output.to_owned()
    None => body.to_owned()
  }
}
