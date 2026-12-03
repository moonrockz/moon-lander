///|
fn nested_arrays(levels : Int32) -> String {
  "[".repeat(levels) + "]".repeat(levels)
}

///|
fn nested_objects(levels : Int32) -> String {
  "{\"a\":".repeat(levels - 1) + "{}" + "}".repeat(levels - 1)
}

///|
/// An Invocation whose total JSON depth from the message root is `levels`.
/// Root `{` is level 1 and `arguments` `[` is level 2.
fn invocation_with_array_depth(levels : Int32) -> String {
  let inner = nested_arrays(levels - 2)
  "{\"type\":1,\"invocationId\":\"1\",\"target\":\"t\",\"arguments\":[\{inner}]}"
}

///|
/// An Invocation whose total JSON depth from the message root is `levels`.
fn invocation_with_object_depth(levels : Int32) -> String {
  let inner = nested_objects(levels - 2)
  "{\"type\":1,\"invocationId\":\"1\",\"target\":\"t\",\"arguments\":[\{inner}]}"
}

///|
test "DepthLimit rejects non-positive values and defaults to 64 levels" {
  let zero = try {
    ignore(@signalr.DepthLimit::levels(0))
    None
  } catch {
    err => Some(err)
  }
  assert_true(zero is Some(NotPositiveDepth(levels=0)))
  let negative = try {
    ignore(@signalr.DepthLimit::levels(-1))
    None
  } catch {
    err => Some(err)
  }
  assert_true(negative is Some(NotPositiveDepth(levels=-1)))
  assert_eq(@signalr.DepthLimit::levels(1).to_levels(), 1)
  let default_depth = @signalr.DepthLimit::default_message_depth()
  assert_eq(default_depth.to_levels(), 64)
  assert_eq(default_depth.to_string(), "64 levels")
  match zero {
    Some(err) => assert_true(err.message().contains("depth limit 0"))
    None => fail("expected NotPositiveDepth")
  }
}

///|
test "HubValue::parse_json and HubMessage::parse enforce 64 vs 65 levels for arrays and objects" {
  // Value at 64 levels succeeds for arrays and objects.
  ignore(@signalr.HubValue::parse_json(nested_arrays(64)))
  ignore(@signalr.HubValue::parse_json(nested_objects(64)))
  // Value at 65 levels raises MessageTooDeep(limit=64).
  for deep in [nested_arrays(65), nested_objects(65)] {
    let err = try {
      ignore(@signalr.HubValue::parse_json(deep))
      None
    } catch {
      e => Some(e)
    }
    assert_true(err is Some(MessageTooDeep(limit=64)))
  }
  // HubMessage counted from root: 64 succeeds, 65 raises MessageTooDeep(limit=64).
  ignore(@signalr.HubMessage::parse(invocation_with_array_depth(64)))
  ignore(@signalr.HubMessage::parse(invocation_with_object_depth(64)))
  for
    deep in [invocation_with_array_depth(65), invocation_with_object_depth(65)] {
    let err = try {
      ignore(@signalr.HubMessage::parse(deep))
      None
    } catch {
      e => Some(e)
    }
    assert_true(err is Some(MessageTooDeep(limit=64)))
  }
}

///|
test "brackets and escapes inside JSON strings and wide siblings do not count as nesting" {
  let tricky = "{\"type\":1,\"target\":\"t\",\"arguments\":[\"\\\"\\\\" +
    "[".repeat(200) +
    "{".repeat(200) +
    "\\\"\"]}"
  assert_true(@signalr.HubMessage::parse(tricky) is Invocation(_))
  // 200 sibling empty arrays inside arguments: total depth is 3.
  let siblings = "[]".repeat(1) + ",[]".repeat(199)
  let wide = "{\"type\":1,\"target\":\"t\",\"arguments\":[\{siblings}]}"
  assert_true(
    @signalr.HubMessage::parse(wide, max_depth=@signalr.DepthLimit::levels(3))
    is Invocation(_),
  )
}

