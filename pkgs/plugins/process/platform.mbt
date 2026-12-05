///|
/// Whether the host runs on Windows.
#cfg(platform="windows")
let on_windows : Bool = true

///|
#cfg(not(platform="windows"))
let on_windows : Bool = false

///|
/// The variables that a process of the platform needs to start: `SystemRoot` on Windows
/// (moonbitlang/async#743), and none on other systems.
fn platform_variables() -> Map[String, String] {
  if on_windows && @env.get_env_var("SystemRoot") is Some(root) {
    { "SystemRoot": root }
  } else {
    {}
  }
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
