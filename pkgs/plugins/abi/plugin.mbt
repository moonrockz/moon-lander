///|
/// The service table of a native plugin, as its entry function gives it. Declare the
/// entry function of each linked plugin with this result type:
///
/// ```moonbit nocheck
/// extern "C" fn acme_heartbeat() -> @plugins_abi.ServiceTable = "acme_heartbeat"
/// ```
#external
pub type ServiceTable

///|
extern "C" fn table_is_null(table : ServiceTable) -> Bool = "moonlander_abi_table_is_null"

///|
extern "C" fn table_version(table : ServiceTable) -> UInt32 = "moonlander_abi_table_version"

///|
extern "C" fn table_size(table : ServiceTable) -> UInt32 = "moonlander_abi_table_size"

///|
extern "C" fn table_has(table : ServiceTable, index : Int32) -> Bool = "moonlander_abi_table_has"

///|
/// A native plugin with a service table that has every function of ABI version 1.
/// The host makes an instance with `create` for each connection.
pub struct NativePlugin {
  priv table : ServiceTable
}

///|
/// Check the service table one time: its ABI version, its size and its functions. No
/// function of the plugin runs. A larger table of version 1 is accepted, and the host
/// uses the fields that it knows.
pub fn NativePlugin::load(
  table : ServiceTable,
) -> NativePlugin raise NativePluginError {
  if table_is_null(table) {
    raise NullTable
  }
  let version = table_version(table)
  if version != ABI_VERSION {
    raise UnsupportedVersion(found=version, supported=ABI_VERSION)
  }
  let size = table_size(table)
  if size < SERVICE_TABLE_SIZE {
    raise TableTooSmall(size~, minimum=SERVICE_TABLE_SIZE)
  }
  for index, function in table_functions {
    if !table_has(table, index) {
      raise MissingFunction(function)
    }
  }
  { table, }
}
