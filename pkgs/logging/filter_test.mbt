///|
/// A minimal 1-method logger that implements only `log`.
struct MinimalLogger {
  events : Array[@logging.LogEvent]
}

///|
impl @logging.Logger for MinimalLogger with fn log(self, event) {
  self.events.push(event)
}

///|
/// A custom logger that overrides only `enabled`, not `enabled_for`.
struct WarningsOnlyLogger {
  mut calls : Int32
}

///|
impl @logging.Logger for WarningsOnlyLogger with fn enabled(_self, level) {
  level >= Warning
}

///|
impl @logging.Logger for WarningsOnlyLogger with fn log(self, _event) {
  self.calls += 1
}

///|
/// A counting logger that counts direct `log` and `enabled_for` calls to verify
/// pre-parse short-circuiting.
struct FilterCountingLogger {
  mut log_calls : Int32
  mut enabled_for_calls : Int32
}

///|
impl @logging.Logger for FilterCountingLogger with fn enabled_for(
  self,
  _category,
  _level,
) {
  self.enabled_for_calls += 1
  true
}

///|
impl @logging.Logger for FilterCountingLogger with fn log(self, _event) {
  self.log_calls += 1
}

///|
fn parse_prefix_error(input : String) -> @logging.FilterError? {
  try {
    ignore(@logging.CategoryPrefix::parse(input))
    None
  } catch {
    error => Some(error)
  }
}

///|
test "minimal 1-method custom logger compiles and delegates enabled_for" {
  let backend = MinimalLogger::{ events: [], }
  let logger : &@logging.Logger = backend
  assert_true(logger.enabled(Trace))
  assert_true(logger.enabled_for(Some("morphir.build"), Trace))
  logger.info("Ready", [])
  assert_eq(backend.events.length(), 1)
}

///|
test "default enabled_for delegates to custom enabled" {
  let backend = WarningsOnlyLogger::{ calls: 0, }
  let logger : &@logging.Logger = backend
  assert_false(logger.enabled_for(Some("morphir.build"), Debug))
  assert_true(logger.enabled_for(Some("morphir.build"), Warning))
  let categorized = @logging.with_category(logger, "morphir.build")
  categorized.debug("Dropped", [])
  categorized.warn("Kept", [])
  assert_eq(backend.calls, 1)
}

///|
test "nested with_category keeps innermost call-site category" {
  let memory = @logging.MemoryLogger::new()
  let logger = memory
    |> @logging.with_category("morphir")
    |> @logging.with_category("morphir.build")
  logger.info("Built", [])
  assert_eq(memory.events().map(e => e.category), [Some("morphir.build")])
}

///|
test "LevelFilter allows and Off rejects every level" {
  let all_levels : Array[@logging.Level] = [
    Trace,
    Debug,
    Information,
    Warning,
    Error,
    Critical,
  ]
  for level in all_levels {
    assert_false(@logging.LevelFilter::Off.allows(level))
  }
  let warning = @logging.LevelFilter::AtLeast(Warning)
  assert_false(warning.allows(Information))
  assert_true(warning.allows(Warning))
  assert_true(warning.allows(Error))
  assert_eq(warning.to_string(), "Warning")
  assert_eq(@logging.LevelFilter::Off.to_string(), "Off")
}

///|
test "CategoryPrefix::parse validates every boundary rule" {
  let single = @logging.CategoryPrefix::parse("a")
  assert_eq(single.to_string(), "a")
  let bounds = @logging.CategoryPrefix::parse("!~")
  assert_eq(bounds.to_string(), "!~")
  let ok = @logging.CategoryPrefix::parse("morphir.build-v1_2")
  assert_eq(ok.to_string(), "morphir.build-v1_2")
  let max_text = String::make(256, 'a')
  assert_eq(@logging.CategoryPrefix::parse(max_text).to_string(), max_text)

  assert_true(
    parse_prefix_error("") is Some(InvalidCategoryPrefix(input="", rule=Empty)),
  )
  let too_long = String::make(257, 'a')
  assert_true(
    parse_prefix_error(too_long)
    is Some(InvalidCategoryPrefix(rule=TooLong, ..)),
  )
  assert_true(
    parse_prefix_error(".morphir")
    is Some(InvalidCategoryPrefix(input=".morphir", rule=LeadingDot)),
  )
  assert_true(
    parse_prefix_error("morphir.")
    is Some(InvalidCategoryPrefix(input="morphir.", rule=TrailingDot)),
  )
  assert_true(
    parse_prefix_error("morphir..build")
    is Some(InvalidCategoryPrefix(input="morphir..build", rule=EmptySegment)),
  )
  assert_true(
    parse_prefix_error("morphir build")
    is Some(
      InvalidCategoryPrefix(input="morphir build", rule=InvalidCharacter(' ')),
    ),
  )
  assert_true(
    parse_prefix_error("morphir\nbuild")
    is Some(
      InvalidCategoryPrefix(input="morphir\nbuild", rule=InvalidCharacter('\n')),
    ),
  )
  assert_true(
    parse_prefix_error("morphir\u{7f}build")
    is Some(
      InvalidCategoryPrefix(
        input="morphir\u{7f}build",
        rule=InvalidCharacter('\u{7f}'),
      ),
    ),
  )
  inspect(
    parse_prefix_error(".morphir").unwrap().message(),
    content="Invalid category prefix \".morphir\": prefix must not start with '.'",
  )
}

