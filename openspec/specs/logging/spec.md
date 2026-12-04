# logging Specification

## Purpose
Give MoonBit applications and libraries one logging abstraction, in the style of
.NET `Microsoft.Extensions.Logging` and Serilog. Library code writes structured
events through it, and the application brings the backend that receives them.

## Requirements

### Requirement: Bring-your-own logger
The root package of the logging module SHALL define one public open trait that
any package can implement to receive log events. The trait SHALL have one
required operation that receives an event, one level check with a default that
enables all levels, and one category-aware level check (`enabled_for`) with a
default that delegates to the level check. A value of a type that implements the
trait SHALL be usable everywhere the package accepts a logger, the same as a
built-in logger.

#### Scenario: Application logger receives events
- **WHEN** an application defines its own type that implements only the required operation, and writes an `Information` event through a value of that type
- **THEN** the application type receives that event with its level, template, and property values unchanged

#### Scenario: Default level check enables all levels
- **WHEN** an application logger does not implement the level check, and code writes one event at each of the six levels
- **THEN** the application logger receives six events

#### Scenario: Default category-aware check delegates to enabled
- **WHEN** an application logger implements only `enabled` (enabling `Warning` and higher) and does not implement `enabled_for`, and a caller checks `enabled_for` with category `Some("morphir.build")` for `Debug` and `Warning`
- **THEN** `enabled_for` returns `false` for `Debug` and `true` for `Warning`

#### Scenario: Library code does not know the backend
- **WHEN** a library function takes a logger value and writes an event, and a test calls it one time with an application logger and one time with the in-memory logger
- **THEN** each logger receives the same event

### Requirement: Log levels
The package SHALL define six log levels in this order, from lowest to highest:
`Trace`, `Debug`, `Information`, `Warning`, `Error`, `Critical`. Levels SHALL
compare by this order.

#### Scenario: Level order
- **WHEN** a test compares `Debug` with `Warning`, and `Critical` with `Error`
- **THEN** `Debug` is lower than `Warning`, and `Critical` is higher than `Error`

### Requirement: Level methods
The package SHALL give one method for each level on a logger value. Each method
SHALL take a message template, positional argument values, and an optional error,
and SHALL write one event at its level.

#### Scenario: Warning method writes a warning event
- **WHEN** code calls the warning method with the template `"Disk {Name} is low"` and the argument `"C"`
- **THEN** the logger receives one event with level `Warning`, template `"Disk {Name} is low"`, and property `Name` equal to the text `"C"`

#### Scenario: Error method keeps the error value
- **WHEN** code calls the error method with the template `"Load failed"`, no arguments, and an application error value
- **THEN** the event holds that error value, and the event has no properties

### Requirement: Level check before event construction
A level method SHALL ask the logger whether its level is enabled before it parses
the template or builds an event. For a disabled level, the method SHALL not parse
the template, SHALL not build an event, and SHALL not call the receive operation.

#### Scenario: Disabled level builds no event
- **WHEN** an application logger enables only `Warning` and higher, counts each call to its receive operation, and code calls the debug method
- **THEN** the receive operation count stays zero

#### Scenario: Enabled level builds the event
- **WHEN** the same application logger gets a call to the error method
- **THEN** the receive operation count becomes one

### Requirement: Structured log events
A log event SHALL be an immutable value that holds the level, an optional
category, the message template text, the template-bound property values as an
ordered list of name and value pairs, optional enriched context property values
as an ordered list of name and value pairs, and an optional error. Property and
context values SHALL be structured JSON values, not text.

#### Scenario: Event keeps a number as a number
- **WHEN** code writes the template `"Loaded {Count} files"` with the argument `3`
- **THEN** the event property `Count` is the JSON number 3, not the text `"3"`

#### Scenario: Event keeps a nested value
- **WHEN** code writes the template `"Saved {Order}"` with a JSON object argument that holds the fields `id` and `total`
- **THEN** the event property `Order` is the same JSON object with both fields

#### Scenario: A change to the read properties does not change the event
- **WHEN** a reader of a kept event removes all its properties, and changes a JSON object in a property value
- **THEN** the next read of the same event gives the original properties and the original message

#### Scenario: A change to an argument does not change the event
- **WHEN** code writes the template `"Saved {Items}"` with a JSON array argument `[1, 2]`, and then adds `3` to that array
- **THEN** the message of the kept event is `"Saved [1,2]"`

#### Scenario: A change to read context does not change the event
- **WHEN** a reader mutates an array or object returned by `context()` or `all_properties()`
- **THEN** the next read of the same event returns the original context values unchanged

### Requirement: Message template binding
The package SHALL bind the positional arguments to the named holes of a template
in order of appearance. A hole is a name in braces. A doubled brace (`{{` or `}}`)
SHALL be a literal brace and not a hole. The bound properties SHALL be in hole
order.

