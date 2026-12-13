///|
async fn hub_boundary() -> Unit {
  let f = reports()
  let caller = f.access()
  let policy = f.policy([f.grant(f.atlas, f.read)])
  let mut now = 19L
  let mut reads = 0
  let read = @signalr.HubMethod::call(
    @signalr.MethodName::parse("read"),
    @signalr.args1(@signalr.string()),
    @signalr.string(),
  )
  let stream = @signalr.HubMethod::stream(
    @signalr.MethodName::parse("watch"),
    @signalr.args1(@signalr.string()),
    @signalr.string(),
  )
  let contract = @signalr.HubContract::new(@signalr.HubName::parse("reports"))
    .server(read)
    .server(stream)
  fn protect(project : String) -> String raise {
    let target = { ..f.atlas, id: @auth.ResourceId::parse(project), }
    let d = policy.decide(caller, @auth.Request::new(f.read, target), now~)
    guard d.allowed() else { raise @signalr.HubError("forbidden") }
    reads += 1
    "report"
  }
  let hub = @hubs.bind(contract)
    .on(read, (_, project) => protect(project), policy=identity => {
      identity.user_id() is Some(_)
    })
    .on_stream(
      stream,
      (_, project, emit) => {
        for _ in 0..<2 {
          emit(protect(project))
        }
      },
      policy=identity => identity.user_id() is Some(_),
    )
    .build()
  let connection = @signalr.ConnectionId::parse("connection")
  let identity = @signalr.Identity::user(@signalr.UserId::parse("ana"))
  let recorder = @hubs.Recorder::new()
  let context = recorder.context(connection, identity~)
  fn call(
    target : @signalr.MethodName,
    project : String,
    kind : @signalr.CallKind,
  ) -> @signalr.Call raise {
    {
      invocation_id: Some(@signalr.InvocationId::parse("1")),
      kind,
      target,
      arguments: ReadOnlyArray::from_array([String(project)]),
      stream_ids: ReadOnlyArray::from_array([]),
      headers: @signalr.Headers::empty(),
    }
  }
  let atlas = call(read.name(), "Atlas", Single)
  assert_true(
    try {
      ignore(hub.invoke(recorder.context(connection), atlas))
      false
    } catch {
      @signalr.HubError(_) => true
      err => raise err
    },
  )
  assert_true(
    try {
      ignore(hub.invoke(context, call(read.name(), "Beta", Single)))
      false
    } catch {
      @signalr.HubError("forbidden") => true
      err => raise err
    },
  )
  assert_eq(reads, 0)
  assert_true(hub.invoke(context, atlas) is Some(String("report")))
  let mut sent = 0
  for project in ["Beta", "Atlas"] {
    assert_true(
      try {
        hub.stream(context, call(stream.name(), project, Stream), _ => {
          sent += 1
          now = 20L
        })
        false
      } catch {
        @signalr.HubError("forbidden") => true
        err => raise err
      },
    )
    assert_eq(sent, if project == "Atlas" { 1 } else { 0 })
  }
  assert_eq(reads, 2)
}