///|
test "CategoryPrefix::matches enforces dot segment boundaries" {
  let prefix = @logging.CategoryPrefix::parse("morphir")
  assert_true(prefix.matches("morphir"))
  assert_true(prefix.matches("morphir.build"))
  assert_true(prefix.matches("morphir.build.ir"))
  assert_false(prefix.matches("morphir2"))
  assert_false(prefix.matches("morphi"))
  assert_false(prefix.matches("other.morphir"))
}

///|
test "FilterRules resolves longest dot-segment prefix and default" {
  let p_root = @logging.CategoryPrefix::parse("morphir")
  let p_build = @logging.CategoryPrefix::parse("morphir.build")
  let p_noisy = @logging.CategoryPrefix::parse("noisy")
  let rules = @logging.FilterRules::new(default=AtLeast(Warning))
    .with_rule(p_root, AtLeast(Information))
    .with_rule(p_build, AtLeast(Debug))
    .with_rule(p_noisy, Off)
  assert_eq(rules.resolve(Some("morphir.build.ir")), AtLeast(Debug))
  assert_eq(rules.resolve(Some("morphir.build")), AtLeast(Debug))
  assert_eq(rules.resolve(Some("morphir.cli")), AtLeast(Information))
  assert_eq(rules.resolve(Some("morphir2")), AtLeast(Warning))
  assert_eq(rules.resolve(Some("noisy.worker")), Off)
  assert_eq(rules.resolve(None), AtLeast(Warning))

  // Canonical equality regardless of insertion order
  let reordered = @logging.FilterRules::new(default=AtLeast(Warning))
    .with_rule(p_noisy, Off)
    .with_rule(p_build, AtLeast(Debug))
    .with_rule(p_root, AtLeast(Information))
  assert_eq(rules, reordered)

  // Replacing an existing rule keeps only the latest value
  let updated = rules.with_rule(p_build, AtLeast(Trace))
  assert_eq(updated.resolve(Some("morphir.build")), AtLeast(Trace))
  assert_eq(rules.resolve(Some("morphir.build")), AtLeast(Debug))
}

///|
test "filter_rules enforces rules on enabled_for and short-circuits disabled categories" {
  let counter = FilterCountingLogger::{ log_calls: 0, enabled_for_calls: 0, }
  let rules = @logging.FilterRules::new(default=AtLeast(Information))
    .with_rule(@logging.CategoryPrefix::parse("morphir.http"), AtLeast(Error))
    .with_rule(@logging.CategoryPrefix::parse("morphir.build"), AtLeast(Debug))
    .with_rule(@logging.CategoryPrefix::parse("noisy"), Off)
  let root = @logging.filter_rules(counter, rules)

  let http = @logging.with_category(root, "morphir.http")
  http.warn("Ignored warning", [])
  assert_eq(counter.log_calls, 0)
  assert_eq(counter.enabled_for_calls, 0)

  let noisy = @logging.with_category(root, "noisy.worker")
  noisy.critical("Muted", [])
  assert_eq(counter.log_calls, 0)
  assert_eq(counter.enabled_for_calls, 0)

  let build = @logging.with_category(root, "morphir.build.ir")
  build.debug("Enabled debug", [])
  assert_eq(counter.log_calls, 1)

  root.debug("Uncategorized debug dropped", [])
  assert_eq(counter.log_calls, 1)
  root.info("Uncategorized info kept", [])
  assert_eq(counter.log_calls, 2)
}

///|
test "fan_out forwards enabled_for per child filter" {
  let console = @logging.MemoryLogger::new()
  let diag = @logging.MemoryLogger::new()
  let console_rules = @logging.FilterRules::from_level(Warning)
  let diag_rules = @logging.FilterRules::from_level(Information).with_rule(
    @logging.CategoryPrefix::parse("morphir.build"),
    AtLeast(Debug),
  )
  let root = @logging.fan_out([
    @logging.filter_rules(console, console_rules),
    @logging.filter_rules(diag, diag_rules),
  ])
  let build = @logging.with_category(root, "morphir.build")
  build.debug("Debug event", [])
  build.error("Error event", [])
  assert_eq(console.events().map(e => e.level), [Error])
  assert_eq(diag.events().map(e => e.level), [Debug, Error])
}
