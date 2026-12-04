///|
/// What the program does after its first record is in the log file.
priv enum Mode {
  /// Write records until the parent ends the process.
  Hold
  /// Close the session.
  Once
}

///|
fn Mode::parse(text : String) -> Mode raise {
  match text {
    "hold" => Hold
    "once" => Once
    _ => fail("Unknown mode: \{text}")
  }
}

///|
/// A writer of the file set `acme` in a directory, as a process of its own.
///
/// Usage: `logging-owner-program hold|once DIRECTORY TEXT`
async fn main {
  guard @env.args() is [_, mode, directory, text] else {
    fail("Usage: logging-owner-program hold|once DIRECTORY TEXT")
  }
  let mode = Mode::parse(mode)
  let directory = @sinks.LogDirectory::from_absolute(
    @lander_core.AbsolutePath::parse(directory),
  )
  let file = @sinks.FileSink::new(
    directory,
    @rolling.LogFileStem::parse("acme"),
  )
  let settings = @sinks.SessionSettings::new(files=[file])
  @sink_runtime.with_session(settings, session => {
    let logger : &@logging.Logger = session.logger()
    logger.info(text, [])
    ignore(session.drain())
    let answer = match session.status().destinations()[0].failure() {
      None => "written"
      Some(failure) => "failed: " + failure.detail()
    }
    // `println` can keep the text in a buffer, and the parent waits for it.
    @stdio.stdout.text.write(answer + "\n")
    while mode is Hold {
      logger.info("more", [])
      ignore(session.drain())
      @async.sleep(1)
    }
  })
}
