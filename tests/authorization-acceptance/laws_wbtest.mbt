///|
test "diamond implications have no reverse edges and cannot borrow a resource" {
  let f = reports()
  let edit = @auth.Entitlement::parse("edit")
  let export_reports = @auth.Entitlement::parse("export_reports")
  let edges = [
    (f.manage, edit),
    (edit, f.read),
    (f.manage, export_reports),
    (export_reports, f.read),
  ]
  let grants = [
    f.grant(f.north, f.manage, extent=Subtree),
    f.grant(f.south, f.read, id="b"),
  ]
  let p = @auth.Authority::Current(
    @auth.Policy::new(
      f.profile,
      f.revision,
      entitlements=[f.manage, f.read, edit, export_reports],
      implications=edges[:],
      resources=[(f.north, None), (f.atlas, Some(f.north)), (f.south, None)],
      grants=grants[:],
    ),
  )
  edges.clear()
  grants.clear()
  let access = f.access()
  assert_true(
    p.decide(access, @auth.Request::new(f.read, f.atlas), now=19L).allowed(),
  )
  for operation in [f.manage, edit, export_reports] {
    assert_false(
      p
      .decide(access, @auth.Request::new(operation, f.south), now=19L)
      .allowed(),
    )
  }
  let atlas_only = f.policy([f.grant(f.atlas, f.read, extent=Subtree)])
  for outside in [f.north, f.sibling, f.south] {
    assert_false(
      atlas_only
      .decide(access, @auth.Request::new(f.read, outside), now=19L)
      .allowed(),
    )
  }
}

///|
/// Compare the evaluator with the index order of two generated chains.
/// Each trial varies both depths, assignment positions, scope and input order.
test "seed 1097 two independent orders require one witness" {
  let f = reports()
  let mut seed = 1097
  fn draw(n : Int32) -> Int32 {
    seed = (seed * 25173 + 13849) % 65536
    seed / 16 % n
  }
  let access = f.access()
  for _ in 0..<96 {
    let n = 3 + draw(12)
    let ops : Array[@auth.Entitlement] = []
    let targets : Array[(@auth.Resource, @auth.Resource?)] = []
    let edges : Array[(@auth.Entitlement, @auth.Entitlement)] = []
    for i in 0..<n {
      let op = @auth.Entitlement::parse(i.to_string())
      let r = { ..f.atlas, id: @auth.ResourceId::parse(i.to_string()), }
      if i > 0 {
        edges.push((ops[i - 1], op))
      }
      targets.push((r, if i == 0 { None } else { Some(targets[i - 1].0) }))
      ops.push(op)
    }
    let row = draw(n)
    let col = draw(n)
    let request = @auth.Request::new(ops[row], targets[col].0)
    let mut expected : @auth.GrantId? = None
    let grants : Array[@auth.Grant] = []
    for i in 0..<4 {
      let permission = draw(n)
      let resource = draw(n)
      let subtree = draw(2) == 1
      let g = f.grant(
        targets[resource].0,
        ops[permission],
        id=i.to_string(),
        extent=if subtree { Subtree } else { Exact },
      )
      grants.push(g)
      if expected is None &&
        permission <= row &&
        (resource == col || (resource < col && subtree)) {
        expected = Some(g.id)
      }
    }
    targets.push((f.south, None))
    for _ in 0..<2 {
      let p = @auth.Authority::Current(
        @auth.Policy::new(
          f.profile,
          f.revision,
          entitlements=ops[:],
          resources=targets[:],
          implications=edges[:],
          grants=grants[:],
        ),
      )
      let decision = p.decide(access, request, now=10L)
      assert_true(decision.grant == expected)
      assert_eq(decision.allowed(), expected is Some(_))
      assert_false(
        p
        .decide(access, @auth.Request::new(ops[row], f.south), now=10L)
        .allowed(),
      )
      targets.rev_in_place()
      grants.rev_in_place()
      edges.rev_in_place()
    }
  }
}
