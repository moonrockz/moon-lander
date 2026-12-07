///|
/// Standalone session consumer on the event loop of core async.
async fn main {
  demo() catch {
    error => abort("logging session failed: \{error}")
  }
  println("ok")
}
