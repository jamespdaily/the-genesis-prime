//// What a bot presses in a fight (`fight_plan.plan`), over the client's rows of the six Exile
//// classes' level-1 abilities (the committed fixture). Expected values come from these places.
//// - A class's bag holds its level-1 abilities in the order of its SpellLevel rows, bag index 0
////   to 2 (`SpellLevel classId=N`; `opcode.0x111.ability_bag`), the Spell4Base of each from its
////   Spell4 row.
//// - A cast's first go is its Spell4.castTime, or the channelInitialDelay of a channel.
//// - The global cooldown is the cooldownTime of the SpellCoolDown row of
////   Spell4.spellCoolDownIdGlobal; the spell's own recharge is Spell4.spellCoolDown.
//// - A press strikes a unit in the TelegraphDamage shape the spell's hit rows place on the
////   caster: Relentless Strikes a cone of 1 to 7, Shred a cone of 1 to 6.5, Telekinetic Strike a
////   rectangle 20 long, Pulse Blast cones from inner radius 3, 4 and 5, Quick Draw a cone from
////   inner radius 3, Discharge a cone of 1 to 15.
//// - The creatures' aggro ring is the server's `aggro_range` of 10 metres.

import bots/aside_kind
import bots/fight_plan.{Plan, Press}
import bots/route_bot/stops
import bots/row_data
import genesis_prime/character/ability/ability_points
import genesis_prime/character/ability/limited_action_set
import genesis_prime/data/message/crowd_control_state
import genesis_prime/data/table/class
import genesis_prime/data/table/creature2
import genesis_prime/data/table/creature2_difficulty
import genesis_prime/data/table/eldan_augmentation
import genesis_prime/data/table/id.{
  ClassId, Creature2DifficultyId, Creature2Id, EldanAugmentationId, Spell4BaseId,
}
import genesis_prime/shared/item/loadout
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/amp_spec
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/recall_spells
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spell_tier
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import support/client_tables
import support/fixture_tables
import support/spell_tables
import tools/owned_test
import unitest

/// The server's `aggro_range`, in metres.
const aggro_range_metres = 10.0

fn rows(aggro aggro: Float) -> fight_plan.Rows {
  fight_plan.Rows(
    plans: spell_tables.fixture_plans(),
    areas: spell_tables.fixture_areas(),
    aggro_range_metres: aggro,
  )
}

/// The Exile classes' bags: the Spell4Base of the level-1 abilities at bag index 0, 1 and 2.
fn bag_of(class class: String) -> List(#(Int, Int)) {
  let bases = case class {
    "Warrior" -> [18_309, 37_968, 38_017]
    "Engineer" -> [26_468, 25_473, 25_635]
    "ESPer" -> [19_102, 19_019, 19_022]
    "Medic" -> [38_201, 16_322, 26_543]
    "Stalker" -> [23_148, 23_161, 23_173]
    "Spellslinger" -> [27_638, 20_684, 20_325]
    _ -> panic as "a class the Exile rows hold"
  }
  list.index_map(bases, fn(base, index) { #(index, base) })
}

fn planned(class class: String, aggro aggro: Float) -> fight_plan.Plan {
  let assert Ok(plan) = fight_plan.plan(bag: bag_of(class:), rows: rows(aggro:))
    as { class <> "'s bag has a plan" }
  plan
}

pub fn the_first_damaging_ability_with_no_cost_and_no_recharge_is_the_killer_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the class, the killer's bag index and Spell4Base, and the time to its first go.
  let cases = [
    #("Warrior", 0, 18_309, 0, "Relentless Strikes: castTime 0"),
    #("Engineer", 0, 26_468, 1250, "Pulse Blast: castTime 1250"),
    #("ESPer", 0, 19_102, 1250, "Telekinetic Strike: castTime 1250"),
    #("Medic", 0, 38_201, 410, "Discharge: a channel, channelInitialDelay 410"),
    #("Stalker", 0, 23_148, 0, "Shred: castTime 0"),
    #(
      "Spellslinger",
      0,
      27_638,
      1000,
      "Quick Draw: castTime 1000, over its channelInitialDelay 366",
    ),
  ]
  list.each(cases, fn(row) {
    let #(class, bag_index, base, cast_ms, why) = row
    let Plan(killer: Press(..) as killer, ..) = planned(class:, aggro: 10.0)
    assert #(killer.bag_index, killer.spell4_base_id, killer.cast_ms)
      == #(bag_index, base, cast_ms)
      as { class <> ": " <> why }
  })
}

pub fn an_ability_with_a_crowd_control_effect_is_the_interrupter_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the class, the interrupter's bag index and Spell4Base, and its own recharge
  // (Spell4.spellCoolDown), which its wait holds after its cast. Crush, Stagger and Gate put
  // their stun on a Proxy child (Spell4Effects type 26 to Spell4 42297, 38780 and 30436).
  let cases = [
    #("Warrior", 2, 38_017, 20_000, "Kick: a stun of 3000"),
    #("Engineer", 2, 25_635, 30_000, "Zap: a stun of 2500"),
    #("ESPer", 2, 19_022, 35_000, "Crush: the stun is its child 42297's, 4000"),
    #("Medic", 2, 26_543, 25_000, "Paralytic Surge: a stun of 2700"),
    #(
      "Stalker",
      2,
      23_173,
      25_000,
      "Stagger: the stun is its child 38780's, 2500",
    ),
    #(
      "Spellslinger",
      2,
      20_325,
      30_000,
      "Gate: the stun is its child 30436's, 3250",
    ),
  ]
  list.each(cases, fn(row) {
    let #(class, bag_index, base, recharge_ms, why) = row
    let Plan(interrupter: Press(..) as interrupter, ..) =
      planned(class:, aggro: 10.0)
    assert #(interrupter.bag_index, interrupter.spell4_base_id)
      == #(bag_index, base)
      as { class <> ": " <> why }
    assert interrupter.wait_ms >= interrupter.cast_ms + recharge_ms
      as { class <> ": the wait holds the recharge " <> why }
  })
}

pub fn the_stand_distance_is_inside_the_shape_and_outside_the_aggro_ring_when_the_shape_allows_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the class, the farthest the killer strikes from (its shape's outer radius), and
  // whether the shape reaches beyond the ring of 10.
  let cases = [
    #("Warrior", 7.0, False, "a cone of 1 to 7, inside the ring"),
    #("Stalker", 6.5, False, "a cone of 1 to 6.5, inside the ring"),
    #("Engineer", 29.0, True, "cones out to 29"),
    #("ESPer", 20.0, True, "a rectangle 20 long"),
    #("Spellslinger", 27.0, True, "a cone out to 27"),
    #("Medic", 15.0, True, "a cone out to 15"),
  ]
  list.each(cases, fn(row) {
    let #(class, outer, beyond, why) = row
    let Plan(killer: Press(..) as killer, ..) =
      planned(class:, aggro: aggro_range_metres)
    assert killer.stand_metres <=. outer
      as { class <> ": inside the shape, " <> why }
    assert { killer.stand_metres >. aggro_range_metres } == beyond
      as {
        class <> ": outside the ring only where the shape reaches it, " <> why
      }
  })
  let Plan(killer: Press(..) as medics, ..) =
    planned(class: "Medic", aggro: aggro_range_metres)
  assert medics.stand_metres == 10.5
    as "the Medic stands as it always has, just outside the ring"
}

