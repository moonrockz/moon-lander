///|
/// The exit code of a run, in the range 0 to 255 that every platform keeps.
#derive(Eq, Debug)
pub struct ExitCode {
  priv code : Int32
}

///|
pub extend ExitCode with Eq::{equal, not_equal}

///|
pub extend ExitCode with @debug.Debug::{to_repr}

///|
/// Make an exit code from a number. It raises `InvalidExitCode` when `code` is
/// not in the range 0 to 255.
pub fn ExitCode::from_int(code : Int32) -> ExitCode raise HostError {
  guard code >= 0 && code <= 255 else { raise InvalidExitCode(code~) }
  { code, }
}

///|
/// The exit code 0: a clean run.
pub fn ExitCode::success() -> ExitCode {
  { code: 0, }
}

///|
/// The exit code 1: an unhandled failure.
pub fn ExitCode::failure() -> ExitCode {
  { code: 1, }
}

///|
/// The exit code as a number for the process.
pub fn ExitCode::to_int(self : ExitCode) -> Int32 {
  self.code
}

///|
/// The values that the services factory gets. The services record does not
/// exist yet, so the factory gets no `Context`.
pub struct BuildContext {
  /// The configuration of the run.
  config : @config.Config
  /// The application name, resolved environment name and content root.
  environment : HostEnvironment
  /// The immutable variable snapshot of this run, in key order.
  env_vars : @sorted_map.SortedMap[String, String]
  /// The absolute working directory of this run.
  working_dir : @lander_core.AbsolutePath
  /// The one argparse result of this run.
  args : @argparse.Matches
}

///|
/// The values that each hook and the command get. The host makes one context
/// for each run, so each hook and the command see the same services record.
pub struct Context[S] {
  /// The services record that the factory built for this run.
  services : S
  /// The configuration of the run.
  config : @config.Config
  /// The application name, resolved environment name and content root.
  environment : HostEnvironment
  /// The immutable variable snapshot of this run, in key order.
  env_vars : @sorted_map.SortedMap[String, String]
  /// The absolute working directory of this run.
  working_dir : @lander_core.AbsolutePath
  /// The events, stop requests and cancellation checks of this run.
  lifetime : Lifetime
  /// The one argparse result, shared with the factory and all hooks.
  /// Do not change it; every hook and the command read the same value.
  args : @argparse.Matches
}

///|
/// A hook of a hosted service, or the command of a run. It can wait, and it
/// can raise an error.
pub type Hook[S] = async (Context[S]) -> Unit

///|
/// A services record that runs as the application command. Implement this
/// trait on your services record and run it with `@lander.run_app(factory)` or
/// with `@hosting.run_app` / `@hosting.run_embedded_app`.
pub(open) trait Program {
  async fn run(Self, Context[Self]) -> Unit
}

///|
/// A hosted service: a name and its optional hooks.
priv struct HostedService[S] {
  name : ServiceName
  starting : Hook[S]?
  start : Hook[S]?
  started : Hook[S]?
  stopping : Hook[S]?
  stop : Hook[S]?
  stopped : Hook[S]?
}

///|
/// The settings of a host before the services factory exists. Each step gives
/// a new builder, so a builder value does not change.
pub struct HostBuilder[S] {
  priv name : @lander_core.AppName
  priv args : Array[String]
  priv prefix : @lander_core.EnvPrefix
  priv variables : Result[@sorted_map.SortedMap[String, String], UsageError]?
  priv directory : @lander_core.AbsolutePath?
  priv environment : @conventions.EnvironmentName?
  priv environments_enabled : Bool
  priv root : @lander_core.AbsolutePath?
  priv reserved : Array[String]
  priv skip_variables : Bool
  priv convention_steps : Array[ConventionStep]
  priv make_command : CommandFactory?
  priv standard_flags : Bool
  priv mappings : Array[Mapping]
  priv report : ErrorReport?
  priv default_formats : Result[Array[@config.Format], HostError]?
  priv configure_sources : Array[
    (@config.ConfigBuilder) -> @config.ConfigBuilder raise,
  ]
  priv file_tree : @config.FileTree
  priv timeout_key : @config.KeyPath?
  priv shutdown_timeout : @lander_core.TimeLimit
  priv services : Array[HostedService[S]]
  priv factory : ((BuildContext) -> S raise)?
}

