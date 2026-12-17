//// A click on a tradeskill trainer: the request 0x7EA {unit, 43} (`interaction.take`) and what
//// the character does with its result. Expected values come from these places.
//// - `0x1403a71f0` (the click call, kind 43): the client opens its own trainer window inside
////   the call, so the server answers with nothing; the click first ends the interaction that
////   was open, so a refused click closes any window.
//// - `0x140479560.trainer_kinds`: the client marks a unit with kind 43 when its Creature2
////   `tradeSkillIdTrainer` is not 0 and the player's level is at least 10 (`cmp 0xa jb`), and
////   reads no level on the click path (`0x14039d2c0`, `0x1403a71f0`, `0x1403add00`), so the
////   server refuses a lower level as a value the client would not send.
//// - `0x1403add00` and `0x1403e85d0.interaction_check`: the client sends no click for a unit
////   that is gone, dead, not a creature, Hostile to the player or beyond the reach; the server
////   still refuses one. The reach of kind 43 is 6.0 (`0x140c48150.43`) plus the 3.0 the
////   request may add (`opcode.0x7ea`), between the two bodies' edges.
//// - The rows (`trainer_support`): Creature2 19938 (Crafting Trainer Thorpe, faction 171) and
////   31898 (Archie the Architect, faction 171) are Friendly to an Exile; 36167 (Adjutant
////   Trixion) is of faction 170, which Faction2Relationship 686 makes Hostile to an Exile, and
////   Faction2Relationship 685 makes faction 171 Hostile to a Dominion player. Their trainer
////   columns are -1, 17 and -1; the nine tradeskills the column -1 lists are the Tradeskill rows
////   whose flags have neither bit 1 nor bit 16, in the table's row order (`0x14065efc0.order`).

import genesis_prime/character/character
import genesis_prime/character/character_rule.{Log}
import genesis_prime/character/interaction.{Closes, Opens, Trainer}
import genesis_prime/character/tradeskill/tradeskill_trainer.{Opened}
import genesis_prime/data/table/id.{TradeskillId}
import genesis_prime/platform/step/step.{LogDebug, LogWarning}
import genesis_prime/shared/unit/player_faction.{Dominion, Exile}
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/character_rule_driver_support as driver
import support/trainer_support as trainers
import support/vendor_support
import tools/owned_test

/// The nine tradeskills a column of -1 lists.
const the_nine = [1, 12, 13, 14, 15, 16, 17, 18, 21]

/// The edge gap a request is answered up to: 6.0 for kind 43 plus the 3.0 a request may add.
const reach = 9.0

fn listed(ids ids: List(Int)) -> List(id.TradeskillId) {
  list.map(ids, TradeskillId)
}

/// What the rule says of a request of kind 43 on the creature, `gap` from the player's edge.
fn click(
  creature_id creature_id: Int,
  gap gap: Float,
  faction faction: player_faction.PlayerFaction,
  level level: Int,
) -> interaction.Taken {
  trainers.taken(
    player: trainers.player(faction:, level:),
    picture: trainers.picture(creature_id:, gap:, alive: True),
    unit_id: trainers.unit,
    kind: trainers.kind,
    logged: set.new(),
  )
}

/// Asserts the request is declined: one warning that holds each of the words, and no window.
fn assert_declined(
  taken taken: interaction.Taken,
  words words: List(String),
) -> Nil {
  let assert [interaction.Log(level: LogWarning, text:)] = taken.effects
    as "a declined request is one warning the first time its reason is met"
  list.each(words, fn(word) {
    assert string.contains(text, word) as { "the warning names " <> word }
  })
  assert taken.window == Closes as "a declined request leaves no window open"
}

