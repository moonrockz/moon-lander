///|
/// A function of the service table.
#derive(Eq, Debug)
pub enum TableFunction {
  Create
  Describe
  Start
  Handle
  Tick
  Stop
  Destroy
}

///|
pub extend TableFunction with Eq::{equal, not_equal}

///|
pub extend TableFunction with @debug.Debug::{to_repr}

///|
/// The name of the function in the table.
pub fn TableFunction::name(self : TableFunction) -> String {
  match self {
    Create => "create"
    Describe => "describe"
    Start => "start"
    Handle => "handle"
    Tick => "tick"
    Stop => "stop"
    Destroy => "destroy"
  }
}

///|
/// The functions of a service table, in the order of the stub.
let table_functions : Array[TableFunction] = [
  Create,
  Describe,
  Start,
  Handle,
  Tick,
  Stop,
  Destroy,
]

///|
/// Why a native plugin cannot load or start. No function of the plugin runs before a
/// `NullTable`, an `UnsupportedVersion`, a `TableTooSmall` or a `MissingFunction`.
#derive(Eq, Debug)
pub suberror NativePluginError {
  /// The entry function gave no table.
  NullTable
  /// The table has an ABI version that the host does not support.
  UnsupportedVersion(found~ : UInt32, supported~ : UInt32)
  /// The table is smaller than the table of its ABI version.
  TableTooSmall(size~ : UInt32, minimum~ : UInt32)
  /// The table has no pointer for this function.
  MissingFunction(TableFunction)
  /// `create` gave this status, which is not 0.
  CreateFailed(status~ : UInt32)
  /// The host had no memory for the instance, so `create` did not run.
  NoMemory
}

///|
pub extend NativePluginError with Eq::{equal, not_equal}

///|
pub extend NativePluginError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the error.
pub fn NativePluginError::message(self : NativePluginError) -> String {
  match self {
    NullTable => "the entry function of the plugin gave no service table"
    UnsupportedVersion(found~, supported~) =>
      "the service table has ABI version \{found}, and the host supports version \{supported}"
    TableTooSmall(size~, minimum~) =>
      "the service table has \{size} bytes, and version \{ABI_VERSION} needs at least \{minimum}"
    MissingFunction(function) =>
      "the service table has no function \{function.name()}"
    CreateFailed(status~) =>
      "the plugin did not create an instance: status \{status}"
    NoMemory => "the host had no memory for an instance of the plugin"
  }
}

///|
pub impl Show for NativePluginError with fn output(self, logger) {
  logger.write_string(self.message())
}
