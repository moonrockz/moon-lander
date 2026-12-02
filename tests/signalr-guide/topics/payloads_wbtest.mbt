///|
test "the payload guide shows the JSON of a message" {
  let value = message.encode({
    user_name: "ana",
    text: "hi",
    mood: Happy,
    sent_at: @signalr.Timestamp::parse("2026-12-02T10:15:00Z"),
    reply_to: None,
  })
  assert_eq(
    value.to_json_text(),
    "{\"userName\":\"ana\",\"text\":\"hi\",\"mood\":1,\"sentAt\":\"2026-12-02T10:15:00Z\",\"replyTo\":null}",
  )
  assert_eq(mood_text.encode(Happy), String("happy"))
  assert_eq(receive.name().to_string(), "receive")
}
