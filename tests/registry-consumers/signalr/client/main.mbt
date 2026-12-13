///|
/// Connect to a port that no program listens on: the start fails with its step.
async fn main {
  let failed = @library.connect(
    @library.HubUrl::parse("http://127.0.0.1:1/hub"),
    _ => false,
  ) catch {
    @library.ClientError::NegotiateFailed(_) => true
    error => raise error
  }
  assert_true(failed)
  println("ok")
}
