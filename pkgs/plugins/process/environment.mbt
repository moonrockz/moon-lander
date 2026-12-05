///|
/// The environment variables that the application gives to a worker. A worker gets no
/// other variable of the host, except the ones that the platform needs to start a
/// process: `SystemRoot` on Windows.
pub struct WorkerEnvironment {
  priv variables : Map[String, String]
}

///|
/// An environment with no variables.
pub fn WorkerEnvironment::empty() -> WorkerEnvironment {
  { variables: {}, }
}

///|
/// A copy of the environment with the variable `name` set to `value`. A name is not
/// empty and has no `=` and no NUL character. A value has no NUL character.
pub fn WorkerEnvironment::set(
  self : WorkerEnvironment,
  name : String,
  value : String,
) -> WorkerEnvironment raise WorkerError {
  guard name != "" && !name.contains("=") && !name.contains_char('\u{0}') else {
    raise InvalidVariableName(name)
  }
  guard !value.contains_char('\u{0}') else { raise InvalidVariableValue(name~) }
  let variables = self.variables.copy()
  variables[name] = value
  { variables, }
}

///|
/// The value of the variable `name`, or `None`.
pub fn WorkerEnvironment::get(
  self : WorkerEnvironment,
  name : String,
) -> String? {
  self.variables.get(name)
}

///|
/// The variables of the process: the platform variables, and the variables of the
/// application, which replace a platform variable of the same name.
fn WorkerEnvironment::for_process(
  self : WorkerEnvironment,
  platform : Map[String, String],
) -> Map[String, String] {
  let variables = platform.copy()
  for name, value in self.variables {
    variables[name] = value
  }
  variables
}
