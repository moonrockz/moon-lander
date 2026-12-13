name = "moonrockz/moon-lander-config"

version = "0.20.0"

import {
  "moonrockz/moon-lander-core@0.20.0",
  "moonbitlang/x@0.5.10",
  "moonbit-community/toml@0.5.2",
  "moonbit-community/yaml@0.0.10",
  "moonrockz/ion@0.8.0",
  "moonrockz/expect@0.8.0",
}

description = "Layered, typed configuration for the Moon-Lander framework"

repository = "https://github.com/moonrockz/moon-lander"

license = "Apache-2.0"

readme = "README.mbt.md"

// The host adapter API exists only on native and js. Canonical interface
// generation needs a backend where that package has code.

preferred_target = "native"
