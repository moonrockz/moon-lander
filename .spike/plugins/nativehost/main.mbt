///|
extern "C" fn heartbeat_plugin() -> @native.ServiceTable = "heartbeat_plugin"

///|
fn u32(v : Int) -> Bytes { Bytes::makei(4, i => (v >> (8 * i)).to_byte()) }

///|
fn event(name : String) -> Bytes {
  let n = @utf8.encode(name)
  u32(n.length()) + n
}

///|
fn main {
  guard @native.Plugin::open(heartbeat_plugin()) is Some(p) else { abort("open") }
  let go = (op : Int, req : Bytes) => {
    let (s, b) = p.call(op, req)
    println("\{op} -> \{s} \{@utf8.decode_lossy(b).escape()}")
  }
  go(0, b"")
  go(1, b"")
  go(1, u32(50))
  println("log: \{p.take_log()}")
  go(3, u32(50) + u32(0))
  go(3, u32(100) + u32(0))
  go(2, event("heartbeat.count"))
  go(2, event("other"))
  println("wake \{p.take_wake()}")
  go(2, event("heartbeat.wake"))
  println("wake \{p.take_wake()} \{p.take_wake()}")
  for _ in 0..<1000000 { ignore(p.call(3, u32(1) + u32(0))) }
  go(2, event("heartbeat.count"))
  go(4, u32(1))
  p.close()
}

///|
extern "C" fn second_plugin() -> @native.ServiceTable = "second_plugin"

///|
fn init {
  guard @native.Plugin::open(second_plugin()) is Some(p) else { abort("open") }
  println("second: \{p.call(0, b"").0}")
  p.close()
}

