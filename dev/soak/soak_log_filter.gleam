//// The soak server's log filter: a primary logger filter that blanks the value of every
//// `password` key (atom, binary or string) in a log event before any handler sees it, so a
//// crashed database process's report cannot carry the scratch database's password into the
//// server log. A password written inside a plain text is not found: a stated gap.

import gleam/dynamic.{type Dynamic}

/// The term with the value of every `password` key blanked.
@external(erlang, "soak_log_filter_ffi", "blank")
pub fn blank(event event: Dynamic) -> Dynamic

/// Adds the filter to the logger, before any handler.
@external(erlang, "soak_log_filter_ffi", "install")
pub fn install() -> Nil

/// Takes the filter away again.
@external(erlang, "soak_log_filter_ffi", "remove")
pub fn remove() -> Nil
