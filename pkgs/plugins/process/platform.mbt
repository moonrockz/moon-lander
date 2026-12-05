///|
/// The variable that a Windows process needs to start (moonbitlang/async#743).
#cfg(platform="windows")
fn platform_variables() -> Map[String, String] {
  match @env.get_env_var("SystemRoot") {
    Some(root) => { "SystemRoot": root }
    None => {}
  }
}

///|
#cfg(not(platform="windows"))
fn platform_variables() -> Map[String, String] {
  {}
}

///|
/// How a worker process ended. A Windows code is an exit code. On other systems a
/// negative code is the number of the signal that ended the process.
#cfg(platform="windows")
fn exit_text(code : Int32) -> String {
  "exit code \{code}"
}

///|
#cfg(not(platform="windows"))
fn exit_text(code : Int32) -> String {
  if code < 0 {
    "signal \{-code}"
  } else {
    "exit code \{code}"
  }
}
