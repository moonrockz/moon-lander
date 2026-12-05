///|
fn u32(v : Int) -> Bytes { Bytes::makei(4, i => (v >> (8 * i)).to_byte()) }

///|
fn le32(b : BytesView, at : Int) -> Int {
  b[at].to_int() | (b[at + 1].to_int() << 8) | (b[at + 2].to_int() << 16) | (b[at + 3].to_int() << 24)
}

///|
fn event(name : String) -> Bytes {
  let n = @utf8.encode(name)
  u32(n.length()) + n
}

///|
async fn call(p : @process.Process, op : Int, body : Bytes) -> Unit {
  p.stdin.write(u32(op) + u32(body.length()) + body)
  let head = p.stdout.read_exactly(8)
  let n = le32(head[:], 4)
  let out = if n == 0 { b"" } else { p.stdout.read_exactly(n) }
  println("  op \{op} -> \{le32(head[:], 0)} \{@utf8.decode_lossy(out).escape()}")
}

///|
async fn kill(signal : String, pid : Int) -> Unit {
  ignore(@process.run("kill", [signal, pid.to_string()]))
}

///|
async fn main {
  let exe = @env.args()[1]
  let posix = @env.args().length() < 3
  // Core writes no terminator for an empty block on Windows, so give one variable.
  let extra_env : Map[String, String] = if posix {
    {}
  } else {
    { "SystemRoot": @env.get_env_var("SystemRoot").unwrap_or("") }
  }
  @async.with_task_group(group => {
    let worker = () => @process.spawn(group, exe, [], extra_env~, inherit_env=false, stdin=FeedFromParent, stdout=Collect, stderr=Inherit, cancel_handler=@process.hard_cancel(), accepted_exit_code=_ => true)
    println("1. calls, signals, closed input")
    let a = worker()
    call(a, 0, b"")
    call(a, 1, u32(50))
    if posix {
      kill("-INT", a.pid)
      kill("-TERM", a.pid)
      @async.sleep(100)
    }
    call(a, 3, u32(50) + u32(0))
    call(a, 2, event("heartbeat.count"))
    a.stdin.close()
    println("  exit \{a.wait()}")
    println("2. kill of a stuck call")
    let b = worker()
    call(b, 1, u32(50))
    let t0 = @async.now()
    let r = @async.with_timeout_opt(300, () => call(b, 2, event("heartbeat.spin")))
    println("  answered \{r is Some(_)}")
    if posix { kill("-TERM", b.pid); @async.sleep(100); println("  after TERM running \{b.try_wait() is None}") }
    b.cancel()
    let code = b.wait() catch { e => { println("  wait raised \{e}"); -1 } }
    println("  exit \{code} after \{@async.now() - t0} ms")
    println("3. crash")
    let c = worker()
    call(c, 2, event("heartbeat.crash")) catch { e => println("  call raised \{e}") }
    println("  exit \{c.wait()}")
    println("parent alive")
  })
}
