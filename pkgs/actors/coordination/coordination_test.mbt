///|
test "BranchId::parse checks empty, length limit and control characters" {
  let ok_one = @coordination.BranchId::parse("a")
  assert_eq(ok_one.to_string(), "a")
  let ok_max = @coordination.BranchId::parse("x".repeat(128))
  assert_eq(ok_max.to_string().length(), 128)
  let ok_urn = @coordination.BranchId::parse("urn:mc:ws:alpha-1/main")
  assert_eq(ok_urn.to_string(), "urn:mc:ws:alpha-1/main")

  assert_true(
    (Ok(@coordination.BranchId::parse("")) catch { err => Err(err) })
    is Err(@coordination.InvalidBranchId(input="", rule=Empty)),
  )
  let too_long = "x".repeat(129)
  assert_true(
    (Ok(@coordination.BranchId::parse(too_long)) catch { err => Err(err) })
    is Err(@coordination.InvalidBranchId(input~, rule=TooLong)) &&
    input == too_long,
  )
  assert_true(
    (Ok(@coordination.BranchId::parse("bad\nname")) catch { err => Err(err) })
    is Err(
      @coordination.InvalidBranchId(
        input="bad\nname",
        rule=ControlCharacter('\n'),
      ),
    ),
  )
  assert_true(
    (Ok(@coordination.BranchId::parse("bad\u{7f}name")) catch {
      err => Err(err)
    })
    is Err(
      @coordination.InvalidBranchId(
        input="bad\u{7f}name",
        rule=ControlCharacter('\u{7f}'),
      ),
    ),
  )
}

///|
test "FanOutLimit and QuorumCount check positive boundaries" {
  assert_eq(@coordination.FanOutLimit::from_int(1).to_int(), 1)
  assert_eq(
    Ok(@coordination.FanOutLimit::from_int(0)) catch {
      err => Err(err)
    },
    Err(@coordination.NonPositiveFanOutLimit(0)),
  )
  assert_eq(
    Ok(@coordination.FanOutLimit::from_int(-3)) catch {
      err => Err(err)
    },
    Err(@coordination.NonPositiveFanOutLimit(-3)),
  )

  assert_eq(@coordination.QuorumCount::from_int(1).to_int(), 1)
  assert_eq(
    Ok(@coordination.QuorumCount::from_int(0)) catch {
      err => Err(err)
    },
    Err(@coordination.NonPositiveQuorum(0)),
  )
  assert_eq(
    Ok(@coordination.QuorumCount::from_int(-1)) catch {
      err => Err(err)
    },
    Err(@coordination.NonPositiveQuorum(-1)),
  )
}

///|
fn sample_ids(
  names : Array[String],
) -> ReadOnlyArray[@coordination.BranchId] raise {
  let out : Array[@coordination.BranchId] = []
  for name in names {
    out.push(@coordination.BranchId::parse(name))
  }
  ReadOnlyArray::from_array(out)
}

///|
test "GatherState::new rejects empty branches, duplicates, and oversized quorum" {
  let limit = @coordination.FanOutLimit::from_int(2)
  let empty : ReadOnlyArray[@coordination.BranchId] = ReadOnlyArray::from_array([],
  )
  let empty_res : Result[
    @coordination.GatherState[Int32, String],
    @coordination.CoordinationError,
  ] = Ok(@coordination.GatherState::new(empty, policy=All, limit~)) catch {
    err => Err(err)
  }
  assert_true(empty_res is Err(EmptyBranches))

  let dup = sample_ids(["alpha", "beta", "alpha"])
  let dup_res : Result[
    @coordination.GatherState[Int32, String],
    @coordination.CoordinationError,
  ] = Ok(@coordination.GatherState::new(dup, policy=All, limit~)) catch {
    err => Err(err)
  }
  assert_true(dup_res is Err(DuplicateBranch(id)) && id.to_string() == "alpha")

  let two = sample_ids(["alpha", "beta"])
  let q3 = @coordination.QuorumCount::from_int(3)
  let q_res : Result[
    @coordination.GatherState[Int32, String],
    @coordination.CoordinationError,
  ] = Ok(@coordination.GatherState::new(two, policy=Quorum(q3), limit~)) catch {
    err => Err(err)
  }
  assert_true(
    q_res is Err(QuorumExceedsBranches(quorum~, branches=2)) && quorum == q3,
  )
}

