///|
/// Capture a raw `ConfigNode` through `@lander_config.bind_with` so callers get exact
/// `DecodePath` and `Blame` provenance for every logging field.
priv struct RawNode {
  node : @lander_config.ConfigNode
}

///|
impl @lander_config.FromConfig for RawNode with fn from_config(node) {
  { node, }
}

///|
/// The default configuration key path (`logging`) for declarative logging
/// binding.
pub fn default_key() -> @lander_config.KeyPath {
  @lander_config.KeyPath::from_names(["logging"]) catch {
    _ => abort("unreachable: static logging key path is always valid")
  }
}

///|
fn section_node(
  config : @lander_config.Config,
  key : @lander_config.KeyPath,
) -> @lander_config.ConfigNode raise @lander_config.ConfigError {
  let raw : RawNode = @lander_config.bind_with(config, key.to_string())
  raw.node
}

///|
fn expect_table(
  node : @lander_config.ConfigNode,
) -> Unit raise @lander_config.ConfigError {
  guard node.value() is Some(value) else { return }
  guard value.type_name() == "struct" else {
    node.fail("expected table, found \{value.type_name()}")
  }
}

///|
priv enum UnknownPolicy {
  AllowAll
  RejectUnless(Array[Array[String]])
}

///|
fn parse_unknown_policy(
  unknown : @lander_config.UnknownKeys,
) -> UnknownPolicy raise @lander_config.ConfigError {
  match unknown {
    Allow => AllowAll
    Reject => RejectUnless([])
    RejectExcept(paths) => {
      let parsed = []
      for text in paths {
        parsed.push(@lander_config.KeyPath::parse(text).names())
      }
      RejectUnless(parsed)
    }
  }
}

///|
fn path_starts_with(path : Array[String], prefix : Array[String]) -> Bool {
  guard path.length() >= prefix.length() else { return false }
  for i, part in prefix {
    if path[i] != part {
      return false
    }
  }
  true
}

///|
fn check_unknown_keys(
  node : @lander_config.ConfigNode,
  prefix : Array[String],
  allowed : Array[String],
  policy : UnknownPolicy,
) -> Unit raise @lander_config.ConfigError {
  guard policy is RejectUnless(exceptions) else { return }
  for entry in node.children() {
    let name = entry.0
    if allowed.contains(name) {
      continue
    }
    let child_rel = [..prefix, name]
    if exceptions.iter().any(exc => path_starts_with(child_rel, exc)) {
      continue
    }
    if exceptions.iter().any(exc => path_starts_with(exc, child_rel)) &&
      entry.1.value() is Some(val) &&
      val.type_name() == "struct" {
      check_unknown_keys(entry.1, child_rel, [], policy)
      continue
    }
    entry.1.fail("unknown key \{name.escape()}")
  }
}

///|
fn normalize_token(text : String) -> String {
  text.trim().to_lower().to_owned()
}

///|
fn decode_level_filter(
  node : @lander_config.ConfigNode,
) -> @logging.LevelFilter raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "trace" => AtLeast(Trace)
    "debug" => AtLeast(Debug)
    "information" => AtLeast(Information)
    "warning" => AtLeast(Warning)
    "error" => AtLeast(Error)
    "critical" => AtLeast(Critical)
    "off" => Off
    _ =>
      node.fail(
        "invalid log level \{raw.escape()}: expected Trace, Debug, Information, Warning, Error, Critical, or Off",
      )
  }
}

///|
fn decode_stream(
  node : @lander_config.ConfigNode,
) -> @sinks.ConsoleStream raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "stderr" | "standarderror" | "standard_error" => StandardError
    "stdout" | "standardoutput" | "standard_output" => StandardOutput
    _ =>
      node.fail(
        "invalid console stream \{raw.escape()}: expected stderr or stdout",
      )
  }
}

///|
fn decode_color_mode(
  node : @lander_config.ConfigNode,
) -> @sinks.ColorMode raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "auto" => Auto
    "always" => Always
    "never" => Never
    _ =>
      node.fail(
        "invalid color mode \{raw.escape()}: expected auto, always, or never",
      )
  }
}

