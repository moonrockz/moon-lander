///|
/// A pure lookup boundary from `SourceId` to indexed `SourceText`.
/// Renderers and LSP codecs consume this trait without performing filesystem I/O.
pub trait SourceProvider {
  /// Return the indexed source text for `id`, or `None` when absent.
  fn get_source(Self, SourceId) -> SourceText?
}

///|
/// An immutable in-memory map implementing `SourceProvider`.
#derive(Eq, Debug)
pub struct SourceMap {
  priv entries : Map[SourceId, SourceText]
}

///|
/// Create an empty `SourceMap`.
pub fn SourceMap::empty() -> SourceMap {
  { entries: Map([]), }
}

///|
/// Return a new `SourceMap` with `id` mapped to `source`, leaving earlier values unchanged.
pub fn SourceMap::with_source(
  self : SourceMap,
  id : SourceId,
  source : SourceText,
) -> SourceMap {
  let next : Map[SourceId, SourceText] = Map([])
  for k, v in self.entries {
    next[k] = v
  }
  next[id] = source
  { entries: next, }
}

///|
/// Return a new `SourceMap` with `id` mapped to an indexed copy of `text`.
pub fn SourceMap::with_text(
  self : SourceMap,
  id : SourceId,
  text : String,
) -> SourceMap {
  self.with_source(id, SourceText::new(text))
}

///|
/// Look up `id` in this map.
pub fn SourceMap::get(self : SourceMap, id : SourceId) -> SourceText? {
  self.entries.get(id)
}

///|
/// Return true when `id` is present in this map.
pub fn SourceMap::contains(self : SourceMap, id : SourceId) -> Bool {
  self.entries.contains(id)
}

///|
/// Return the number of registered sources.
pub fn SourceMap::length(self : SourceMap) -> Int32 {
  self.entries.length()
}

///|
pub impl SourceProvider for SourceMap with fn get_source(self, id) {
  self.entries.get(id)
}
