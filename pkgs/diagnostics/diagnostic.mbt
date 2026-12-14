///|
/// The visual and semantic emphasis of a diagnostic label.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum LabelStyle {
  /// The primary location causing the diagnostic.
  Primary
  /// A related or contextual location.
  Secondary
}

///|
/// A labeled location attached to a diagnostic (may target any `Location` kind).
#derive(Eq, Compare, Hash, Debug)
pub struct Label {
  priv style : LabelStyle
  priv location : @location.Location
  priv message : String?
}

///|
/// Construct a label with explicit style, location, and optional message.
pub fn Label::new(
  style~ : LabelStyle,
  location~ : @location.Location,
  message? : String,
) -> Label {
  { style, location, message, }
}

///|
/// Construct a primary label.
pub fn Label::primary(
  location : @location.Location,
  message? : String,
) -> Label {
  { style: Primary, location, message, }
}

///|
/// Construct a secondary (related) label.
pub fn Label::secondary(
  location : @location.Location,
  message? : String,
) -> Label {
  { style: Secondary, location, message, }
}

///|
/// Return the label style.
pub fn Label::style(self : Label) -> LabelStyle {
  self.style
}

///|
/// Return the attached location.
pub fn Label::location(self : Label) -> @location.Location {
  self.location
}

///|
/// Return the optional label message.
pub fn Label::message(self : Label) -> String? {
  self.message
}

///|
/// Confidence level for applying a suggested fix automatically.
#derive(Eq, Compare, Hash, Debug)
pub(all) enum Applicability {
  /// Safe to apply automatically without user edits.
  MachineApplicable
  /// Likely helpful, though it may change semantics and should be reviewed.
  MaybeIncorrect
  /// Contains placeholders that a user must fill in (for example step stubs).
  HasPlaceholders
  /// Applicability is unknown or unspecified.
  Unspecified
}

///|
pub impl Show for Applicability with fn output(self, logger) {
  logger.write_string(
    match self {
      MachineApplicable => "machine-applicable"
      MaybeIncorrect => "maybe-incorrect"
      HasPlaceholders => "has-placeholders"
      Unspecified => "unspecified"
    },
  )
}

///|
/// A single source text replacement belonging to a `Suggestion`.
#derive(Eq, Compare, Hash, Debug)
pub struct TextEdit {
  priv location : @location.SourceLocation
  priv replacement : String
}

///|
/// Construct a source text edit.
pub fn TextEdit::new(
  location : @location.SourceLocation,
  replacement~ : String,
) -> TextEdit {
  { location, replacement, }
}

///|
/// Return the source location replaced by this edit.
pub fn TextEdit::location(self : TextEdit) -> @location.SourceLocation {
  self.location
}

///|
/// Return the replacement text (empty string means deletion).
pub fn TextEdit::replacement(self : TextEdit) -> String {
  self.replacement
}

///|
/// A structured fix suggestion carrying text edits and/or an illustrative snippet.
#derive(Eq, Compare, Hash, Debug)
pub struct Suggestion {
  priv message : String
  priv applicability : Applicability
  priv edits : ReadOnlyArray[TextEdit]
  priv snippet : String?
}

///|
/// Construct an immutable fix suggestion.
pub fn Suggestion::new(
  message~ : String,
  applicability~ : Applicability = Unspecified,
  edits~ : ReadOnlyArray[TextEdit] = [],
  snippet? : String,
) -> Suggestion {
  { message, applicability, edits, snippet, }
}

///|
/// Return the suggestion description.
pub fn Suggestion::message(self : Suggestion) -> String {
  self.message
}

///|
/// Return the applicability level.
pub fn Suggestion::applicability(self : Suggestion) -> Applicability {
  self.applicability
}

///|
/// Return the immutable list of source text edits.
pub fn Suggestion::edits(self : Suggestion) -> ReadOnlyArray[TextEdit] {
  self.edits
}

///|
/// Return the optional code or step snippet.
pub fn Suggestion::snippet(self : Suggestion) -> String? {
  self.snippet
}