pub fn a_shape_with_an_inner_radius_is_never_stood_inside_test() -> Nil {
  use <- owned_test.run(5000)
  // With no ring to stay outside (aggro range 0), the bot would stand as near as it can: never
  // nearer than the shape's inner radius, measured from where the shape is placed: the hit rows
  // place each cone `ahead` of the caster (TelegraphDamage z), Pulse Blast's three cones 4, 3 and
  // 2 behind it and Quick Draw's 2 behind it, so a cone of inner radius 5 less 4 starts 1 metre
  // ahead of the caster. Each row: the class, the nearest a cone's inner radius reaches ahead of
  // the caster.
  let cases = [
    #(
      "Engineer",
      1.0,
      "Pulse Blast's cones begin at 5 less 4, 4 less 3, 3 less 2",
    ),
    #("Spellslinger", 1.0, "Quick Draw's cone begins at 3 less 2"),
  ]
  list.each(cases, fn(row) {
    let #(class, nearest, why) = row
    let Plan(killer: Press(..) as killer, ..) = planned(class:, aggro: 0.0)
    assert killer.stand_metres >=. nearest as { class <> ": " <> why }
    assert killer.reach_metres.0 >=. nearest as { class <> ": " <> why }
  })
}

pub fn a_tap_abilitys_recharge_starts_when_its_tap_window_closes_test() -> Nil {
  use <- owned_test.run(5000)
  // The client starts a tap ability's cooldowns when its threshold's timer runs out
  // (`opcode.0x816`). Each row: the Spell4Base and how long after the press it is ready again.
  let cases = [
    #(
      37_968,
      12_000,
      "Rampage, Spell4 58524: thresholdTime 4000 and spellCoolDown 8000",
    ),
    #(18_309, 0, "Relentless Strikes, Spell4 32078: no spellCoolDown"),
  ]
  list.each(cases, fn(row) {
    let #(base, recharge_ms, why) = row
    let assert Ok(held) =
      fight_plan.slotted(bag_index: 0, base:, rows: rows(aggro: 10.0))
      as why
    assert held.recharge_ms == recharge_ms as why
  })
}

pub fn the_wait_between_presses_covers_the_cast_the_global_cooldown_and_the_recharge_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the class, the killer's global cooldown (SpellCoolDown cooldownTime of the row
  // Spell4.spellCoolDownIdGlobal names).
  let cases = [
    #("Warrior", 750),
    #("Engineer", 1250),
    #("ESPer", 1000),
    #("Medic", 1250),
    #("Stalker", 1000),
    #("Spellslinger", 1000),
  ]
  list.each(cases, fn(row) {
    let #(class, global_ms) = row
    let Plan(killer: Press(..) as killer, ..) = planned(class:, aggro: 10.0)
    assert killer.wait_ms >= global_ms
      as { class <> ": the wait covers the global cooldown" }
    assert killer.wait_ms >= killer.cast_ms
      as { class <> ": the wait covers the cast" }
  })
}

pub fn a_loadout_with_no_damaging_ability_or_no_interrupter_is_a_stop_with_the_slots_contents_test() -> Nil {
  use <- owned_test.run(5000)
  // Gamma Rays costs 2 of the Medic's vital 18, so it is no killer; Pulse Blast puts no state
  // on the unit it strikes.
  let cases = [
    #(
      [#(1, 16_322)],
      fight_plan.NoKiller(bag: [#(1, 16_322)]),
      "a bag whose only ability costs a vital has no killer",
    ),
    #(
      [#(0, 26_468)],
      fight_plan.NoInterrupter(bag: [#(0, 26_468)]),
      "a bag whose only ability strikes with no state has no interrupter",
    ),
    #(
      [#(2, 26_468), #(0, 38_201)],
      fight_plan.NoInterrupter(bag: [#(0, 38_201), #(2, 26_468)]),
      "the bag is told in slot order",
    ),
  ]
  list.each(cases, fn(row) {
    let #(bag, refusal, why) = row
    assert fight_plan.plan(bag:, rows: rows(aggro: 10.0)) == Error(refusal)
      as why
  })
}

/// The sitting bot's own bag at level 10 and at level 50 holds Spell4Base 28756 in slot 5, which
/// no class's level-1 ability is (the live run of 2026-12-11); the killer comes from the bases
/// the plans do hold, as the drop check needs only one press.
pub fn the_killer_is_chosen_among_the_bases_the_plans_hold_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(killer) =
    fight_plan.killer(
      bag: [#(0, 19_102), #(5, 28_756)],
      rows: rows(aggro: 10.0),
    )
    as "an unplanned base in the bag is no reason to press nothing"
  assert #(killer.bag_index, killer.spell4_base_id) == #(0, 19_102)
    as "the ESPer's Telekinetic Strike in slot 0"
}

pub fn a_bag_frame_that_names_a_base_the_rows_do_not_hold_is_an_execution_failure_test() -> Nil {
  use <- owned_test.run(5000)
  assert fight_plan.plan(
      bag: [#(0, 18_309), #(1, 12_345)],
      rows: rows(aggro: 10.0),
    )
    == Error(fight_plan.UnknownBase(bag_index: 1, spell4_base_id: 12_345))
    as "a base with no plan is no ability of the script's limit: a stop would rest on no row"
}

/// The Recall Ability item (Spell4Base 7575, `recall_spells.recall_item_base`), the House item
/// (22919) and the Escape House item (25520) sit in the ability bag after the innate since buttons
/// press them; none is a combat ability, so the plan skips all three and keeps the server's bag
/// indices, which shift by three for the abilities after them.
pub fn the_recall_item_in_the_bag_is_no_ability_the_plan_chooses_from_test() -> Nil {
  use <- owned_test.run(5000)
  let plain = planned(class: "Warrior", aggro: 10.0)
  let with_recall =
    list.index_map(
      [
        recall_spells.recall_item_base,
        recall_spells.house_item_base,
        recall_spells.escape_item_base,
        18_309,
        37_968,
        38_017,
      ],
      fn(base, index) { #(index, base) },
    )
  let assert Ok(shifted) =
    fight_plan.plan(bag: with_recall, rows: rows(aggro: 10.0))
    as "a bag with the three button items first has a plan"
  assert shifted.killer.spell4_base_id == plain.killer.spell4_base_id
    as "the same killer"
  assert shifted.killer.bag_index == plain.killer.bag_index + 3
    as "the killer's slot is the server's, three further on"
  assert shifted.interrupter.spell4_base_id == plain.interrupter.spell4_base_id
    as "the same interrupter"
  assert shifted.interrupter.bag_index == plain.interrupter.bag_index + 3
    as "the interrupter's slot is the server's, three further on"
}

pub fn an_interrupter_whose_tree_holds_a_damage_effect_strikes_damage_with_its_stun_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the class and whether its interrupter's tree holds a damage effect
  // (Spell4Effects type 8) that strikes by the area (targetFlags 4 or 6), in the stun's own
  // spell or a Proxy child it starts.
  let cases = [
    #("Warrior", True, "Kick 58591: damage 140383 beside its stun 140382"),
    #("Engineer", True, "Zap 41438: damage 125182 beside its stun 125183"),
    #(
      "ESPer",
      True,
      "Crush: its child 42297 holds damage 95950 beside the stun",
    ),
    #("Medic", True, "Paralytic Surge 42352: damage 96125 beside stun 96126"),
    #(
      "Stalker",
      False,
      "Stagger: its child 38780 proxies 38781, whose damage 83829 has targetFlags 2, the primary target alone, and the press names none",
    ),
    #(
      "Spellslinger",
      False,
      "Gate: its child 30436 holds only the stun 100836 and 25190 is type 17",
    ),
  ]
  list.each(cases, fn(row) {
    let #(class, strikes_damage, why) = row
    let Plan(interrupter: Press(..) as interrupter, ..) =
      planned(class:, aggro: 10.0)
    assert interrupter.strikes_damage == strikes_damage
      as { class <> ": " <> why }
  })
}

pub fn a_walkers_plan_is_made_from_the_bags_bases_the_plans_hold_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = rows(aggro: 10.0)
  let level_one = bag_of(class: "Warrior")
  // Spell4Base 18359 is the Warrior's at level 4 (`SpellLevel`, class 1), which no plan holds.
  let grown = [#(3, 18_359), ..level_one]
  let assert Ok(expected) = fight_plan.plan(bag: level_one, rows:)
    as "the level-1 bag makes a plan"
  assert fight_plan.plan(bag: fight_plan.planned(bag: grown, rows:), rows:)
    == Ok(expected)
    as "the killer and the interrupter are the level-1 bag's, at its bag indexes"
}

pub fn a_hurt_bot_out_of_combat_rests_until_its_health_reads_full_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: what it is, the health, the health read last while resting, whether the
  // player is in a fight, and what the bot does. The maximum is 1000.
  let cases = [
    #("hurt and out of combat", 400, None, False, fight_plan.RestOn),
    #("health rising", 700, Some(400), False, fight_plan.RestOn),
    #("health full", 1000, Some(700), False, fight_plan.Rested),
    #("full with no rest", 1000, None, False, fight_plan.Rested),
    #("hurt in a fight", 400, None, True, fight_plan.FightingNow),
    #(
      "health no longer rising",
      400,
      Some(400),
      False,
      fight_plan.HealthStopped(health: 400, most: 1000),
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, health, before, in_combat, expected) = row
    assert fight_plan.rest(health:, most: 1000, before:, in_combat:) == expected
      as name
  })
}

pub fn a_bar_is_saved_when_the_fight_ends_and_not_waited_for_under_blows_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #("out of the fight", False, 400, 10, fight_plan.Calm),
      #("the fight lingers with no blow", True, 500, 10, fight_plan.CalmOn),
      #("health rises in the fight", True, 600, 1, fight_plan.CalmOn),
      #("struck while it waits", True, 499, 10, fight_plan.NoCalm),
      #("the fight outlasts the wait", True, 500, 0, fight_plan.NoCalm),
    ],
    fn(row) {
      let #(name, in_combat, health, tries, expected) = row
      assert fight_plan.calm(in_combat:, health:, before: 500, tries:)
        == expected
        as name
    },
  )
}

