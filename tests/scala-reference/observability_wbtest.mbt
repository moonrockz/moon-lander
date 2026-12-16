///|
struct ObservationWorld {
  mut code : Result[@diagnostics.Code, @diagnostics.DiagnosticError]?
  memory : @logging.MemoryLogger
}

///|
fn ObservationWorld::event(self : ObservationWorld) -> @logging.LogEvent raise {
  guard self.memory.events() is [event] else { fail("expected one event") }
  event
}

///|
impl @moonspec.World for ObservationWorld with fn configure(self, setup) {
  setup.when1("I parse diagnostic code {string}", (input : String) => {
    self.code = Some(
      Ok(@diagnostics.Code::parse(input)) catch {
        err => Err(err)
      },
    )
  })
  setup.then2("the code matches {string} but excludes {string}", (
    prefix : String,
    other : String,
  ) => {
    guard self.code is Some(Ok(code)) else {
      fail("expected a valid diagnostic code")
    }
    assert_true(code.matches_prefix(@diagnostics.Code::parse(prefix)))
    assert_false(code.matches_prefix(@diagnostics.Code::parse(other)))
  })
  setup.then0("diagnostic code parsing fails", () => {
    assert_true(self.code is Some(Err(_)))
  })
  setup.when2("I log a build for {string} in the {string} context", (
    target : String,
    context : String,
  ) => {
    @logging.with_property(self.memory, "Target", Json::string(context)).info(
      "Building {Target}",
      [Json::string(target)],
    )
  })
  setup.when2("I log the template {string} with number {int}", (
    template : String,
    value : Int32,
  ) => {
    let logger : &@logging.Logger = self.memory
    logger.info(template, [Json::number(value.to_double())])
  })
  setup.then1("the build message is {string}", (expected : String) => {
    assert_eq(self.event().message(), expected)
  })
  setup.then2("the ordered targets are {string} and {string}", (
    outer : String,
    inner : String,
  ) => {
    assert_eq(self.event().all_properties(), [
      ("Target", Json::string(outer)),
      ("Target", Json::string(inner)),
    ])
  })
  setup.then1("the single property is the number {int}", (expected : Int32) => {
    assert_eq(self.event().properties(), [
      ("Count", Json::number(expected.to_double())),
    ])
  })
}

///|
async test "portable observability cases" {
  let result = @moonspec.run(
    () => ObservationWorld::{
      code: None,
      memory: @logging.MemoryLogger::new(),
    },
    @moonspec.RunOptions::RunOptions([
      @moonspec.FeatureSource::File("scala-reference/observability.feature"),
    ]),
  )
  assert_eq(result.parse_errors.length(), 0)
  assert_true(result.summary.total_scenarios > 0)
  for feature in result.features {
    for scenario in feature.scenarios {
      assert_true(scenario.tags.contains("@tck"))
      let ids = scenario.tags.filter(tag => tag.has_prefix("@case."))
      assert_eq(ids.length(), 1)
      guard scenario.status is Passed else {
        fail("\{ids[0]} failed: \{scenario.scenario_name}")
      }
      println("\{ids[0]}\t\{scenario.scenario_name}")
    }
  }
}