///|
fn decode_theme(
  node : @lander_config.ConfigNode,
) -> @formatting.Theme raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "literate" => Literate
    "plain" => Plain
    _ =>
      node.fail(
        "invalid console theme \{raw.escape()}: expected literate or plain",
      )
  }
}

///|
fn decode_file_format(
  node : @lander_config.ConfigNode,
) -> @rolling.FileFormat raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "text" => Text
    "jsonl" | "json_lines" | "jsonlines" => JsonLines
    _ =>
      node.fail("invalid file format \{raw.escape()}: expected text or jsonl")
  }
}

///|
fn decode_json_properties(
  node : @lander_config.ConfigNode,
) -> @formatting.JsonProperties raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "ordered_array" | "orderedarray" => OrderedArray
    "named_object" | "namedobject" => NamedObject
    _ =>
      node.fail(
        "invalid json_properties \{raw.escape()}: expected ordered_array or named_object",
      )
  }
}

///|
priv enum RollingKind {
  DailyOnly
  SizeOnly
  DailyAndSizeBoth
}

///|
fn decode_rolling_kind(
  node : @lander_config.ConfigNode,
) -> RollingKind raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  match normalize_token(raw) {
    "daily" => DailyOnly
    "size" => SizeOnly
    "daily_and_size" | "dailyandsize" => DailyAndSizeBoth
    _ =>
      node.fail(
        "invalid rolling policy \{raw.escape()}: expected daily, size, or daily_and_size",
      )
  }
}

///|
fn decode_retention(
  node : @lander_config.ConfigNode,
) -> @rolling.Retention raise @lander_config.ConfigError {
  guard node.value() is Some(value) else {
    return @rolling.Retention::default()
  }
  if value.type_name() == "string" || value.type_name() == "symbol" {
    let raw : String = @lander_config.FromConfig::from_config(node)
    if normalize_token(raw) == "all" {
      return KeepAll
    }
    node.fail(
      "invalid retain_files \{raw.escape()}: expected a positive integer or \"all\"",
    )
  }
  let count : Int32 = @lander_config.FromConfig::from_config(node)
  let retained = @rolling.RetainedFileCount::count(count) catch {
    error => node.fail(error.message())
  }
  KeepNewest(retained)
}

///|
fn decode_categories(
  node : @lander_config.ConfigNode,
  base : @logging.FilterRules,
) -> @logging.FilterRules raise @lander_config.ConfigError {
  guard node.value() is Some(_) else { return base }
  expect_table(node)
  let mut rules = base
  for entry in node.children() {
    let prefix = @logging.CategoryPrefix::parse(entry.0) catch {
      error => entry.1.fail(error.message())
    }
    let level = decode_level_filter(entry.1)
    rules = rules.with_rule(prefix, level)
  }
  rules
}

///|
fn decode_log_directory(
  node : @lander_config.ConfigNode,
  base_dir : @lander_core.AbsolutePath,
) -> @sinks.LogDirectory raise @lander_config.ConfigError {
  let raw : String = @lander_config.FromConfig::from_config(node)
  let absolute = match
    (Some(@lander_core.AbsolutePath::parse(raw)) catch { _ => None }) {
    Some(abs) =>
      match
        (Some(@lander_config.FileTreePath::from_absolute(abs)) catch {
          _ => None
        }) {
        Some(tree) =>
          @lander_core.AbsolutePath::parse(tree.to_string()) catch {
            _ => abs
          }
        None => abs
      }
    None => {
      let base_tree = @lander_config.FileTreePath::from_absolute(base_dir) catch {
        error => node.fail(error.message())
      }
      let rel_tree = @lander_config.FileTreePath::parse(raw) catch {
        error => node.fail(error.message())
      }
      let resolved = base_tree.resolve(rel_tree).to_string()
      @lander_core.AbsolutePath::parse(resolved) catch {
        error => node.fail(error.message())
      }
    }
  }
  @sinks.LogDirectory::from_absolute(absolute) catch {
    error => node.fail(error.message())
  }
}