#### Scenario: Two holes bind in order
- **WHEN** code writes the template `"Loaded {Count} files from {Path}"` with the arguments `3` and `"src"`
- **THEN** the event properties are `Count` equal to 3 and then `Path` equal to `"src"`

#### Scenario: Escaped braces are not holes
- **WHEN** code writes the template `"Use {{Name}} for {Value}"` with the argument `7`
- **THEN** the event has one property, `Value` equal to 7, and the rendered message is `"Use {Name} for 7"`

### Requirement: Template mismatches do not fail
A template or argument mismatch SHALL not raise an error and SHALL not drop the
event. A hole without an argument SHALL stay as its literal text in the rendered
message and SHALL give no property. An argument without a hole SHALL not appear in
the properties. A malformed hole, such as an unclosed brace or an empty name,
SHALL be literal text.

#### Scenario: Missing argument
- **WHEN** code writes the template `"From {Path} to {Target}"` with only the argument `"a"`
- **THEN** the event has one property, `Path` equal to `"a"`, and the rendered message is `"From a to {Target}"`

#### Scenario: Extra argument
- **WHEN** code writes the template `"Done {Count}"` with the arguments `1` and `2`
- **THEN** the event has one property, `Count` equal to 1, and the rendered message is `"Done 1"`

#### Scenario: Unclosed brace
- **WHEN** code writes the template `"Value {Name"` with the argument `5`
- **THEN** the event has no properties, and the rendered message is `"Value {Name"`

### Requirement: Message rendering
The package SHALL render the message text of an event by putting each bound
property value in place of its hole. A JSON string value SHALL render as its text
without quotes. Each other JSON value SHALL render as its compact JSON text.

#### Scenario: String and number values
- **WHEN** the package renders an event with the template `"Loaded {Count} files from {Path}"` and the properties `Count` equal to 3 and `Path` equal to `"src"`
- **THEN** the message text is `"Loaded 3 files from src"`

#### Scenario: Object value
- **WHEN** the package renders an event with the template `"Saved {Order}"` and the property `Order` equal to the JSON object with `id` equal to 1
- **THEN** the message text is `"Saved {\"id\":1}"`

### Requirement: Text line rendering
The package SHALL render an event as one text line: a three-letter level code in
brackets, then the category and a colon when the event has a category, then the
message text. The level codes SHALL be `TRC`, `DBG`, `INF`, `WRN`, `ERR`, and
`CRT`. When the event has an error, the package SHALL add the error text on a
second line.

#### Scenario: Line with a category
- **WHEN** the package renders an `Information` event with category `"morphir.build"` and message text `"Loaded 3 files from src"`
- **THEN** the line is `"[INF] morphir.build: Loaded 3 files from src"`

#### Scenario: Line without a category
- **WHEN** the package renders a `Warning` event with no category and message text `"Disk C is low"`
- **THEN** the line is `"[WRN] Disk C is low"`

#### Scenario: Line with an error
- **WHEN** the package renders an `Error` event with no category, message text `"Load failed"`, and an error whose text is `"NotFound"`
- **THEN** the result is `"[ERR] Load failed"`, a line break, and `"  error: NotFound"`

### Requirement: Null logger
The package SHALL give a logger that disables all levels and drops each event.

#### Scenario: Null logger drops events
- **WHEN** code writes a `Critical` event to the null logger
- **THEN** no error occurs and no other logger receives the event

### Requirement: In-memory logger
The package SHALL give an in-memory logger that keeps each event it receives, in
receive order, and lets a test read the kept events.

#### Scenario: Events kept in order
- **WHEN** code writes an `Information` event and then a `Warning` event to an in-memory logger
- **THEN** the in-memory logger gives two events, the `Information` event first

### Requirement: Minimum level filter
The package SHALL give a combinator that wraps a logger with a minimum level. The
wrapper SHALL enable a level only when the level is equal to or higher than the
minimum and the wrapped logger enables it. The wrapper SHALL pass only enabled
events to the wrapped logger.

#### Scenario: Lower levels are dropped
- **WHEN** an in-memory logger is wrapped with minimum level `Warning`, and code writes one event at each of the six levels through the wrapper
- **THEN** the in-memory logger holds three events, at `Warning`, `Error`, and `Critical`

#### Scenario: Wrapped logger can disable more
- **WHEN** an application logger that enables only `Error` and higher is wrapped with minimum level `Debug`, and code writes a `Warning` event through the wrapper
- **THEN** the application logger receives no event

### Requirement: Fan-out logger
The package SHALL give a combinator that sends each event to a list of loggers, in
list order. The fan-out SHALL enable a level when any logger in the list enables
it, and SHALL give each event only to the loggers that enable its level.

#### Scenario: Two loggers receive one event
- **WHEN** a fan-out holds two in-memory loggers and code writes one `Information` event
- **THEN** each in-memory logger holds that one event

