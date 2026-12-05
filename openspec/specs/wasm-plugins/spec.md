# wasm-plugins Specification

## Purpose

Wasm plugins let an application run a service from a WebAssembly module of any source
language, with limits and with only the authority that the application gives.

## Requirements

### Requirement: Wasm plugin module

The system SHALL accept a core WebAssembly module that follows the Extism plugin ABI
and exports one function for each contract operation. The operation input and output
MUST be the contract message bytes. A module that lacks an operation export MUST be
refused before any guest code runs, with an error that names the export.

#### Scenario: Complete module

- **WHEN** an application loads a module with the five operation exports
- **THEN** the plugin starts and gets events as the `service-plugins` contract specifies

#### Scenario: Missing export

- **WHEN** a module has no export for the operation `tick`
- **THEN** the load fails with an error that names the missing export, and no guest code runs

### Requirement: Supported hosts

Wasm plugins SHALL run in native hosts and in js hosts on Node.js. A build for wasm or
wasm-gc that imports the wasm plugin support MUST fail. The other parts of the plugin
module MUST still build on their targets.

#### Scenario: Native and js

- **WHEN** the same wasm module runs in a native host and in a Node.js host
- **THEN** both hosts give the same replies for the same events

#### Scenario: Wasm host

- **WHEN** a program for wasm-gc imports the wasm plugin support
- **THEN** the build fails and names the unsupported target

### Requirement: No authority by default

A wasm plugin SHALL get no network, file, environment or process access by default. The
application MUST be able to permit a host function explicitly. A module that imports a
function that the host does not supply MUST be refused before any guest code runs, with
an error that names the import.

#### Scenario: Denied HTTP request

- **WHEN** a plugin calls the Extism HTTP function, and the application did not permit it
- **THEN** the call is denied, no connection opens, and the plugin fails with an error that names the function

#### Scenario: Unknown import

- **WHEN** a module imports `acme.launch`, and the application registers no such function
- **THEN** the load fails with an error that names `acme.launch`

### Requirement: Wasm limits

Each wasm plugin SHALL have a memory limit, and the application MUST be able to set it.
A native host MUST enforce the call limit for each call. A js host MUST report that it
does not enforce the call limit. A plugin that traps or passes a limit MUST NOT be
called again.

#### Scenario: Memory limit

- **WHEN** a plugin needs more memory than its limit in `handle`
- **THEN** the plugin fails with a memory limit error, and the host process continues to its stop phase

#### Scenario: Call limit on js

- **WHEN** an application on Node.js asks if the call limit of a wasm plugin is enforced
- **THEN** the answer is no

### Requirement: Wasm guests written in MoonBit

The system SHALL let an author build a wasm plugin from the same MoonBit service value
that runs as a MoonBit plugin. The guest support MUST build with the pinned MoonBit
toolchain and MUST NOT import a runtime that exists only under Moonrun.

#### Scenario: One service value, two kinds

- **WHEN** an author builds the MoonBit heartbeat service as a wasm module with the guest support
- **THEN** a host loads the module, and its imports hold no Moonrun runtime function