///|
fn decode_sink_filter(
  node : @lander_config.ConfigNode,
  session_default : @logging.LevelFilter,
) -> @logging.FilterRules? raise @lander_config.ConfigError {
  let level_node = node.child("level")
  let categories_node = node.child("categories")
  let has_level = level_node.value() is Some(_)
  let has_categories = categories_node.value() is Some(_)
  guard has_level || has_categories else { return None }
  let default_filter = if has_level {
    decode_level_filter(level_node)
  } else {
    session_default
  }
  let rules = decode_categories(
    categories_node,
    @logging.FilterRules::new(default=default_filter),
  )
  Some(rules)
}

///|
fn decode_console(
  node : @lander_config.ConfigNode,
  session_default : @logging.LevelFilter,
  default_include_context : Bool,
  policy : UnknownPolicy,
) -> @sinks.ConsoleSink? raise @lander_config.ConfigError {
  expect_table(node)
  check_unknown_keys(
    node,
    ["console"],
    [
      "enabled", "stream", "level", "categories", "color", "theme", "include_context",
    ],
    policy,
  )
  let enabled_node = node.child("enabled")
  let enabled = if enabled_node.value() is Some(_) {
    @lander_config.FromConfig::from_config(enabled_node)
  } else {
    true
  }
  guard enabled else { return None }
  let stream_node = node.child("stream")
  let stream = if stream_node.value() is Some(_) {
    decode_stream(stream_node)
  } else {
    StandardError
  }
  let color_node = node.child("color")
  let color = if color_node.value() is Some(_) {
    decode_color_mode(color_node)
  } else {
    Auto
  }
  let theme_node = node.child("theme")
  let theme = if theme_node.value() is Some(_) {
    decode_theme(theme_node)
  } else {
    Literate
  }
  let ctx_node = node.child("include_context")
  let include_context = if ctx_node.value() is Some(_) {
    @lander_config.FromConfig::from_config(ctx_node)
  } else {
    default_include_context
  }
  let filter = decode_sink_filter(node, session_default)
  Some(
    @sinks.ConsoleSink::new(stream~, filter?, color~, theme~, include_context~),
  )
}

///|
fn decode_file_sink(
  name : String,
  node : @lander_config.ConfigNode,
  base_dir : @lander_core.AbsolutePath,
  session_default : @logging.LevelFilter,
  default_include_context : Bool,
  policy : UnknownPolicy,
) -> @sinks.FileSink? raise @lander_config.ConfigError {
  expect_table(node)
  check_unknown_keys(
    node,
    ["files", name],
    [
      "enabled", "directory", "stem", "format", "json_properties", "rolling", "max_bytes",
      "retain_files", "level", "categories", "include_context",
    ],
    policy,
  )
  let enabled_node = node.child("enabled")
  let enabled = if enabled_node.value() is Some(_) {
    @lander_config.FromConfig::from_config(enabled_node)
  } else {
    true
  }
  guard enabled else { return None }
  let directory = decode_log_directory(node.child("directory"), base_dir)
  let stem_node = node.child("stem")
  let stem_text = if stem_node.value() is Some(_) {
    @lander_config.FromConfig::from_config(stem_node)
  } else {
    name
  }
  let stem_blame = if stem_node.value() is Some(_) { stem_node } else { node }
  let stem = @rolling.LogFileStem::parse(stem_text) catch {
    error => stem_blame.fail(error.message())
  }
  let format_node = node.child("format")
  let format = if format_node.value() is Some(_) {
    decode_file_format(format_node)
  } else {
    @rolling.FileFormat::default()
  }
  let json_props_node = node.child("json_properties")
  let json_properties = if json_props_node.value() is Some(_) {
    decode_json_properties(json_props_node)
  } else {
    OrderedArray
  }
  let max_bytes_node = node.child("max_bytes")
  let byte_limit = if max_bytes_node.value() is Some(_) {
    let raw : Int64 = @lander_config.FromConfig::from_config(max_bytes_node)
    @rolling.FileByteLimit::bytes(raw) catch {
      error => max_bytes_node.fail(error.message())
    }
  } else {
    @rolling.FileByteLimit::default()
  }
  let rolling_node = node.child("rolling")
  let policy : @rolling.RollingPolicy = if rolling_node.value() is Some(_) {
    match decode_rolling_kind(rolling_node) {
      DailyOnly => Daily
      SizeOnly => Size(byte_limit)
      DailyAndSizeBoth => DailyAndSize(byte_limit)
    }
  } else {
    DailyAndSize(byte_limit)
  }
  let retention = decode_retention(node.child("retain_files"))
  let ctx_node = node.child("include_context")
  let include_context = if ctx_node.value() is Some(_) {
    @lander_config.FromConfig::from_config(ctx_node)
  } else {
    default_include_context
  }
  let filter = decode_sink_filter(node, session_default)
  Some(
    @sinks.FileSink::new(
      directory,
      stem,
      format~,
      policy~,
      retention~,
      filter?,
      json_properties~,
      include_context~,
    ),
  )
}

