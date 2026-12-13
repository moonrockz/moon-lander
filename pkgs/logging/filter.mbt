///|
/// A threshold for filtering log events without adding an unemit-able level to
/// `Level`. `AtLeast(min)` accepts events at `min` or higher; `Off` rejects
/// every event including `Critical`.
#derive(Eq, Debug)
pub(all) enum LevelFilter {
  /// Accept events at this level or higher.
  AtLeast(Level)
  /// Reject all events.
  Off
}

///|
pub extend LevelFilter with Eq::{equal, not_equal}

///|
pub extend LevelFilter with @debug.Debug::{to_repr}

///|
/// The level filter text: the level name for `AtLeast`, or `"Off"`.
pub impl Show for LevelFilter with fn output(self, logger) {
  match self {
    AtLeast(level) => level.output(logger)
    Off => logger.write_string("Off")
  }
}

///|
pub extend LevelFilter with Show::{output, to_string}

///|
/// The default level filter: `AtLeast(Information)`.
pub fn LevelFilter::default() -> LevelFilter {
  AtLeast(Information)
}

///|
/// Whether `self` accepts an event at `level`.
pub fn LevelFilter::allows(self : LevelFilter, level : Level) -> Bool {
  match self {
    AtLeast(minimum) => level >= minimum
    Off => false
  }
}

///|
/// The rule that a category prefix input broke.
#derive(Eq, Debug)
pub enum CategoryPrefixRule {
  /// The prefix text is empty.
  Empty
  /// The prefix text is longer than 256 characters.
  TooLong
  /// The prefix starts with `.`.
  LeadingDot
  /// The prefix ends with `.`.
  TrailingDot
  /// The prefix contains an empty segment (`..`).
  EmptySegment
  /// The prefix contains a character outside printable ASCII without whitespace.
  InvalidCharacter(Char)
}

///|
pub extend CategoryPrefixRule with Eq::{equal, not_equal}

///|
pub extend CategoryPrefixRule with @debug.Debug::{to_repr}

///|
/// A failure while parsing a logging filter rule.
#derive(Eq, Debug)
pub suberror FilterError {
  InvalidCategoryPrefix(input~ : String, rule~ : CategoryPrefixRule)
}

///|
pub extend FilterError with Eq::{equal, not_equal}

///|
pub extend FilterError with @debug.Debug::{to_repr}

///|
/// Human-readable description naming the input and broken rule.
pub fn FilterError::message(self : FilterError) -> String {
  match self {
    InvalidCategoryPrefix(input~, rule~) => {
      let reason = match rule {
        Empty => "prefix must not be empty"
        TooLong => "prefix must be at most 256 characters"
        LeadingDot => "prefix must not start with '.'"
        TrailingDot => "prefix must not end with '.'"
        EmptySegment => "prefix must not contain an empty segment ('..')"
        InvalidCharacter(ch) =>
          "character \{ch.escape()} is not allowed in a category prefix"
      }
      "Invalid category prefix \{input.escape()}: \{reason}"
    }
  }
}

///|
let max_category_prefix_length : Int32 = 256

///|
/// A validated dot-separated category prefix, for example `morphir.build`.
#derive(Eq, Compare, Hash, Debug)
pub struct CategoryPrefix {
  priv value : String
}

///|
pub extend CategoryPrefix with Eq::{equal, not_equal}

///|
pub extend CategoryPrefix with Compare::{
  compare,
  lt as op_lt,
  le as op_le,
  ge as op_ge,
  gt as op_gt,
}

///|
pub extend CategoryPrefix with Hash::{hash, hash_combine}

///|
pub extend CategoryPrefix with @debug.Debug::{to_repr}

///|
/// Parse a dot-separated category prefix. A valid prefix is 1 to 256 printable
/// ASCII characters without whitespace, does not start or end with `.`, and has
/// no empty `..` segment.
pub fn CategoryPrefix::parse(
  input : String,
) -> CategoryPrefix raise FilterError {
  let chars = input.to_array()
  let length = chars.length()
  guard length > 0 else { raise InvalidCategoryPrefix(input~, rule=Empty) }
  guard length <= max_category_prefix_length else {
    raise InvalidCategoryPrefix(input~, rule=TooLong)
  }
  guard chars[0] != '.' else {
    raise InvalidCategoryPrefix(input~, rule=LeadingDot)
  }
  guard chars[length - 1] != '.' else {
    raise InvalidCategoryPrefix(input~, rule=TrailingDot)
  }
  let mut previous_dot = false
  for ch in chars {
    let code = ch.to_int()
    guard code >= 0x21 && code <= 0x7E else {
      raise InvalidCategoryPrefix(input~, rule=InvalidCharacter(ch))
    }
    if ch == '.' {
      guard !previous_dot else {
        raise InvalidCategoryPrefix(input~, rule=EmptySegment)
      }
      previous_dot = true
    } else {
      previous_dot = false
    }
  }
  { value: input, }
}