pub fn a_trainer_click_opens_the_window_for_a_player_of_level_10_in_reach_test() -> Nil {
  use <- owned_test.run(10_000)
  assert !trainers.hostile_to(faction_id: trainers.faction_of(
    creature_id: trainers.thorpe,
  )).exile
    as "precondition: the faction 171 trainer is not Hostile to an Exile"
  list.each(
    [
      #(trainers.thorpe, 10, the_nine, "level 10 is the first level that opens"),
      #(trainers.thorpe, 11, the_nine, "level 11 opens: the boundary is 10"),
      #(trainers.thorpe, 50, the_nine, "level 50 opens"),
      #(
        trainers.archie,
        10,
        [17],
        "a trainer whose column is 17 lists that one tradeskill",
      ),
    ],
    fn(row) {
      let #(creature_id, level, ids, why) = row
      let taken = click(creature_id:, gap: 1.0, faction: Exile, level:)
      assert taken.effects == []
        as {
          why
          <> ": the client opens its own window, so the server answers nothing"
        }
      assert taken.window
        == Opens(
          opened: Trainer(Opened(unit_id: trainers.unit, listed: listed(ids:))),
        )
        as {
          why
          <> ": the window is held on the unit with the tradeskills it lists"
        }
      assert taken.logged == set.new() as { why <> ": nothing is logged" }
    },
  )
}

pub fn a_trainer_click_by_a_player_below_level_10_is_declined_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each([1, 5, 9], fn(level) {
    assert_declined(
      click(creature_id: trainers.thorpe, gap: 1.0, faction: Exile, level:),
      ["below level 10"],
    )
  })
}

pub fn a_trainer_click_on_a_unit_with_no_trainer_column_is_declined_test() -> Nil {
  use <- owned_test.run(10_000)
  // Dorian Walker (a vendor and a quest giver, faction 171) and the Dominion Battle Beast (a
  // creature with a quest, faction 1441, Hostile to an Exile by Faction2Relationship 2943) have
  // the column 0: the client marks neither with kind 43. Each is clicked by the player it is not
  // Hostile to, so the column is the only reason.
  list.each([#(74_812, Exile), #(73_464, Dominion)], fn(row) {
    let #(creature_id, faction) = row
    let hostile =
      trainers.hostile_to(faction_id: trainers.faction_of(creature_id:))
    assert !{
      case faction {
        Exile -> hostile.exile
        Dominion -> hostile.dominion
      }
    }
      as "precondition: the unit is not Hostile to the clicking player, so the column is the reason"
    assert_declined(click(creature_id:, gap: 1.0, faction:, level: 10), [
      "not a tradeskill trainer",
    ])
  })
}

pub fn a_trainer_click_by_a_player_hostile_to_the_trainer_is_declined_test() -> Nil {
  use <- owned_test.run(10_000)
  let trixion_faction = trainers.faction_of(creature_id: trainers.trixion)
  let thorpe_faction = trainers.faction_of(creature_id: trainers.thorpe)
  assert trainers.hostile_to(faction_id: trixion_faction).exile
    as "precondition: Faction2Relationship 686 makes faction 170 Hostile to an Exile"
  assert trainers.hostile_to(faction_id: thorpe_faction).dominion
    as "precondition: Faction2Relationship 685 makes faction 171 Hostile to a Dominion player"
  assert !trainers.hostile_to(faction_id: trixion_faction).dominion
    as "precondition: faction 170 is Friendly to a Dominion player"
  assert_declined(
    click(creature_id: trainers.trixion, gap: 1.0, faction: Exile, level: 10),
    ["Hostile"],
  )
  assert_declined(
    click(creature_id: trainers.thorpe, gap: 1.0, faction: Dominion, level: 10),
    ["Hostile"],
  )
  // The control: the same Dominion player opens the window of the trainer that is not Hostile.
  let taken =
    click(creature_id: trainers.trixion, gap: 1.0, faction: Dominion, level: 10)
  assert taken.window
    == Opens(
      opened: Trainer(Opened(
        unit_id: trainers.unit,
        listed: listed(ids: the_nine),
      )),
    )
    as "a trainer that is not Hostile to the Dominion player opens"
}