///|
/// Bind only the default level and category prefix `FilterRules` from `config`
/// at `key` (default `default_key()`). When the section is absent, returns
/// rules with `default_level` and no category overrides.
pub fn bind_filter_rules(
  config : @lander_config.Config,
  key~ : @lander_config.KeyPath = default_key(),
  default_level~ : @logging.LevelFilter = @logging.LevelFilter::default(),
) -> @logging.FilterRules raise @lander_config.ConfigError {
  let node = section_node(config, key)
  guard node.value() is Some(_) else {
    return @logging.FilterRules::new(default=default_level)
  }
  expect_table(node)
  let level_node = node.child("level")
  let resolved_default = if level_node.value() is Some(_) {
    decode_level_filter(level_node)
  } else {
    default_level
  }
  decode_categories(
    node.child("categories"),
    @logging.FilterRules::new(default=resolved_default),
  )
}

///|
/// Bind declarative logging `SessionSettings` from `config` at `key` (default
/// `default_key()`). Relative file sink directories resolve against `base_dir`.
/// When the section is absent, returns `defaults` (or
/// `SessionSettings::standard()`). Unknown keys are rejected by default with
/// exact `ConfigError` provenance.
pub fn bind_session_settings(
  config : @lander_config.Config,
  base_dir~ : @lander_core.AbsolutePath,
  key~ : @lander_config.KeyPath = default_key(),
  defaults? : @sinks.SessionSettings,
  unknown~ : @lander_config.UnknownKeys = Reject,
) -> @sinks.SessionSettings raise @lander_config.ConfigError {
  let base_settings = match defaults {
    Some(settings) => settings
    None => @sinks.SessionSettings::standard()
  }
  let node = section_node(config, key)
  let unknown_policy = parse_unknown_policy(unknown)
  guard node.value() is Some(_) else { return base_settings }
  expect_table(node)
  check_unknown_keys(
    node,
    [],
    ["level", "include_context", "categories", "console", "files", "queue"],
    unknown_policy,
  )

  let level_node = node.child("level")
  let categories_node = node.child("categories")
  let has_filter_config = level_node.value() is Some(_) ||
    categories_node.value() is Some(_)
  let session_default = if level_node.value() is Some(_) {
    decode_level_filter(level_node)
  } else {
    base_settings.filter().default_filter()
  }
  let mut session_filter = @logging.FilterRules::new(default=session_default)
  for entry in base_settings.filter().rules() {
    session_filter = session_filter.with_rule(entry.0, entry.1)
  }
  session_filter = decode_categories(categories_node, session_filter)

  let ctx_node = node.child("include_context")
  let default_include_context = if ctx_node.value() is Some(_) {
    @lander_config.FromConfig::from_config(ctx_node)
  } else {
    false
  }

  let console_node = node.child("console")
  let console = if console_node.value() is Some(_) {
    decode_console(
      console_node, session_default, default_include_context, unknown_policy,
    )
  } else {
    match base_settings.console() {
      Some(existing) =>
        if ctx_node.value() is Some(_) {
          let filter = match existing.filter() {
            Inherit => None
            Rules(rules) => Some(rules)
          }
          Some(
            @sinks.ConsoleSink::new(
              stream=existing.stream(),
              filter?,
              color=existing.color(),
              theme=existing.theme(),
              include_context=default_include_context,
            ),
          )
        } else {
          Some(existing)
        }
      None => None
    }
  }

  let files : Array[@sinks.FileSink] = []
  let files_node = node.child("files")
  if files_node.value() is Some(_) {
    expect_table(files_node)
    let entries = files_node.children()
    entries.sort_by((a, b) => a.0.compare(b.0))
    for entry in entries {
      if decode_file_sink(
          entry.0,
          entry.1,
          base_dir,
          session_default,
          default_include_context,
          unknown_policy,
        )
        is Some(file_sink) {
        for existing in files {
          if existing.directory() == file_sink.directory() &&
            existing.files().marker_name() == file_sink.files().marker_name() {
            entry.1.fail(
              "duplicate file sink for \{file_sink.files().marker_name()} in \{file_sink.directory()}",
            )
          }
        }
        files.push(file_sink)
      }
    }
  } else {
    for existing in base_settings.files() {
      files.push(existing)
    }
  }

  let mut event_limit = base_settings.event_limit()
  let mut byte_limit = base_settings.byte_limit()
  let mut record_limit = base_settings.record_limit()
  let mut drain_limit = base_settings.drain_limit()
  let queue_node = node.child("queue")
  let mut max_bytes_blame : @lander_config.ConfigNode? = None
  let mut max_record_blame : @lander_config.ConfigNode? = None
  if queue_node.value() is Some(_) {
    expect_table(queue_node)
    check_unknown_keys(
      queue_node,
      ["queue"],
      ["max_events", "max_bytes", "max_record_bytes", "drain_limit"],
      unknown_policy,
    )
    let max_events_node = queue_node.child("max_events")
    if max_events_node.value() is Some(_) {
      let raw : Int32 = @lander_config.FromConfig::from_config(max_events_node)
      event_limit = @sinks.QueueEventLimit::count(raw) catch {
        error => max_events_node.fail(error.message())
      }
    }
    let max_bytes_node = queue_node.child("max_bytes")
    if max_bytes_node.value() is Some(_) {
      max_bytes_blame = Some(max_bytes_node)
      let raw : Int64 = @lander_config.FromConfig::from_config(max_bytes_node)
      byte_limit = @sinks.QueueByteLimit::bytes(raw) catch {
        error => max_bytes_node.fail(error.message())
      }
    }
    let max_record_node = queue_node.child("max_record_bytes")
    if max_record_node.value() is Some(_) {
      max_record_blame = Some(max_record_node)
      let raw : Int64 = @lander_config.FromConfig::from_config(max_record_node)
      record_limit = @sinks.RecordByteLimit::bytes(raw) catch {
        error => max_record_node.fail(error.message())
      }
    }
    let drain_node = queue_node.child("drain_limit")
    if drain_node.value() is Some(_) {
      drain_limit = @lander_config.FromConfig::from_config(drain_node)
    }
  }

  let effective_switch = if has_filter_config {
    None
  } else {
    base_settings.filter_switch()
  }
  @sinks.SessionSettings::new(
    console?,
    files~,
    filter=session_filter,
    filter_switch?=effective_switch,
    event_limit~,
    byte_limit~,
    record_limit~,
    drain_limit~,
  ) catch {
    RecordLimitAboveQueueLimit(..) as error =>
      match (max_record_blame, max_bytes_blame) {
        (Some(rec), Some(buf)) =>
          raise Decode(failure={
            at: [
              { path: rec.path(), blame: rec.blame(), },
              { path: buf.path(), blame: buf.blame(), },
            ],
            detail: error.message(),
          })
        (Some(rec), None) => rec.fail(error.message())
        (None, Some(buf)) => buf.fail(error.message())
        (None, None) => node.fail(error.message())
      }
    error => node.fail(error.message())
  }
}
