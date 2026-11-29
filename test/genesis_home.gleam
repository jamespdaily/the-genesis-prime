//// The folder of this machine's saved files outside the repository: the extracted
//// tables, the ground files and the table cache are each a folder under it.

import envoy

/// `sub` under `GENESIS_HOME`, else under `~/.genesis-prime`. A machine with
/// neither variable set stops the caller, so a folder is never made at the root.
pub fn folder(sub: String) -> String {
  case envoy.get("GENESIS_HOME") {
    Ok(home) -> home <> "/" <> sub
    Error(Nil) -> {
      let assert Ok(home) = envoy.get("HOME")
        as "neither GENESIS_HOME nor HOME is set"
      home <> "/.genesis-prime/" <> sub
    }
  }
}
