//// The supervision tree's part of the health report: the five supervisors the sampler counts, what
//// the report holds of each, and the pure rule that tells a restart from the pids the sampler found.
//// Nothing here calls a process or reads the clock.

import gleam/dict.{type Dict}
import gleam/option.{type Option}

/// The supervisors the report lists: the factory supervisors the server's settings name. Only a
/// factory supervisor can be found by name (`gleam_otp` 1.3.0's `static_supervisor` has no `named`),
/// and only one is safe to call: a call to a worker could crash it.
pub type Key {
  Store
  Writers
  Creatures
  Units
  Maps
}

/// Every key, in the order the report lists them.
pub fn all() -> List(Key) {
  [Store, Writers, Creatures, Units, Maps]
}

/// The key's name in the report's JSON.
pub fn key(key: Key) -> String {
  case key {
    Store -> "store"
    Writers -> "writers"
    Creatures -> "creatures"
    Units -> "units"
    Maps -> "maps"
  }
}

/// The key a name in the report's JSON stands for, or an error for any other text.
pub fn from_key(text: String) -> Result(Key, Nil) {
  case text {
    "store" -> Ok(Store)
    "writers" -> Ok(Writers)
    "creatures" -> Ok(Creatures)
    "units" -> Ok(Units)
    "maps" -> Ok(Maps)
    _ -> Error(Nil)
  }
}

/// What the report holds of a supervisor that answered: its own count of active children and the
/// times the sampler saw its pid change.
pub type Counted {
  Counted(active: Int, restarts: Int)
}

/// The report's tree: each watched supervisor with its counts, or none when it gave no answer at
/// that tick.
pub type Tree =
  Dict(Key, Option(Counted))

/// What the sampler keeps of one supervisor between ticks: the last pid it found for the name and
/// how many times a later pid differed from the one before.
pub type Seen(pid) {
  Seen(last: Option(pid), restarts: Int)
}

/// What the sampler has seen of a supervisor before its first look.
pub fn unseen() -> Seen(pid) {
  Seen(last: option.None, restarts: 0)
}

/// The tally after a look that found `found` (none when no process holds the name). A restart is
/// each time the pid found differs from the last pid found: the first pid found is a first sight
/// and counts nothing, the same pid again counts nothing, and a look that finds no process keeps
/// the last pid and the tally, so the same pid after a gap is no restart and a new one is one.
///
/// This is a lower bound, as a supervisor keeps no public lifetime count (`supervisor.erl`
/// :2262-2300 holds only the restarts inside its period, privately, and a factory's children are
/// temporary, so `count_children` always gives 0 for them): two replacements between two looks
/// count once, and the tally starts again at 0 when the sampler restarts, since it lives in the
/// sampler's state. It cannot say why: a registry that fails in the world's `rest_for_one` order
/// replaces the creature, unit and map supervisors together, and each shows one restart.
pub fn seen_after(seen: Seen(pid), found: Option(pid)) -> Seen(pid) {
  case seen.last, found {
    _, option.None -> seen
    option.None, option.Some(_) -> Seen(..seen, last: found)
    option.Some(last), option.Some(now) if last == now -> seen
    option.Some(_), option.Some(_) ->
      Seen(last: found, restarts: seen.restarts + 1)
  }
}
