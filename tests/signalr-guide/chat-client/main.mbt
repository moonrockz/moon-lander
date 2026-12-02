///|
async fn main {
  let url = @client.HubUrl::parse("http://127.0.0.1:5080/chat")
  @client.connect(url, connection => {
    connection.on(@contract.receive_message, message => {
      let (user, text) = message
      println("\{user}: \{text}")
    })
    connection.invoke(@contract.send_message, ("moon", "hi from MoonBit"))
    // Stay for a minute to see what the others write.
    @async.sleep(60000)
  })
}
