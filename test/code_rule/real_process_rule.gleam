//// The real-process rule: a test that starts a real process is tagged.

import code_rule/source.{type Breach, type SourceFile}
import code_rule/whole_server_rule.{type Found}

/// A function the call graph does not pass through: a short program it runs.
pub type ShortCall {
  ShortCall(module: String, function: String, reason: String)
}

pub const short_calls: List(ShortCall) = []

pub const tool_calls: List(ShortCall) = []

pub fn real_process_tests(
  files _files: List(SourceFile),
  short_calls _short_calls: List(ShortCall),
) -> List(Found) {
  panic as "the real-process rule is not built"
}

pub fn untagged_breaches(
  files _files: List(SourceFile),
  short_calls _short_calls: List(ShortCall),
) -> List(Breach) {
  panic as "the real-process rule is not built"
}

pub fn stale_breaches(
  files _files: List(SourceFile),
  short_calls _short_calls: List(ShortCall),
) -> List(Breach) {
  panic as "the real-process rule is not built"
}

pub fn primitive_breaches(
  files _files: List(SourceFile),
  erlang _erlang: List(SourceFile),
  short_calls _short_calls: List(ShortCall),
  tool_calls _tool_calls: List(ShortCall),
) -> List(Breach) {
  panic as "the real-process rule is not built"
}
