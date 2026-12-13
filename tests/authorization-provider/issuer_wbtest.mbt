///|
// Isolated issuer. No account, production credentials or external requests.
// The transport calls a local endpoint in process on every backend.
#derive(Eq)
priv enum Fault {
  Healthy
  State
  Signature
  Issuer
  Audience
  Nonce
  Expiry
  WrongApi
  Offline
  NoClock
  NoEntropy
  KeysUnavailable
  Rotated
}

///|
priv suberror FlowError {
  Refused
  Unavailable
}

///|
priv struct AuthorizationCode {
  id : String
  challenge : String
  nonce : String
}

///|
priv struct Tokens {
  identity : String
  access : String
}

///|
priv enum Request {
  Authorize(String, String, String)
  Exchange(String, String)
  Keys
}

///|
priv enum Response {
  Callback(String, String)
  Issued(Tokens)
  PublicKey(@ed25519.PublicKey)
}

///|
priv struct Host {
  random : () -> String raise FlowError
  http : (Request) -> Response raise FlowError
  clock : () -> Int64 raise FlowError
}

///|
fn encode(bytes : Bytes) -> String {
  @base64.encode(bytes[:], kind=Url, padding=false)
}

///|
fn digest(text : String) -> Bytes {
  @sha2.hash(@utf8.encode(text)[:])
}

///|
fn issuer_host(fault : Fault, seed : Bytes) -> Host raise {
  let key = @ed25519.PrivateKey::new(digest(encode(seed) + "/issuer")[:])
  let other = @ed25519.PrivateKey::new(digest(encode(seed) + "/rotation")[:])
  let mut pending : AuthorizationCode? = None
  let client_seed = digest(encode(seed) + "/client")
  let mut sequence = 0
  let random = () => {
    if fault == NoEntropy {
      raise Unavailable
    }
    sequence += 1
    encode(digest(encode(client_seed) + "/transaction/" + sequence.to_string()))
  }
  let clock = () => {
    if fault == NoClock {
      raise Unavailable
    }
    1700000000L
  }
  let http = request => {
    if fault == Offline {
      raise Unavailable
    }
    match request {
      Authorize(state, nonce, challenge) => {
        let id = random()
        pending = Some({ id, nonce, challenge, })
        Callback(if fault == State { "" } else { state }, id)
      }
      Exchange(code, verifier) => {
        guard pending is Some(issued) else { raise Refused }
        pending = None
        guard issued.id == code && issued.challenge == encode(digest(verifier)) else {
          raise Refused
        }
        let claims : Map[String, Json] = {
          "iss": if fault == Issuer {
            "https://other.invalid"
          } else {
            "https://issuer.invalid"
          },
          "sub": "ana",
          "aud": if fault == Audience {
            "other"
          } else {
            "client"
          },
          "nonce": if fault == Nonce {
            "other"
          } else {
            issued.nonce
          },
          "iat": 1699999900,
          "exp": if fault == Expiry {
            1700000000
          } else {
            1700000300
          },
        }
        let identity = @jwt.sign(
          claims,
          EdDSA,
          if fault == Signature {
            other
          } else {
            key
          },
        )
        let access = @jwt.sign(
          {
            "iss": if fault == Issuer {
              "https://other.invalid"
            } else {
              "https://issuer.invalid"
            },
            "sub": "ana",
            "aud": if fault == WrongApi {
              "other"
            } else {
              "reports"
            },
            "iat": 1699999900,
            "exp": if fault == Expiry {
              1700000000
            } else {
              1700000300
            },
            "scope": "reports",
            "roles": ["reader"],
          },
          EdDSA,
          if fault == Signature {
            other
          } else {
            key
          },
          typ=Some("at+jwt"),
        )
        Issued({ identity, access, })
      }
      Keys => {
        if fault == KeysUnavailable {
          raise Unavailable
        }
        PublicKey(key.public())
      }
    }
  }
  { random, clock, http, }
}

