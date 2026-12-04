///|
test "LevelSwitch raises, lowers, and mutes verbosity live" {
  let memory = @logging.MemoryLogger::new()
  let switch = @logging.LevelSwitch::new(initial=AtLeast(Warning))
  let logger = @logging.min_level_switch(memory, switch)

  assert_eq(switch.get(), AtLeast(Warning))
  logger.debug("First debug dropped", [])
  assert_eq(memory.events().length(), 0)

  switch.set(AtLeast(Debug))
  assert_eq(switch.get(), AtLeast(Debug))
  logger.debug("Second debug kept", [])
  assert_eq(memory.events().length(), 1)
  assert_eq(memory.events()[0].message(), "Second debug kept")

  switch.set(Off)
  assert_false(logger.enabled(Critical))
  logger.critical("Muted critical", [])
  assert_eq(memory.events().length(), 1)
}

///|
test "FilterSwitch swaps rules for already-created derived category loggers" {
  let memory = @logging.MemoryLogger::new()
  let switch = @logging.FilterSwitch::new(
    initial=@logging.FilterRules::from_level(Warning),
  )
  let root = @logging.filter_switch(memory, switch)
  let build = @logging.with_category(root, "morphir.build")
  let http = @logging.with_category(root, "morphir.http")

  assert_false(build.enabled(Trace))
  build.trace("Before swap", [])
  assert_eq(memory.events().length(), 0)

  let next = @logging.FilterRules::from_level(Warning)
    .with_rule(@logging.CategoryPrefix::parse("morphir.build"), AtLeast(Trace))
    .with_rule(@logging.CategoryPrefix::parse("morphir.http"), Off)
  switch.set(next)
  assert_eq(switch.get(), next)

  assert_true(build.enabled(Trace))
  build.trace("After swap", [])
  assert_false(http.enabled(Critical))
  http.critical("Muted http", [])

  assert_eq(memory.events().length(), 1)
  assert_eq(memory.events()[0].message(), "After swap")
  assert_eq(memory.events()[0].category, Some("morphir.build"))
}
