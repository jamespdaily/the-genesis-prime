//// The channels service and the who list at 5,000 simulated players.

import load/load_judged.{type Condition}

pub fn storm_conditions(
  listed_ms _listed_ms: List(Int),
  unsettled _unsettled: Int,
) -> List(Condition) {
  []
}

pub fn restart_conditions(
  listed_ms _listed_ms: List(Int),
  unsettled _unsettled: Int,
) -> List(Condition) {
  []
}

pub fn who_conditions(
  answer_us _answer_us: List(Int),
  rows _rows: List(Int),
) -> List(Condition) {
  []
}

pub fn held_conditions(
  carried_ms _carried_ms: List(Int),
  refused_ms _refused_ms: List(Int),
  ended _ended: Bool,
  series _series: List(#(Int, Int)),
  released_ms _released_ms: Int,
) -> List(Condition) {
  []
}

pub fn room_conditions(
  line_ms _line_ms: List(Int),
  kick_ms _kick_ms: List(Int),
  listed _listed: List(Int),
) -> List(Condition) {
  []
}
