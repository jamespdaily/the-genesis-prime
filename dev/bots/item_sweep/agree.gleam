//// How the server's answer to the use of an item stands to what the client's rows allow.

import bots/item_sweep/answer.{type Answer}
import bots/item_sweep/expect.{type Expected}
import gleam/option.{type Option, None}

/// A class of answers the sweep cannot hold to the client's rows, each stated and counted.
pub type Gap {
  /// 285 where the rows name no refusal: the server's own answer for a spell it does not build.
  NotBuilt
  /// 285 where the rows allow the refusal `first` (17, 151 or 281).
  NotBuiltBehind(first: Int)
  /// A refusal the rows allow, but not their first: the earlier one is a prerequisite.
  LaterRefusal(server: Int, first: Int)
  /// 105: the spell's range is under the distance the character stands from the creature.
  OutOfRange
  /// 89: the spell is cast at a creature of a target group, which the creature is not in.
  OtherTargetGroup
  /// 180: an item earlier in the run taught the same schematic.
  SchematicTaught
}

/// What the sweep says of one answer.
pub type Agreement {
  Agrees
  Gap(gap: Gap)
  Differs(why: String)
}

/// What a "no target" answer hides: the effects of its spell the sweep does not see.
pub type Hidden {
  LostBuff
  LostSchematic
  NoEffectRows
  OtherEffects
}

/// The number of answers of each class of gap.
pub const gap_counts: List(#(Gap, Int)) = []

/// The number of "no target" answers of each class.
pub const hidden_counts: List(#(Hidden, Int)) = []

pub fn agreement(
  row row: Expected,
  answer answer: Answer,
  level level: Int,
) -> Agreement {
  let _ = #(row, answer, level)
  Differs(why: "not read yet")
}

pub fn hidden(row row: Expected, answer answer: Answer) -> Option(Hidden) {
  let _ = #(row, answer)
  None
}