///|
/// Start a bare host builder with the application name and the command-line
/// arguments. The builder adds the prefixed variable source, but no services.
/// Omitted variables and directory come from the process on native and js,
/// and from the empty set and `/` on wasm and wasm-gc, once per run.
/// `environment` sets a default name and enables the environments part.
/// Environment files need a primary part such as `app_dirs()`. Parse the name
/// with `@conventions.EnvironmentName::parse` at the caller boundary.
pub fn[S] builder(
  name : @lander_core.AppName,
  args : Array[String],
  env_vars? : &IntoEnvVars,
  working_dir? : @lander_core.AbsolutePath,
  environment? : @conventions.EnvironmentName,
) -> HostBuilder[S] {
  {
    name,
    args: args.copy(),
    prefix: @lander_core.EnvPrefix::from_app_name(name),
    variables: env_vars.map(vars => snapshot_variables(vars)),
    directory: working_dir,
    environment,
    environments_enabled: environment is Some(_),
    root: None,
    reserved: [],
    skip_variables: false,
    convention_steps: [],
    default_formats: None,
    configure_sources: [],
    file_tree: @config.FileTree::new(),
    timeout_key: None,
    make_command: None,
    standard_flags: false,
    mappings: [],
    services: [],
    factory: None,
    report: None,
    shutdown_timeout: default_shutdown_timeout(),
  }
}

///|
fn default_shutdown_timeout() -> @lander_core.TimeLimit {
  @lander_core.TimeLimit::seconds(30) catch {
    _ => abort("30 seconds is a valid time limit")
  }
}

///|
/// Set one time budget for the full stop phase, after the command task ends.
/// The default is 30 seconds. A later step replaces an earlier value.
/// `run` applies the limit, so the console driver on native and js and the
/// Moonrun driver on wasm apply it. The embedded driver has no timer.
/// The host cancels the current hook at the limit. A hook that protects itself
/// from cancellation, or does not yield, runs until it returns, and `run` waits
/// for it.
pub fn[S] shutdown_timeout(
  builder : HostBuilder[S],
  limit : @lander_core.TimeLimit,
) -> HostBuilder[S] {
  { ..builder, shutdown_timeout: limit, }
}

///|
/// Add a hosted service with six optional hooks. The host runs all `starting`,
/// then all `start`, then all `started` hooks in registration order. After the
/// command it runs all `stopping`, then all `stop`, then all `stopped` hooks in
/// reverse order, for started services only.
/// A service counts as started when its `start` hook returns without an error,
/// or when the service has no `start` hook, the start phase reached its
/// `starting` step, and its `starting` hook succeeded or is absent.
/// A service that the start phase did not reach is not started.
/// A start failure skips the remaining start hooks and the command. A stop
/// failure does not skip later hooks.
///
/// Each service has its own name, without regard to letter case. A duplicate
/// raises `DuplicateService`. `name` is a `ServiceName`, or a `String` that the
/// step parses; a bad name raises `InvalidServiceName`.
pub fn[S] service(
  builder : HostBuilder[S],
  name : &IntoServiceName,
  starting? : Hook[S],
  start? : Hook[S],
  started? : Hook[S],
  stopping? : Hook[S],
  stop? : Hook[S],
  stopped? : Hook[S],
) -> HostBuilder[S] raise HostError {
  let name = name.into_service_name()
  for service in builder.services {
    if service.name.same_file(name) {
      raise DuplicateService(name~, existing=service.name)
    }
  }
  let services = builder.services.copy()
  services.push({ name, starting, start, started, stopping, stop, stopped, })
  { ..builder, services, }
}

