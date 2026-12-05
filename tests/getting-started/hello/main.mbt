///|
fn main raise {
  "hello"
  |> @lander.AppName::parse
  |> @lander.cli(@env.args()[1:].to_owned())
  |> @lander.configure(sources => {
    sources |> @config.defaults({ "greeting": { "name": "world" } })
  })
  |> @lander.run(ctx => {
    let name = @config.get_text(ctx.config, "greeting.name")
    println("Hello, \{name}!")
  })
}
