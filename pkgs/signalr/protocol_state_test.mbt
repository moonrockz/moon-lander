///|
let rs : String = "\u{1E}"

///|
fn open_server() -> @signalr.ProtocolState raise {
  let (state, outputs) = @signalr.ProtocolState::server().receive(
    "{\"protocol\":\"json\",\"version\":1}\{rs}",
  )
  assert_eq(outputs, [Send("{}\{rs}"), HandshakeCompleted])
  assert_true(state.is_open())
  state
}

///|
fn open_client() -> @signalr.ProtocolState raise {
  let (state, outputs) = @signalr.ProtocolState::client()
  assert_eq(outputs, [Send("{\"protocol\":\"json\",\"version\":1}\{rs}")])
  let (state, outputs) = state.receive("{}\{rs}")
  assert_eq(outputs, [HandshakeCompleted])
  state
}

///|
/// The texts of the `Send` outputs, without the record separator.
fn sent(outputs : Array[@signalr.Output]) -> Array[String] {
  outputs.filter_map(output => {
    match output {
      Send(text) => Some(text.trim_end(chars="\u{1E}").to_owned())
      _ => None
    }
  })
}

///|
fn violation(outputs : Array[@signalr.Output]) -> @signalr.ProtocolError? {
  for output in outputs {
    if output is Violation(error) {
      return Some(error)
    }
  }
  None
}

///|
fn id(text : String) -> @signalr.InvocationId {
  @signalr.InvocationId::parse(text) catch {
    _ => panic()
  }
}

///|
fn target(text : String) -> @signalr.MethodName {
  @signalr.MethodName::parse(text) catch {
    _ => panic()
  }
}

///|
test "the server accepts JSON and then hub messages in the same frame" {
  let (state, outputs) = @signalr.ProtocolState::server().receive(
    "{\"protocol\":\"json\",\"version\":1}\{rs}{\"type\":1,\"target\":\"send\",\"arguments\":[]}\{rs}",
  )
  assert_true(state.is_open())
  assert_eq(outputs.length(), 3)
  assert_true(
    outputs[2] is Dispatch({ invocation_id: None, target: name, .. }) &&
    name == target("send"),
  )
}

///|
test "the server refuses another protocol and closes" {
  let (state, outputs) = @signalr.ProtocolState::server().receive(
    "{\"protocol\":\"messagepack\",\"version\":1}\{rs}",
  )
  assert_true(state.is_closed())
  assert_eq(sent(outputs), [
    "{\"error\":\"The protocol 'messagepack' is not supported.\"}",
  ])
  assert_eq(outputs[outputs.length() - 1], Closed)
}

///|
test "a hub message before the handshake closes with no response" {
  let (state, outputs) = @signalr.ProtocolState::server().receive(
    "{\"type\":1,\"target\":\"send\",\"arguments\":[]}\{rs}",
  )
  assert_true(state.is_closed())
  assert_eq(sent(outputs), [])
  assert_true(violation(outputs) is Some(MessageBeforeHandshake))
  assert_eq(outputs[outputs.length() - 1], Closed)
}

///|
test "a client reports a refused handshake" {
  let (state, _) = @signalr.ProtocolState::client()
  let (state, outputs) = state.receive("{\"error\":\"no\"}\{rs}")
  assert_eq(outputs, [HandshakeFailed("no"), Closed])
  assert_true(state.is_closed())
}

///|
test "a non-blocking invocation gets no reply" {
  let state = open_server()
  let (state, outputs) = state.receive(
    "{\"type\":1,\"target\":\"log\",\"arguments\":[1]}\{rs}",
  )
  guard outputs is [Dispatch(call)] else { fail("expected one dispatch") }
  assert_eq(call.invocation_id, None)
  assert_eq(state.open_calls(), 0)
}

///|
test "an ID used again by the same endpoint is a protocol error" {
  let state = open_server()
  let invocation = "{\"type\":1,\"invocationId\":\"4\",\"target\":\"a\",\"arguments\":[]}\{rs}"
  let (state, first) = state.receive(invocation)
  assert_true(first is [Dispatch(_)])
  let (state, second) = state.receive(invocation)
  assert_true(violation(second) is Some(InvocationIdInUse(..)))
  assert_eq(sent(second), [
    "{\"type\":7,\"error\":\"The invocation ID '4' is already in use.\"}",
  ])
  assert_true(state.is_closed())
  // A closed connection ignores more text.
  let (_, more) = state.receive(invocation)
  assert_eq(more, [])
}

