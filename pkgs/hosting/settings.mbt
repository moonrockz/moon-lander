///|
/// A variable set supplied as a string map or a JSON object. Conversion runs
/// at the builder step and gives an owned snapshot. The run raises any stored
/// conversion error before argument parsing or configuration I/O.
pub trait IntoEnvVars {
  fn into_env_vars(Self) -> Map[String, String] raise UsageError
}

///|
pub impl IntoEnvVars for Map[String, String] with fn into_env_vars(self) {
  self.copy()
}

///|
pub impl IntoEnvVars for Json with fn into_env_vars(self) {
  guard self is Object(fields) else {
    raise UsageError("The environment-variable set must be a JSON object")
  }
  let vars : Map[String, String] = Map([])
  for key, value in fields {
    match value {
      Null => ()
      String(text) => vars[key] = text
      _ => vars[key] = value.stringify()
    }
  }
  vars
}

///|
/// Replace the prefix for both the variable source and application directories.
pub fn[S] env_prefix(
  builder : HostBuilder[S],
  prefix : @lander_core.EnvPrefix,
) -> HostBuilder[S] {
  { ..builder, prefix, }
}

///|
/// Replace the variable set for every reader. Conversion errors end the run
/// with a usage error, before configuration I/O or hooks.
pub fn[S] env_vars(
  builder : HostBuilder[S],
  vars : &IntoEnvVars,
) -> HostBuilder[S] {
  { ..builder, variables: Some(snapshot_variables(vars)), }
}

///|
/// Replace the absolute working directory. The last step wins.
pub fn[S] working_dir(
  builder : HostBuilder[S],
  path : @lander_core.AbsolutePath,
) -> HostBuilder[S] {
  { ..builder, directory: Some(path), }
}

///|
/// Add full variable names that the source must not turn into keys. Names are
/// compared after conversion to upper case, as in the variable source.
/// A later `env_prefix` step does not change these names.
pub fn[S] reserve_env(
  builder : HostBuilder[S],
  names : Array[String],
) -> HostBuilder[S] {
  { ..builder, reserved: builder.reserved + names, }
}

///|
/// Skip only the prefixed configuration source. Other readers keep the set.
pub fn[S] skip_env_source(builder : HostBuilder[S]) -> HostBuilder[S] {
  { ..builder, skip_variables: true, }
}

///|
/// Enable application directory discovery with the final name and prefix.
pub fn[S] app_dirs(builder : HostBuilder[S]) -> HostBuilder[S] {
  { ..builder, convention_steps: builder.convention_steps + [AppDirs], }
}

///|
priv struct RunSettings {
  variables : @sorted_map.SortedMap[String, String]
  directory : @lander_core.AbsolutePath
}

///|
/// Fill only absent inputs, once. Injectable process readers let portable tests
/// prove that explicit settings never read either process input.
fn[S] resolve_settings(
  host : Host[S],
  read_variables~ : () -> Map[String, String] = process_variables,
  read_directory~ : () -> @lander_core.AbsolutePath raise WorkingDirectoryError = process_directory,
) -> RunSettings raise {
  let variables = match host.variables {
    Some(Ok(vars)) => vars
    Some(Err(error)) => raise error
    None => @sorted_map.from_iter(read_variables().iter())
  }
  let directory = match host.directory {
    Some(path) => path
    None => read_directory()
  }
  { variables, directory, }
}

///|
/// Compose the same inputs for the core source and the conventions reader.
fn[S] configuration_builder(
  host : Host[S],
  settings : RunSettings,
  options : @conventions.DiscoveryOptions,
) -> @config.ConfigBuilder raise {
  let mut builder = @config.builder()
    |> @config.env_vars(Map::from_iter(settings.variables.iter()))
    |> @config.working_dir(settings.directory.to_string())
  match host.default_formats {
    Some(Ok(formats)) =>
      for format in formats {
        builder = builder |> @config.format(format)
      }
    Some(Err(error)) => raise error
    None => ()
  }
  for configure in host.configure_sources {
    builder = configure(builder)
  }
  // Run settings own these inputs, even when an application callback sets them.
  builder = builder
    |> @config.env_vars(Map::from_iter(settings.variables.iter()))
    |> @config.working_dir(settings.directory.to_string())
  let mut profile_enabled = false
  if !host.convention_steps.is_empty() {
    let mut conventions = @conventions.base(
      host.name.to_string(),
      prefix=host.prefix.to_string(),
    )
    for step in host.convention_steps {
      conventions = match step {
        AppDirs =>
          @conventions.app_dirs(
            host.name.to_string(),
            prefix=host.prefix.to_string(),
          )
        Transform(f) => f(conventions)
      }
    }
    let conventions = if host.environments_enabled {
      match host.environment {
        Some(name) =>
          conventions |> @conventions.environments(default=name.to_string())
        None => conventions |> @conventions.environments()
      }
    } else {
      conventions
    }
    profile_enabled = conventions.profiles_enabled()
    builder = builder |> @conventions.add(conventions, options~)
  } else if host.environment is Some(_) {
    builder = builder
      |> @config.provider({
        name: host.name.to_string(),
        expand: _ => {
          Done(
            @config.Expansion::new([], warnings=[
              Note(
                source=host.name.to_string(),
                message="default_environment applies only to the host-owned conventions set; add app_dirs() or conventions(f)",
              ),
            ]),
          )
        },
      })
  }
  if host.convention_steps.is_empty() && options.profiles != Unspecified {
    builder = builder
      |> @config.provider({
        name: host.name.to_string(),
        expand: _ => {
          Done(
            @config.Expansion::new([], warnings=[
              Note(
                source=host.name.to_string(),
                message="profiles are off, so the host ignores the profiles option",
              ),
            ]),
          )
        },
      })
  }
  let prefix = host.prefix.to_string()
  let reserved = ["\{prefix}_ENVIRONMENT", "\{prefix}_HOME"] +
    host.reserved +
    (if profile_enabled { ["\{prefix}_PROFILES"] } else { [] })
  builder
  |> @config.env(
    prefix~,
    reserved~,
    selection=if host.skip_variables { Skip } else { Discover },
  )
}

///|
// Store failure as data so a non-raising builder step defers the error to run.
#warnings("-78")
fn snapshot_variables(
  vars : &IntoEnvVars,
) -> Result[@sorted_map.SortedMap[String, String], UsageError] {
  Ok(@sorted_map.from_iter(vars.into_env_vars().iter())) catch {
    error => Err(error)
  }
}
