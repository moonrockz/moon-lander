///|
/// These tests use the file system of the process. On native and wasm the
/// ownership is a lock of the operating system.
async fn with_real_files(
  run : async (String, @sinks.SessionSettings) -> Unit,
) -> Unit {
  let dir = @fs.tmpdir(prefix="lander-log-owner").replace_all(old="\\", new="/")
  defer @async.protect_from_cancel(() => @fs.remove(dir, recursive=true))
  let directory = @sinks.LogDirectory::from_absolute(
    @lander_core.AbsolutePath::parse(dir),
  )
  let file = @sinks.FileSink::new(directory, acme())
  let settings = @sinks.SessionSettings::new(files=[file])
  run(dir, settings)
}

///|
/// Log one event in a new session, and give the report and what `body` gives
/// while the session still owns its files.
async fn log_once(
  settings : @sinks.SessionSettings,
  text : String,
  body : async () -> Unit,
) -> @sinks.SessionReport {
  with_session(settings, clock=sample_time, session => {
    (session.logger() : &@logging.Logger).info(text, [])
    ignore(session.drain())
    body()
    session.close()
  })
}

///|
async test "a lock file without an owner does not stop the next writer" {
  with_real_files((dir, settings) => {
    @fs.write_text(dir + "/acme.log.lock", "left by a crash")
    let report = log_once(settings, "after the crash", () => ())
    assert_false(report.delivery_failed())
    let log = dir + "/acme-20261027.log"
    assert_eq(@fs.read_text(log), line("after the crash"))
  })
}

///|
async test "a second writer fails while the first one is active, and works after it" {
  with_real_files((dir, settings) => {
    let first = log_once(settings, "first", () => {
      let second = log_once(settings, "second", () => ())
      guard second.destinations()[0].failure() is Some(failure) else {
        fail("two writers own one file set")
      }
      assert_eq(failure.operation(), AcquireOwnership)
      assert_eq(failure.subject(), Some(dir + "/acme.log.lock"))
      assert_eq(failure.detail(), "another writer has the lock")
    })
    assert_false(first.delivery_failed())
    let third = log_once(settings, "third", () => ())
    assert_false(third.delivery_failed())
    let log = dir + "/acme-20261027.log"
    assert_eq(@fs.read_text(log), line("first") + line("third"))
  })
}

///|
async test "a file set with no event has no lock file" {
  with_real_files((dir, settings) => {
    let report = with_session(settings, session => session.close())
    assert_false(report.delivery_failed())
    assert_eq(@fs.readdir(dir, include_hidden=true), [])
  })
}