///|
/// The prefix text.
pub impl Show for CategoryPrefix with fn output(self, logger) {
  logger.write_string(self.value)
}

///|
pub extend CategoryPrefix with Show::{output, to_string}

///|
/// Whether `self` matches `category` either exactly or on a dot segment boundary.
pub fn CategoryPrefix::matches(
  self : CategoryPrefix,
  category : String,
) -> Bool {
  if category == self.value {
    return true
  }
  let prefix_len = self.value.length()
  category.length() > prefix_len &&
  category.code_unit_at(prefix_len) == '.'.to_int().to_uint16() &&
  category.has_prefix(self.value)
}

///|
/// Immutable category filter rules: a default `LevelFilter` plus dot-segment
/// prefix overrides resolved by longest prefix match.
#derive(Eq, Debug)
pub struct FilterRules {
  priv default_filter : LevelFilter
  priv rules : Array[(CategoryPrefix, LevelFilter)]
}

///|
pub extend FilterRules with Eq::{equal, not_equal}

///|
pub extend FilterRules with @debug.Debug::{to_repr}

///|
/// Make filter rules with `default` and no category overrides.
pub fn FilterRules::new(
  default~ : LevelFilter = LevelFilter::default(),
) -> FilterRules {
  { default_filter: default, rules: [], }
}

///|
/// Make filter rules with default `AtLeast(level)` and no category overrides.
pub fn FilterRules::from_level(level : Level) -> FilterRules {
  { default_filter: AtLeast(level), rules: [], }
}

///|
/// Make filter rules with default `Off` and no category overrides.
pub fn FilterRules::off() -> FilterRules {
  { default_filter: Off, rules: [], }
}

///|
/// The default filter used when an event has no category or matches no prefix.
pub fn FilterRules::default_filter(self : FilterRules) -> LevelFilter {
  self.default_filter
}

///|
/// The prefix override rules, ordered from longest prefix to shortest prefix.
pub fn FilterRules::rules(
  self : FilterRules,
) -> Array[(CategoryPrefix, LevelFilter)] {
  self.rules.copy()
}

///|
/// Return new filter rules with `prefix` mapped to `filter`. Replacing an
/// existing prefix keeps only the latest filter for that prefix.
pub fn FilterRules::with_rule(
  self : FilterRules,
  prefix : CategoryPrefix,
  filter : LevelFilter,
) -> FilterRules {
  let next : Array[(CategoryPrefix, LevelFilter)] = []
  let mut replaced = false
  for entry in self.rules {
    if entry.0 == prefix {
      next.push((prefix, filter))
      replaced = true
    } else {
      next.push(entry)
    }
  }
  if !replaced {
    next.push((prefix, filter))
  }
  next.sort_by((a, b) => {
    let len_cmp = b.0.value.length().compare(a.0.value.length())
    if len_cmp != 0 {
      len_cmp
    } else {
      a.0.value.compare(b.0.value)
    }
  })
  { default_filter: self.default_filter, rules: next, }
}

///|
/// Resolve the effective `LevelFilter` for `category` by longest dot-segment
/// prefix match, falling back to `default_filter`.
pub fn FilterRules::resolve(
  self : FilterRules,
  category : String?,
) -> LevelFilter {
  guard category is Some(name) else { return self.default_filter }
  for entry in self.rules {
    if entry.0.matches(name) {
      return entry.1
    }
  }
  self.default_filter
}

///|
/// Whether `self` accepts an event with `category` and `level`.
pub fn FilterRules::allows(
  self : FilterRules,
  category : String?,
  level : Level,
) -> Bool {
  self.resolve(category).allows(level)
}

///|
priv struct FilterRulesLogger {
  inner : &Logger
  rules : FilterRules
}

///|
impl Logger for FilterRulesLogger with fn enabled(self, level) {
  self.rules.allows(None, level) && self.inner.enabled(level)
}

///|
impl Logger for FilterRulesLogger with fn enabled_for(self, category, level) {
  self.rules.allows(category, level) && self.inner.enabled_for(category, level)
}

///|
impl Logger for FilterRulesLogger with fn log(self, event) {
  if Logger::enabled_for(self, event.category, event.level) {
    self.inner.log(event)
  }
}

///|
/// Wrap `logger` with static `rules`. The wrapper evaluates `rules` by category
/// and level before forwarding events to `logger`.
pub fn filter_rules(logger : &Logger, rules : FilterRules) -> &Logger {
  FilterRulesLogger::{ inner: logger, rules, }
}
