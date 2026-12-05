///|
extern "C" fn heartbeat_plugin() -> @native.ServiceTable = "heartbeat_plugin"

///|
extern "C" fn ignore_signals() -> Int = "spike_ignore_signals"

///|
fn u32(v : Int) -> Bytes { Bytes::makei(4, i => (v >> (8 * i)).to_byte()) }

///|
fn le32(b : BytesView, at : Int) -> Int {
  b[at].to_int() | (b[at + 1].to_int() << 8) | (b[at + 2].to_int() << 16) | (b[at + 3].to_int() << 24)
}

///|
async fn main {
  @signal.set_global_cancellation_signals([])
  if ignore_signals() != 0 { abort("signals") }
  guard @native.Plugin::open(heartbeat_plugin()) is Some(p) else { abort("open") }
  @stdio.stderr.write(@utf8.encode("env \{@env.get_env_vars().length()}\n"))
  for ;; {
    if @stdio.stdin.peek() is None { break }
    let head = @stdio.stdin.read_exactly(8)
    let n = le32(head[:], 4)
    let body = if n == 0 { b"" } else { @stdio.stdin.read_exactly(n) }
    let (status, out) = p.call(le32(head[:], 0), body)
    @stdio.stdout.write(u32(status) + u32(out.length()) + out)
  }
  p.close()
  @stdio.stderr.write(b"closed input\n")
}
