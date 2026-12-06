//// A non-empty list of reward ids that a number picks from by its remainder: the server's own
//// pick among rows the client's tables hold equal (a marked guess, so a reader of the pick finds
//// one place). The pick is stable: the same list and number give the same id.

import gleam/list

/// A list of ids in the order the caller gave, with at least one.
pub type Rotation {
  Rotation(first: Int, rest: List(Int))
}

/// The ids as a rotation, or nothing when there are none.
pub fn from_ids(ids ids: List(Int)) -> Result(Rotation, Nil) {
  case ids {
    [] -> Error(Nil)
    [first, ..rest] -> Ok(Rotation(first:, rest:))
  }
}

/// The id at `turn` modulo the count of ids; `turn` is not negative.
pub fn at(rotation rotation: Rotation, turn turn: Int) -> Int {
  let Rotation(first:, rest:) = rotation
  let place = turn % { 1 + list.length(rest) }
  list.index_fold(rest, first, fn(picked, id, index) {
    case index + 1 == place {
      True -> id
      False -> picked
    }
  })
}

/// The seconds of a day, the step of a daily pick: the reset comes once a day.
const seconds_in_a_day = 86_400

/// The id the day of a reset picks, `reset_time` in Unix seconds (0 before the server has told
/// the reset): `at` the day number. The Good contracts and the rotation essence both pick by
/// it, so the two rotate together.
pub fn of_reset(
  rotation rotation: Rotation,
  reset_time reset_time: Int,
) -> Int {
  at(rotation:, turn: reset_time / seconds_in_a_day)
}