pub fn the_wanted_creature_with_the_fewest_hostile_neighbours_is_chosen_test() -> Nil {
  use <- owned_test.run(5000)
  let at = fn(x) { #(x, 0.0, 0.0) }
  // The bot stands 5 metres along x from the unit it takes, and a hostile unit within 10
  // metres of that stand joins the fight.
  let chosen = fn(wanted, others) {
    fight_plan.loneliest(
      wanted:,
      hostiles: list.append(wanted, others),
      stand_metres: 5.0,
      ring_metres: 10.0,
      from: at(0.0),
    )
  }
  let near = #(1, at(10.0))
  let far = #(2, at(100.0))
  assert chosen([near, far], [#(3, at(14.0)), #(4, at(18.0))]) == Ok(far)
    as "a lone creature far away is chosen over a near one in a crowd"
  let nearer = #(2, at(30.0))
  let farther = #(1, at(60.0))
  assert chosen([farther, nearer], []) == Ok(nearer)
    as "of creatures with equal counts the nearest is chosen"
  assert chosen([far], [#(3, at(105.0))]) == Ok(far)
    as "the only creature is chosen, however crowded"
  assert chosen([], [#(3, at(5.0))]) == Error(Nil) as "no creature, no choice"
}

/// The client's Creature2Difficulty rows: `group_value` is the players a row is made for,
/// 0 for a creature of one player's strength.
pub fn every_difficulty_row_reads_as_solo_or_its_group_size_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let rows = creature2_difficulty.all(client_tables.shared())
  assert list.length(rows) == 24 as "the client's table holds 24 rows"
  list.each(rows, fn(row) {
    let expected = case row.id {
      id if id <= 6 -> fight_plan.Solo
      id if id <= 12 -> fight_plan.Group(players: 5)
      id if id <= 18 -> fight_plan.Group(players: 20)
      _ -> fight_plan.Group(players: 40)
    }
    assert fight_plan.strength_of(difficulty: row) == expected
      as { "Creature2Difficulty " <> int.to_string(row.id) }
  })
}

pub fn a_creature_for_a_group_sets_the_quest_aside_before_the_first_press_test() -> Nil {
  use <- owned_test.run(5000)
  // Each row: the Creature2Difficulty id and the players it is made for; 6 is a Prime
  // creature, made for one player.
  let cases = [#(11, Some(5)), #(12, Some(5)), #(18, Some(20)), #(6, None)]
  list.each(cases, fn(row) {
    let #(id, players) = row
    let assert Ok(difficulty) =
      creature2_difficulty.get(
        tables: fixture_tables.shared(),
        id: Creature2DifficultyId(id),
      )
      as "the fixture holds the difficulty row"
    let stop =
      stops.group_stop(
        creature_id: 7,
        strength: fight_plan.strength_of(difficulty:),
      )
    let name = "Creature2Difficulty " <> int.to_string(id)
    case players {
      Some(players) -> {
        assert stop == Some(stops.GroupCreature(creature_id: 7, players:))
          as name
        let assert Some(stop) = stop
        assert option.is_some(stops.sets_quest_aside(stop:))
          as { name <> " sets the quest aside and the run goes on" }
      }
      None -> {
        assert stop == None as name
      }
    }
  })
}

/// The bar of an Exile (faction 167) of this class at this level, over the rows the server's
/// own load would give the bot (`row_data.rows_over`), its bag the ability book's at the level.
fn bar_at(
  class_id class_id: Int,
  level level: Int,
) -> #(List(fight_plan.Slotted), Int) {
  let tables = fixture_tables.shared()
  let assert Ok(held) =
    loadout.of(tables:, class_id: ClassId(class_id), faction_id: 167)
    as "the fixture holds the class's Novice loadout"
  let bag =
    list.index_map(ability_book.bag(loadout: held, level:), fn(base, index) {
      let Spell4BaseId(base) = base
      #(index, base)
    })
  let open =
    list.length(limited_action_set.open_slots(
      limited_action_set.unlocks(tables:),
      level:,
    ))
  #(
    fight_plan.bar(
      bag:,
      loadout: held,
      open:,
      rows: row_data.rows_over(tables:, aggro_range_metres:),
    ),
    open,
  )
}

pub fn the_bar_fills_the_open_slots_with_the_level_one_abilities_then_a_heal_then_strikes_test() -> Nil {
  use <- owned_test.run(20_000)
  // Each row: the class, the level, the slots open at it (`ActionSlotPrereq`, Prerequisite
  // 8235-8241 and 22215) and the Spell4Base of each ability in slot order (`SpellLevel`).
  let rows = [
    #("Medic 3: the level-1 abilities", 4, 3, 3, [38_201, 16_322, 26_543]),
    #("Medic 6: the heal and then Fissure", 4, 6, 5, [
      38_201, 16_322, 26_543, 25_530, 26_038,
    ]),
    #("Medic 9: the later strikes with a recharge", 4, 9, 7, [
      38_201, 16_322, 26_543, 25_530, 26_038, 25_692, 47_807,
    ]),
    #("Warrior 6: a class with no self-heal", 1, 6, 5, [
      18_309, 37_968, 38_017, 18_359, 19_778,
    ]),
  ]
  list.each(rows, fn(row) {
    let #(name, class_id, level, slots, expected) = row
    let #(bar, open) = bar_at(class_id:, level:)
    assert open == slots as { name <> ": the slots open" }
    assert list.map(bar, fn(held) { held.spell4_base_id }) == expected as name
  })
}

