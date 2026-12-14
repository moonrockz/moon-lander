///|
test "elastic bounds use checked sizes and positive durations" {
  let low = @workers.PoolSize(1)
  let high = @workers.PoolSize(64)
  let threshold = @lander_core.TimeLimit::millis(1)
  let cooldown = @lander_core.TimeLimit::millis(2)
  let idle = @lander_core.TimeLimit::millis(2147483647)
  let policy = @workers.ElasticPolicy(
    minimum=low,
    maximum=high,
    threshold~,
    cooldown~,
    idle~,
  )
  let size : @workers.PoolSizing = Elastic(policy)
  assert_eq(size.minimum(), low)
  assert_eq(size.maximum(), high)
  assert_eq(policy.threshold(), threshold)
  assert_eq(policy.cooldown(), cooldown)
  assert_eq(policy.idle(), idle)
  let fixed : @workers.PoolSizing = Fixed(high)
  assert_eq(fixed.minimum(), high)
  assert_eq(fixed.maximum(), high)
  let equal = @workers.ElasticPolicy(
    minimum=low,
    maximum=low,
    threshold~,
    cooldown~,
    idle~,
  )
  assert_eq(equal.minimum(), equal.maximum())
  let inverted = Ok(
    @workers.ElasticPolicy(
      minimum=high,
      maximum=low,
      threshold~,
      cooldown~,
      idle~,
    ),
  ) catch {
    error => Err(error)
  }
  assert_eq(inverted, Err(InvertedBounds(minimum=high, maximum=low)))
  for ms in [-1, 0] {
    assert_true(
      (Ok(@lander_core.TimeLimit::millis(ms)) catch { error => Err(error) })
      is Err(InvalidTimeLimit(rule=NotPositive, ..)),
    )
  }
}

///|
test "snapshot rejects empty and repeated IDs, including the top slot" {
  for n in [-1, 64] {
    let parsed = Ok(@workers.Slot::from_int(n)) catch { error => Err(error) }
    assert_eq(parsed, Err(InvalidSlot(n)))
  }
  let first = @workers.Slot::from_int(0)
  let last = @workers.Slot::from_int(63)
  assert_eq(@workers.Membership([first, last]).slots(), [first, last])
  assert_eq(@workers.Membership([last]).select(0UL), last)
  assert_true(
    (Ok(@workers.Membership([])) catch { error => Err(error) })
    is Err(EmptyMembership),
  )
  let repeated = Ok(@workers.Membership([last, first, last])) catch {
    error => Err(error)
  }
  guard repeated is Err(DuplicateSlot(duplicate)) else { fail("duplicate") }
  assert_eq(duplicate, last)
}

///|
test "rendezvous scores match the UTF-8 FNV-1a examples and order unsigned values" {
  let zero = @workers.Slot::from_int(0)
  let one = @workers.Slot::from_int(1)
  let members = @workers.Membership([zero, one])
  let luna = 0xb1ba25adf2988067UL
  let atlas = 0x890c8c80c57b984cUL
  assert_eq(@workers.rendezvous_score(luna, zero), 0x311ec1a0209eba1fUL)
  assert_eq(@workers.rendezvous_score(luna, one), 0x2f480aca9b514020UL)
  assert_eq(@workers.rendezvous_score(atlas, zero), 0xdc8f499e6c01e756UL)
  assert_eq(@workers.rendezvous_score(atlas, one), 0xf9538e9f24e986e1UL)
  assert_eq(members.select(luna), zero)
  assert_eq(members.select(atlas), one)
  assert_eq(@workers.rendezvous_score(0UL, zero), 0xe220a8397b1dcdafUL)
  assert_eq(@workers.rendezvous_score(0UL, one), 0x6e789e6aa1b965f4UL)
  assert_eq(members.select(0UL), zero)
  assert_eq(members.select(0x8000000000000000UL), one)
}

///|
test "law: membership order is irrelevant and only the joining slot wins moved keys" {
  // 1,008 deterministic keys. An odd step modulo 64 visits every slot
  // once and exercises sparse snapshots before the membership fills.
  let mut seed = 0xabad1deaUL
  let mut moved = 0
  let mut stayed = 0
  let slots = [@workers.Slot::from_int(0)]
  for n in 1..<64 {
    let before = @workers.Membership(ReadOnlyArray::from_array(slots))
    let joining = @workers.Slot::from_int(n * 37 % 64)
    slots.push(joining)
    let after = @workers.Membership(ReadOnlyArray::from_array(slots))
    let descending = Array::makei(n, i => slots[n - 1 - i])
    let restored = @workers.Membership(ReadOnlyArray::from_array(descending))
    descending.insert(0, joining)
    let reversed = @workers.Membership(ReadOnlyArray::from_array(descending))
    for _ in 0..<16 {
      seed = seed * 6364136223846793005UL + 1442695040888963407UL
      let old_owner = before.select(seed)
      let new_owner = after.select(seed)
      assert_eq(reversed.select(seed), new_owner)
      assert_eq(restored.select(seed), old_owner)
      if old_owner != new_owner {
        assert_eq(new_owner, joining)
        moved += 1
      } else {
        stayed += 1
      }
    }
  }
  assert_true(moved > 0)
  assert_true(stayed > 0)
}
