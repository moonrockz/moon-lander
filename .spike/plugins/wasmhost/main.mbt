///|
fn u32(v : Int) -> Bytes { Bytes::makei(4, i => (v >> (8 * i)).to_byte()) }

///|
fn event(name : String) -> Bytes {
  let n = @utf8.encode(name)
  u32(n.length()) + n
}

///|
fn go(p : @extism.Plugin, op : String, req : Bytes) -> Unit raise {
  let name = @extism.ExportName::parse(op)
  let r : Result[Bytes, @extism.CallError] = try p.call(name, req) catch { e => Err(e) } noraise { b => Ok(b) }
  println("\{op}: \{@debug.to_string(r)}")
}

///|
fn main {
  try {
    let limits = @extism.Limits::default().deadline(@engine.Deadline::parse(300)).budget(@engine.Budget::parse(2147483647L))
    let p = @extism.Plugin::load(@extism.Manifest::new(guest).limits(limits))
    println(@debug.to_string(p.bounds()))
    go(p, "moonlander_describe", b"")
    go(p, "moonlander_start", u32(50))
    go(p, "moonlander_tick", u32(50) + u32(0))
    go(p, "moonlander_tick", u32(100) + u32(0))
    go(p, "moonlander_handle", event("heartbeat.count"))
    go(p, "moonlander_handle", event("other"))
    go(p, "moonlander_stop", u32(1))
    go(p, "moonlander_start", b"")
    go(p, "moonlander_handle", event("heartbeat.trap"))
    if p.bounds().interruption is Enforced {
      let q = @extism.Plugin::load(@extism.Manifest::new(guest).limits(limits))
      go(q, "moonlander_start", u32(50))
      go(q, "moonlander_handle", event("heartbeat.spin"))
      go(q, "moonlander_tick", u32(50) + u32(0))
    }
  } catch { _ => println("load failed") }
}
