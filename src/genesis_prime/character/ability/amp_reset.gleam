//// A stub of the AMP reset's rule that compiles, prices nothing, refuses nothing, removes nothing
//// and answers with no frame.

import genesis_prime/data/message/amp_reset_request.{type AmpResetRequest}
import genesis_prime/data/table/id.{
  type ClassId, type EldanAugmentationCategoryId, type EldanAugmentationId,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/spell/amp_spec

/// What the rule knows of the player.
pub type Player {
  Player(
    level: Int,
    class_id: ClassId,
    credits: Int,
    dead: Bool,
    in_combat: Bool,
  )
}

/// A reset the rule accepts.
pub type Reset {
  Reset(
    cost: Int,
    removed: List(EldanAugmentationId),
    remaining: List(EldanAugmentationId),
  )
}

/// Why a request is refused.
pub type Refusal {
  FreeReset
  UnknownType(reset_type: Int)
  NoCategoryRow(category: EldanAugmentationCategoryId)
  NoAmpRow(id: EldanAugmentationId)
  NotHeld(id: EldanAugmentationId)
  OtherSet(set: Int)
  Dead
  InCombat
  NotEnoughCredits(cost: Int, credits: Int)
  LeavesListRefused(refusal: amp_spec.Refusal)
}

pub fn base_cost(specs _specs: amp_spec.Specs, level _level: Int) -> Int {
  0
}

pub fn take(
  specs _specs: amp_spec.Specs,
  player _player: Player,
  request _request: AmpResetRequest,
  held held: List(EldanAugmentationId),
) -> Result(Reset, Refusal) {
  Ok(Reset(cost: 0, removed: [], remaining: held))
}

pub fn answer(reset _reset: Reset) -> List(Frame) {
  []
}
