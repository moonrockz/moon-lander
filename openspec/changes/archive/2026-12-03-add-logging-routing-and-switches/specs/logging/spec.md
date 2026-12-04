# logging Delta Specification

## MODIFIED Requirements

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

## ADDED Requirements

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