pub fn only_the_free_strike_refused_again_and_again_ends_a_fight_test() -> Nil {
  use <- owned_test.run(20_000)
  let #(bar, _) = bar_at(class_id: 4, level: 9)
  let held = fn(base) {
    let assert Ok(ability) =
      list.find(bar, fn(held) { held.spell4_base_id == base })
      as "the bar holds it"
    ability
  }
  let last = fight_plan.strikes_refused_most - 1
  // Discharge 38201 costs nothing and has no recharge; Paralytic Surge 26543 recharges and
  // Gamma Rays 16322 costs Actuators.
  let rows = [
    #("the free strike once: a stun may pass", 38_201, 0, Ok(1)),
    #("the free strike too often", 38_201, last, Error(Nil)),
    #("a strike with a recharge", 26_543, last, Ok(last)),
    #("a strike with a cost", 16_322, last, Ok(last)),
  ]
  list.each(rows, fn(row) {
    let #(name, base, before, expected) = row
    assert fight_plan.refused(ability: held(base), before:) == expected as name
  })
}

pub fn each_fight_state_presses_the_first_matching_ability_test() -> Nil {
  use <- owned_test.run(20_000)
  // The level 9 Medic's bar: Discharge 38201, Gamma Rays 16322, Paralytic Surge 26543, Mending
  // Probes 25530, Fissure 26038, Atomize 25692 and Spell4Base 47807. Evidence: Spell4's
  // spellCoolDown and innateCost0, targetMaxRange, and the cast method of Spell4Base.
  let #(bar, _) = bar_at(class_id: 4, level: 9)
  let assert Ok(medic) =
    class.get(tables: fixture_tables.shared(), id: ClassId(4))
    as "the fixture holds the Medic's Class row"
  let pools = fn(actuators: Float, focus: Float) {
    fight_plan.Pools(
      slots: dict.from_list([#(1, actuators)]),
      vitals: class_resource.vitals_of(medic),
      focus:,
    )
  }
  let full = pools(4.0, 1000.0)
  let seen =
    fight_plan.Seen(
      health: 100,
      most: 100,
      pools: full,
      // The BEAM's monotonic clock, which the bot reads, starts below 0.
      now_ms: -5000,
      ready_ms: dict.new(),
      metres: 8.0,
      held: [],
      barred: set.new(),
    )
  let low = fight_plan.Seen(..seen, health: 40)
  let recharging = fn(seen: fight_plan.Seen, bases: List(Int)) {
    fight_plan.Seen(
      ..seen,
      ready_ms: dict.from_list(list.map(bases, fn(base) { #(base, 1000) })),
    )
  }
  let strikes_with_recharge = [26_543, 26_038, 25_692, 47_807]
  let rows = [
    #("full health: the first strike with a recharge", seen, Some(26_543)),
    #("below half: the heal", low, Some(25_530)),
    #(
      "below half, Mending Probes recharging: the other ability that heals",
      recharging(low, [25_530]),
      Some(47_807),
    ),
    #(
      "below half, both heals recharging: the stun",
      recharging(low, [25_530, 47_807]),
      Some(26_543),
    ),
    #(
      "below half, Mending Probes unpaid and the other recharging: the stun",
      recharging(fight_plan.Seen(..low, pools: pools(0.0, 1000.0)), [47_807]),
      Some(26_543),
    ),
    #(
      "the first strike recharging: the next",
      recharging(seen, [26_543]),
      Some(26_038),
    ),
    #(
      "every recharge spent: the paid spender",
      recharging(seen, strikes_with_recharge),
      Some(16_322),
    ),
    #(
      "the spender unpaid: the free strike",
      recharging(
        fight_plan.Seen(..seen, pools: pools(0.0, 1000.0)),
        strikes_with_recharge,
      ),
      Some(38_201),
    ),
    #(
      "all recharging: wait",
      recharging(seen, [38_201, 16_322, ..strikes_with_recharge]),
      None,
    ),
    #("out of reach: wait", fight_plan.Seen(..seen, metres: 100.0), None),
  ]
  list.each(rows, fn(row) {
    let #(name, seen, expected) = row
    let pressed =
      fight_plan.turn(bar:, seen:)
      |> option.map(fn(held) { held.spell4_base_id })
    assert pressed == expected as name
  })
  // The same bar with its first strike with a recharge made a ChargeRelease ability, which
  // takes a second press.
  let charged =
    list.map(bar, fn(held) {
      case held.spell4_base_id {
        26_543 -> fight_plan.Slotted(..held, method: spell_plan.ChargeRelease)
        _ -> held
      }
    })
  assert fight_plan.turn(bar: charged, seen:)
    |> option.map(fn(held) { held.spell4_base_id })
    == Some(26_038)
    as "a ChargeRelease ability is not pressed"
}

pub fn the_weakest_creatures_that_count_are_hunted_first_test() -> Nil {
  use <- owned_test.run(20_000)
  // Each row: the creatures that count, the loaded spawns, what the slay is for and the
  // groups looked for in order. Creature2Difficulty.rankValue, then Creature2.minLevel.
  // TargetGroup 3253 holds 9603, 61478 and 10108, 14424 holds 61510 and 24857 among its
  // members, 5157 holds 24143 to 24146 and 61560.
  let rows = [
    #("TargetGroup 3253", [10_108, 61_478, 9603], None, fight_plan.ForQuest, [
      [9603],
      [61_478],
      [10_108],
    ]),
    #("TargetGroup 14424", [61_510, 24_857], None, fight_plan.ForQuest, [
      [24_857],
      [61_510],
    ]),
    #(
      "TargetGroup 5157",
      [61_560, 24_146, 24_145, 24_144, 24_143],
      None,
      fight_plan.ForQuest,
      [[24_145], [24_143, 24_144], [24_146], [61_560]],
    ),
    // 9603 (minLevel 5) and 24146 (minLevel 11) are both of rankValue 0.
    #(
      "one rank, levels further apart than a band",
      [24_146, 9603],
      None,
      fight_plan.ForQuest,
      [[9603], [24_146]],
    ),
    #("one creature", [12_526], None, fight_plan.ForQuest, [[12_526]]),
    #(
      "no spawn in the lowest rank",
      [10_108, 61_478, 9603],
      Some(set.from_list([61_478, 10_108])),
      fight_plan.ForQuest,
      [[61_478], [10_108]],
    ),
    #(
      "a creature with no difficulty row goes last",
      [999_999, 10_108],
      None,
      fight_plan.ForQuest,
      [[10_108], [999_999]],
    ),
    #(
      "a hunt's list is not reordered",
      [10_108, 9603],
      None,
      fight_plan.ForHunt,
      [[10_108, 9603]],
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, creatures, spawned, slaying, expected) = row
    assert fight_plan.weakest_first(
        tables: fixture_tables.shared(),
        creatures:,
        spawned:,
        slaying:,
      )
      == expected
      as { name <> " in " <> string.inspect(expected) }
  })
}

