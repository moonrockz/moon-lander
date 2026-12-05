# native-plugin-abi Specification

## Purpose

The native plugin ABI lets an author write a service in Zig, C, Rust or another
language with a C ABI, and lets an application link it into a Moon-Lander program.

## Requirements

### Requirement: Zig is the source of the ABI

The ABI types, constants and version SHALL have one Zig source in the repository. The C
header and the MoonBit layout constants MUST come from that source through a task. A
check MUST fail when a generated file differs from a new generation, and it MUST NOT
rewrite the file.

#### Scenario: Changed field

- **WHEN** a maintainer adds a field to the Zig service table and does not generate the files again
- **THEN** the check fails and names each stale file

#### Scenario: Clean checkout

- **WHEN** the check runs on a clean checkout on Linux, macOS and Windows
- **THEN** it passes, and the generated files do not change

### Requirement: No Zig for applications

The published module SHALL hold the generated C header and the Zig source. An
application that uses the module MUST build with its C compiler and with no Zig. An
author in Zig MUST be able to import the Zig source directly. An author in another
language MUST be able to use the C header with no Moon-Lander source.

#### Scenario: Registry consumer

- **WHEN** an isolated consumer on a machine with no Zig links a plugin that is written in C
- **THEN** the build passes and the plugin runs

#### Scenario: Zig author

- **WHEN** an author builds the heartbeat service in Zig against the published Zig source
- **THEN** the service links into a native host and passes the contract scenarios

### Requirement: Zig build package

The published module SHALL hold a Zig package with the ABI source and a build helper. The
helper MUST give a static library that links into a MoonBit executable on Linux, macOS
and Windows, and the author MUST NOT need compiler flags for this. The package MUST name
the minimum Zig version that it supports.

#### Scenario: Plugin with a thread

- **WHEN** an author builds a Zig service that starts a thread, with the helper and no other build option, on Linux, macOS and Windows
- **THEN** the library links into a native host with the link flags of the guide, and the thread can ask for a tick

#### Scenario: Old Zig

- **WHEN** an author builds the plugin with a Zig version that is older than the minimum version
- **THEN** the build fails and names the minimum version

### Requirement: Versioned tables

The service table and the host table SHALL start with an ABI version and their size in
bytes. The host MUST refuse a service table with an unsupported version, a size that is
too small or a missing function, before it calls the service. A later version with more
fields at the end of a table MUST keep the meaning of the earlier fields.

#### Scenario: Unsupported version

- **WHEN** a service table has ABI version 2, and the host supports version 1
- **THEN** the load fails with an error that names both versions, and no service function runs

#### Scenario: Missing function

- **WHEN** a service table has no `handle` function
- **THEN** the load fails with an error that names `handle`

#### Scenario: Larger table

- **WHEN** a version 1 service table has a larger size than the host knows
- **THEN** the host uses the fields that it knows, and the plugin runs

### Requirement: Memory ownership

Request bytes SHALL belong to the host and MUST be valid only during the call. Response
bytes MUST come from the allocator in the host table, and they belong to the host after
the call returns. No MoonBit object MUST cross the boundary. Each byte length MUST be a
64-bit unsigned integer.

#### Scenario: Response release

- **WHEN** a service gives a 1 MiB response in 1000 calls
- **THEN** the host releases each response, and the memory use does not grow with the number of calls

#### Scenario: Empty response

- **WHEN** a service gives a response with length 0 and no data pointer
- **THEN** the host reads an empty response

### Requirement: Build-time linking

An application SHALL be able to link a native plugin at build time and select it by its
entry function. Each plugin MUST be able to use its own entry symbol, so one executable
can hold more than one native plugin. The contract MUST NOT depend on how the host
finds the entry function.

#### Scenario: Two native plugins

- **WHEN** an application links two native plugins with the entry symbols `acme_heartbeat` and `acme_audit`
- **THEN** both run in one host as separate hosted services

### Requirement: Native targets

Native plugins SHALL run in native hosts on Linux, macOS and Windows. A build for wasm,
wasm-gc or js that imports the native plugin support MUST fail.

#### Scenario: Js host

- **WHEN** a js program imports the native plugin support
- **THEN** the build fails and names the unsupported target

### Requirement: Wake request from a native thread

A native plugin that owns a thread SHALL be able to ask for a tick from any thread. The
host MUST call `tick` on its own thread within 100 ms when no other call is in progress.
Requests before that tick MUST give one tick. The plugin MUST end its threads before its
release returns. All other host functions MUST be used only during a call, on the thread
of that call.

#### Scenario: Wake from a thread

- **WHEN** an idle native plugin asks for a tick from its own thread
- **THEN** the host calls `tick` one time within 100 ms

#### Scenario: Many wake requests

- **WHEN** a plugin thread asks for a tick 100 times during one long `handle` call
- **THEN** the host calls `tick` one time after that call

### Requirement: Trusted code in the host process

The documentation SHALL state that a native plugin in the host process can end the host
with a crash, and that the host cannot stop its calls. It MUST name the worker process
as the choice for code that can crash or not return. It MUST state that a worker process
is not a sandbox.

#### Scenario: Read the guide

- **WHEN** an author reads the native plugin guide
- **THEN** the guide gives these three statements before its first linking example