///|
/// A host that is ready to run. `build` does no I/O, so the same host can run
/// more than one time.
// Only `run_embedded` (wasm, wasm-gc) and `run` on wasm read `file_tree`;
// native and js read disk. MoonBit has no override for one field, so this covers the struct.
// Remove when the build system can limit a field read to targets.
#warnings("-7")
pub struct Host[S] {
  priv name : @lander_core.AppName
  priv args : Array[String]
  priv prefix : @lander_core.EnvPrefix
  priv variables : Result[@sorted_map.SortedMap[String, String], UsageError]?
  priv directory : @lander_core.AbsolutePath?
  priv environment : @conventions.EnvironmentName?
  priv environments_enabled : Bool
  priv root : @lander_core.AbsolutePath?
  priv reserved : Array[String]
  priv skip_variables : Bool
  priv convention_steps : Array[ConventionStep]
  priv make_command : CommandFactory?
  priv standard_flags : Bool
  priv mappings : Array[Mapping]
  priv report : ErrorReport?
  priv default_formats : Result[Array[@config.Format], HostError]?
  priv configure_sources : Array[
    (@config.ConfigBuilder) -> @config.ConfigBuilder raise,
  ]
  priv file_tree : @config.FileTree
  priv timeout_key : @config.KeyPath?
  priv shutdown_timeout : @lander_core.TimeLimit
  priv services : Array[HostedService[S]]
  priv factory : (BuildContext) -> S raise
  priv missing_factory : Bool
  priv report_writer : ReportWriter?
}

///|
fn copy_format(format : @config.Format) -> @config.Format {
  { ..format, extensions: format.extensions.copy(), }
}

///|
/// Set the default configuration formats on the builder, replacing any earlier
/// default formats. Used by `@lander.cli` and `@lander.formats`.
pub fn[S] default_formats(
  builder : HostBuilder[S],
  formats : Array[@config.Format],
) -> HostBuilder[S] {
  { ..builder, default_formats: Some(Ok(formats.map(copy_format))), }
}

///|
/// Select formats from `linked` whose `Format.name` matches an entry in `names`
/// without regard to ASCII letter case, preserving linked order. If any name is
/// unknown, store `HostError::UnknownFormat` so the run fails before any file
/// read with exit code 1.
pub fn[S] select_formats(
  builder : HostBuilder[S],
  linked : Array[@config.Format],
  names : Array[String],
) -> HostBuilder[S] {
  let available = linked.map(format => format.name)
  let wanted : Array[String] = []
  for name in names {
    let lower = name.to_lower()
    if !linked.iter().any(format => format.name.to_lower() == lower) {
      return {
        ..builder,
        default_formats: Some(Err(UnknownFormat(name~, available~))),
      }
    }
    wanted.push(lower)
  }
  let selected = linked
    .filter(format => wanted.contains(format.name.to_lower()))
    .map(copy_format)
  { ..builder, default_formats: Some(Ok(selected)), }
}

///|
fn[S] adapt_unit_hook(hook : Hook[Unit]?) -> Hook[S]? {
  hook.map(f => {
    ctx => {
      let unit_ctx : Context[Unit] = {
        services: (),
        config: ctx.config,
        environment: ctx.environment,
        env_vars: ctx.env_vars,
        working_dir: ctx.working_dir,
        lifetime: ctx.lifetime,
        args: ctx.args,
      }
      f(unit_ctx)
    }
  })
}

///|
/// Store `factory` on a `HostBuilder[Unit]` and change its services type to `S`,
/// keeping every earlier setting and hosted service. Services registered before
/// this step keep their registration order and receive a `Context[Unit]`.
pub fn[S] with_factory(
  builder : HostBuilder[Unit],
  factory : (BuildContext) -> S raise,
) -> HostBuilder[S] {
  let services : Array[HostedService[S]] = builder.services.map(service => {
    name: service.name,
    starting: adapt_unit_hook(service.starting),
    start: adapt_unit_hook(service.start),
    started: adapt_unit_hook(service.started),
    stopping: adapt_unit_hook(service.stopping),
    stop: adapt_unit_hook(service.stop),
    stopped: adapt_unit_hook(service.stopped),
  })
  {
    name: builder.name,
    args: builder.args,
    prefix: builder.prefix,
    variables: builder.variables,
    directory: builder.directory,
    environment: builder.environment,
    environments_enabled: builder.environments_enabled,
    root: builder.root,
    reserved: builder.reserved,
    skip_variables: builder.skip_variables,
    convention_steps: builder.convention_steps,
    make_command: builder.make_command,
    standard_flags: builder.standard_flags,
    mappings: builder.mappings,
    report: builder.report,
    default_formats: builder.default_formats,
    configure_sources: builder.configure_sources,
    file_tree: builder.file_tree,
    timeout_key: builder.timeout_key,
    shutdown_timeout: builder.shutdown_timeout,
    services,
    factory: Some(factory),
  }
}