#### Scenario: Each logger keeps its own level
- **WHEN** a fan-out holds an in-memory logger and a second in-memory logger wrapped with minimum level `Error`, and code writes a `Warning` event
- **THEN** the first logger holds the event and the second logger holds no event

### Requirement: Category wrapper
The package SHALL give a combinator that wraps a logger with a category name.
The wrapper SHALL query the inner logger's `enabled_for` with its category when
checking whether a level is enabled, before any template parsing or event
construction. The wrapper SHALL set that category on each event that has no
category yet, SHALL preserve an existing category set by an inner (call-site)
wrapper, and SHALL not change the other fields of the event.

#### Scenario: Category is set
- **WHEN** an in-memory logger is wrapped with category `"morphir.build"`, and code writes an `Information` event through the wrapper
- **THEN** the kept event has category `"morphir.build"` and the same level, template, and properties

#### Scenario: Innermost category wins in nested wrappers
- **WHEN** an in-memory logger is wrapped with category `"morphir"` and then wrapped again with category `"morphir.build"`, and code writes an `Information` event through the outer call-site wrapper
- **THEN** the kept event has category `"morphir.build"`

#### Scenario: Disabled category builds no event
- **WHEN** a counting logger is wrapped with filter rules that allow `Information` by default and `Error` for `"morphir.http"`, and code wraps that logger with category `"morphir.http"` and calls `warn`
- **THEN** the category wrapper checks `enabled_for` with `"morphir.http"` and `Warning`, builds no event, and the counting logger receives zero calls

### Requirement: Logging never fails the caller
No operation of the logging package SHALL raise an error to the code that writes
an event. The receive operation of the logger trait SHALL not be able to raise.

#### Scenario: Write has no error path
- **WHEN** a test reads the generated public interface of the package
- **THEN** no level method and no receive operation has a `raise` effect

### Requirement: Same behavior on all targets
The root package of the logging module SHALL have the same public interface and the
same behavior on `wasm`, `wasm-gc`, `js`, and `native`. It SHALL use only the
MoonBit core library, and SHALL do no I/O.

#### Scenario: Suite runs on each target
- **WHEN** the logging acceptance suite runs on each of the four targets
- **THEN** each target runs more than zero logging tests and all of them pass

#### Scenario: Interface is the same on each target
- **WHEN** the generated public interface of the package is made for each of the four targets
- **THEN** the four interfaces are the same

### Requirement: Immutable message segments for formatters

An event SHALL expose its rendered message as ordered literal and bound-value
segments. Concatenating the segment text MUST give the existing `message()`
result. Bound segments MUST retain the property's JSON type. Reads MUST give
copies of mutable values. Existing template mismatch and repeated-name rules
MUST remain unchanged.

#### Scenario: Renderers distinguish text and values

- **WHEN** an event has template `Loaded {Count} files from {Path}` and arguments `3` and `src`
- **THEN** a renderer can distinguish both bound values from the literal text and recover the message `Loaded 3 files from src`

#### Scenario: Existing template behavior is preserved

- **WHEN** events contain escaped braces, missing arguments, malformed holes, or repeated property names
- **THEN** concatenated segment text equals the existing message text in every case

#### Scenario: A renderer cannot mutate a kept event

- **WHEN** a reader changes an array or object obtained from a bound segment
- **THEN** later segment, property, and message reads return the original values

### Requirement: Level filter without unemit-able event levels
The package SHALL define a typed `LevelFilter` enum with cases `AtLeast(Level)`
and `Off`. `Level` SHALL keep only the six emit-able severity levels. A
`LevelFilter` SHALL accept a level only when it is `AtLeast(min)` and the level
is greater than or equal to `min`, and SHALL reject all levels when it is `Off`.

#### Scenario: Off rejects every level including Critical
- **WHEN** code evaluates `LevelFilter::Off` against each of the six `Level` values
- **THEN** every level is rejected

#### Scenario: AtLeast matches level order
- **WHEN** code evaluates `LevelFilter::AtLeast(Warning)` against `Information`, `Warning`, and `Error`
- **THEN** `Information` is rejected and `Warning` and `Error` are accepted

### Requirement: Category prefix rules
The package SHALL define a smart-constructed `CategoryPrefix` domain type with
a typed `FilterError` for dot-separated category prefixes, and an immutable
`FilterRules` type holding a default `LevelFilter` and prefix overrides.
`FilterRules` SHALL resolve a category by exact match or longest dot-segment
prefix match, and SHALL use its default filter when the category is absent or
matches no prefix. A prefix SHALL match only at a segment boundary.

