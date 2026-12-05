---
title: Your first application
summary: Write a program that reads its configuration from defaults, a file, the environment and the command line.
order: 2
---
# Your first application

You write a program that greets a name. The name comes from its configuration, so you can
change it with a file, an environment variable or a command-line flag, and the code stays
the same.

Do the steps of [Install](install.md) first.

## 1. Write the program

`cmd/main/moon.pkg`:

```text
import {
  "moonrockz/moon-lander" @lander,
  "moonrockz/moon-lander-config" @config,
  "moonbitlang/core/env",
}

pkgtype(kind: "executable")
```

`cmd/main/main.mbt`:

```moonbit notest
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
```

| Line | What it does |
| --- | --- |
| `AppName::parse` | Gives the program its name. The name sets the file names and the prefix of the environment variables |
| `cli` | Starts a host with good defaults: the formats, the standard flags, the files and the environment variables |
| `configure` | Adds a default value for `greeting.name` |
| `run` | Loads the configuration, runs the command and stops the host with an exit code |

## 2. Run it

```shell
moon run cmd/main --target native
```

```text
Hello, world!
```

## 3. Change the name without a code change

Each source has a priority. A source with a higher priority replaces the value of a source
with a lower one.

| Source | Example | Output |
| --- | --- | --- |
| The default in the code | `"name": "world"` | `Hello, world!` |
| `hello.toml` in the working directory | `[greeting]` and `name = "Grace"` | `Hello, Grace!` |
| An environment variable | `HELLO_GREETING__NAME=Ada` | `Hello, Ada!` |
| A file that you name | `--config other.toml` | The name in `other.toml` |

The environment variable has the prefix of the program name, `HELLO_`. Two underscores
separate the parts of a key.

Try the file:

```shell
printf '[greeting]\nname = "Grace"\n' > hello.toml
moon run cmd/main --target native
```

```text
Hello, Grace!
```

## 4. See the flags

```shell
moon run cmd/main --target native -- --help
```

```text
Usage: hello [options]

Options:
  -h, --help                   Show help information.
  --isolated                   Skip the optional configuration layers.
  --environment <environment>  The environment name, for example Staging.
  --config <config>            The primary configuration file.
  --project <project>          The workspace member, by path or name.
```

## Next

| To | Read |
| --- | --- |
| Add your own commands, services and a services record | [Moon-Lander](../../pkgs/lander/README.mbt.md) |
| Bind configuration to typed values | [Configuration](../../pkgs/config/README.mbt.md) |
| Write structured logs | [Logging](../../pkgs/logging/README.mbt.md) |
| Run plugins as services | [Plugin guides](../guides/plugins/index.md) |
