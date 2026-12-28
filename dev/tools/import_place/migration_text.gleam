//// The migration that writes a plan.

import gleam/option.{type Option}
import tools/import_place/plan.{type Plan}

pub type Target {
  DryRun
  ToFile(path: String)
}

/// The migration's text, `None` for a dry run and for a plan that stops. `header`
/// is the command line and the commit of the files.
pub fn text(
  plan _plan: Plan,
  header _header: List(String),
  target _target: Target,
) -> Option(String) {
  todo
}
