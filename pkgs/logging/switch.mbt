///|
/// A mutable handle holding a live `LevelFilter`. Loggers wrapped with
/// `min_level_switch` read the current threshold on each level check without
/// rebuilding derived loggers.
pub struct LevelSwitch {
  priv mut current : LevelFilter
}

///|
/// Make a `LevelSwitch` initialized to `initial`.
pub fn LevelSwitch::new(
  initial~ : LevelFilter = LevelFilter::default(),
) -> LevelSwitch {
  { current: initial, }
}

///|
/// Read the current `LevelFilter`.
pub fn LevelSwitch::get(self : LevelSwitch) -> LevelFilter {
  self.current
}

///|
/// Update the current `LevelFilter` to `next`.
pub fn LevelSwitch::set(self : LevelSwitch, next : LevelFilter) -> Unit {
  self.current = next
}

///|
/// Whether the current filter accepts `level`.
pub fn LevelSwitch::allows(self : LevelSwitch, level : Level) -> Bool {
  self.current.allows(level)
}

///|
priv struct LevelSwitchLogger {
  inner : &Logger
  switch : LevelSwitch
}

///|
impl Logger for LevelSwitchLogger with fn enabled(self, level) {
  self.switch.allows(level) && self.inner.enabled(level)
}

///|
impl Logger for LevelSwitchLogger with fn enabled_for(self, category, level) {
  self.switch.allows(level) && self.inner.enabled_for(category, level)
}

///|
impl Logger for LevelSwitchLogger with fn log(self, event) {
  if Logger::enabled_for(self, event.category, event.level) {
    self.inner.log(event)
  }
}

///|
/// Wrap `logger` with a live `LevelSwitch`. Updates to `switch` take effect on
/// the next level check and log call.
pub fn min_level_switch(logger : &Logger, switch : LevelSwitch) -> &Logger {
  LevelSwitchLogger::{ inner: logger, switch, }
}

///|
/// A mutable handle holding an immutable `FilterRules` snapshot. Loggers wrapped
/// with `filter_switch` and sessions bound to the switch observe updates on the
/// next level check and log call without rebuilding derived loggers.
pub struct FilterSwitch {
  priv mut current : FilterRules
}

///|
/// Make a `FilterSwitch` initialized to `initial`.
pub fn FilterSwitch::new(
  initial~ : FilterRules = FilterRules::new(),
) -> FilterSwitch {
  { current: initial, }
}

///|
/// Read the current `FilterRules` snapshot.
pub fn FilterSwitch::get(self : FilterSwitch) -> FilterRules {
  self.current
}

///|
/// Replace the current `FilterRules` snapshot with `next`.
pub fn FilterSwitch::set(self : FilterSwitch, next : FilterRules) -> Unit {
  self.current = next
}

///|
/// Whether the current rules accept an event with `category` and `level`.
pub fn FilterSwitch::allows(
  self : FilterSwitch,
  category : String?,
  level : Level,
) -> Bool {
  self.current.allows(category, level)
}

///|
priv struct FilterSwitchLogger {
  inner : &Logger
  switch : FilterSwitch
}

///|
impl Logger for FilterSwitchLogger with fn enabled(self, level) {
  self.switch.allows(None, level) && self.inner.enabled(level)
}

///|
impl Logger for FilterSwitchLogger with fn enabled_for(self, category, level) {
  self.switch.allows(category, level) && self.inner.enabled_for(category, level)
}

///|
impl Logger for FilterSwitchLogger with fn log(self, event) {
  if Logger::enabled_for(self, event.category, event.level) {
    self.inner.log(event)
  }
}

///|
/// Wrap `logger` with a live `FilterSwitch`. Updates to `switch` take effect on
/// the next level check and log call for all derived loggers.
pub fn filter_switch(logger : &Logger, switch : FilterSwitch) -> &Logger {
  FilterSwitchLogger::{ inner: logger, switch, }
}
