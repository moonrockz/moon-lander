///|
/// The program arguments, without the name of the program.
fn arguments() -> Array[String] {
  @env.args()[1:].to_owned()
}

///|
/// End the program.
fn exit(code : Int32) -> Unit {
  @env.exit(code)
}
