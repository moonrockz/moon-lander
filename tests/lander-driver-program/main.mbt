///|
struct DriverApp {
  label : String
}

///|
impl @lander.Program for DriverApp with fn run(self, ctx) {
  println("app=\{self.label}")
  ctx.lifetime.stop_application()
}

///|
fn main raise {
  let tree = @config.FileTree::new(complete=true)
  "acme"
  |> @lander.AppName::parse
  |> @lander.cli(
    [],
    env_vars=({} : Map[String, String]),
    working_dir=@lander.AbsolutePath::root(),
  )
  |> @lander.files(tree)
  |> @lander.command((name, standard) => {
    @hosting_argparse.Command(
      name,
      options=standard.options(),
      flags=standard.flags(),
    )
  })
  |> @lander.service("a", start=_ => println("hook=a.start"), stop=_ => {
    println("hook=a.stop")
  })
  |> @lander.run_app(_ => DriverApp::{ label: "ok", })
}