///|
test "an ID can be used again after its completion" {
  let state = open_server()
  let invocation = "{\"type\":1,\"invocationId\":\"4\",\"target\":\"a\",\"arguments\":[]}\{rs}"
  let (state, _) = state.receive(invocation)
  let (state, outputs) = state.complete(id("4"), NoResult)
  assert_eq(sent(outputs), ["{\"type\":3,\"invocationId\":\"4\"}"])
  let (_, again) = state.receive(invocation)
  assert_true(again is [Dispatch(_)])
}

///|
test "the other endpoint can use the same ID" {
  // A client that counts as the server does: both calls have the ID `s0`.
  let server = open_server()
  let (server, invoked, outputs) = server.call(Blocking, target("ask"), [])
  assert_eq(invoked.invocation_id, Some(id("s0")))
  assert_eq(sent(outputs), [
    "{\"type\":1,\"invocationId\":\"s0\",\"target\":\"ask\",\"arguments\":[]}",
  ])
  let (server, outputs) = server.receive(
    "{\"type\":1,\"invocationId\":\"s0\",\"target\":\"a\",\"arguments\":[]}\{rs}",
  )
  assert_true(outputs is [Dispatch(_)])
  let (_, outputs) = server.receive(
    "{\"type\":3,\"invocationId\":\"s0\",\"result\":true}\{rs}",
  )
  assert_eq(outputs, [Completed(id("s0"), Result(Bool(true)))])
}

///|
test "a client result does not end an upload stream with the first counter value" {
  // The stock clients give the ID `0` to their first upload stream.
  let server = open_server()
  let (server, _) = server.receive(
    "{\"type\":1,\"invocationId\":\"1\",\"target\":\"upload\",\"arguments\":[],\"streamIds\":[\"0\"]}\{rs}",
  )
  let (server, invoked, _) = server.call(Blocking, target("confirm"), [])
  guard invoked.invocation_id is Some(call) else { fail("expected an ID") }
  let (server, outputs) = server.receive(
    "{\"type\":3,\"invocationId\":\"\{call}\",\"result\":true}\{rs}",
  )
  assert_eq(outputs, [Completed(call, Result(Bool(true)))])
  assert_eq(server.open_upload_count(), 1)
  let (_, outputs) = server.receive(
    "{\"type\":2,\"invocationId\":\"0\",\"item\":7}\{rs}",
  )
  assert_eq(outputs, [UploadItem(@signalr.StreamId::parse("0"), Int(7L))])
}

///|
test "a message after the completion is a protocol error" {
  let client = open_client()
  let (client, invoked, _) = client.call(Streaming, target("counter"), [])
  guard invoked.invocation_id is Some(stream) else { fail("expected an ID") }
  let (client, outputs) = client.receive(
    "{\"type\":3,\"invocationId\":\"\{stream}\"}\{rs}",
  )
  assert_eq(outputs, [Completed(stream, NoResult)])
  let (client, outputs) = client.receive(
    "{\"type\":2,\"invocationId\":\"\{stream}\",\"item\":1}\{rs}",
  )
  assert_true(violation(outputs) is Some(UnknownInvocation(..)))
  assert_true(client.is_closed())
}

///|
test "a result after stream items is a protocol error" {
  let client = open_client()
  let (client, _, _) = client.call(Streaming, target("counter"), [])
  let (client, outputs) = client.receive(
    "{\"type\":2,\"invocationId\":\"0\",\"item\":1}\{rs}{\"type\":3,\"invocationId\":\"0\",\"result\":5}\{rs}",
  )
  assert_eq(outputs[0], ItemReceived(id("0"), Int(1L)))
  assert_true(violation(outputs) is Some(ResultAfterStreamItems(..)))
  assert_true(client.is_closed())
}

///|
test "a stream item for a single-result invocation is a protocol error" {
  let client = open_client()
  let (client, _, _) = client.call(Blocking, target("add"), [Int(1L)])
  let (_, outputs) = client.receive(
    "{\"type\":2,\"invocationId\":\"0\",\"item\":1}\{rs}",
  )
  assert_true(violation(outputs) is Some(StreamItemForInvocation(..)))
}

///|
test "a completion for an unknown ID is a protocol error" {
  let client = open_client()
  let (_, outputs) = client.receive("{\"type\":3,\"invocationId\":\"9\"}\{rs}")
  assert_true(violation(outputs) is Some(UnknownInvocation(..)))
}

