///|
fn alloc(length : Int64) -> Int64 = "extism:host/env" "alloc"

///|
fn store_u8(offset : Int64, byte : Int32) = "extism:host/env" "store_u8"

///|
fn http_request(request : Int64, body : Int64) -> Int64 = "extism:host/env" "http_request"

///|
fn store(bytes : Bytes) -> Int64 {
  let offset = alloc(bytes.length().to_int64())
  for index, byte in bytes {
    store_u8(offset + index.to_int64(), byte.to_int())
  }
  offset
}

///|
/// The events of the plugin. Each one breaks one rule of the host.
let events : Array[String] = [
  "fault.loop", "fault.http", "fault.grow", "fault.trap",
]

///|
/// Keeps the memory of `fault.grow`, so the compiler cannot remove the allocation.
let kept : Array[Bytes] = []

///|
fn faults() -> @plugins.Service raise {
  let description = @plugins.Description::new(
    @plugins.PluginName::parse("faults"),
    @plugins.PluginVersion::parse("0.1.0"),
    events.map(@plugins.EventName::parse),
  )
  @plugins.Service::new(description, (_, _) => {
    @plugins.RunningService::new(Idle, handle=(event, _) => {
      match event.to_string() {
        "fault.loop" => {
          let mut count = 0
          while count >= 0 {
            count = (count + 1) % 1000
          }
          (Idle, @utf8.encode(count.to_string()))
        }
        "fault.http" => {
          let request = @utf8.encode(
            "{\"method\":\"GET\",\"url\":\"https://example.com/\"}",
          )
          ignore(http_request(store(request), 0L))
          (Idle, b"")
        }
        "fault.grow" => {
          for _ in 0..<64 {
            kept.push(Bytes::make(1024 * 1024, b'x'))
          }
          (Idle, @utf8.encode(kept.length().to_string()))
        }
        _ => panic()
      }
    })
  })
}

///|
let guest : @plugins_guest.Guest = @plugins_guest.Guest::new(faults)

///|
#export_name("moonlander_describe")
pub fn moonlander_describe() -> Int32 {
  guest.serve(Describe)
}

///|
#export_name("moonlander_start")
pub fn moonlander_start() -> Int32 {
  guest.serve(Start)
}

///|
#export_name("moonlander_handle")
pub fn moonlander_handle() -> Int32 {
  guest.serve(Handle)
}

///|
#export_name("moonlander_tick")
pub fn moonlander_tick() -> Int32 {
  guest.serve(Tick)
}

///|
#export_name("moonlander_stop")
pub fn moonlander_stop() -> Int32 {
  guest.serve(Stop)
}
