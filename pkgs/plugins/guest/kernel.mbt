///|
/// The functions of the Extism kernel that a guest uses. The host links each one
/// from the namespace `extism:host/env`, and the module imports only the functions
/// that the program calls.
fn input_length() -> Int64 = "extism:host/env" "input_length"

///|
fn input_load_u8(offset : Int64) -> Int32 = "extism:host/env" "input_load_u8"

///|
fn alloc(length : Int64) -> Int64 = "extism:host/env" "alloc"

///|
fn store_u8(offset : Int64, byte : Int32) = "extism:host/env" "store_u8"

///|
fn output_set(offset : Int64, length : Int64) = "extism:host/env" "output_set"

///|
fn error_set(offset : Int64) = "extism:host/env" "error_set"

///|
fn log_trace(offset : Int64) = "extism:host/env" "log_trace"

///|
fn log_debug(offset : Int64) = "extism:host/env" "log_debug"

///|
fn log_info(offset : Int64) = "extism:host/env" "log_info"

///|
fn log_warn(offset : Int64) = "extism:host/env" "log_warn"

///|
fn log_error(offset : Int64) = "extism:host/env" "log_error"

///|
/// The input bytes of the current call.
fn read_input() -> Bytes {
  Bytes::makei(input_length().to_int(), index => {
    input_load_u8(index.to_int64()).to_byte()
  })
}

///|
/// Copy `bytes` to a new block of kernel memory, and give its offset. No bytes
/// give offset 0, which the kernel reads as no block.
fn store(bytes : Bytes) -> Int64 {
  if bytes.length() == 0 {
    return 0L
  }
  let offset = alloc(bytes.length().to_int64())
  for index, byte in bytes {
    store_u8(offset + index.to_int64(), byte.to_int())
  }
  offset
}
