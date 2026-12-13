///|
priv struct Job {
  pinned_workflow : Int32
  request : @auth.Request
}

///|
test "JOB-1 delegated rights remain distinct from authorship, observation and editing" {
  let f = reports()
  let operations : Array[@auth.Entitlement] = []
  for
    name in [
      "edit", "activate", "grant", "approve", "audit", "pause", "resume", "observe",
      "disclose",
    ] {
    operations.push(@auth.Entitlement::parse(name))
  }
  let folder = { ..f.atlas, kind: @auth.ResourceKind::parse("folder"), }
  for kind in [@auth.Kind::Agent, Service] {
    let actor = { ..f.actor, kind, }
    let caller = f.access(actor~)
    let edit = {
      ..f.grant(f.atlas, operations[0]),
      actor,
      grantor: Some(f.actor),
    }
    let observe = {
      ..f.grant(folder, operations[7], id="watch"),
      actor,
      grantor: Some(f.actor),
    }
    let author = f.grant(f.atlas, operations[1], id="author")
    let policy = @auth.Authority::Current(
      @auth.Policy::new(
        f.profile,
        f.revision,
        entitlements=operations[:],
        resources=[(f.atlas, None), (f.sibling, None), (folder, None)],
        grants=[edit, author, observe],
      ),
    )
    fn check(operation : Int32, target : @auth.Resource) -> @auth.Decision {
      policy.decide(
        caller,
        @auth.Request::new(operations[operation], target),
        now=10L,
      )
    }
    let d = check(0, f.atlas)
    assert_true(
      d.allowed() && d.actor == Some(actor) && d.grantor == Some(f.actor),
    )
    assert_true(d.grant == Some(edit.id) && d.revision == Some(f.revision))
    for i in 1..<=6 {
      assert_false(check(i, f.atlas).allowed())
    }
    assert_false(check(0, f.sibling).allowed())
    assert_true(check(7, folder).allowed())
    let mut sent = 0
    if check(8, folder).allowed() {
      sent += 1
    }
    assert_eq(sent, 0)
    assert_false(
      policy
      .decide(Missing, @auth.Request::new(operations[0], f.atlas), now=10L)
      .allowed(),
    )
  }
}

///|
async fn boundaries() -> Unit {
  let f = reports()
  let actor = { ..f.actor, kind: @auth.Kind::Agent, }
  let caller = f.access(actor~)
  let request = @auth.Request::new(f.read, f.atlas)
  let delegated = { ..f.grant(f.atlas, f.read), actor, grantor: Some(f.actor), }
  let mut current = f.policy([delegated])
  let mut effects = 0
  let raw : @mediator.Sender[Unit, @auth.Request, Unit] = @mediator.sender((
    _,
    _,
  ) => effects += 1)
  let ui = raw.use_(
    @mediator.before((_, r) => current.decide(caller, r, now=10L).require()),
  )
  let cli : @mediator_async.Sender[Unit, @auth.Request, Unit] = @mediator_async.sender((
      _,
      _,
    ) => effects += 1,
  ).use_(
    @mediator_async.before((_, r) => {
      current.decide(caller, r, now=10L).require()
    }),
  )
  ui.send((), request)
  cli.send((), request)
  assert_eq(effects, 2)
  let queue : Array[Job] = [{ pinned_workflow: 1, request, }]
  let next = @auth.Revision::parse("r2")
  current = f.policy([], revision=next)
  effects = 0
  assert_true(
    try {
      ui.send((), request)
      false
    } catch {
      @auth.Forbidden(NoCoveringGrant) => true
      _ => false
    },
  )
  assert_true(
    try {
      cli.send((), request)
      false
    } catch {
      @auth.Forbidden(NoCoveringGrant) => true
      _ => false
    },
  )
  // A new actor receives only the persisted work. It looks up current
  // authority in its handler, independently of the pinned workflow version.
  @actors.scope(scope => {
    let worker : @actors.RequestActor[Job, @auth.Decision] = scope.respond(job => {
      let d = current.decide(caller, job.request, now=10L)
      if d.allowed() {
        effects += 1
      }
      d
    })
    assert_eq(queue[0].pinned_workflow, 1)
    let refused = worker.ask(queue[0])
    assert_true(
      refused.reason == NoCoveringGrant && refused.revision == Some(next),
    )
    current = Unavailable
    let unknown = worker.ask(queue[0])
    assert_true(
      unknown.outcome() == Indeterminate &&
      unknown.reason == AuthorityUnavailable,
    )
    assert_eq(effects, 0)
    current = f.policy([delegated])
    assert_true(worker.ask(queue[0]).allowed())
    worker.close()
    worker.join()
  })
  assert_eq(effects, 1)
  raw.send((), request)
  assert_eq(effects, 2)
}
