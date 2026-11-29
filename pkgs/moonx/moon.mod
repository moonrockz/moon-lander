name = "moonrockz/moon-lander-moonx"

version = "0.11.0"

import {
  "moonbitlang/x@0.5.6",
}

description = "Optional isolated Moonx process launcher and private Node payload lifetime"

repository = "https://github.com/moonrockz/moon-lander"

license = "Apache-2.0"

readme = "README.mbt.md"

// The frozen async 0.22.5 subset in runtime/ calls `Set::add`, which MoonBit 1.0 deprecates, and
// the subset must not change (RUNTIME.md). So deprecation warnings are off for this module, and
// the root, driver and launch packages turn them on again. Remove this when the frozen closure
// goes away (see the return path in RUNTIME.md).

warnings = "-deprecated"