///|
test "a stream of three items and a completion" {
  let server = open_server()
  let (server, outputs) = server.receive(
    "{\"type\":4,\"invocationId\":\"1\",\"target\":\"counter\",\"arguments\":[3]}\{rs}",
  )
  guard outputs is [Dispatch({ kind: Stream, invocation_id: Some(stream), .. })] else {
    fail("expected a stream dispatch")
  }
  let mut state = server
  let texts = []
  for n in 1L..<=3L {
    let (next, out) = state.send_item(stream, Int(n))
    state = next
    texts.append(sent(out))
  }
  let (state, out) = state.complete(stream, NoResult)
  texts.append(sent(out))
  assert_eq(texts, [
    "{\"type\":2,\"invocationId\":\"1\",\"item\":1}", "{\"type\":2,\"invocationId\":\"1\",\"item\":2}",
    "{\"type\":2,\"invocationId\":\"1\",\"item\":3}", "{\"type\":3,\"invocationId\":\"1\"}",
  ])
  assert_eq(state.open_calls(), 0)
  // A stream does not end with a result.
  let (server, _) = server.receive(
    "{\"type\":4,\"invocationId\":\"2\",\"target\":\"counter\",\"arguments\":[]}\{rs}",
  )
  let misuse = try {
    ignore(server.complete(id("2"), Result(Int(1L))))
    None
  } catch {
    err => Some(err)
  }
  assert_true(misuse is Some(ResultForStream(..)))
}

///|
test "a server does not get a stream invocation from a client role" {
  let client = open_client()
  let (_, outputs) = client.receive(
    "{\"type\":4,\"invocationId\":\"1\",\"target\":\"x\",\"arguments\":[]}\{rs}",
  )
  assert_true(violation(outputs) is Some(UnexpectedMessage(message_type=4)))
  let server = open_server()
  let misuse = try {
    ignore(server.call(Streaming, target("x"), []))
    None
  } catch {
    err => Some(err)
  }
  assert_true(misuse is Some(StreamFromServer))
}

///|
test "an upload of two items and the end of the stream" {
  let server = open_server()
  let (server, outputs) = server.receive(
    "{\"type\":1,\"invocationId\":\"1\",\"target\":\"upload\",\"arguments\":[],\"streamIds\":[\"u1\"]}\{rs}" +
    "{\"type\":2,\"invocationId\":\"u1\",\"item\":\"a\"}\{rs}" +
    "{\"type\":2,\"invocationId\":\"u1\",\"item\":\"b\"}\{rs}" +
    "{\"type\":3,\"invocationId\":\"u1\"}\{rs}",
  )
  let u1 = @signalr.StreamId::parse("u1")
  assert_eq(outputs.length(), 4)
  assert_true(
    outputs[0] is Dispatch({ stream_ids, .. }) && stream_ids.length() == 1,
  )
  assert_eq(outputs[1], UploadItem(u1, String("a")))
  assert_eq(outputs[2], UploadItem(u1, String("b")))
  assert_eq(outputs[3], UploadEnded(u1, None))
  // The stream ID is free again after the end of the stream.
  let (_, outputs) = server.receive(
    "{\"type\":1,\"target\":\"upload\",\"arguments\":[],\"streamIds\":[\"u1\"]}\{rs}",
  )
  assert_true(outputs is [Dispatch(_)])
}

///|
test "a stream ID used again while it is open is a protocol error" {
  let server = open_server()
  let (_, outputs) = server.receive(
    "{\"type\":1,\"invocationId\":\"1\",\"target\":\"a\",\"arguments\":[],\"streamIds\":[\"u1\"]}\{rs}" +
    "{\"type\":1,\"invocationId\":\"2\",\"target\":\"b\",\"arguments\":[],\"streamIds\":[\"u1\"]}\{rs}",
  )
  assert_true(violation(outputs) is Some(StreamIdInUse(..)))
}

///|
test "a client uploads a stream with IDs from one counter" {
  let client = open_client()
  let (client, invoked, outputs) = client.call(
    Blocking,
    target("upload"),
    [],
    uploads=2,
  )
  assert_eq(invoked.invocation_id, Some(id("0")))
  assert_eq(invoked.stream_ids.length(), 2)
  assert_eq(sent(outputs), [
    "{\"type\":1,\"invocationId\":\"0\",\"target\":\"upload\",\"arguments\":[],\"streamIds\":[\"1\",\"2\"]}",
  ])
  let first = invoked.stream_ids[0]
  let (client, outputs) = client.upload_item(first, Int(7L))
  assert_eq(sent(outputs), ["{\"type\":2,\"invocationId\":\"1\",\"item\":7}"])
  let (client, outputs) = client.end_upload(first, error="stopped")
  assert_eq(sent(outputs), [
    "{\"type\":3,\"invocationId\":\"1\",\"error\":\"stopped\"}",
  ])
  let misuse = try {
    ignore(client.upload_item(first, Null))
    None
  } catch {
    err => Some(err)
  }
  assert_true(misuse is Some(UnknownStream(..)))
}

