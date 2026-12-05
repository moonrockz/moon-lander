name = "moonrockz/moon-lander-tests"

// Tooling and tests must never publish. The pinned toolchain rejects private publication.

private = true

version = "0.17.0"

import {
  "moonrockz/notebooks@0.17.0",
  "moonrockz/moon-lander@0.17.0",
  "moonrockz/moon-lander-core@0.17.0",
  "moonrockz/moon-lander-config@0.17.0",
  "moonrockz/moon-lander-logging@0.17.0",
  "moonrockz/moon-lander-mediator@0.17.0",
  "moonrockz/moon-lander-hosting@0.17.0",
  "moonrockz/moon-lander-moonx@0.17.0",
  "moonrockz/moon-lander-logging-hosting-async@0.17.0",
  "moonrockz/moon-lander-actors@0.17.0",
  "moonrockz/openrpc@0.17.0",
  "moonrockz/sigstore@0.17.0",
  "moonrockz/signalr@0.17.0",
  "moonrockz/moon-lander-hubs@0.17.0",
  "moonrockz/moon-lander-plugins@0.17.0",
  "moonrockz/ion@0.8.0",
  "moonrockz/extism@0.3.1",
  "moonrockz/moonspec@0.13.0",
  "moonrockz/expect@0.8.0",
}

description = "Acceptance tests and domain laws for Moon-Lander, excluded from publication"

license = "Apache-2.0"

readme = "README.md"

preferred_target = "js"