///|
fn exchange(host : Host) -> (Tokens, String) raise FlowError {
  let state = (host.random)()
  let nonce = (host.random)()
  let verifier = (host.random)()
  let challenge = encode(digest(verifier))
  guard (host.http)(Authorize(state, nonce, challenge))
    is Callback(returned, code) &&
    returned == state else {
    raise Refused
  }
  guard (host.http)(Exchange(code, verifier)) is Issued(tokens) else {
    raise Refused
  }
  (tokens, nonce)
}

///|
fn verify_token(
  host : Host,
  raw : String,
  purpose : String,
  audience : String,
) -> Map[String, Json] raise FlowError {
  let now = (host.clock)()
  guard (host.http)(Keys) is PublicKey(key) else { raise Unavailable }
  @jwt.verify(
    raw[:],
    EdDSA,
    key,
    now=At(now),
    policy=@jwt.Policy::new(
      typ=purpose,
      issuer="https://issuer.invalid",
      audience=[audience],
      required=["sub", "exp", "iat"],
    ),
  ) catch {
    _ => raise Refused
  }
}

///|
fn login(host : Host) -> (String, Tokens) raise FlowError {
  let (tokens, nonce) = exchange(host)
  let claims = verify_token(host, tokens.identity, "JWT", "client")
  guard claims.get("nonce") == Some(Json::string(nonce)) &&
    claims.get("sub") is Some(String(subject)) else {
    raise Refused
  }
  (subject, tokens)
}

///|
// Ordinary unit runs use a public test vector. The qualification task supplies
// fresh platform entropy for each target, including Moonrun's wasm-gc host.
fn fixture_seed() -> Bytes raise {
  match @env.get_env_var("LANDER_TEST_ISSUER_ENTROPY") {
    Some(input) => {
      guard input.length() >= 64 else { fail("short test entropy") }
      digest(input)
    }
    None => digest("public synthetic issuer vector")
  }
}

///|
test "sign-in checks the state, nonce, issuer, audience, signature and expiry" {
  let seed = fixture_seed()
  for fault in [State, Nonce, Issuer, Audience, Signature, Expiry] {
    let host = issuer_host(fault, seed)
    let refused = try {
      ignore(login(host))
      false
    } catch {
      Refused => true
      Unavailable => false
    }
    assert_true(refused)
  }
}

///|
test "unavailable host inputs and unavailable keys stop the exchange" {
  for fault in [NoEntropy, NoClock, Offline, KeysUnavailable] {
    let host = issuer_host(fault, fixture_seed())
    let missing = try {
      ignore(login(host))
      false
    } catch {
      Unavailable => true
      Refused => false
    }
    assert_true(missing)
  }
}

///|
test "a signed ID token cannot authorize a Reports API call" {
  let host = issuer_host(Healthy, fixture_seed())
  let (name, tokens) = login(host)
  assert_eq(name, "ana")
  let other = issuer_host(WrongApi, fixture_seed())
  let (_, wrong) = login(other)
  assert_true(
    try {
      ignore(verify_token(other, wrong.access, "at+jwt", "reports"))
      false
    } catch {
      Refused => true
      Unavailable => false
    },
  )
  assert_true(
    try {
      ignore(verify_token(host, tokens.identity, "at+jwt", "reports"))
      false
    } catch {
      Refused => true
      Unavailable => false
    },
  )
  ignore(verify_token(host, tokens.access, "at+jwt", "reports"))
}

///|
test "a new issuer key verifies new tokens and rejects old tokens" {
  let seed = fixture_seed()
  let old = issuer_host(Healthy, seed)
  let fresh = issuer_host(Rotated, digest(encode(seed) + "/next"))
  let (_, before) = login(old)
  let (_, after) = login(fresh)
  assert_true(
    try {
      ignore(verify_token(fresh, before.access, "at+jwt", "reports"))
      false
    } catch {
      Refused => true
      Unavailable => false
    },
  )
  ignore(verify_token(fresh, after.access, "at+jwt", "reports"))
}
