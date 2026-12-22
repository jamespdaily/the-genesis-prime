//// How a strike's states meet a unit's Interrupt Armor.

import genesis_prime/data/message/crowd_control_result.{type CrowdControlResult}
import genesis_prime/shared/creature/creature_combat.{type InterruptArmor}

pub type Met {
  Lands
  Blocks(left: Int, lines: List(Line))
}

pub type Line {
  Line(points: Int, result: CrowdControlResult)
}

pub fn met(
  maximum _maximum: InterruptArmor,
  current _current: Int,
  points _points: List(Int),
) -> Met {
  Lands
}
