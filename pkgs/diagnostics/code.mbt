///|
fn is_code_ident_char(ch : Char) -> Bool {
  (ch >= 'a' && ch <= 'z') ||
  (ch >= 'A' && ch <= 'Z') ||
  (ch >= '0' && ch <= '9') ||
  ch == '_'
}

///|
fn is_code_separator(ch : Char) -> Bool {
  ch == '.' || ch == '-'
}

///|
/// A checked stable diagnostic code supporting both hyphen-prefixed codes
/// (`SM-SCAN-001`, `KR-PARSE-012`, `GL-PARSE-001`) and dot-hierarchical codes
/// (`morphir.naming.collision`, `EmitEachSelector.Unused`).
#derive(Eq, Compare, Hash, Debug)
pub struct Code {
  priv text : String
}

///|
/// Parse a diagnostic code at a boundary.
pub fn Code::parse(text : String) -> Code raise DiagnosticError {
  if text.is_empty() {
    raise InvalidDiagnostic(input=text, rule=EmptyCode)
  }
  let mut prev_sep = false
  let mut idx : Int32 = 0
  let mut last_ch : Char = ' '
  for ch in text {
    if is_code_separator(ch) {
      if idx == 0 {
        raise InvalidDiagnostic(input=text, rule=LeadingSeparator(ch))
      }
      if prev_sep {
        raise InvalidDiagnostic(input=text, rule=ConsecutiveSeparator)
      }
      prev_sep = true
    } else if is_code_ident_char(ch) {
      prev_sep = false
    } else {
      raise InvalidDiagnostic(input=text, rule=InvalidCodeCharacter(ch))
    }
    last_ch = ch
    idx = idx + 1
  }
  if prev_sep {
    raise InvalidDiagnostic(input=text, rule=TrailingSeparator(last_ch))
  }
  { text, }
}

///|
/// Return the underlying code string.
pub fn Code::as_str(self : Code) -> String {
  self.text
}

///|
/// Return true when `self` equals `prefix` or is a descendant separated by `.` or `-`.
pub fn Code::matches_prefix(self : Code, prefix : Code) -> Bool {
  if self.text == prefix.text {
    return true
  }
  let plen = prefix.text.length()
  if self.text.length() <= plen || !self.text.has_prefix(prefix.text) {
    return false
  }
  let boundary = self.text.code_unit_at(plen).to_int()
  boundary == 0x2E || boundary == 0x2D
}

///|
pub impl Show for Code with fn output(self, logger) {
  logger.write_string(self.text)
}

///|
pub extend Code with Show::{to_string}

///|
/// A checked suppression or override pattern matching an exact code or a
/// hierarchical namespace prefix (`EmitEachSelector`, `EmitEachSelector.*`,
/// `SM-SCAN-*`, `morphir.naming.*`).
#derive(Eq, Compare, Hash, Debug)
pub struct SuppressionRule {
  priv pattern : String
  priv base : Code
  priv wildcard : Bool
}

///|
/// Parse a suppression or override rule pattern at a boundary.
pub fn SuppressionRule::parse(
  pattern : String,
) -> SuppressionRule raise DiagnosticError {
  if pattern.is_empty() {
    raise InvalidDiagnostic(input=pattern, rule=EmptySuppressionRule)
  }
  if pattern.has_suffix(".*") || pattern.has_suffix("-*") {
    let base_text = pattern[:pattern.length() - 2].to_owned()
    if base_text.contains("*") {
      raise InvalidDiagnostic(input=pattern, rule=InvalidWildcardPlacement)
    }
    let base = Code::parse(base_text)
    { pattern, base, wildcard: true, }
  } else if pattern.contains("*") {
    raise InvalidDiagnostic(input=pattern, rule=InvalidWildcardPlacement)
  } else {
    let base = Code::parse(pattern)
    { pattern, base, wildcard: false, }
  }
}

///|
/// Construct a rule targeting one exact code (and its hierarchical children).
pub fn SuppressionRule::from_code(code : Code) -> SuppressionRule {
  { pattern: code.text, base: code, wildcard: false, }
}

///|
/// Return the original pattern string.
pub fn SuppressionRule::pattern(self : SuppressionRule) -> String {
  self.pattern
}

///|
/// Return the base code or namespace prefix of this rule.
pub fn SuppressionRule::base_code(self : SuppressionRule) -> Code {
  self.base
}

///|
/// Return true when this rule was written with a trailing wildcard (`.*` or `-*`).
pub fn SuppressionRule::is_wildcard(self : SuppressionRule) -> Bool {
  self.wildcard
}

///|
/// Return true when `code` matches this rule at a separator boundary.
pub fn SuppressionRule::matches(self : SuppressionRule, code : Code) -> Bool {
  code.matches_prefix(self.base)
}

///|
pub impl Show for SuppressionRule with fn output(self, logger) {
  logger.write_string(self.pattern)
}

///|
pub extend SuppressionRule with Show::{to_string}

///|
/// A checked non-empty stage or producer name (for example `smithy-syntax`,
/// `gleam-parser`, `morphir-ir`).
#derive(Eq, Compare, Hash, Debug)
pub struct Stage {
  priv text : String
}

///|
/// Parse a stage or producer name at a boundary.
pub fn Stage::parse(text : String) -> Stage raise DiagnosticError {
  if text.is_empty() {
    raise InvalidDiagnostic(input=text, rule=EmptyStage)
  }
  for ch in text {
    let cp = ch.to_int()
    if cp < 0x20 || cp == 0x7F {
      raise InvalidDiagnostic(input=text, rule=ControlCharacterInStage(ch))
    }
  }
  { text, }
}

///|
/// Return the underlying stage name.
pub fn Stage::as_str(self : Stage) -> String {
  self.text
}

///|
pub impl Show for Stage with fn output(self, logger) {
  logger.write_string(self.text)
}

///|
pub extend Stage with Show::{to_string}
