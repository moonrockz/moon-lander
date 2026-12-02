///|
/// The program arguments, without the name of the program.
fn arguments() -> Array[String] {
  @env.args()[1:].to_owned()
}

///|
/// End the program with a failure.
fn exit_failed() -> Unit {
  @env.exit(1)
}
