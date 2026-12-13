///|
// Public verifier and S256 challenge from RFC 7636, Appendix B.
fn example() -> Transaction {
  {
    issuer: "http://127.0.0.1:8080",
    state: "example-state",
    nonce: "example-nonce",
    verifier: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk",
  }
}

///|
test "the client sends the S256 challenge and reserves the verifier for exchange" {
  let tx = example()
  let url = tx.authorize()
  assert_true(
    url.contains("code_challenge=E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"),
  )
  assert_true(url.contains("code_challenge_method=S256"))
  assert_false(url.contains(tx.verifier))
  guard tx.redeem(tx.issuer + "/callback?state=example-state&code=test-code")
    is Some(form) else {
    fail("valid callback rejected")
  }
  assert_true(form.contains("code_verifier=" + tx.verifier))
}

///|
test "only the registered callback with one state and one code can start exchange" {
  let tx = example()
  for
    callback in [
      "http://127.0.0.1:8081/callback?state=example-state&code=a",
      tx.issuer + "/callback/other?state=example-state&code=a",
      tx.issuer + "/callback?state=example-state&code=",
      tx.issuer + "/callback?state=example-state&code=a&code=b",
      tx.issuer + "/callback?state=other&state=example-state&code=a",
      tx.issuer + "/callback?state=example-state&error=denied",
      tx.issuer + "/callback?state=example-state&code=a&error=denied",
      tx.issuer + "/callback?state=example-state-other&code=a",
      tx.issuer + "/callback?code=a",
    ] {
    assert_true(tx.redeem(callback) is None)
  }
}
