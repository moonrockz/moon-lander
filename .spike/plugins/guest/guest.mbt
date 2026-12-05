///|
fn input_length() -> Int64 = "extism:host/env" "input_length"

///|
fn input_load_u8(offset : Int64) -> Byte = "extism:host/env" "input_load_u8"

///|
fn alloc(length : Int64) -> Int64 = "extism:host/env" "alloc"

///|
fn store_u8(offset : Int64, b : Byte) = "extism:host/env" "store_u8"

///|
fn output_set(offset : Int64, length : Int64) = "extism:host/env" "output_set"

///|
fn error_set(offset : Int64) = "extism:host/env" "error_set"

///|
let heartbeat : @service.Heartbeat = @service.Heartbeat::make()

///|
fn run(op : @service.Operation) -> Int {
  let n = input_length().to_int()
  let req = Bytes::makei(n, i => input_load_u8(i.to_int64()))
  let (status, out) = heartbeat.call(op, req)
  let at = alloc(out.length().to_int64())
  for i, b in out { store_u8(at + i.to_int64(), b) }
  if status == 0 { output_set(at, out.length().to_int64()) } else { error_set(at) }
  status
}

///|
#export_name("moonlander_describe")
pub fn describe() -> Int { run(Describe) }

///|
#export_name("moonlander_start")
pub fn start() -> Int { run(Start) }

///|
#export_name("moonlander_handle")
pub fn handle() -> Int { run(Handle) }

///|
#export_name("moonlander_tick")
pub fn tick() -> Int { run(Tick) }

///|
#export_name("moonlander_stop")
pub fn stop() -> Int { run(Stop) }
