name = "moonrockz/moon-lander-tests"

// Tooling and tests must never publish. The pinned toolchain rejects private publication.

private = true

version = "0.25.0"

import {
  "moonrockz/notebooks@0.25.0",
  "moonrockz/moon-lander@0.25.0",
  "moonrockz/moon-lander-core@0.25.0",
  "moonrockz/moon-lander-config@0.25.0",
  "moonrockz/moon-lander-logging@0.25.0",
  "moonrockz/moon-lander-diagnostics@0.25.0",
  "moonrockz/moon-lander-mediator@0.25.0",
  "moonrockz/moon-lander-hosting@0.25.0",
  "moonrockz/moon-lander-moonx@0.25.0",
  "moonrockz/moon-lander-logging-hosting-async@0.25.0",
  "moonrockz/moon-lander-actors@0.25.0",
  "moonrockz/moon-lander-runtime@0.25.0",
  "moonrockz/openrpc@0.25.0",
  "moonrockz/sigstore@0.25.0",
  "moonrockz/signalr@0.25.0",
  "moonrockz/moon-lander-hubs@0.25.0",
  "moonrockz/moon-lander-plugins@0.25.0",
  "moonrockz/moon-lander-eventing@0.25.0",
  "moonrockz/eventing@0.1.0",
  "moonrockz/ion@0.8.0",
  "moonrockz/extism@0.3.1",
  "moonrockz/moonspec@0.13.0",
  "moonrockz/expect@0.8.0",
  "moonbitstack/mooncred@0.9.0",
  "moonbitstack/mooncrypt@0.5.3",
  "moonbitstack/moonbase@0.5.2",
  "ryota0624/oauth2@0.2.3",
}

description = "Acceptance tests and domain laws for Moon-Lander, excluded from publication"

license = "Apache-2.0"

readme = "README.md"

preferred_target = "js"
