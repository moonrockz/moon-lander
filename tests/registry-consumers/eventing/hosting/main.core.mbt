///|
async fn main {
  demo() catch {
    error => abort("eventing hosting consumer failed: \{error}")
  }
  println("ok")
}