///|
fn[T] append_readonly(items : ReadOnlyArray[T], item : T) -> ReadOnlyArray[T] {
  let buf : Array[T] = []
  for x in items {
    buf.push(x)
  }
  buf.push(item)
  ReadOnlyArray::from_array(buf)
}

///|
fn[T] extend_readonly(
  items : ReadOnlyArray[T],
  extra : ReadOnlyArray[T],
) -> ReadOnlyArray[T] {
  let buf : Array[T] = []
  for x in items {
    buf.push(x)
  }
  for x in extra {
    buf.push(x)
  }
  ReadOnlyArray::from_array(buf)
}

///|
/// An immutable structured diagnostic shared across compilers, parsers,
/// validators, and protocol tools. Message, title, note, help, and example
/// fields are free-form human text with no syntax rules.
#derive(Eq, Debug)
pub struct Diagnostic {
  priv code : Code
  priv severity : Severity
  priv title : String
  priv message : String
  priv stage : Stage?
  priv primary : @location.Location?
  priv labels : ReadOnlyArray[Label]
  priv notes : ReadOnlyArray[String]
  priv help : ReadOnlyArray[String]
  priv examples : ReadOnlyArray[String]
  priv suggestions : ReadOnlyArray[Suggestion]
  priv suppression : Suppression?
  priv data : Json?
}

///|
/// Construct a new immutable diagnostic with required `code`, `severity`, and `message`.
pub fn Diagnostic::new(
  code~ : Code,
  severity~ : Severity,
  message~ : String,
  title~ : String = "",
  stage? : Stage,
  primary? : @location.Location,
) -> Diagnostic {
  {
    code,
    severity,
    title,
    message,
    stage,
    primary,
    labels: [],
    notes: [],
    help: [],
    examples: [],
    suggestions: [],
    suppression: None,
    data: None,
  }
}

///|
/// Return a copy with an updated short headline title.
pub fn Diagnostic::with_title(self : Diagnostic, title : String) -> Diagnostic {
  { ..self, title, }
}

///|
/// Return a copy with an updated stage or producer name.
pub fn Diagnostic::with_stage(self : Diagnostic, stage : Stage) -> Diagnostic {
  { ..self, stage: Some(stage), }
}

///|
/// Return a copy with an updated primary location.
pub fn Diagnostic::with_primary(
  self : Diagnostic,
  location : @location.Location,
) -> Diagnostic {
  { ..self, primary: Some(location), }
}

///|
/// Return a copy with one additional label appended.
pub fn Diagnostic::with_label(self : Diagnostic, label : Label) -> Diagnostic {
  { ..self, labels: append_readonly(self.labels, label), }
}

///|
/// Return a copy with multiple labels appended.
pub fn Diagnostic::with_labels(
  self : Diagnostic,
  labels : ReadOnlyArray[Label],
) -> Diagnostic {
  { ..self, labels: extend_readonly(self.labels, labels), }
}

///|
/// Return a copy with one note appended.
pub fn Diagnostic::with_note(self : Diagnostic, note : String) -> Diagnostic {
  { ..self, notes: append_readonly(self.notes, note), }
}

///|
/// Return a copy with one help/hint line appended.
pub fn Diagnostic::with_help(self : Diagnostic, help : String) -> Diagnostic {
  { ..self, help: append_readonly(self.help, help), }
}

///|
/// Return a copy with one example snippet appended.
pub fn Diagnostic::with_example(
  self : Diagnostic,
  example : String,
) -> Diagnostic {
  { ..self, examples: append_readonly(self.examples, example), }
}

///|
/// Return a copy with one fix suggestion appended.
pub fn Diagnostic::with_suggestion(
  self : Diagnostic,
  suggestion : Suggestion,
) -> Diagnostic {
  { ..self, suggestions: append_readonly(self.suggestions, suggestion), }
}

///|
fn clone_json(value : Json) -> Json {
  match value {
    Null | True | False | Number(_) | String(_) => value
    Array(items) => {
      let copy : Array[Json] = []
      for item in items {
        copy.push(clone_json(item))
      }
      Json::array(copy)
    }
    Object(entries) => {
      let copy : Map[String, Json] = Map([])
      for k, v in entries {
        copy[k] = clone_json(v)
      }
      Json::object(copy)
    }
  }
}

