///|
test "a tie favors the lower stable slot ID" {
  let low = Slot::from_int(1)
  let high = Slot::from_int(63)
  assert_true(higher_rank(7UL, low, 7UL, high))
  assert_false(higher_rank(7UL, high, 7UL, low))
}

///|
test "growth must separate the keys and cannot split a collision" {
  let delay = @lander_core.TimeLimit::millis(1)
  let policy = ElasticPolicy(
    minimum=PoolSize(1),
    maximum=PoolSize(2),
    threshold=delay,
    cooldown=delay,
    idle=delay,
  )
  let owner = Slot::from_int(0)
  let candidate = Slot::from_int(1)
  let luna = 0xb1ba25adf2988067UL
  let atlas = 0x890c8c80c57b984cUL
  assert_true(candidate_wins(atlas, candidate, owner))
  assert_false(candidate_wins(luna, candidate, owner))
  assert_true(
    policy.separates(candidate~, owner~, waiting_hash=atlas, other_hash=luna),
  )
  assert_true(
    policy.separates(candidate~, owner~, waiting_hash=luna, other_hash=atlas),
  )
  assert_false(
    policy.separates(candidate~, owner~, waiting_hash=atlas, other_hash=atlas),
  )
  assert_false(
    policy.separates(
      candidate~,
      owner~,
      waiting_hash=atlas,
      other_hash=0x404dab3852af2839UL,
    ),
  )
}

///|
test "a resize requires both elapsed time and room within the bounds" {
  let policy = ElasticPolicy(
    minimum=PoolSize(1),
    maximum=PoolSize(2),
    threshold=@lander_core.TimeLimit::millis(10),
    cooldown=@lander_core.TimeLimit::millis(20),
    idle=@lander_core.TimeLimit::millis(30),
  )
  let since = WorkerTime(100L)
  let resized_at = Some(WorkerTime(95L))
  assert_eq(
    policy.next_change(since~, resized_at=None, growing=true),
    WorkerTime(110L),
  )
  assert_eq(
    policy.next_change(since~, resized_at~, growing=true),
    WorkerTime(115L),
  )
  assert_eq(
    policy.next_change(since~, resized_at~, growing=false),
    WorkerTime(130L),
  )
  let recent = Some(WorkerTime(111L))
  assert_false(
    policy.can_retire(
      count=2,
      now=WorkerTime(130L),
      idle_since=since,
      resized_at=recent,
    ),
  )
  assert_true(
    policy.can_retire(
      count=2,
      now=WorkerTime(131L),
      idle_since=since,
      resized_at=recent,
    ),
  )
  assert_eq(
    policy.next_change(
      since=WorkerTime(@int64.MAX_VALUE - 1L),
      resized_at~,
      growing=true,
    ),
    WorkerTime(@int64.MAX_VALUE),
  )
  for ms in [99L, 109L, 110L, 114L, 115L, 129L, 130L] {
    let now = WorkerTime(ms)
    assert_eq(
      policy.can_grow(count=1, now~, waiting_since=since, resized_at=None),
      ms >= 110L,
    )
    assert_eq(
      policy.can_grow(count=1, now~, waiting_since=since, resized_at~),
      ms >= 115L,
    )
    assert_false(
      policy.can_grow(count=2, now~, waiting_since=since, resized_at~),
    )
    assert_eq(
      policy.can_retire(count=2, now~, idle_since=since, resized_at~),
      ms >= 130L,
    )
    assert_false(
      policy.can_retire(count=1, now~, idle_since=since, resized_at~),
    )
  }
}
