///|
/// The same service value that the conformance suite runs as a MoonBit plugin.
let guest : @plugins_guest.Guest = @plugins_guest.Guest::new(
  @conformance.heartbeat,
)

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