///|
test "handshake, negotiate and direct HubValue::from_json enforce the depth limit" {
  let deep_arr = nested_arrays(64)
  let deep_handshake = "{\"protocol\":\"json\",\"version\":1,\"extra\":\{deep_arr}}"
  let hs_req = try {
    ignore(@signalr.HandshakeRequest::parse(deep_handshake))
    None
  } catch {
    e => Some(e)
  }
  assert_true(hs_req is Some(MessageTooDeep(limit=64)))
  let hs_res = try {
    ignore(@signalr.HandshakeResponse::parse("{\"extra\":\{deep_arr}}"))
    None
  } catch {
    e => Some(e)
  }
  assert_true(hs_res is Some(MessageTooDeep(limit=64)))
  let neg_res = try {
    ignore(
      @signalr.NegotiateResponse::parse(
        "{\"connectionId\":\"c1\",\"negotiateVersion\":0,\"availableTransports\":[],\"extra\":\{deep_arr}}",
      ),
    )
    None
  } catch {
    e => Some(e)
  }
  assert_true(neg_res is Some(MessageTooDeep(limit=64)))
  // Direct HubValue::from_json on an already-parsed Json tree.
  let parsed_64 = @json.parse(nested_arrays(64))
  let parsed_65 = @json.parse(nested_arrays(65))
  ignore(@signalr.HubValue::from_json(parsed_64))
  let from_err = try {
    ignore(@signalr.HubValue::from_json(parsed_65))
    None
  } catch {
    e => Some(e)
  }
  assert_true(from_err is Some(MessageTooDeep(limit=64)))
  // Also reject an empty container at depth limit + 1.
  let empty_at_2 = @json.parse("[{}]")
  let limit_one = @signalr.DepthLimit::levels(1)
  let empty_err = try {
    ignore(@signalr.HubValue::from_json(empty_at_2, max_depth=limit_one))
    None
  } catch {
    e => Some(e)
  }
  assert_true(empty_err is Some(MessageTooDeep(limit=1)))
}

///|
test "ProtocolState closes with MessageTooDeep on deep frames for server and client" {
  let (server, _) = @signalr.ProtocolState::server().receive(
    "{\"protocol\":\"json\",\"version\":1}\u{1E}",
  )
  // 16000 nested arrays fit inside 32768 bytes and must close cleanly.
  let hostile = "{\"type\":1,\"invocationId\":\"1\",\"target\":\"t\",\"arguments\":[" +
    nested_arrays(16000) +
    "]}\u{1E}"
  assert_true(@signalr.utf8_length(hostile) <= 32768)
  let (closed, outputs) = server.receive(hostile)
  assert_true(outputs[0] is Violation(MessageTooDeep(limit=64)))
  assert_true(
    outputs is [_, Send(text), Closed] &&
    text.contains("the maximum depth of 64 levels") &&
    !text.contains("allowReconnect"),
  )
  assert_true(closed.is_closed())
  // Custom depth limit of 8: depth 8 succeeds, depth 9 closes.
  let (custom, _) = @signalr.ProtocolState::server(
    max_message_depth=@signalr.DepthLimit::levels(8),
  ).receive("{\"protocol\":\"json\",\"version\":1}\u{1E}")
  let (custom, ok_out) = custom.receive(
    invocation_with_array_depth(8) + "\u{1E}",
  )
  assert_true(ok_out is [Dispatch(_)])
  let (custom_closed, bad_out) = custom.receive(
    invocation_with_object_depth(9) + "\u{1E}",
  )
  assert_true(bad_out[0] is Violation(MessageTooDeep(limit=8)))
  assert_true(custom_closed.is_closed())
  // Client end enforces max_message_depth too.
  let (client, _) = @signalr.ProtocolState::client()
  let (client, _) = client.receive("{}\u{1E}")
  let (client_closed, client_out) = client.receive(
    invocation_with_array_depth(65) + "\u{1E}",
  )
  assert_true(client_out[0] is Violation(MessageTooDeep(limit=64)))
  assert_true(client_closed.is_closed())
}

///|
test "iterative HubValue::from_json and HubValue::to_json handle 3000 levels without stack overflow" {
  let depth = 3000
  // Build a 3000-level nested HubValue::Array and serialize it.
  let mut arr_val : @signalr.HubValue = Int(42L)
  for _ in 0..<depth {
    arr_val = @signalr.HubValue::array([arr_val])
  }
  let arr_text = arr_val.to_json_text()
  assert_eq(arr_text, "[".repeat(depth) + "42" + "]".repeat(depth))
  // Parse it back with an explicit higher depth limit.
  let parsed_arr = @signalr.HubValue::parse_json(
    arr_text,
    max_depth=@signalr.DepthLimit::levels(depth),
  )
  assert_eq(parsed_arr.to_json_text(), arr_text)
  // Build a 3000-level nested HubValue::Map and serialize it.
  let mut map_val : @signalr.HubValue = String("ok")
  for _ in 0..<depth {
    map_val = Map(@signalr.HubMap::new([("k", map_val)]))
  }
  let map_text = map_val.to_json_text()
  assert_eq(map_text, "{\"k\":".repeat(depth) + "\"ok\"" + "}".repeat(depth))
  let parsed_map = @signalr.HubValue::parse_json(
    map_text,
    max_depth=@signalr.DepthLimit::levels(depth),
  )
  assert_eq(parsed_map.to_json_text(), map_text)
}

///|
test "iterative HubValue JSON conversion preserves element and key order" {
  let text = "{\"first\":[1,{\"b\":true,\"a\":[null,\"x\",{}]},3],\"second\":[]}"
  let value = @signalr.HubValue::parse_json(text)
  assert_eq(value.to_json_text(), text)
}
