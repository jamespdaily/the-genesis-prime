//// The soak server's log filter. Not written yet: `blank` changes nothing and `install`
//// installs nothing.

import gleam/dynamic.{type Dynamic}

/// The term with the value of every `password` key blanked.
pub fn blank(event event: Dynamic) -> Dynamic {
  event
}

/// Adds the filter to the logger, before any handler.
@external(erlang, "soak_log_filter_ffi", "install")
pub fn install() -> Nil

/// Takes the filter away again.
@external(erlang, "soak_log_filter_ffi", "remove")
pub fn remove() -> Nil
