///|
/// A checked capacity limit for a `DiagnosticBag`.
#derive(Eq, Compare, Hash, Debug)
pub struct BagLimit {
  priv max : Int32?
}

///|
/// Return an unlimited bag capacity.
pub fn BagLimit::unlimited() -> BagLimit {
  { max: None, }
}

///|
/// Parse a positive maximum diagnostic count.
pub fn BagLimit::max_count(count : Int32) -> BagLimit raise DiagnosticError {
  if count < 1 {
    raise InvalidDiagnostic(
      input=count.to_string(),
      rule=NonPositiveBagLimit(count),
    )
  }
  { max: Some(count), }
}

///|
/// Return the maximum count, or `None` when unlimited.
pub fn BagLimit::limit(self : BagLimit) -> Int32? {
  self.max
}

///|
/// Immutable counts of diagnostics by severity and suppression status.
#derive(Eq, Debug)
pub struct SeverityCounts {
  priv error : Int32
  priv danger : Int32
  priv warning : Int32
  priv info : Int32
  priv hint : Int32
  priv suppressed : Int32
}

///|
/// Return the count of active (unsuppressed) `Error` diagnostics.
pub fn SeverityCounts::error(self : SeverityCounts) -> Int32 {
  self.error
}

///|
/// Return the count of active (unsuppressed) `Danger` diagnostics.
pub fn SeverityCounts::danger(self : SeverityCounts) -> Int32 {
  self.danger
}

///|
/// Return the count of active (unsuppressed) `Warning` diagnostics.
pub fn SeverityCounts::warning(self : SeverityCounts) -> Int32 {
  self.warning
}

///|
/// Return the count of active (unsuppressed) `Info` diagnostics.
pub fn SeverityCounts::info(self : SeverityCounts) -> Int32 {
  self.info
}

///|
/// Return the count of active (unsuppressed) `Hint` diagnostics.
pub fn SeverityCounts::hint(self : SeverityCounts) -> Int32 {
  self.hint
}

///|
/// Return the count of suppressed diagnostics.
pub fn SeverityCounts::suppressed(self : SeverityCounts) -> Int32 {
  self.suppressed
}

///|
/// Return the total count of retained diagnostics (active + suppressed).
pub fn SeverityCounts::total(self : SeverityCounts) -> Int32 {
  self.error +
  self.danger +
  self.warning +
  self.info +
  self.hint +
  self.suppressed
}

///|
/// An immutable, bounded, completeness-tracking collection of diagnostics.
#derive(Eq, Debug)
pub struct DiagnosticBag {
  priv items : ReadOnlyArray[Diagnostic]
  priv limit : BagLimit
  priv dropped : Int32
  priv dropped_failing : Bool
}

///|
/// Create an empty diagnostic bag with the given limit (unlimited by default).
pub fn DiagnosticBag::empty(
  limit~ : BagLimit = BagLimit::unlimited(),
) -> DiagnosticBag {
  { items: [], limit, dropped: 0, dropped_failing: false, }
}

///|
/// Create a diagnostic bag populated from an array, applying `limit`.
pub fn DiagnosticBag::from_array(
  diagnostics : ReadOnlyArray[Diagnostic],
  limit~ : BagLimit = BagLimit::unlimited(),
) -> DiagnosticBag {
  DiagnosticBag::empty(limit~).push_all(diagnostics)
}

///|
/// Reconstruct a `DiagnosticBag` from transported or serialized parts,
/// enforcing bag capacity, dropped-count, and dropped-error invariants.
pub fn DiagnosticBag::from_parts(
  diagnostics : ReadOnlyArray[Diagnostic],
  limit~ : BagLimit = BagLimit::unlimited(),
  dropped_count~ : Int32 = 0,
  dropped_errors~ : Bool = false,
) -> DiagnosticBag raise DiagnosticError {
  if dropped_count < 0 {
    raise InvalidDiagnostic(
      input=dropped_count.to_string(),
      rule=NegativeDroppedCount(dropped_count),
    )
  }
  if dropped_errors && dropped_count == 0 {
    raise InvalidDiagnostic(
      input="dropped_errors=true, dropped_count=0",
      rule=DroppedErrorsWithoutDrops,
    )
  }
  match limit.max {
    None =>
      if dropped_count > 0 {
        raise InvalidDiagnostic(
          input=dropped_count.to_string(),
          rule=DroppedWithoutLimit(dropped_count),
        )
      }
    Some(cap) =>
      if diagnostics.length() > cap {
        raise InvalidDiagnostic(
          input=diagnostics.length().to_string(),
          rule=ItemsExceedBagLimit(count=diagnostics.length(), limit=cap),
        )
      }
  }
  {
    items: diagnostics,
    limit,
    dropped: dropped_count,
    dropped_failing: dropped_errors,
  }
}

///|
/// Return a new bag with `diagnostic` added, or recorded as dropped when full.
pub fn DiagnosticBag::push(
  self : DiagnosticBag,
  diagnostic : Diagnostic,
) -> DiagnosticBag {
  match self.limit.max {
    Some(cap) if self.items.length() >= cap =>
      {
        ..self,
        dropped: self.dropped + 1,
        dropped_failing: self.dropped_failing || diagnostic.is_active_error(),
      }
    _ => { ..self, items: append_readonly(self.items, diagnostic), }
  }
}

