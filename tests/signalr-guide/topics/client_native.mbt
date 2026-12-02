///|
pub async fn use_streams(connection : @client.HubConnection) -> Unit {
  connection.stream(countdown, 5, n => println("\{n}..."))
  let numbers = @client.Upload::new(@signalr.double(), send => {
    for number in [1.0, 2.0, 6.0] {
      send(number)
    }
  })
  let result = connection.invoke(average, (), uploads=[numbers])
  println("average: \{result}")
}

///|
pub async fn answer_questions(connection : @client.HubConnection) -> Unit {
  connection.on_call(confirm, question => {
    println(question)
    true
  })
  connection.invoke(leave_room, @signalr.GroupName::parse("lobby"))
}

///|
pub async fn connect_as(token : String) -> Unit {
  let options = @client.ClientOptions::new(access_token=() => {
    Some(@signalr.AccessToken::parse(token))
  })
  let url = @client.HubUrl::parse("http://127.0.0.1:5080/chat")
  @client.connect(url, options~, connection => {
    connection.invoke(enter_room, @signalr.GroupName::parse("lobby"))
  })
}
