///|
/// The program arguments of Node.js and Bun as one text with line breaks.
extern "js" fn argument_lines() -> String =
  #|() => process.argv.slice(2).join("\n")

///|
/// The program arguments, without the runtime and the script.
fn arguments() -> Array[String] {
  argument_lines().split("\n").map(line => line.to_owned()).collect()
}

///|
/// End the program with a failure.
extern "js" fn exit_failed() -> Unit =
  #|() => { process.exitCode = 1; }