pub fn a_group_found_standing_nowhere_is_left_out_until_its_respawn_test() -> Nil {
  use <- owned_test.run(5000)
  // A quest's slay is one kill, so the next slay asks for the groups again. Each row: the
  // groups found empty until 60000, the clock, the groups looked for and why.
  let groups = [[1, 2], [3], [4]]
  let rows = [
    #([[1, 2]], 59_999, [[3], [4]], "an empty group before its respawn"),
    #([[1, 2]], 60_000, groups, "its respawn has come"),
    #([[1], [3]], 0, [[1, 2], [4]], "a group with a creature not known empty"),
    #([[1, 2], [3], [4]], 0, [[4]], "the last group is always looked for"),
  ]
  list.each(rows, fn(row) {
    let #(found_empty, now_ms, expected, why) = row
    let empty =
      list.fold(found_empty, dict.new(), fn(empty, group) {
        fight_plan.emptied(empty:, group:, until_ms: 60_000)
      })
    assert fight_plan.standing_groups(groups:, empty:, now_ms:) == expected
      as why
  })
}

pub fn a_strike_of_two_areas_is_not_pressed_from_the_gap_between_them_test() -> Nil {
  use <- owned_test.run(20_000)
  // The level 9 Medic's free strike, Discharge 38201, given two areas with a gap between them:
  // no row of the Medic's holds one, so its own row's reach is replaced.
  let #(bar, _) = bar_at(class_id: 4, level: 9)
  let assert Ok(free) =
    list.find(bar, fn(held) { held.spell4_base_id == 38_201 })
    as "the bar holds Discharge"
  let bar = [
    fight_plan.Slotted(..free, reach_metres: Some([#(1.0, 3.0), #(8.0, 10.0)])),
  ]
  let seen =
    fight_plan.Seen(
      health: 100,
      most: 100,
      pools: fight_plan.Pools(slots: dict.new(), vitals: [], focus: 0.0),
      now_ms: 0,
      ready_ms: dict.new(),
      metres: 0.0,
      held: [],
      barred: set.new(),
    )
  let rows = [
    #(2.0, Some(38_201), "in the near area"),
    #(5.0, None, "between the areas"),
    #(9.0, Some(38_201), "in the far area"),
  ]
  list.each(rows, fn(row) {
    let #(metres, expected, why) = row
    assert fight_plan.turn(bar:, seen: fight_plan.Seen(..seen, metres:))
      |> option.map(fn(held) { held.spell4_base_id })
      == expected
      as why
  })
}

fn creature(id: Int) -> creature2.Creature2 {
  let assert Ok(row) =
    creature2.get(tables: fixture_tables.shared(), id: Creature2Id(id))
    as "the fixture holds the creature"
  row
}

pub fn a_creature_a_player_cannot_target_is_never_hunted_test() -> Nil {
  use <- owned_test.run(60_000)
  // The health of 58265 and 34600 is their retail pages' and 52863's the world database's
  // (spawn 51152).
  let rows = [
    #(
      "the Ultraform Reaper, uiFlags 0x4000 (`0x14055b0e0`)",
      58_265,
      135_244,
      Error(fight_plan.NotTargetable),
    ),
    #(
      "the Firestorm Scout, a lying body (uiFlags 0x100)",
      29_903,
      922,
      Error(fight_plan.LyingBody),
    ),
    #(
      "a Target Dummy, whose health no bot takes",
      34_600,
      100_000_248,
      Error(fight_plan.OutOfReach),
    ),
    #("the Grimrock Pummeler", 52_863, 23_982, Ok(Nil)),
  ]
  list.each(rows, fn(row) {
    let #(name, id, health, expected) = row
    assert fight_plan.may_be_fought(
        creature: creature(id),
        health: Some(health),
        damage_a_second: fight_plan.damage_a_second_guess,
      )
      == expected
      as name
  })
}

pub fn a_quest_whose_only_creature_cannot_be_targeted_is_set_aside_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let left = [#(58_265, fight_plan.NotTargetable)]
  assert fight_plan.fightable(tables:, creatures: [58_265]) == Error(left)
    as "no creature of the slay can be targeted"
  assert fight_plan.fightable(tables:, creatures: [58_265, 52_863])
    == Ok([52_863])
    as "another creature of the slay is fought"
  let stop = stops.NoCreatureToFight(left:)
  assert stops.sets_quest_aside(stop:) == Some(aside_kind.NothingToFight)
  assert stops.describe(stop:)
    == "no creature to fight: Creature2 58265 no player can target"
}

/// A Grimrock Devastator (52841) and a Grimrock Pummeler (52863) of the traced run: their
/// damage a second on the bot, the median of its fights, and the health of their spawns
/// 51120 and 51152.
fn devastator(health health: Int) -> fight_plan.Attacker {
  fight_plan.Attacker(unit_id: 8, damage_a_second: 1455, health:)
}

fn pummeler(health health: Int) -> fight_plan.Attacker {
  fight_plan.Attacker(unit_id: 7, damage_a_second: 972, health:)
}

pub fn the_attacker_that_costs_the_most_health_is_struck_first_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #("one attacker", [pummeler(health: 23_982)], Some(7)),
    #(
      "the counted creature nearly dead",
      [devastator(health: 34_125), pummeler(health: 2000)],
      Some(7),
    ),
    #(
      "a strong one beside a weak one: more damage a second for its health",
      [pummeler(health: 23_982), devastator(health: 34_125)],
      Some(8),
    ),
    #("none", [], None),
  ]
  list.each(rows, fn(row) {
    let #(name, attackers, expected) = row
    assert fight_plan.next_struck(attackers) == expected as name
  })
}

pub fn the_outermost_enemy_round_a_counted_creature_is_drawn_first_test() -> Nil {
  use <- owned_test.run(5000)
  // Public event 142's places: the Warbot (31792) and the five Contractors (31895) round it.
  // The bot stands `10.5` metres from the Warbot along x, and the ring is the server's 10.
  let warbot = #(1, #(-7958.679, -941.2162, -1340.321))
  let contractors = [
    #(2, #(-7947.0019, -941.2162, -1340.0488)),
    #(3, #(-7952.5297, -941.2162, -1332.4403)),
    #(4, #(-7961.474, -941.1321, -1335.3465)),
    #(5, #(-7961.474, -941.2162, -1344.751)),
    #(6, #(-7952.5297, -941.2162, -1347.6572)),
  ]
  let stand = #(-7948.179, -941.2162, -1340.321)
  let middle = #(1, #(0.0, 0.0, 0.0))
  let rows = [
    #(
      "five round one: of the three whose ring holds the stand, the farthest from it",
      warbot,
      contractors,
      stand,
      Some(2),
    ),
    #("none in reach", warbot, contractors, #(-7930.0, -941.2, -1340.3), None),
    #(
      "two at equal distance: the lower unit",
      middle,
      [#(9, #(0.0, 0.0, 5.0)), #(3, #(0.0, 0.0, -5.0))],
      #(5.0, 0.0, 0.0),
      Some(3),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, counted, others, stand, expected) = row
    assert fight_plan.drawn_first(
        counted:,
        others:,
        stand:,
        ring_metres: aggro_range_metres,
      )
      |> option.map(fn(drawn) { drawn.0 })
      == expected
      as name
  })
}