///|
/// Build a host using the factory stored on `builder` (from `@lander.cli` or
/// `@lander.build`). If no factory was stored, the resulting host fails before
/// any file read or hook with `HostError::MissingServicesFactory` and exit
/// code 1.
pub fn[S] build_ready(builder : HostBuilder[S]) -> Host[S] {
  match builder.factory {
    Some(factory) => build(builder, factory)
    None =>
      {
        ..build(builder, _ => raise MissingServicesFactory),
        missing_factory: true,
      }
  }
}

///|
/// Give the host with the services factory. The run calls the factory one time,
/// after the configuration load and before the first hook.
pub fn[S] build(
  builder : HostBuilder[S],
  factory : (BuildContext) -> S raise,
) -> Host[S] {
  {
    name: builder.name,
    args: builder.args,
    prefix: builder.prefix,
    variables: builder.variables,
    directory: builder.directory,
    environment: builder.environment,
    environments_enabled: builder.environments_enabled,
    root: builder.root,
    reserved: builder.reserved,
    skip_variables: builder.skip_variables,
    convention_steps: builder.convention_steps,
    make_command: builder.make_command,
    standard_flags: builder.standard_flags,
    mappings: builder.mappings,
    services: builder.services,
    factory,
    missing_factory: false,
    report: builder.report,
    shutdown_timeout: builder.shutdown_timeout,
    default_formats: builder.default_formats,
    configure_sources: builder.configure_sources,
    file_tree: builder.file_tree,
    timeout_key: builder.timeout_key,
    report_writer: None,
  }
}

///|
/// The result of a run. The run does not end the process. Only the run makes an
/// outcome, so the exit code always agrees with the failures.
pub struct RunOutcome {
  priv exit_code : ExitCode
  priv timed_out : Bool
  priv failures : Array[Error]
  priv reason : StopReason
  priv requested_code : ExitCode?
  priv signal : SignalKind?
}

///|
/// The code selected by signal, failure and application-code precedence.
pub fn RunOutcome::exit_code(self : RunOutcome) -> ExitCode {
  self.exit_code
}

///|
/// The first event that ended the run. Later stop requests do not replace it.
pub fn RunOutcome::stop_reason(self : RunOutcome) -> StopReason {
  self.reason
}

///|
/// Each failure of the factory, a hook or the command, and a shutdown timeout,
/// in the order that it occurred. The array is a copy.
pub fn RunOutcome::failures(self : RunOutcome) -> Array[Error] {
  self.failures.copy()
}

///|
/// A replacement failure report. It may write asynchronously, and receives the
/// final exit code with each failure, in occurrence order.
/// Each shutdown timeout is reported for every exit code. Other failures are
/// reported only for code 1 or 2.
/// If a report raises, the driver ignores its error and reports the next failure.
/// A report error cannot change the outcome or make `run` raise.
pub type ErrorReport = async (Error, ExitCode) -> Unit

///|
/// Replace the default standard-error report. At the end of a run, the driver
/// calls this for each shutdown timeout for every exit code, and for each other
/// failure only for code 1 or 2. Reports follow failure order.
/// If a report raises, the driver ignores its error and reports the next failure.
/// A report error cannot change the outcome or make `run` raise.
pub fn[S] error_report(
  builder : HostBuilder[S],
  report : ErrorReport,
) -> HostBuilder[S] {
  { ..builder, report: Some(report), }
}

///|
/// A writer of the lines of the default failure report.
pub type ReportWriter = async (String) -> Unit

///|
/// Send each line of the default failure report, `<name>: <message>`, to
/// `writer` instead of standard error. The run reports the same failures in the
/// same order. An application report from `error_report` keeps its behavior and
/// the writer gets no line. If the writer raises, the driver ignores its error
/// and reports the next failure. The host logging bridge uses this step to
/// write the default report through its logger.
pub fn[S] report_writer(host : Host[S], writer : ReportWriter) -> Host[S] {
  { ..host, report_writer: Some(writer), }
}
