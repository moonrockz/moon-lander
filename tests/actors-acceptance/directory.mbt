///|
priv enum Tick {
  Bump
  Value(@actors.Reply[Int32])
}

///|
fn ticker(
  scope : @actors.Scope,
  name? : @actors.ActorName,
) -> @actors.Actor[Tick, Unit] raise @actors.ActorError {
  scope.start(
    0,
    (count, message) => {
      match message {
        Bump => Continue(count + 1)
        Value(reply) => {
          ignore(reply.send(count))
          Continue(count)
        }
      }
    },
    name?,
  )
}

///|
fn named(text : String) -> @actors.ActorName {
  @actors.ActorName::parse(text) catch {
    _ => panic()
  }
}

///|
pub async fn directory_discover_a_named_actor_lookup_gives_a_counter_reference() -> Unit {
  @actors.scope(scope => {
    let counter = ticker(scope, name=named("counter"))
    let directory = @actors.Directory::of(counter.to_ref())
    guard directory.lookup(named("counter")) is Found(found) else {
      fail("not found")
    }
    found.send(Bump)
    assert_eq(counter.ask(reply => Value(reply)), 1)
  })
}

///|
pub fn directory_valid_names_and_boundaries_and_invalid_names_with_their_rule() -> Unit raise {
  for text in ["a", "worker-17", "counter.total", "a".repeat(128)] {
    assert_eq(@actors.ActorName::parse(text).to_string(), text)
  }
  for
    text in [
      "",
      "9counter",
      "counter/total",
      "zähler",
      "two words",
      "a".repeat(129),
    ] {
    let failed = try {
      ignore(@actors.ActorName::parse(text))
      false
    } catch {
      InvalidName(input~, ..) => input == text
    }
    assert_true(failed)
  }
}

///|
pub async fn directory_same_name_in_separate_directories_each_lookup_finds_its_own_actor() -> Unit {
  let worker = named("worker")
  let (first, second) = @actors.scope(outer => {
    let first = ticker(outer, name=worker)
    let second = @actors.scope(inner => ticker(inner, name=worker).to_ref())
    (first.to_ref(), second)
  })
  assert_true(first.address() != second.address())
  let one = @actors.Directory::of(first)
  let two = @actors.Directory::of(second)
  guard one.lookup(worker) is Found(found_one) else { fail("one") }
  guard two.lookup(worker) is Found(found_two) else { fail("two") }
  assert_true(found_one.address() == first.address())
  assert_true(found_two.address() == second.address())
  guard (one + two).lookup(worker) is Ambiguous(conflict) else {
    fail("not ambiguous")
  }
  assert_eq(conflict.refs().length(), 2)
}

///|
pub async fn directory_replacement_with_the_same_name_old_directories_keep_the_old_actor() -> Unit {
  @actors.scope(scope => {
    let counter = named("counter")
    let a = ticker(scope, name=counter)
    let old = @actors.Directory::of(a.to_ref())
    ignore(a.close())
    a.join()
    let b = ticker(scope, name=counter)
    let fresh = old.remove(a.to_ref()).add(b.to_ref())
    assert_true(a.address() != b.address())
    guard old.lookup(counter) is Found(found_a) else { fail("old") }
    guard fresh.lookup(counter) is Found(found_b) else { fail("fresh") }
    assert_true(found_a.address() == a.address())
    assert_true(found_b.address() == b.address())
    assert_true(fresh.resolve(a.address()) is None)
    assert_eq(old.resolve(a.address()).unwrap().try_send(Bump), Closed)
  })
}

///|
pub async fn directory_preserve_an_earlier_directory_add_and_remove_give_new_values() -> Unit {
  @actors.scope(scope => {
    let a = ticker(scope).to_ref()
    let b = ticker(scope).to_ref()
    let original = @actors.Directory::of(a)
    let both = original.add(b)
    let only_b = both.remove(a)
    assert_eq((original.size(), both.size(), only_b.size()), (1, 2, 1))
    assert_true(original.resolve(a.address()) is Some(_))
    assert_true(only_b.resolve(a.address()) is None)
  })
}

///|
pub async fn directory_directory_difference_a_minus_b_a_minus_empty_and_a_minus_a() -> Unit {
  @actors.scope(scope => {
    let one = ticker(scope).to_ref()
    let two = ticker(scope).to_ref()
    let three = ticker(scope).to_ref()
    let a = @actors.Directory::of(one).add(two)
    let b = @actors.Directory::of(two).add(three)
    let empty : @actors.Directory[Tick] = @actors.Directory::empty()
    assert_true(a - b == @actors.Directory::of(one))
    assert_true(a - empty == a)
    assert_true(a - a == empty)
  })
}

///|
pub async fn directory_compose_across_owner_scopes_scope_a_ends_b_s_actor_stays_the_directory_keeps_both() -> Unit {
  @actors.scope(outer => {
    let kept = ticker(outer)
    let gone = @actors.scope(inner => ticker(inner).to_ref())
    let directory = @actors.Directory::of(kept.to_ref()).add(gone)
    assert_eq(directory.size(), 2)
    assert_eq(directory.resolve(gone.address()).unwrap().try_send(Bump), Closed)
    kept.send(Bump)
    assert_eq(kept.ask(reply => Value(reply)), 1)
  })
}