///|
/// Return a new bag with every diagnostic in `diagnostics` pushed in order.
pub fn DiagnosticBag::push_all(
  self : DiagnosticBag,
  diagnostics : ReadOnlyArray[Diagnostic],
) -> DiagnosticBag {
  let buf : Array[Diagnostic] = []
  for item in self.items {
    buf.push(item)
  }
  let mut dropped = self.dropped
  let mut dropped_failing = self.dropped_failing
  for diag in diagnostics {
    match self.limit.max {
      Some(cap) if buf.length() >= cap => {
        dropped = dropped + 1
        if diag.is_active_error() {
          dropped_failing = true
        }
      }
      _ => buf.push(diag)
    }
  }
  {
    items: ReadOnlyArray::from_array(buf),
    limit: self.limit,
    dropped,
    dropped_failing,
  }
}

///|
/// Return the retained diagnostics in order.
pub fn DiagnosticBag::diagnostics(
  self : DiagnosticBag,
) -> ReadOnlyArray[Diagnostic] {
  self.items
}

///|
/// Return the configured capacity limit.
pub fn DiagnosticBag::limit(self : DiagnosticBag) -> BagLimit {
  self.limit
}

///|
/// Return how many diagnostics were dropped due to the bag limit.
pub fn DiagnosticBag::dropped_count(self : DiagnosticBag) -> Int32 {
  self.dropped
}

///|
/// Return true when any active (unsuppressed) failing diagnostic (`Error` or
/// `Danger`) was dropped after reaching the bag limit.
pub fn DiagnosticBag::has_dropped_errors(self : DiagnosticBag) -> Bool {
  self.dropped_failing
}

///|
/// Return true when no diagnostics were dropped (`dropped_count() == 0`).
pub fn DiagnosticBag::is_complete(self : DiagnosticBag) -> Bool {
  self.dropped == 0
}

///|
/// Return true when no diagnostics are retained.
pub fn DiagnosticBag::is_empty(self : DiagnosticBag) -> Bool {
  self.items.is_empty()
}

///|
/// Return the number of retained diagnostics.
pub fn DiagnosticBag::length(self : DiagnosticBag) -> Int32 {
  self.items.length()
}

///|
/// Return true when any active (unsuppressed) `Error` or `Danger` diagnostic
/// was recorded (including any failing diagnostic dropped after reaching the limit).
pub fn DiagnosticBag::has_errors(self : DiagnosticBag) -> Bool {
  if self.dropped_failing {
    return true
  }
  for diag in self.items {
    if diag.is_active_error() {
      return true
    }
  }
  false
}

///|
/// Count retained diagnostics by active severity and suppression state.
pub fn DiagnosticBag::counts(self : DiagnosticBag) -> SeverityCounts {
  let mut error : Int32 = 0
  let mut danger : Int32 = 0
  let mut warning : Int32 = 0
  let mut info : Int32 = 0
  let mut hint : Int32 = 0
  let mut suppressed : Int32 = 0
  for diag in self.items {
    if diag.is_suppressed() {
      suppressed = suppressed + 1
    } else {
      match diag.severity {
        Error => error = error + 1
        Danger => danger = danger + 1
        Warning => warning = warning + 1
        Info => info = info + 1
        Hint => hint = hint + 1
      }
    }
  }
  { error, danger, warning, info, hint, suppressed, }
}

///|
fn compare_diagnostics(a : Diagnostic, b : Diagnostic) -> Int32 {
  let loc_a = match a.effective_primary() {
    Some(loc) => loc.summary()
    None => ""
  }
  let loc_b = match b.effective_primary() {
    Some(loc) => loc.summary()
    None => ""
  }
  let c_loc = loc_a.compare(loc_b)
  if c_loc != 0 {
    return c_loc
  }
  // Higher severity first
  let c_sev = Compare::compare(b.severity, a.severity)
  if c_sev != 0 {
    return c_sev
  }
  let c_code = Compare::compare(a.code, b.code)
  if c_code != 0 {
    return c_code
  }
  a.message.compare(b.message)
}

///|
/// Return a new bag with retained diagnostics sorted deterministically by
/// location summary, descending severity, code, and message.
pub fn DiagnosticBag::sorted(self : DiagnosticBag) -> DiagnosticBag {
  let buf : Array[Diagnostic] = []
  for item in self.items {
    buf.push(item)
  }
  buf.sort_by(compare_diagnostics)
  { ..self, items: ReadOnlyArray::from_array(buf), }
}

///|
/// Return a new bag keeping only the first retained diagnostic for each key
/// returned by `key_fn`.
pub fn DiagnosticBag::dedup_by(
  self : DiagnosticBag,
  key_fn : (Diagnostic) -> String,
) -> DiagnosticBag {
  let seen : Map[String, Bool] = Map([])
  let buf : Array[Diagnostic] = []
  for item in self.items {
    let key = key_fn(item)
    if !seen.contains(key) {
      seen[key] = true
      buf.push(item)
    }
  }
  { ..self, items: ReadOnlyArray::from_array(buf), }
}
