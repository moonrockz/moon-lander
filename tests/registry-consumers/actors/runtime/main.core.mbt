///|
/// A standalone runtime consumer on the event loop of core async.
async fn main {
  demo() catch {
    error => abort("the counter failed: \{error}")
  }
  println("ok")
}
