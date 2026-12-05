///|
/// Why a worker plugin cannot start, or why a value for it is not valid.
#derive(Eq, Debug)
pub suberror WorkerError {
  /// The name of an environment variable is empty, or has `=` or a NUL character.
  InvalidVariableName(String)
  /// The value of the variable `name` has a NUL character.
  InvalidVariableValue(name~ : String)
  /// The program of the worker did not start.
  StartFailed(program~ : @lander_core.AbsolutePath, reason~ : String)
}

///|
pub extend WorkerError with Eq::{equal, not_equal}

///|
pub extend WorkerError with @debug.Debug::{to_repr}

///|
/// Text for people that describes the error.
pub fn WorkerError::message(self : WorkerError) -> String {
  match self {
    InvalidVariableName(name) =>
      "the environment variable name \{@debug.to_string(name)} is not valid: it must not be empty or have = or a NUL character"
    InvalidVariableValue(name~) =>
      "the value of the environment variable \{name} has a NUL character"
    StartFailed(program~, reason~) =>
      "the worker program \{program} did not start: \{reason}"
  }
}

///|
pub impl Show for WorkerError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
pub extend WorkerError with Show::{output, to_string}
