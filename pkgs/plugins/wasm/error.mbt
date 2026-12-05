///|
/// The rule that a host function breaks when an application permits it.
#derive(Eq, Debug)
pub enum HostFunctionRule {
  /// The namespace `extism:host/env` belongs to the Extism kernel.
  ReservedNamespace
  /// The application already permits a function with this namespace and name.
  AlreadyPermitted
}

///|
pub extend HostFunctionRule with Eq::{equal, not_equal}

///|
pub extend HostFunctionRule with @debug.Debug::{to_repr}

///|
/// Why a wasm plugin cannot load. Each case names the part of the module or the
/// setting that breaks a rule. No guest code runs before a `MissingExport`, a
/// `WrongExport`, an `UnknownImport` or a `WrongImport`.
#derive(Eq, Debug)
pub suberror WasmError {
  /// The memory limit is not from 1 to 65536 pages of 64 KiB.
  InvalidMemoryLimit(pages~ : Int32)
  /// The application permits a host function, as `namespace.name`, that breaks
  /// a rule.
  InvalidHostFunction(function~ : String, rule~ : HostFunctionRule)
  /// The engine does not accept the module, for this reason: invalid bytes, a
  /// missing engine feature, a memory limit below the start size, or a start
  /// function that failed.
  InvalidModule(String)
  /// The module does not export the function of an operation.
  MissingExport(String)
  /// The export of an operation is not a function with no parameters and one
  /// `i32` result; it has this type.
  WrongExport(name~ : String, found~ : String)
  /// The module imports a function that the host does not supply, as
  /// `module.name`.
  UnknownImport(String)
  /// The module imports a host function with another type, as `module.name`.
  WrongImport(import_~ : String, reason~ : String)
}

///|
pub extend WasmError with Eq::{equal, not_equal}

///|
pub extend WasmError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the error.
pub fn WasmError::message(self : WasmError) -> String {
  match self {
    InvalidMemoryLimit(pages~) =>
      "the memory limit of \{pages} pages is not from 1 to 65536 pages"
    InvalidHostFunction(function~, rule=ReservedNamespace) =>
      "the host function \{function} cannot be permitted: the namespace extism:host/env belongs to the Extism kernel"
    InvalidHostFunction(function~, rule=AlreadyPermitted) =>
      "the host function \{function} cannot be permitted: it is already permitted"
    InvalidModule(reason) => "the engine does not accept the module: \{reason}"
    MissingExport(name) => "the module does not export the function \{name}"
    WrongExport(name~, found~) =>
      "the export \{name} must be a function () -> i32, but it is \{found}"
    UnknownImport(import_) =>
      "the module imports the function \{import_}, which the host does not supply"
    WrongImport(import_~, reason~) =>
      "the module imports the function \{import_} with a wrong type: \{reason}"
  }
}

///|
pub impl Show for WasmError with fn output(self, logger) {
  logger.write_string(self.message())
}
