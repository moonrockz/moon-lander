///|
extern "C" fn fixture_probe() -> @plugins_abi.ServiceTable = "fixture_probe"

///|
/// The modes of the program, for the usage text.
let modes : String = "moonbit, wasm, native, probe, old-version or huge"

///|
/// Read one frame of the host and drop it.
async fn drop_frame() -> Unit {
  let header = @stdio.stdin.read_exactly(16)
  let length = header[12].to_int() |
    (header[13].to_int() << 8) |
    (header[14].to_int() << 16) |
    (header[15].to_int() << 24)
  if length > 0 {
    ignore(@stdio.stdin.read_exactly(length))
  }
}

///|
/// A reply header with this version and length, and no body.
fn reply_header(version : Int32, length : Int32) -> Bytes {
  let bytes = FixedArray::make(16, b'\x00')
  for index, byte in b"MLWF" {
    bytes[index] = byte
  }
  bytes[4] = version.to_byte()
  bytes[5] = (version >> 8).to_byte()
  bytes[6] = b'\x02'
  for index in 0..<4 {
    bytes[12 + index] = (length >> (8 * index)).to_byte()
  }
  Bytes::from_array(bytes)
}

///|
/// Answer the first call with a frame of an older message version.
async fn old_version() -> Unit {
  drop_frame()
  @stdio.stdout.write(reply_header(0, 0)[:])
  ignore(@stdio.stdin.read_all())
}

///|
/// Answer the first call with a reply header of 20 MiB and no body.
async fn huge() -> Unit {
  drop_frame()
  @stdio.stdout.write(reply_header(1, 20 * 1024 * 1024)[:])
  ignore(@stdio.stdin.read_all())
}

///|
async fn main {
  let args = @env.args()
  match args.get(1) {
    Some("moonbit") => @plugins_worker.serve(@conformance.heartbeat())
    Some("wasm") =>
      @plugins_worker.serve(
        @plugins_wasm.WasmPlugin::new(@wasm_guests.heartbeat_module()),
      )
    Some("native") => @plugins_worker.serve(@native_fixtures.heartbeat())
    Some("probe") =>
      @plugins_worker.serve(@plugins_abi.NativePlugin::load(fixture_probe()))
    Some("old-version") => old_version()
    Some("huge") => huge()
    _ => {
      let usage = "usage: plugins-worker-program <mode>, with the mode \{modes}\n"
      @stdio.stderr.write(@utf8.encode(usage)[:])
      @env.exit(2)
    }
  }
}
