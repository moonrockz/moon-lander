///|
test "nested with_property and with_properties preserve outer-to-inner order" {
  let memory = @logging.MemoryLogger::new()
  let logger = memory
    |> @logging.with_property("Tenant", "acme")
    |> @logging.with_properties([("RequestId", "req-42"), ("Step", 1)])
  logger.info("Loaded {Count} files", [3])
  let event = memory.events()[0]
  assert_eq(event.context(), [
    ("Tenant", "acme"),
    ("RequestId", "req-42"),
    ("Step", 1),
  ])
  assert_eq(event.properties(), [("Count", 3)])
  assert_eq(event.all_properties(), [
    ("Tenant", "acme"),
    ("RequestId", "req-42"),
    ("Step", 1),
    ("Count", 3),
  ])
}

///|
test "context properties stay isolated from template hole rendering" {
  let memory = @logging.MemoryLogger::new()
  let enriched = @logging.with_property(memory, "Target", "linux")

  enriched.info("Building {Target}", ["wasm"])
  let bound = memory.events()[0]
  assert_eq(bound.message(), "Building wasm")
  assert_eq(bound.segments(), [
    Text("Building "),
    Value(name="Target", value="wasm"),
  ])
  assert_eq(bound.properties(), [("Target", "wasm")])
  assert_eq(bound.property("Target"), Some("wasm"))
  assert_eq(bound.context(), [("Target", "linux")])
  assert_eq(bound.all_properties(), [("Target", "linux"), ("Target", "wasm")])

  enriched.info("Building {Target}", [])
  let unbound = memory.events()[1]
  assert_eq(unbound.message(), "Building {Target}")
  assert_eq(unbound.segments(), [Text("Building {Target}")])
  assert_eq(unbound.properties(), [])
  assert_eq(unbound.property("Target"), None)
  assert_eq(unbound.context(), [("Target", "linux")])
}

///|
test "mutating input or read context does not mutate wrapper or recorded event" {
  let memory = @logging.MemoryLogger::new()
  let items : Array[Json] = [1, 2]
  let input = Json::array(items)
  let logger = @logging.with_property(memory, "Ids", input)
  items.push(3)
  logger.info("First", [])

  let event = memory.events()[0]
  let read_ctx = event.context()
  guard read_ctx[0].1 is Array(read_items) else { fail("expected array") }
  read_items.push(99)
  read_ctx.clear()

  let read_all = event.all_properties()
  guard read_all[0].1 is Array(all_items) else { fail("expected array") }
  all_items.push(100)

  assert_eq(event.context(), [("Ids", [1, 2])])
  assert_eq(event.all_properties(), [("Ids", [1, 2])])
}

///|
fn non_raising_scoped_call(logger : &@logging.Logger) -> Int32 {
  @logging.scoped(logger, [("RequestId", "req-9")], log => {
    log.info("Handled", [])
    42
  })
}

///|
test "scoped runs with enriched logger without forcing a raise effect" {
  let memory = @logging.MemoryLogger::new()
  let value = non_raising_scoped_call(memory)
  assert_eq(value, 42)
  (memory : &@logging.Logger).info("Outside", [])
  let events = memory.events()
  assert_eq(events.length(), 2)
  assert_eq(events[0].context(), [("RequestId", "req-9")])
  assert_eq(events[1].context(), [])
}

///|
test "enrichment wrappers forward enabled_for and short-circuit when disabled" {
  let counter = FilterCountingLogger::{ log_calls: 0, enabled_for_calls: 0, }
  let rules = @logging.FilterRules::from_level(Warning).with_rule(
    @logging.CategoryPrefix::parse("morphir.build"),
    AtLeast(Debug),
  )
  let root = @logging.filter_rules(counter, rules)
  let http = root
    |> @logging.with_property("RequestId", "req-1")
    |> @logging.with_category("morphir.http")
  http.debug("Dropped", [])
  assert_eq(counter.log_calls, 0)
  assert_eq(counter.enabled_for_calls, 0)

  let build = root
    |> @logging.with_property("RequestId", "req-2")
    |> @logging.with_category("morphir.build")
  build.debug("Accepted", [])
  assert_eq(counter.log_calls, 1)
}

///|
struct EnabledOnlyLogger {
  events : Array[@logging.LogEvent]
}

///|
impl @logging.Logger for EnabledOnlyLogger with fn enabled(_self, level) {
  level >= Information
}

///|
impl @logging.Logger for EnabledOnlyLogger with fn enabled_for(
  _self,
  _category,
  _level,
) {
  false
}

///|
impl @logging.Logger for EnabledOnlyLogger with fn log(self, event) {
  self.events.push(event)
}

///|
test "with_property remains transparent on log without adding extra filtering" {
  let backend = EnabledOnlyLogger::{ events: [], }
  let logger = @logging.with_property(backend, "RequestId", "req-1")
  logger.info("Accepted via enabled", [])
  assert_eq(backend.events.length(), 1)
  assert_eq(backend.events[0].context(), [("RequestId", "req-1")])
}
