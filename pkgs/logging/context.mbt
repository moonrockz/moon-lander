///|
priv struct WithProperties {
  inner : &Logger
  entries : Array[(String, Json)]
}

///|
impl Logger for WithProperties with fn enabled(self, level) {
  self.inner.enabled(level)
}

///|
impl Logger for WithProperties with fn enabled_for(self, category, level) {
  self.inner.enabled_for(category, level)
}

///|
impl Logger for WithProperties with fn log(self, event) {
  if self.inner.enabled_for(event.category, event.level) {
    if self.entries.is_empty() {
      self.inner.log(event)
    } else {
      let combined : Array[(String, Json)] = []
      for entry in self.entries {
        combined.push((entry.0, copy_json(entry.1)))
      }
      for entry in event.context_props {
        combined.push(entry)
      }
      self.inner.log({ ..event, context_props: combined, })
    }
  }
}

///|
/// Wrap `logger` with one structured context property `(name, value)`. The
/// value is deep-copied at wrap time so later mutations do not affect the
/// wrapper. Context properties stay separate from template hole rendering and
/// are ordered outer-to-inner.
pub fn with_property(logger : &Logger, name : String, value : Json) -> &Logger {
  WithProperties::{ inner: logger, entries: [(name, copy_json(value))], }
}

///|
/// Wrap `logger` with structured context `properties`. All values are
/// deep-copied at wrap time. Context properties stay separate from template
/// hole rendering and are ordered outer-to-inner.
pub fn with_properties(
  logger : &Logger,
  properties : Array[(String, Json)],
) -> &Logger {
  WithProperties::{
    inner: logger,
    entries: properties.map(entry => (entry.0, copy_json(entry.1))),
  }
}

///|
/// Run `body` with a logger enriched by `properties`. Preserves whether `body`
/// raises an error so non-raising callers pay no error effect.
pub fn[T] scoped(
  logger : &Logger,
  properties : Array[(String, Json)],
  body : (&Logger) -> T raise?,
) -> T raise? {
  body(with_properties(logger, properties))
}
