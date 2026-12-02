///|
#derive(Eq, Debug)
pub(all) enum Mood {
  Calm
  Happy
  Angry
}

///|
pub extend Mood with Eq::{equal, not_equal}

///|
pub impl Show for Mood with fn output(self, logger) {
  logger.write_string(@debug.to_string(self))
}

///|
pub(all) struct Message {
  user_name : String
  text : String
  mood : Mood
  sent_at : @signalr.Timestamp
  reply_to : Int32?
}

///|
pub let mood : @signalr.Codec[Mood] = @signalr.enumeration([Calm, Happy, Angry])

///|
pub let message : @signalr.Codec[Message] = @signalr.record5(
  (user_name, text, mood, sent_at, reply_to) => {
    user_name,
    text,
    mood,
    sent_at,
    reply_to,
  },
  @signalr.field("user_name", @signalr.string(), m => m.user_name),
  @signalr.field("text", @signalr.string(), m => m.text),
  @signalr.field("mood", mood, m => m.mood),
  @signalr.field("sent_at", @signalr.timestamp(), m => m.sent_at),
  @signalr.field("reply_to", @signalr.option(@signalr.int()), m => m.reply_to),
)

///|
pub let receive : @signalr.ClientMethod[Message] = @signalr.ClientMethod::new(
  name("receive"),
  @signalr.args1(message),
)

///|
pub let mood_text : @signalr.Codec[Mood] = @signalr.enum_names(
  @signalr.EnumMapping::new([(Calm, "calm"), (Happy, "happy"), (Angry, "angry")]) catch {
    _ => abort("two moods have the same text")
  },
)
