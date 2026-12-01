//// What a fight's press must show (`fight_bot.struck_or_missed`). A press that struck
//// nothing is a crash, a RapidTap ability's first tap included: its base proxies a Damage 1
//// spell, so the first tap strikes (Spell4Effects 177146 to Spell4 70033 and 83776 to 38767,
//// both type 26 over a damage row).

import bots/fight_bot
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_target_info.{SpellTargetInfo}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/unit/cast/frame as cast_frame
import tools/owned_test

const target = 0x1001

const other = 0x2002

fn opened() -> Frame {
  cast_frame.opened_frame(
    spell4_id: Spell4Id(32_078),
    bag_spell: Spell4Id(32_078),
    cast_id: 5,
  )
}

fn go_on(unit_id unit_id: Int) -> Frame {
  cast_frame.went_frame(go: SpellGo(
    cast_id: 5,
    ignore_cooldown: 0,
    destination: SpellPosition(x: 0, y: 0, z: 0),
    targets: [
      SpellTargetInfo(
        unit_id:,
        index: 0,
        flags: 0,
        instance_count: 1,
        combat_result: combat_result.Hit,
        effects: [],
      ),
    ],
    initial_positions: [],
    telegraph_positions: [],
    missiles: [],
    phase: 0,
  ))
}

pub fn a_press_that_opened_a_threshold_and_struck_nothing_is_not_struck_test() -> Nil {
  use <- owned_test.run(5000)
  assert !fight_bot.struck_or_missed(
    seen: [opened(), go_on(unit_id: other)],
    pressed: [opened(), go_on(unit_id: other)],
    target:,
  )
    as "a 0x816 with no go on the target is a press that struck nothing"
  assert fight_bot.struck_or_missed(
    seen: [opened(), go_on(unit_id: target)],
    pressed: [opened(), go_on(unit_id: target)],
    target:,
  )
    as "a go on the target is a strike"
}
