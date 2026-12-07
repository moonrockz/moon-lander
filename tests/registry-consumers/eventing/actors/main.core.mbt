///|
async fn main {
  demo() catch {
    error => abort("eventing actors consumer failed: \{error}")
  }
  println("ok")
}