///|
/// Return a copy with machine-readable `Json` metadata attached.
/// Deep-copies mutable JSON arrays and objects so external mutation cannot
/// affect the diagnostic.
pub fn Diagnostic::with_data(self : Diagnostic, data : Json) -> Diagnostic {
  { ..self, data: Some(clone_json(data)), }
}

///|
/// Return a copy with an updated severity.
pub fn Diagnostic::with_severity(
  self : Diagnostic,
  severity : Severity,
) -> Diagnostic {
  { ..self, severity, }
}

///|
/// Return a copy marked suppressed while keeping its original `Severity` intact.
pub fn Diagnostic::with_suppression(
  self : Diagnostic,
  suppression : Suppression,
) -> Diagnostic {
  { ..self, suppression: Some(suppression), }
}

///|
/// Return a copy with any suppression cleared.
pub fn Diagnostic::clear_suppression(self : Diagnostic) -> Diagnostic {
  { ..self, suppression: None, }
}

///|
/// Return the diagnostic code.
pub fn Diagnostic::code(self : Diagnostic) -> Code {
  self.code
}

///|
/// Return the diagnostic severity (preserved even when suppressed).
pub fn Diagnostic::severity(self : Diagnostic) -> Severity {
  self.severity
}

///|
/// Return the optional headline title (empty string when unset).
pub fn Diagnostic::title(self : Diagnostic) -> String {
  self.title
}

///|
/// Return the primary diagnostic message.
pub fn Diagnostic::message(self : Diagnostic) -> String {
  self.message
}

///|
/// Return the optional stage or producer name.
pub fn Diagnostic::stage(self : Diagnostic) -> Stage? {
  self.stage
}

///|
/// Return the optional primary location.
pub fn Diagnostic::primary(self : Diagnostic) -> @location.Location? {
  self.primary
}

///|
/// Return all attached labels.
pub fn Diagnostic::labels(self : Diagnostic) -> ReadOnlyArray[Label] {
  self.labels
}

///|
/// Return all attached notes.
pub fn Diagnostic::notes(self : Diagnostic) -> ReadOnlyArray[String] {
  self.notes
}

///|
/// Return all attached help messages.
pub fn Diagnostic::help(self : Diagnostic) -> ReadOnlyArray[String] {
  self.help
}

///|
/// Return all attached examples.
pub fn Diagnostic::examples(self : Diagnostic) -> ReadOnlyArray[String] {
  self.examples
}

///|
/// Return all attached fix suggestions.
pub fn Diagnostic::suggestions(self : Diagnostic) -> ReadOnlyArray[Suggestion] {
  self.suggestions
}

///|
/// Return the optional orthogonal suppression record.
pub fn Diagnostic::suppression(self : Diagnostic) -> Suppression? {
  self.suppression
}

///|
/// Return a defensive copy of the optional structured `Json` payload.
pub fn Diagnostic::data(self : Diagnostic) -> Json? {
  match self.data {
    Some(d) => Some(clone_json(d))
    None => None
  }
}

///|
/// Return true when this diagnostic is suppressed.
pub fn Diagnostic::is_suppressed(self : Diagnostic) -> Bool {
  self.suppression is Some(_)
}

///|
/// Return true when this diagnostic is not suppressed and has failing severity (`Error` or `Danger`).
pub fn Diagnostic::is_active_error(self : Diagnostic) -> Bool {
  !self.is_suppressed() && self.severity.is_failing()
}

///|
/// Return the effective primary location: `primary` if set, otherwise the first
/// `Primary` label's location, otherwise the first label's location.
pub fn Diagnostic::effective_primary(self : Diagnostic) -> @location.Location? {
  if self.primary is Some(loc) {
    return Some(loc)
  }
  for label in self.labels {
    if label.style is Primary {
      return Some(label.location)
    }
  }
  if self.labels.length() > 0 {
    Some(self.labels[0].location)
  } else {
    None
  }
}