///|
test "GatherState All respects concurrency bound, preserves order, and fails fast" {
  let ids = sample_ids(["a", "b", "c"])
  let limit = @coordination.FanOutLimit::from_int(2)
  let state : @coordination.GatherState[Int32, String] = @coordination.GatherState::new(
    ids,
    policy=All,
    limit~,
  )
  let (s1, a1) = state.step(Start)
  assert_eq(a1, [Launch(ids[0]), Launch(ids[1])])
  let (s2, a2) = s1.step(BranchSucceeded(ids[1], 20))
  assert_eq(a2, [Launch(ids[2])])
  let (s3, a3) = s2.step(BranchSucceeded(ids[2], 30))
  assert_eq(a3, [])
  let (s4, a4) = s3.step(BranchSucceeded(ids[0], 10))
  assert_eq(a4, [Complete(Satisfied)])
  assert_true(s4.is_settled())
  let report = s4.report()
  assert_true(report.is_satisfied())
  assert_eq(report.succeeded(), [(ids[0], 10), (ids[1], 20), (ids[2], 30)])

  // Fail-fast cancels remaining active branches and marks pending cancelled.
  let (f1, _) = state.step(Start)
  let (f2, fa2) = f1.step(BranchFailed(ids[0], "boom"))
  assert_eq(fa2, [CancelActive([ids[1]]), Complete(Failed)])
  assert_eq(f2.report().status(), Failed)
  assert_eq(f2.report().entries(), [
    { id: ids[0], outcome: Failed("boom"), },
    { id: ids[1], outcome: Cancelled, },
    { id: ids[2], outcome: Cancelled, },
  ])
  // Late events after settlement are ignored.
  let (f3, fa3) = f2.step(BranchSucceeded(ids[1], 99))
  assert_eq(fa3, [])
  assert_eq(f3.report(), f2.report())
}

///|
test "GatherState FirstSuccessful cancels slow branches on first success" {
  let ids = sample_ids(["a", "b", "c"])
  let limit = @coordination.FanOutLimit::from_int(3)
  let state : @coordination.GatherState[Int32, String] = @coordination.GatherState::new(
    ids,
    policy=FirstSuccessful,
    limit~,
  )
  let (s1, _) = state.step(Start)
  let (s2, a2) = s1.step(BranchSucceeded(ids[1], 42))
  assert_eq(a2, [CancelActive([ids[0], ids[2]]), Complete(Satisfied)])
  assert_eq(s2.report().first_success(), Some((ids[1], 42)))

  // Fails only when all branches fail.
  let (e1, _) = state.step(Start)
  let (e2, ea2) = e1.step(BranchFailed(ids[0], "e0"))
  assert_eq(ea2, [])
  let (e3, ea3) = e2.step(BranchFailed(ids[1], "e1"))
  assert_eq(ea3, [])
  let (e4, ea4) = e3.step(BranchFailed(ids[2], "e2"))
  assert_eq(ea4, [Complete(Failed)])
  assert_eq(e4.report().status(), Failed)
}

///|
test "GatherState Quorum settles on k successes and fails early when unreachable" {
  let ids = sample_ids(["a", "b", "c", "d"])
  let limit = @coordination.FanOutLimit::from_int(4)
  let q3 = @coordination.QuorumCount::from_int(3)
  let state : @coordination.GatherState[Int32, String] = @coordination.GatherState::new(
    ids,
    policy=Quorum(q3),
    limit~,
  )
  // Two failures out of four make quorum 3 impossible -> fail early!
  let (s1, _) = state.step(Start)
  let (s2, a2) = s1.step(BranchFailed(ids[0], "f0"))
  assert_eq(a2, [])
  let (s3, a3) = s2.step(BranchFailed(ids[1], "f1"))
  assert_eq(a3, [CancelActive([ids[2], ids[3]]), Complete(Failed)])
  assert_eq(s3.report().status(), Failed)

  // Three successes settle early and cancel the fourth.
  let (g1, _) = state.step(Start)
  let (g2, _) = g1.step(BranchSucceeded(ids[3], 4))
  let (g3, _) = g2.step(BranchSucceeded(ids[0], 1))
  let (g4, ga4) = g3.step(BranchSucceeded(ids[2], 3))
  assert_eq(ga4, [CancelActive([ids[1]]), Complete(Satisfied)])
  assert_eq(g4.report().succeeded(), [(ids[0], 1), (ids[2], 3), (ids[3], 4)])
}

///|
test "GatherState BestEffort returns partial successes on deadline" {
  let ids = sample_ids(["a", "b", "c", "d"])
  let limit = @coordination.FanOutLimit::from_int(2)
  let state : @coordination.GatherState[Int32, String] = @coordination.GatherState::new(
    ids,
    policy=BestEffort,
    limit~,
  )
  let (s1, _) = state.step(Start)
  let (s2, _) = s1.step(BranchSucceeded(ids[0], 10))
  let (s3, _) = s2.step(BranchFailed(ids[1], "err"))
  let (s4, a4) = s3.step(DeadlineReached)
  assert_eq(a4, [CancelActive([ids[2], ids[3]]), Complete(Satisfied)])
  assert_eq(s4.report().status(), Satisfied)
  assert_eq(s4.report().entries(), [
    { id: ids[0], outcome: Succeeded(10), },
    { id: ids[1], outcome: Failed("err"), },
    { id: ids[2], outcome: Expired, },
    { id: ids[3], outcome: Expired, },
  ])
}