pub fn a_trainer_click_out_of_reach_is_declined_test() -> Nil {
  use <- owned_test.run(10_000)
  let opens =
    click(
      creature_id: trainers.thorpe,
      gap: reach -. 0.1,
      faction: Exile,
      level: 10,
    )
  assert opens.window
    == Opens(
      opened: Trainer(Opened(
        unit_id: trainers.unit,
        listed: listed(ids: the_nine),
      )),
    )
    as "a gap just inside 9.0 opens"
  list.each([reach +. 0.1, 40.0], fn(gap) {
    assert_declined(
      click(creature_id: trainers.thorpe, gap:, faction: Exile, level: 10),
      ["too far"],
    )
  })
}

pub fn a_trainer_click_on_a_dead_unit_a_missing_unit_or_another_player_is_declined_test() -> Nil {
  use <- owned_test.run(10_000)
  let player = trainers.player(faction: Exile, level: 10)
  let declined = fn(picture, unit_id) {
    trainers.taken(
      player:,
      picture:,
      unit_id:,
      kind: trainers.kind,
      logged: set.new(),
    )
  }
  assert_declined(
    declined(
      trainers.picture(creature_id: trainers.thorpe, gap: 1.0, alive: False),
      trainers.unit,
    ),
    ["dead"],
  )
  assert_declined(
    declined(
      trainers.picture(creature_id: trainers.thorpe, gap: 1.0, alive: True),
      99,
    ),
    ["not shown"],
  )
  assert_declined(
    declined(
      trainers.picture(creature_id: trainers.thorpe, gap: 1.0, alive: True),
      trainers.another_player,
    ),
    ["not a creature"],
  )
}

pub fn a_declined_trainer_click_closes_any_open_window_and_logs_once_test() -> Nil {
  use <- owned_test.run(10_000)
  // A Dominion character of level 10, with Adjutant Trixion (Friendly to it) 40.0 away.
  let #(entered, rules) = driver.a_medic_at(level: 10)
  let rules = trainers.rules_with_the_vendor(rules:)
  let far =
    trainers.picture(creature_id: trainers.trixion, gap: 40.0, alive: True)
  let hostile =
    trainers.picture(creature_id: trainers.thorpe, gap: 1.0, alive: True)
  let trainer_window =
    Some(Trainer(Opened(unit_id: trainers.unit, listed: listed(ids: [13]))))
  let debug_lines = fn(outs) {
    list.filter(outs, fn(out) {
      case out {
        Log(level: LogDebug, ..) -> True
        _ -> False
      }
    })
  }
  // A vendor window is open: the refused click closes it, and the first refusal warns.
  let vendor_open =
    character.State(
      ..entered.character,
      window: option.map(vendor_support.walkers_window(), interaction.Vendor),
    )
  let #(after, outs) =
    trainers.clicked(
      state: vendor_open,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture: far,
    )
  assert after.window == None
    as "a refused trainer click closes the vendor window and opens no trainer window"
  let assert [first] = driver.warnings(outs)
    as "the first refusal of a reason is one warning"
  assert string.contains(first, "too far") as "the warning names the reason"
  // A trainer window is open: the same refusal closes it, and a reason met before is a debug line.
  let #(again, outs) =
    trainers.clicked(
      state: character.State(..after, window: trainer_window),
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture: far,
    )
  assert again.window == None
    as "a refused trainer click closes the trainer window and opens no vendor window"
  assert driver.warnings(outs) == []
    as "the same reason a second time is not a warning"
  let assert [Log(level: LogDebug, text: second)] = debug_lines(outs)
    as "the same reason a second time is one debug line"
  assert string.contains(second, "too far") as "the debug line names the reason"
  // Another reason warns again.
  let #(_, outs) =
    trainers.clicked(
      state: again,
      rules:,
      unit_id: trainers.unit,
      kind: trainers.kind,
      picture: hostile,
    )
  let assert [other] = driver.warnings(outs)
    as "a reason not met before warns the first time it is met"
  assert string.contains(other, "Hostile")
    as "the second warning names its own reason"
}