#### Scenario: Longest dot-segment prefix wins
- **WHEN** `FilterRules` has default `Warning`, prefix `"morphir"` set to `Information`, and prefix `"morphir.build"` set to `Debug`
- **THEN** `"morphir.build.ir"` resolves to `Debug`, `"morphir.cli"` resolves to `Information`, `"morphir2"` resolves to `Warning`, and `None` resolves to `Warning`

#### Scenario: Invalid prefix is rejected at parse time
- **WHEN** code parses an empty string, a leading dot `".morphir"`, a trailing dot `"morphir."`, an empty segment `"morphir..build"`, or a prefix with whitespace or control characters as a `CategoryPrefix`
- **THEN** `CategoryPrefix::parse` raises a typed `FilterError` naming the input and broken rule

#### Scenario: Filter combinator enforces rules on enabled_for and log
- **WHEN** an in-memory logger is wrapped with `filter_rules` allowing `Information` by default, `Debug` for `"morphir.build"`, and `Off` for `"noisy"`
- **THEN** a `"morphir.build"` category wrapper receives `Debug` events, a `"noisy.worker"` wrapper drops even `Critical` events without building them, and an uncategorized write uses `Information`

### Requirement: Dynamic level and filter switches
The package SHALL provide mutable `LevelSwitch` and `FilterSwitch` handles that
wrap a `LevelFilter` or `FilterRules` snapshot and expose non-raising read and
update operations. Combinators backed by a switch SHALL observe updates on the
next level check and log call without rebuilding derived loggers, and SHALL keep
the same behavior across `wasm`, `wasm-gc`, `js`, and `native`.

#### Scenario: LevelSwitch raises and lowers verbosity live
- **WHEN** a logger is wrapped with `min_level_switch` using a `LevelSwitch` starting at `AtLeast(Warning)`, code writes a `Debug` event, updates the switch to `AtLeast(Debug)`, writes a second `Debug` event, and updates the switch to `Off` before writing a `Critical` event
- **THEN** only the second `Debug` event is received

#### Scenario: FilterSwitch swaps category rules for existing derived loggers
- **WHEN** a root logger is wrapped with `filter_switch` and a derived `"morphir.build"` logger is created once, and the switch later replaces the rules to allow `Trace` for `"morphir.build"`
- **THEN** subsequent `trace` calls on the already-created derived logger are enabled and delivered

### Requirement: Explicit context enrichment
The package SHALL provide non-raising combinators `with_property` and
`with_properties` (and a lexical `scoped` helper) that return a derived logger
attaching structured `(String, Json)` pairs to each event it forwards. Nested
enrichment wrappers SHALL preserve outer-to-inner order. Mutating input arrays
or JSON values after wrapping SHALL not mutate the derived logger or any
recorded event. Enrichment wrappers SHALL forward `enabled` and `enabled_for`
checks unchanged to their inner logger.

#### Scenario: Nested enrichment preserves outer-to-inner order
- **WHEN** an in-memory logger is wrapped with `with_property("Tenant", "acme")` and then with `with_properties([("RequestId", "req-42"), ("Step", 1)])`, and code writes an `Information` event
- **THEN** `event.context()` returns `[("Tenant", "acme"), ("RequestId", "req-42"), ("Step", 1)]` and `event.properties()` returns only the event's template-bound properties

#### Scenario: Mutating caller inputs does not affect the enricher
- **WHEN** code passes a mutable JSON array `[1, 2]` to `with_property("Ids", items)`, mutates `items` to `[1, 2, 3]`, and then logs an event
- **THEN** the recorded event context holds `[1, 2]`

#### Scenario: Lexical scoped helper runs with enriched logger
- **WHEN** code calls `scoped(logger, [("RequestId", "req-9")], log => log.info("Handled", []))` and then logs `"Outside"` on `logger`
- **THEN** the first event carries `RequestId` equal to `"req-9"` and the second event has empty context

### Requirement: Template isolation from context
Context properties SHALL stay separate from template-bound properties when
rendering `message()` and `segments()`. A context property SHALL never replace
a template-bound hole value and SHALL never fill a hole whose positional
argument was omitted. `all_properties()` SHALL return context properties in
outer-to-inner order followed by template-bound properties in hole order.

#### Scenario: Context property with same name does not alter rendered message
- **WHEN** a logger enriched with `with_property("Target", "linux")` writes `"Building {Target}"` with argument `"wasm"`
- **THEN** `event.message()` is `"Building wasm"`, `event.segments()` binds `Target` to `"wasm"`, `event.context()` holds `[("Target", "linux")]`, and `event.all_properties()` holds `[("Target", "linux"), ("Target", "wasm")]`

#### Scenario: Context property does not fill an unbound template hole
- **WHEN** a logger enriched with `with_property("Target", "linux")` writes `"Building {Target}"` with no arguments
- **THEN** `event.message()` stays `"Building {Target}"`, `event.properties()` is empty, and `event.context()` holds `[("Target", "linux")]`
