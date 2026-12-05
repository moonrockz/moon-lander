---
title: Troubleshooting
summary: Find why a plugin does not start, fails while it runs, or does not stop.
order: 7
---
# Troubleshooting

Each failure of a plugin names its service. Give the host a logger with `logger` of
`plugin_service` to see the entries of the plugin and the reason of each failure.

## The host does not start

`plugin_service` connects to the plugin in the start hook of the host. A failure there
stops the start, and the error is a `PluginServiceError`:

| Error | Cause | What to do |
| --- | --- | --- |
| `SettingsFailed` | The `settings` function raised | Check the configuration that `settings` reads |
| `ConnectFailed` | The plugin did not load: a wasm module with a missing export or an unknown import, a native table of another ABI version, or a worker program that did not start | Read the cause in the message. For a worker, check the absolute path of the program |
| `StartFailed` | `describe` or `start` failed, for example settings in a wrong form | Give the settings in the form that the plugin wants |

## A call fails

| The sender gets | Cause | The plugin |
| --- | --- | --- |
| `UnknownEvent` | The description of the plugin has no event with this name | Gets no call, and continues |
| `RejectedEvent` | `handle` refused the event, for example a wrong payload | Continues, and its planned tick stays |
| `PluginFailed` | Another error, a trap, a call over an enforced limit, a crash or a broken message | Fails. The host stops with exit code 1 |
| `PluginStopped` | The host stops | Gets its `stop` call after the call in progress |

A failed plugin gets no more calls and no `stop`. There is no automatic restart.

## A call is slow

| Message or symptom | Cause | What to do |
| --- | --- | --- |
| A warning that the service "needed N ms" and that its limit "cannot be enforced" | A call of a plugin with a limit that is not enforced took longer than the call limit | Make the call shorter, or run the plugin in a [worker](workers.md) |
| The host does not react at all | A call that is not enforced never returns | Run the plugin in a worker, or as a [wasm plugin](wasm.md) on a native host |
| `LimitReached` | A call passed an enforced limit | Raise `call_limit` of `plugin_service`, or make the call shorter |

A call runs on the event loop of the host, unless the plugin is in a worker. While a call
runs in the host process, the host does no other work.

## A wasm plugin fails

| Error | Cause |
| --- | --- |
| `MissingExport` | The module has no export for an operation, such as `moonlander_tick` |
| `UnknownImport` | The module imports a function that the host does not supply. Give it with `permit`, or remove the import |
| `MemoryLimitReached` | The plugin needs more memory than `memory(...)` allows |
| `Denied` | The plugin called a host function that the application did not permit, for example `http_request` |

## A worker fails

| Message | Cause | What to do |
| --- | --- | --- |
| "the worker ended with exit code N" | The worker program ended before its stop | Read the warnings above it: standard error of the worker is in the log |
| "the worker broke the message contract" | The plugin or a library wrote text to standard output | Write to standard error instead. Standard output belongs to the frames |
| "the host ended the worker at the call limit of N ms" | A call did not return in time | Find the slow call, or raise `call_limit` |
| A missing variable in the worker | The worker gets only the variables of its `WorkerEnvironment` | Add the variable with `WorkerEnvironment::set` |

## Still stuck

Read the contract and the failure rules in
[the plugins module guide](../../../pkgs/plugins/README.mbt.md), and open an issue on
[GitHub](https://github.com/moonrockz/moon-lander/issues) with the log of the host.
