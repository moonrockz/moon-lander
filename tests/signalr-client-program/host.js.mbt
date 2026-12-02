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
/// End the program. Node.js and Bun keep a program alive while a server does not
/// answer the close of a WebSocket, so the program does not only return.
extern "js" fn exit(code : Int32) -> Unit =
  #|(code) => process.exit(code)