///|
test "cancel a stream" {
  let server = open_server()
  let (server, _) = server.receive(
    "{\"type\":4,\"invocationId\":\"1\",\"target\":\"counter\",\"arguments\":[]}\{rs}",
  )
  let (server, outputs) = server.receive(
    "{\"type\":5,\"invocationId\":\"1\"}\{rs}",
  )
  assert_eq(outputs, [CancelRequested(id("1"))])
  // No more stream items after the cancel, but the Completion still goes out.
  let (server, outputs) = server.send_item(id("1"), Int(1L))
  assert_eq(outputs, [])
  let (server, outputs) = server.complete(id("1"), NoResult)
  assert_eq(sent(outputs), ["{\"type\":3,\"invocationId\":\"1\"}"])
  assert_true(server.is_open())
}

///|
test "cancel a regular invocation" {
  let server = open_server()
  let (server, _) = server.receive(
    "{\"type\":1,\"invocationId\":\"1\",\"target\":\"slow\",\"arguments\":[]}\{rs}",
  )
  let (server, outputs) = server.receive(
    "{\"type\":5,\"invocationId\":\"1\"}\{rs}",
  )
  assert_eq(outputs, [CancelRequested(id("1"))])
  let (_, outputs) = server.complete(id("1"), Error("Invocation canceled."))
  assert_eq(sent(outputs), [
    "{\"type\":3,\"invocationId\":\"1\",\"error\":\"Invocation canceled.\"}",
  ])
}

///|
test "cancel an unknown invocation is ignored" {
  let server = open_server()
  let (server, outputs) = server.receive(
    "{\"type\":5,\"invocationId\":\"77\"}\{rs}",
  )
  assert_eq(outputs, [])
  assert_true(server.is_open())
}

///|
test "a client cancels its own call and waits for the completion" {
  let client = open_client()
  let (client, invoked, _) = client.call(Streaming, target("counter"), [])
  guard invoked.invocation_id is Some(stream) else { fail("expected an ID") }
  let (client, outputs) = client.cancel(stream)
  assert_eq(sent(outputs), ["{\"type\":5,\"invocationId\":\"0\"}"])
  assert_eq(client.pending_calls(), 1)
  let (client, outputs) = client.receive(
    "{\"type\":3,\"invocationId\":\"0\"}\{rs}",
  )
  assert_eq(outputs, [Completed(stream, NoResult)])
  assert_eq(client.pending_calls(), 0)
}

///|
test "an invocation ID over the limit closes the connection" {
  let server = open_server()
  let long = "a".repeat(129)
  let (server, outputs) = server.receive(
    "{\"type\":1,\"invocationId\":\"\{long}\",\"target\":\"a\",\"arguments\":[]}\{rs}",
  )
  assert_true(violation(outputs) is Some(BadIdentifier(..)))
  assert_true(sent(outputs)[0].contains("the limit is 128"))
  assert_true(server.is_closed())
  let server = open_server()
  let ok = "a".repeat(128)
  let (_, outputs) = server.receive(
    "{\"type\":1,\"invocationId\":\"\{ok}\",\"target\":\"a\",\"arguments\":[]}\{rs}",
  )
  assert_true(outputs is [Dispatch(_)])
}

///|
test "close messages from each side" {
  let server = open_server()
  let (server, outputs) = server.close()
  assert_eq(sent(outputs), ["{\"type\":7}"])
  assert_eq(outputs[outputs.length() - 1], Closed)
  assert_true(server.is_closed())
  let client = open_client()
  let (client, outputs) = client.receive("{\"type\":7,\"error\":\"bye\"}\{rs}")
  assert_true(outputs[0] is CloseReceived({ error: Some("bye"), .. }))
  assert_true(client.is_closed())
  let misuse = try {
    ignore(client.ping())
    None
  } catch {
    err => Some(err)
  }
  assert_true(misuse is Some(NotOpen))
}