pub fn a_fight_goes_on_while_the_units_health_falls_test() -> Nil {
  use <- owned_test.run(5000)
  // Unit 1848 of the traced run, a Target Dummy, lost health at every blow and did not die.
  let turns = fn(count, health_at) {
    list.repeat(Nil, count)
    |> list.index_map(fn(_, turn) {
      fight_plan.Struck(health: health_at(turn + 1), ms: 1000)
    })
  }
  let rows = [
    #(
      "falls slowly past 200 turns",
      30_000,
      turns(250, fn(turn) { 30_000 - 100 * turn }),
      Ok(Nil),
    ),
    #(
      "stands still",
      30_000,
      turns(60, fn(_) { 30_000 }),
      Error(fight_plan.HealthStood),
    ),
    #(
      "rises again",
      30_000,
      turns(60, fn(turn) {
        case turn <= 10 {
          True -> 30_000 - 1000 * turn
          False -> 25_000
        }
      }),
      Error(fight_plan.HealthStood),
    ),
    #(
      "a refused press is no turn",
      30_000,
      list.repeat(fight_plan.Refused, 500),
      Ok(Nil),
    ),
    #(
      "a Target Dummy, whose health falls at every blow",
      100_000_248,
      turns(60, fn(turn) { 100_000_248 - 300 * turn }),
      Error(fight_plan.TooSlow),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, health, turned, expected) = row
    let ended =
      list.try_fold(turned, fight_plan.progress_from(health:), fn(held, turned) {
        fight_plan.progressed(held:, turned:)
      })
      |> result.replace(Nil)
    assert ended == expected as name
  })
}

pub fn a_held_state_is_waited_out_and_an_ability_refused_for_its_caster_is_left_alone_test() -> Nil {
  use <- owned_test.run(20_000)
  // The level 9 Medic's bar. A Stun masks every ability whose Spell4.casterCCConditions names
  // it; Paralytic Surge 26543 is the first strike with a recharge, Fissure 26038 the next.
  let #(bar, _) = bar_at(class_id: 4, level: 9)
  let seen =
    fight_plan.Seen(
      health: 100,
      most: 100,
      pools: fight_plan.Pools(slots: dict.new(), vitals: [], focus: 1000.0),
      now_ms: 0,
      ready_ms: dict.new(),
      metres: 8.0,
      held: [],
      barred: set.new(),
    )
  let rows = [
    #(
      "stunned: wait",
      fight_plan.Seen(..seen, held: [
        crowd_control_state.Stun,
      ]),
      None,
    ),
    #(
      "refused for its caster condition (result 151): the next ability",
      fight_plan.Seen(..seen, barred: set.from_list([26_543])),
      Some(26_038),
    ),
  ]
  list.each(rows, fn(row) {
    let #(name, seen, expected) = row
    assert fight_plan.turn(bar:, seen:)
      |> option.map(fn(held) { held.spell4_base_id })
      == expected
      as name
  })
}

// The price of a fight (`fight_plan.safest`, `fight_plan.price`). The places of prey 38105 and
// of Meldrid (Creature2 50629) are their rows in priv/places/farside.sql; Meldrid's body is the
// hitRadius of Creature2DisplayInfo 29036, 2.6, and its health 70,167. The exchange is what
// one play of the Medic dealt and took a minute of fight (48,600 and 22,600), ten times over.

const prey_place = #(1107.0, -958.7, -1581.0)

const meldrid_place = #(1103.0, -958.69, -1575.0)

const medic_health = 26_600

const play_exchange = fight_plan.Exchange(dealt: 486_000, taken: 226_000)

fn medic_strike() -> fight_plan.Press {
  planned(class: "Medic", aggro: aggro_range_metres).killer
}

fn hostile(
  unit_id: Int,
  at: #(Float, Float, Float),
  health: Int,
) -> fight_plan.Hostile {
  fight_plan.Hostile(
    unit_id:,
    at:,
    hit_radius: 0.0,
    health: Some(health),
    weight: 1.0,
  )
}

/// A unit `x` and `z` metres from the prey.
fn from_prey(x: Float, z: Float) -> #(Float, Float, Float) {
  #(prey_place.0 +. x, prey_place.1, prey_place.2 +. z)
}

fn meldrid() -> fight_plan.Hostile {
  fight_plan.Hostile(
    unit_id: 2,
    at: meldrid_place,
    hit_radius: 2.6,
    health: Some(70_167),
    weight: 1.0,
  )
}

/// The price of the prey from the stand 10.5 metres along x, where the bot stood in the play,
/// from which it faces along -x.
fn price_from_the_x_side(
  prey prey: fight_plan.Hostile,
  others others: List(fight_plan.Hostile),
) -> option.Option(Int) {
  fight_plan.price(
    prey:,
    stand: from_prey(10.5, 0.0),
    hostiles: [prey, ..others],
    press: medic_strike(),
    ring_metres: aggro_range_metres,
    exchange: play_exchange,
  )
}

fn chosen(
  prey prey: List(fight_plan.Hostile),
  others others: List(fight_plan.Hostile),
  exchange exchange: fight_plan.Exchange,
  most most: Int,
  from from: #(Float, Float, Float),
) -> fight_plan.Choice {
  fight_plan.safest(
    prey:,
    hostiles: list.append(prey, others),
    press: medic_strike(),
    ring_metres: aggro_range_metres,
    exchange:,
    most_health: most,
    from:,
    slaying: fight_plan.ForQuest,
  )
}

pub fn a_strong_creature_behind_the_prey_is_part_of_the_price_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 11_000)
  assert price_from_the_x_side(prey:, others: []) == Some(5115)
    as "11,000 x 226,000 / 486,000"
  // 15.7 metres from the stand and 22 degrees off the aim, outside the ring.
  assert price_from_the_x_side(prey:, others: [meldrid()]) == Some(37_744)
    as "(11,000 + 70,167) x 226,000 / 486,000"
}

pub fn the_stand_is_on_the_side_where_the_strike_wakes_the_fewest_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 11_000)
  let bot_at = from_prey(20.0, 0.0)
  let assert fight_plan.Choice(fight: Some(fight), dear: []) =
    chosen(
      prey: [prey],
      others: [meldrid()],
      exchange: play_exchange,
      most: medic_health,
      from: bot_at,
    )
    as "a side without Meldrid is affordable"
  assert fight.price == 5115 as "the prey alone"
  assert fight.unit_id == 1
  assert fight.stand != from_prey(10.5, 0.0) as "not the x side"
}

pub fn a_creature_beside_the_cone_is_not_part_of_the_price_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 11_000)
  // 14 metres from the stand at x + 10.5, outside the ring of 10: first 40 degrees off the
  // aim, past the half angle of 25, then 10 degrees off it.
  let beside = hostile(2, from_prey(10.5 -. 10.72, 9.0), 70_000)
  let inside = hostile(2, from_prey(10.5 -. 13.79, 2.43), 70_000)
  assert price_from_the_x_side(prey:, others: [beside]) == Some(5115)
  assert price_from_the_x_side(prey:, others: [inside]) == Some(37_666)
}

pub fn a_creature_in_the_ring_is_part_of_the_price_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 11_000)
  // 8 metres behind the stand, where no strike goes.
  let behind = hostile(2, from_prey(18.5, 0.0), 70_000)
  assert price_from_the_x_side(prey:, others: [behind]) == Some(37_666)
}

pub fn a_lone_weak_creature_is_fought_from_the_nearest_side_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 300)
  let from = from_prey(-40.0, 0.0)
  assert chosen(
      prey: [prey],
      others: [],
      exchange: play_exchange,
      most: medic_health,
      from:,
    )
    == fight_plan.Choice(
      fight: Some(fight_plan.Engagement(
        unit_id: 1,
        unit: prey_place,
        stand: from_prey(-10.5, 0.0),
        price: 139,
      )),
      dear: [],
    )
}

