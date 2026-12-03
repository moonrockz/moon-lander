///|
test "the page of the client guide" {
  let home = site(@server.HttpRequest::new(Get, "/?v=1"))
  assert_eq(home.status(), 200)
  assert_eq(home.header("content-type"), Some("text/html; charset=utf-8"))
  assert_eq(home.body(), @utf8.encode(page))
  assert_eq(site(@server.HttpRequest::new(Get, "/other")).status(), 404)
  assert_eq(site(@server.HttpRequest::new(Post, "/")).status(), 404)
  site_options() |> ignore
}

///|
test "the client guide admits only its own site" {
  let host = ("host", "127.0.0.1:5080")
  let of = headers => {
    same_site(@server.HttpRequest::new(Get, "/chat", headers~))
  }
  assert_true(of([host]) is Admit)
  assert_true(of([host, ("origin", "http://127.0.0.1:5080")]) is Admit)
  assert_true(of([host, ("origin", "https://other.example")]) is Deny(_))
  assert_true(of([host, ("origin", "null")]) is Deny(_))
  assert_true(of([("host", "other.example:5080")]) is Deny(_))
  assert_true(of([]) is Deny(_))
}
