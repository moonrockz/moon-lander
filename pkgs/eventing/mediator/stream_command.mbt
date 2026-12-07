///|
/// Immutable command envelope pairing a validated `@eventing.StreamId`,
/// a domain command `C`, and `@eventing.EventMetadata`.
#derive(Eq, @debug.Debug)
pub struct StreamCommand[C] {
  priv stream_id : @eventing.StreamId
  priv command : C
  priv metadata : @eventing.EventMetadata
}

///|
/// Construct an immutable `StreamCommand` for `stream_id` and `command`.
/// When `metadata` is omitted, `@eventing.EventMetadata::empty()` is used.
pub fn[C] StreamCommand::new(
  stream_id~ : @eventing.StreamId,
  command~ : C,
  metadata? : @eventing.EventMetadata,
) -> StreamCommand[C] {
  {
    stream_id,
    command,
    metadata: metadata.unwrap_or(@eventing.EventMetadata::empty()),
  }
}

///|
/// Return the target `@eventing.StreamId` of `self`.
pub fn[C] StreamCommand::stream_id(
  self : StreamCommand[C],
) -> @eventing.StreamId {
  self.stream_id
}

///|
/// Return the domain command carried by `self`.
pub fn[C] StreamCommand::command(self : StreamCommand[C]) -> C {
  self.command
}

///|
/// Return the `@eventing.EventMetadata` attached to `self`.
pub fn[C] StreamCommand::metadata(
  self : StreamCommand[C],
) -> @eventing.EventMetadata {
  self.metadata
}

///|
/// Return a new `StreamCommand` with `metadata` replaced while leaving `self`
/// unchanged.
pub fn[C] StreamCommand::with_metadata(
  self : StreamCommand[C],
  metadata : @eventing.EventMetadata,
) -> StreamCommand[C] {
  { stream_id: self.stream_id, command: self.command, metadata, }
}