pub fn prey_dearer_than_the_bots_health_allows_is_passed_over_test() -> Nil {
  use <- owned_test.run(5000)
  let from = from_prey(20.0, 0.0)
  // One taken for each dealt, so the price is the health; 70 of 100 is the most paid.
  let even = fight_plan.Exchange(dealt: 200_000, taken: 200_000)
  let one = fn(health) {
    chosen(
      prey: [hostile(1, prey_place, health)],
      others: [],
      exchange: even,
      most: 100,
      from:,
    )
  }
  let assert fight_plan.Choice(fight: Some(_), dear: []) = one(70)
    as "70 % of the health is paid"
  assert one(71) == fight_plan.Choice(fight: None, dear: [1])
  let cheap = hostile(2, from_prey(0.0, 200.0), 60)
  let assert fight_plan.Choice(fight: Some(fight), dear: [1]) =
    chosen(
      prey: [hostile(1, prey_place, 71), cheap],
      others: [],
      exchange: even,
      most: 100,
      from:,
    )
    as "the farther prey the bot can pay is taken"
  assert fight.unit_id == 2
}

pub fn a_hostile_unit_of_unknown_health_makes_the_fight_too_dear_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 300)
  let unknown = fn(unit_id, at) {
    fight_plan.Hostile(
      unit_id:,
      at:,
      hit_radius: 0.0,
      health: None,
      weight: 1.0,
    )
  }
  let from = from_prey(20.0, 0.0)
  let judged = fn(prey, others) {
    chosen(
      prey: [prey],
      others:,
      exchange: play_exchange,
      most: medic_health,
      from:,
    )
  }
  // 3 metres from the prey, in every side's strike.
  assert judged(prey, [unknown(2, from_prey(0.0, 3.0))])
    == fight_plan.Choice(fight: None, dear: [1])
  assert judged(unknown(1, prey_place), [])
    == fight_plan.Choice(fight: None, dear: [1])
}

pub fn a_price_before_the_first_damage_uses_the_guessed_exchange_test() -> Nil {
  use <- owned_test.run(5000)
  let prey = hostile(1, prey_place, 11_000)
  let price = fn(dealt, taken) {
    fight_plan.price(
      prey:,
      stand: from_prey(10.5, 0.0),
      hostiles: [prey],
      press: medic_strike(),
      ring_metres: aggro_range_metres,
      exchange: fight_plan.Exchange(dealt:, taken:),
    )
  }
  assert price(0, 0) == Some(5500) as "one taken for two dealt"
  assert price(100_000, 0) == Some(5500) as "too little dealt to judge by"
  assert price(100_001, 0) == Some(1100)
    as "never under one taken for ten dealt, beside a guard too"
  assert price(200_000, 50_000) == Some(2750) as "what was measured"
}

/// `count` units of 100 health in one place, numbered from 100.
fn pack(count: Int, at: #(Float, Float, Float)) -> List(fight_plan.Hostile) {
  list.repeat(Nil, count)
  |> list.index_map(fn(_, index) { hostile(100 + index, at, 100) })
}

pub fn a_strikes_reach_is_bounded_by_its_shapes_too_test() -> Nil {
  use <- owned_test.run(60_000)
  // The killers of the Warrior (Spell4 32078), the Stalker (38765) and the Spellslinger
  // (43468) hold no area row, so their shapes alone bound them, each far short of 50
  // metres. More than 32 units within a strike of the prey make its fight too dear
  // uncounted. Each row: the class, how many units stand how far from the prey, and whether
  // the prey is paid.
  let rows = [
    #("Warrior", 33, 50.0, True),
    #("Stalker", 33, 50.0, True),
    #("Spellslinger", 33, 50.0, True),
    #("Warrior", 32, 3.0, True),
    #("Warrior", 33, 3.0, False),
  ]
  list.each(rows, fn(row) {
    let #(class, count, metres, paid) = row
    let prey = hostile(1, prey_place, 1000)
    let choice =
      fight_plan.safest(
        prey: [prey],
        hostiles: [prey, ..pack(count, from_prey(0.0, metres))],
        press: planned(class:, aggro: aggro_range_metres).killer,
        ring_metres: aggro_range_metres,
        exchange: play_exchange,
        most_health: medic_health,
        from: from_prey(20.0, 0.0),
        slaying: fight_plan.ForQuest,
      )
    assert option.is_some(choice.fight) == paid
      as { class <> " " <> int.to_string(count) }
  })
}

pub fn the_price_counts_only_the_units_the_strike_takes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Pulse Blast (Spell4 42276, Spell4AoeTargetConstraints 404) takes 1 unit and Discharge
  // takes 5, the nearest first. The units stand behind the prey, outside the ring of the
  // stand and in the strike's shape. One taken for each dealt, so the price is the health.
  let even = fight_plan.Exchange(dealt: 200_000, taken: 200_000)
  let rows = [
    #("Engineer", 1, 1000),
    #("Medic", 6, 1400),
  ]
  list.each(rows, fn(row) {
    let #(class, behind, expected) = row
    let press = planned(class:, aggro: aggro_range_metres).killer
    let stand = from_prey(press.stand_metres, 0.0)
    let prey = hostile(1, prey_place, 1000)
    let others = pack(behind, from_prey(press.stand_metres -. 11.0, 0.0))
    assert fight_plan.price(
        prey:,
        stand:,
        hostiles: [prey, ..others],
        press:,
        ring_metres: aggro_range_metres,
        exchange: even,
      )
      == Some(expected)
      as class
  })
}

pub fn a_hunt_takes_the_best_paying_prey_and_a_quest_the_cheapest_test() -> Nil {
  use <- owned_test.run(60_000)
  // A hunt is for experience, which a kill pays by the creature's Creature2Difficulty
  // weight; a quest wants kills. Unit 1 stands nearer than unit 2, and neither wakes the
  // other. One taken for each dealt, and 70 of 100 health is the most paid. Each row: the
  // health and the weight of each, what is taken in a hunt and for a quest.
  let even = fight_plan.Exchange(dealt: 200_000, taken: 200_000)
  let rows = [
    #("equal price, the far one pays better", #(50, 0.5), #(50, 1.25), 2, 1),
    #("a dearer one that pays far better", #(40, 0.5), #(60, 1.25), 2, 1),
    #("a dearer one that pays a little better", #(40, 1.0), #(60, 1.25), 1, 1),
    #("one that pays nothing is taken last", #(10, 0.0), #(60, 0.2), 2, 1),
    #("equal for each weight: the nearer", #(20, 0.5), #(40, 1.0), 1, 1),
    #("a better one too dear to pay", #(50, 0.5), #(71, 5.0), 1, 1),
  ]
  list.each(rows, fn(row) {
    let #(why, near, far, in_a_hunt, for_a_quest) = row
    let unit = fn(unit_id, at, held: #(Int, Float)) {
      fight_plan.Hostile(..hostile(unit_id, at, held.0), weight: held.1)
    }
    let prey = [
      unit(1, prey_place, near),
      unit(2, from_prey(-200.0, 0.0), far),
    ]
    let taken = fn(slaying) {
      fight_plan.safest(
        prey:,
        hostiles: prey,
        press: medic_strike(),
        ring_metres: aggro_range_metres,
        exchange: even,
        most_health: 100,
        from: from_prey(20.0, 0.0),
        slaying:,
      ).fight
      |> option.map(fn(fight) { fight.unit_id })
    }
    assert taken(fight_plan.ForHunt) == Some(in_a_hunt) as why
    assert taken(fight_plan.ForQuest) == Some(for_a_quest) as why
  })
}

/// The Medic's bar of level 45 (`bar_at`), cut to its four strikes with tier rows in the
/// fixture: Discharge 38201, Gamma Rays 16322, Paralytic Surge 26543 and Fissure 26038.
fn medic_strikes() -> List(fight_plan.Slotted) {
  let #(bar, _) = bar_at(class_id: 4, level: 45)
  list.filter(bar, fn(held) {
    list.contains([38_201, 16_322, 26_543, 26_038], held.spell4_base_id)
  })
}

