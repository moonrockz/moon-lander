///|
pub(all) enum Operation { Describe; Start; Handle; Tick; Stop }

///|
pub struct Heartbeat { mut interval : Int; mut count : Int }

///|
pub fn Heartbeat::make() -> Heartbeat { { interval: 0, count: 0 } }

///|
fn le32(b : BytesView, at : Int) -> Int {
  b[at].to_int() | (b[at + 1].to_int() << 8) | (b[at + 2].to_int() << 16) | (b[at + 3].to_int() << 24)
}

///|
fn next(kind : Int, ms : Int, reply : Bytes) -> Bytes {
  let out = @buffer.Buffer()
  for v in [kind, ms] {
    for s in [0, 8, 16, 24] { out.write_byte((v >> s).to_byte()) }
  }
  for b in reply { out.write_byte(b) }
  out.to_bytes()
}

///|
pub fn Heartbeat::call(self : Heartbeat, op : Operation, req : Bytes) -> (Int, Bytes) {
  match op {
    Describe =>
      (0, @utf8.encode("{\"contract\":1,\"name\":\"heartbeat\",\"version\":\"0.1.0\",\"events\":[\"heartbeat.count\"]}"))
    Start => {
      if req.length() != 4 { return (2, b"no interval") }
      self.interval = le32(req[:], 0)
      (0, next(1, self.interval, b""))
    }
    Handle => {
      let n = le32(req[:], 0)
      let name = @utf8.decode_lossy(req[4:4 + n])
      if name == "heartbeat.count" {
        (0, next(1, self.interval, @utf8.encode(self.count.to_string())))
      } else if name == "heartbeat.trap" {
        abort("trap")
      } else if name == "heartbeat.spin" {
        while true {  }
        (0, b"")
      } else { (1, b"bad event") }
    }
    Tick => { self.count += 1; (0, next(1, self.interval, b"")) }
    Stop => (0, b"")
  }
}
