///|
/// Guest code that runs when the module is instantiated. The host must refuse the
/// module first, so this trap never runs in a test.
fn init {
  panic()
}

///|
fn launch() -> Int32 = "acme" "launch"

///|
#export_name("moonlander_describe")
pub fn moonlander_describe() -> Int32 {
  launch()
}

///|
#export_name("moonlander_start")
pub fn moonlander_start() -> Int32 {
  launch()
}

///|
#export_name("moonlander_handle")
pub fn moonlander_handle() -> Int32 {
  launch()
}

///|
#export_name("moonlander_tick")
pub fn moonlander_tick() -> Int32 {
  launch()
}

///|
#export_name("moonlander_stop")
pub fn moonlander_stop() -> Int32 {
  launch()
}