/// The tiers a bar is raised to at a level with this many points.
fn raised(
  bar bar: List(fight_plan.Slotted),
  points points: Int,
  level level: Int,
) -> List(#(Int, Int)) {
  fight_plan.tiers_of_bar(
    bar:,
    tiers: spell_tier.tiers(tables: fixture_tables.shared()),
    points:,
    level:,
  )
}

pub fn a_bars_points_go_to_its_strikes_first_and_never_past_the_levels_total_test() -> Nil {
  use <- owned_test.run(20_000)
  // Spell4.abilityPointCost: tiers 2 to 4 and 6 to 8 cost 1, tiers 5 and 9 cost 5.
  // Spell4TierRequirements: tier n opens at level 5n. XpPerLevel: 33 points at level 42, 36 at
  // level 45. The picks are the ones of the trial that won quest 7404.
  let tables = fixture_tables.shared()
  let tiers = spell_tier.tiers(tables:)
  let rows = [
    #("level 45", 45, [
      #(38_201, 9),
      #(16_322, 9),
      #(26_543, 4),
      #(26_038, 2),
    ]),
    #("level 42", 42, [#(38_201, 8), #(16_322, 8), #(26_543, 8)]),
  ]
  list.each(rows, fn(row) {
    let #(name, level, expected) = row
    let #(bar, _) = bar_at(class_id: 4, level:)
    let points = ability_points.total(tables:, level:)
    assert raised(bar:, points:, level:) == expected as name
  })
  // A heal waits for the strikes: Mending Probes 25530 stands before Fissure in the bar and
  // gets nothing at level 45.
  int.range(from: 1, to: 51, with: Nil, run: fn(_, level) {
    let #(bar, _) = bar_at(class_id: 4, level:)
    let points = ability_points.total(tables:, level:)
    let held =
      list.map(raised(bar:, points:, level:), fn(pick) {
        #(Spell4BaseId(pick.0), pick.1)
      })
    assert spell_tier.spent(tiers:, held:) <= points
      as { "level " <> int.to_string(level) }
  })
}

pub fn a_tier_above_the_level_or_the_points_left_is_not_bought_test() -> Nil {
  use <- owned_test.run(20_000)
  // Spell4TierRequirements: tier 2 needs level 10, 3 level 15, 4 level 20. XpPerLevel gives no
  // point up to level 9 and one at level 10.
  let bar = medic_strikes()
  let total = fn(level) {
    ability_points.total(tables: fixture_tables.shared(), level:)
  }
  let rows = [
    #("level 9 has no points", total(9), 9, []),
    #("no points at a high level", 0, 45, []),
    #("level 10 has one point", total(10), 10, [#(38_201, 2)]),
    #("level 19 opens tier 3", 100, 19, [
      #(38_201, 3),
      #(16_322, 3),
      #(26_543, 3),
      #(26_038, 3),
    ]),
    // Tier 5 of the first would cost 8 in all, so it stops at tier 4 and the 2 points left
    // raise the next to tier 3.
    #("the points left bound a tier", 5, 45, [#(38_201, 4), #(16_322, 3)]),
  ]
  list.each(rows, fn(row) {
    let #(name, points, level, expected) = row
    assert raised(bar:, points:, level:) == expected as name
  })
}

pub fn a_held_tier_the_bar_no_longer_buys_is_given_back_test() -> Nil {
  use <- owned_test.run(20_000)
  // The server keeps the tier of an ability a save does not name, and counts its points
  // (`limited_action_set`, result 42). Quick Draw 20684 names the alternate 46615, which a
  // save may not name (result 18): its tier is its ability's.
  let tables = fixture_tables.shared()
  let tiers = spell_tier.tiers(tables:)
  let assert Ok(Spell4BaseId(alternate)) =
    spell_tier.alternate_of(tiers:, base: Spell4BaseId(20_684))
    as "Quick Draw names an alternate"
  let rows = [
    #("a held tier is not sent again", [#(38_201, 8)], [#(38_201, 8)], []),
    #("a raise", [#(38_201, 9)], [#(38_201, 8)], [#(38_201, 9)]),
    #("an ability that gets no point falls to tier 1", [], [#(26_038, 2)], [
      #(26_038, 1),
    ]),
    #("an alternate is left alone", [], [#(20_684, 3), #(alternate, 3)], [
      #(20_684, 1),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(name, wanted, held, expected) = row
    assert fight_plan.tier_changes(wanted:, held:, tiers:) == expected as name
  })
}

/// The AMPs the fill gives the class at a level over the held ones.
fn filled(class_id class_id: Int, level level: Int, held held: List(Int)) {
  fight_plan.amps_of_level(
    tables: fixture_tables.shared(),
    class_id: ClassId(class_id),
    level:,
    held:,
  )
}

/// The client's check of a list that adds `picks` to `held` (`amp_spec.check`, `0x1403d02a0`).
fn checked(
  class_id class_id: Int,
  level level: Int,
  held held: List(Int),
  picks picks: List(Int),
) -> Result(Nil, amp_spec.Refusal) {
  amp_spec.check(
    specs: amp_spec.specs(tables: fixture_tables.shared()),
    class_id: ClassId(class_id),
    level:,
    held: list.map(held, EldanAugmentationId),
    picks: list.map(picks, EldanAugmentationId),
  )
}

/// The ids of the classes a player can be (the Class table).
fn classes() -> List(Int) {
  let ids = list.map(class.all(fixture_tables.shared()), fn(row) { row.id })
  assert list.length(ids) == 6 as "the client's six classes"
  ids
}

pub fn a_levels_amps_pass_the_clients_check_for_every_class_test() -> Nil {
  use <- owned_test.run(60_000)
  // GameFormula 942: no AMP power below level 10.
  use class_id <- list.each(classes())
  let of_class =
    eldan_augmentation.all(fixture_tables.shared())
    |> list.filter_map(fn(row) {
      case row.class_id == class_id {
        True -> Ok(row.id)
        False -> Error(Nil)
      }
    })
  use level <- list.each([9, 10, 25, 45, 50])
  let name =
    "class " <> int.to_string(class_id) <> " level " <> int.to_string(level)
  let amps = filled(class_id:, level:, held: [])
  assert checked(class_id:, level:, held: [], picks: amps) == Ok(Nil) as name
  assert list.unique(amps) == amps as name
  assert list.is_empty(amps) == level < 10 as name
  list.each(of_class, fn(id) {
    case list.contains(amps, id) {
      True -> Nil
      False -> {
        assert checked(
            class_id:,
            level:,
            held: [],
            picks: list.append(amps, [id]),
          )
          != Ok(Nil)
          as { name <> ": AMP " <> int.to_string(id) <> " still fits" }
      }
    }
  })
}

pub fn a_higher_levels_amps_keep_every_held_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // The server refuses a save that leaves a held AMP out (result 43).
  use class_id <- list.each(classes())
  let at_50 =
    int.range(from: 10, to: 51, with: [], run: fn(held, level) {
      let amps = filled(class_id:, level:, held:)
      let name =
        "class " <> int.to_string(class_id) <> " level " <> int.to_string(level)
      assert list.all(held, list.contains(amps, _)) as name
      let picks = list.filter(amps, fn(id) { !list.contains(held, id) })
      assert checked(class_id:, level:, held:, picks:) == Ok(Nil) as name
      amps
    })
  assert list.length(at_50)
    > list.length(filled(class_id:, level: 10, held: []))
    as { "class " <> int.to_string(class_id) <> " takes more AMPs by level 50" }
}
