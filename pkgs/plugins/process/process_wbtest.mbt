///|
test "a line ends at a line feed, and a carriage return before it goes" {
  let cutter = LineCutter::new()
  assert_eq(cutter.feed(b"cache miss\r\nsecond"[:]), ["cache miss"])
  assert_eq(cutter.feed(b" half\n\n"[:]), ["second half", ""])
  assert_eq(cutter.finish(), None)
}

///|
test "the last line without a line feed comes at the end" {
  let cutter = LineCutter::new()
  assert_eq(cutter.feed(b"no end"[:]), [])
  assert_eq(cutter.finish(), Some("no end"))
  assert_eq(cutter.finish(), None)
}

///|
test "a line of 8 KiB is whole, and a longer line is cut and marked" {
  let cutter = LineCutter::new()
  let whole = Bytes::make(8192, b'a')
  assert_eq(cutter.feed(whole[:]), [])
  assert_eq(cutter.feed(b"\n"[:]), ["a".repeat(8192)])
  let long = Bytes::make(8193, b'b')
  assert_eq(cutter.feed(long[:]), [])
  assert_eq(cutter.feed(b"\nnext\n"[:]), ["b".repeat(8192) + " [cut]", "next"])
}

///|
test "a cut line keeps its mark when the stream ends" {
  let cutter = LineCutter::new()
  ignore(cutter.feed(Bytes::make(9000, b'c')[:]))
  assert_eq(cutter.finish(), Some("c".repeat(8192) + " [cut]"))
}

///|
test "invalid UTF-8 on standard error becomes replacement characters" {
  let cutter = LineCutter::new()
  assert_eq(cutter.feed(b"a\xffb\n"[:]), ["a\u{FFFD}b"])
}

///|
test "a variable name must not be empty or have = or NUL" {
  let empty = WorkerEnvironment::empty()
  assert_eq(empty.set("A", "1").get("A"), Some("1"))
  assert_eq(empty.set("ACME_TOKEN", "").get("ACME_TOKEN"), Some(""))
  for name in ["", "A=B", "=", "A\u{0}B"] {
    let error = try {
      ignore(empty.set(name, "1"))
      None
    } catch {
      error => Some(error)
    }
    assert_eq(error, Some(InvalidVariableName(name)))
  }
}

///|
test "a variable value must not have NUL" {
  let error = try {
    ignore(WorkerEnvironment::empty().set("A", "x\u{0}y"))
    None
  } catch {
    error => Some(error)
  }
  assert_eq(error, Some(InvalidVariableValue(name="A")))
}

///|
test "set gives a copy and leaves the first environment unchanged" {
  let first = WorkerEnvironment::empty().set("A", "1")
  let second = first.set("A", "2").set("B", "3")
  assert_eq(first.get("A"), Some("1"))
  assert_eq(first.get("B"), None)
  assert_eq(second.get("A"), Some("2"))
}

///|
test "the variables of the application replace a platform variable" {
  let environment = WorkerEnvironment::empty().set("A", "1")
  assert_eq(environment.for_process({ "SystemRoot": "C:/Windows" }), {
    "SystemRoot": "C:/Windows",
    "A": "1",
  })
  assert_eq(
    WorkerEnvironment::empty()
    .set("SystemRoot", "D:/Win")
    .for_process({ "SystemRoot": "C:/Windows" }),
    { "SystemRoot": "D:/Win" },
  )
  assert_eq(environment.for_process({}), { "A": "1" })
}

///|
test "the errors name the input and the rule" {
  assert_eq(
    InvalidVariableName("A=B").message(),
    "the environment variable name \"A=B\" is not valid: it must not be empty or have = or a NUL character",
  )
  assert_eq(
    InvalidVariableValue(name="A").message(),
    "the value of the environment variable A has a NUL character",
  )
  let program = @lander_core.AbsolutePath::parse("/opt/acme/worker")
  assert_eq(
    StartFailed(program~, reason="not found").message(),
    "the worker program /opt/acme/worker did not start: not found",
  )
}

///|
test "an exit code 0 reads as an exit code" {
  assert_eq(exit_text(0), "exit code 0")
  assert_eq(exit_text(3), "exit code 3")
}
