//// A player's side of a creature's fight (`genesis_prime/unit/life/player_life`), as the
//// pure rule it is. Expected values come from these places.
//// - A player's defence (`player.level1_defence`): the fights below use a player whose
////   properties list the gear alone, so deflect, critical deflect and glance are 0 from
////   UnitProperty2's defaults and no roll changes a hit; a player as its entry makes it
////   has CreatureLevel row 101's 0.05 deflect (`player.base_combat_properties`);
////   physical mitigation is GameFormula 1234 of the gear's Armor (`0x140464240`):
////   0.5996959 at Armor 150 (an Esper, class 3), the 0.75 cap at Armor 250 (a Warrior,
////   class 1) (`player.level1_gear_properties`), whose shield holds 450 and takes up
////   to ShieldMitigationMax 0.625 of each blow.
//// - Effect 184741 hits for 12 before mitigation (`Spell4Effects.184741`), Physical
////   (`Spell4Effects.damageType`). The creature's armor pierce is planted at 0: its
////   IgnoreArmorBase (property 122) is not read, a gap the decode named.
//// - The hit order, after mitigation the shield, and rounding half away from zero at
////   each step are the server's choice (genesis_prime/shared/combat/hit, 274 section 3):
////   Armor 150 takes 12 x (1 - 0.5996959) = 4.80 to 5, the shield round(5 x 0.625) =
////   3 of it, the health 2; Armor 250 takes 3, the shield round(1.875) = 2, the health
////   1. A level-1 player has 736 health (`player.level1_base_health`).
//// - 0x92f is the player's own health, 0x938 of stat 20 its shield and 0x937 another
////   unit's health (`opcode.0x92f`, `opcode.0x938`, `opcode.0x937`); 0x89a has no
////   client timer, so the server sends it on with the first fighter and off with the
////   last (`opcode.0x89a`).

import connection/intent_support
import genesis_prime/data/message/float32
import genesis_prime/data/message/unit_property.{UnitProperty}
import genesis_prime/data/table/id.{
  ClassId, Spell4EffectsId, Spell4Id, UnitProperty2Id,
}
import genesis_prime/data/table/spell4_effects
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/step/step.{TimerId}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit
import genesis_prime/shared/combat/rating
import genesis_prime/shared/combat/strike_tell.{
  Answered, CreatureStriker, Key, Landed, Refused, Strike,
}
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_property
import genesis_prime/shared/item/loadout
import genesis_prime/shared/item/worn_gear
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/life/player_life.{
  Answer, CancelTimer, ControlBody, ControlGhost, ControlGiven, EndCasts,
  GhostCreated, GhostRemoved, GoOutside, GoToHolocrypt, OwnCameBackLogged,
  OwnCombatState, OwnDeathLogged, OwnDeathState, OwnHealth, OwnInterruptArmor,
  OwnResurrectionWindow, OwnShield, StartTimer, StreamTo, ToClient, ToViewers,
}
import genesis_prime/unit/life/resurrection
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import shared/creature/spawn_support
import support/boss_fight_support
import support/character_tables
import support/fixture_tables
import support/message_support
import support/properties_support
import support/spell_tables
import support/strike_record_support
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

fn attack(cast_id: Int) -> strike_tell.Tell {
  Strike(
    key: Key(cast_id:, occasion: strike_tell.AtGo(phase: 0), unit_id: 20),
    from: player_life_support.beast(),
    striker: spawn_support.beast_striker(),
    offence: spawn_support.beast_attack().offence,
    controls: [],
    gates: [],
    stack: None,
  )
}

/// The defence of the class's Dominion Novice at level 1, on the planted tables, from the
/// properties `of` makes of its loadout.
fn defence_with(
  class_id: Int,
  of properties_of: fn(loadout.Loadout) -> unit_properties.Properties,
) -> hit.Defence {
  let tables = character_tables.shared()
  let assert Ok(loadout) =
    loadout.of(tables:, class_id: ClassId(class_id), faction_id: 166)
    as "the class has a Dominion Novice set"
  player_life.defence(
    properties: properties_of(loadout),
    level: 1,
    formulas: rating.formulas(tables:),
  )
}

/// The defence of the class's Dominion Novice at level 1: its gear's properties alone.
fn defence_of(class_id: Int) -> hit.Defence {
  defence_with(class_id, of: properties_support.wearing)
}

pub fn a_level_1_players_defence_is_its_base_deflect_with_no_crit_deflect_or_glance_and_its_armors_mitigation_test() -> Nil {
  use <- owned_test.run(60_000)
  let esper = defence_of(3)
  let warrior = defence_of(1)
  assert esper.deflect_chance == 0.0
    && esper.crit_deflect_chance == 0.0
    && esper.glance_chance == 0.0
    as "player.level1_defence: no roll changes a hit"
  assert float.loosely_equals(
    esper.physical_mitigation,
    with: 0.5996959,
    tolerating: 0.0000005,
  )
    as "Armor 150 at level 1: 0.5996959 (0x140464240)"
  assert warrior.physical_mitigation == 0.75
    as "Armor 250 reaches the 0.75 cap (GameFormula 1234's 75)"
  assert esper.shield_mitigation_max == 0.625 as "ShieldMitigationMax 0.625"
  let entered = defence_with(3, of: properties_support.wearing_with_base_combat)
  assert float.loosely_equals(
    entered.deflect_chance,
    with: 0.05,
    tolerating: 0.0000001,
  )
    as "a player's BaseAvoidChance is CreatureLevel row 101's 0.05 (the server's guess: no archetype, difficulty or tier factor), 0x1404585c0"
  assert entered.crit_deflect_chance == 0.0
    && entered.glance_chance == 0.0
    && entered.glance_amount == 0.0
    as "row 101's critical deflect, glance chance and glance amount are 0"
}

/// The defence of a level-1 player whose 0x262 lists exactly `listed`, each as base and
/// value: every other property at its default, so no rating.
fn defence_listing(listed listed: List(#(Int, Float))) -> hit.Defence {
  player_life.defence(
    properties: properties_support.listing(level: 1, listed:),
    level: 1,
    formulas: rating.formulas(tables: character_tables.shared()),
  )
}

/// Whether each number found is the one expected, to the 32-bit floats' error.
fn all_near(found found: List(Float), expected expected: List(Float)) -> Bool {
  list.zip(found, expected)
  |> list.all(fn(pair) {
    float.loosely_equals(pair.0, with: pair.1, tolerating: 0.0000001)
  })
}

/// The four chances and the glance amount of a defence, in the order of the rows.
fn chances_of(defence defence: hit.Defence) -> List(Float) {
  [
    defence.deflect_chance,
    defence.crit_deflect_chance,
    defence.glance_chance,
    defence.glance_amount,
  ]
}

/// Each row lists one base property of the 26 at 0.02: the defence's chance of the
/// formula that reads it is the base (the formulas give 0 at rating 0: GameFormula 1231,
/// 1235, 1236 and 1245 have int0 0) and no other chance moves. The properties are
/// BaseAvoidChance 101 (deflect, `0x140463340`), BaseAvoidCritChance 105 (critical
/// deflect, `0x140463ac0`), BaseGlanceChance 164 (`0x140461a30`) and BaseGlanceAmount
/// 195 (`0x1404615f0`).
pub fn a_players_defence_reads_its_base_deflect_critical_deflect_glance_and_glance_amount_test() -> Nil {
  use <- owned_test.run(10_000)
  [
    #(101, [0.02, 0.0, 0.0, 0.0], "BaseAvoidChance is the deflect chance"),
    #(105, [0.0, 0.02, 0.0, 0.0], "BaseAvoidCritChance is the critical deflect"),
    #(164, [0.0, 0.0, 0.02, 0.0], "BaseGlanceChance is the glance chance"),
    #(195, [0.0, 0.0, 0.0, 0.02], "BaseGlanceAmount is the glance amount"),
  ]
  |> list.each(fn(row) {
    let #(property, expected, reason) = row
    let found =
      chances_of(defence: defence_listing(listed: [#(property, 0.02)]))
    assert all_near(found:, expected:) as reason
  })
}

/// Each row lists one rating a worn item may give at 1000 (an item stat: flag 4, valuePerPoint
/// 10): Rating_AvoidIncrease 33, Rating_CritChanceDecrease 43, RatingGlanceChance 58 and
/// RatingGlanceAmount 61. The chance of the formula that reads it rises above 0 (the base is
/// 0 here), and no other chance moves, as for a creature (`0x140463340`, `0x140463ac0`,
/// `0x140461a30`, `0x1404615f0`).
pub fn a_players_defence_reads_the_ratings_its_items_give_test() -> Nil {
  use <- owned_test.run(10_000)
  [
    #(33, 0, "Rating_AvoidIncrease raises the deflect chance"),
    #(43, 1, "Rating_CritChanceDecrease raises the critical deflect"),
    #(58, 2, "RatingGlanceChance raises the glance chance"),
    #(61, 3, "RatingGlanceAmount raises the glance amount"),
  ]
  |> list.each(fn(row) {
    let #(property, index, reason) = row
    let found =
      chances_of(defence: defence_listing(listed: [#(property, 1000.0)]))
    list.index_map(found, fn(chance, at) {
      assert { chance >. 0.0 } == { at == index } as reason
    })
  })
}

/// Each row lists a resist: ResistPhysical 26, ResistTech 27 and ResistMagic 28 add to the
/// Armor as the rating of their type's mitigation, as for a creature (`0x140464240`).
pub fn a_players_mitigation_reads_the_resist_of_its_type_test() -> Nil {
  use <- owned_test.run(10_000)
  [
    #(26, [True, False, False], "26 is Physical's alone"),
    #(27, [False, True, False], "27 is Tech's alone"),
    #(28, [False, False, True], "28 is Magic's alone"),
  ]
  |> list.each(fn(row) {
    let #(property, expected, reason) = row
    let defence = defence_listing(listed: [#(property, 1000.0)])
    assert [
        defence.physical_mitigation >. 0.0,
        defence.tech_mitigation >. 0.0,
        defence.magic_mitigation >. 0.0,
      ]
      == expected
      as reason
  })
}

/// Each row lists the mitigation offsets: DamageMitigationPctOffset 103 adds to all three
/// types and 144, 145 and 146 each to its own (Physical, Tech, Magic), added to the
/// formula's base before the Armor's rating, which is 0 here (`0x140464240`).
pub fn a_players_mitigation_adds_the_two_mitigation_offsets_to_its_base_test() -> Nil {
  use <- owned_test.run(10_000)
  [
    #([#(103, 0.1)], [0.1, 0.1, 0.1], "103 is every type's"),
    #([#(144, 0.1)], [0.1, 0.0, 0.0], "144 is Physical's alone"),
    #([#(145, 0.1)], [0.0, 0.1, 0.0], "145 is Tech's alone"),
    #([#(146, 0.1)], [0.0, 0.0, 0.1], "146 is Magic's alone"),
    #(
      [#(103, 0.1), #(144, 0.02), #(145, 0.03), #(146, 0.04)],
      [0.12, 0.13, 0.14],
      "a type's mitigation is the two offsets added",
    ),
  ]
  |> list.each(fn(row) {
    let #(listed, expected, reason) = row
    let defence = defence_listing(listed:)
    assert all_near(
      found: [
        defence.physical_mitigation,
        defence.tech_mitigation,
        defence.magic_mitigation,
      ],
      expected:,
    )
      as reason
  })
}

pub fn a_creatures_hit_takes_the_shield_first_up_to_its_share_and_the_rest_from_health_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(esper, esper_effects) =
    player_life.struck(
      life: player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(3),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert #(player_life.health(life: esper), player_life.shield(life: esper))
    == #(734, 447)
    as "Armor 150: 12 mitigated to 5, the shield takes 3, the health 2"
  let #(warrior, _) =
    player_life.struck(
      life: player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert #(player_life.health(life: warrior), player_life.shield(life: warrior))
    == #(735, 448)
    as "Armor 250: 12 mitigated to 3, the shield takes 2, the health 1"
  let assert [
    ToClient(OwnShield(shield: 447)),
    ToViewers(unit_news.Shield(shield: 447)),
    ToClient(OwnHealth(health: 734)),
    ToViewers(unit_news.Health(health: 734, dead: False)),
    player_life.BlowTaken(
      striker: CreatureStriker(..),
      took: player_life.Landed(
        lowered: True,
        critical: False,
        shield_depleted: False,
      ),
    ),
    Answer(
      unit_id:,
      life: answered_life,
      spell4_id: _,
      answered: Answered(
        outcome: Landed(
          descriptions: [description],
          controls: [],
          armor_removed: 0,
          gates_passed: [],
          stack: None,
        ),
        ..,
      ),
    ),
    StartTimer(timer: TimerId(9), after_ms: 2500),
    StartTimer(timer: TimerId(8), after_ms: 500),
  ] = esper_effects
    as "0x938 stat 20 to the player and its viewers, 0x92f to the player, 0x937 to the viewers, then the damage taken that ends a stealth, then the answer, then the shield's reboot and, the player out of combat and below its maximum, the health tick"
  assert #(unit_id, answered_life) == #(7, 3)
    as "the answer goes to the striker, the Beast that struck: unit 7, life 3"
  assert description.damage.raw_damage == 12
    && description.damage.absorbed == 7
    && description.damage.shield_absorbed == 3
    && description.damage.health_damage_with_overkill == 2
    as "the description the creature's 0x7f4 carries: raw 12, 7 mitigated, 3 to the shield, 2 to health"
}

pub fn health_is_floored_at_0_the_answer_is_landed_and_killed_and_a_later_strike_is_refused_dead_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, effects) =
    player_life.struck(
      life: player_life.new(
        health: 1,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert player_life.health(life:) == 0 as "3 against 1 health: floored at 0"
  let assert [
    ToClient(OwnHealth(health: 0)),
    ToViewers(unit_news.Health(health: 0, dead: True)),
    player_life.BlowTaken(
      striker: CreatureStriker(..),
      took: player_life.Landed(
        lowered: True,
        critical: False,
        shield_depleted: False,
      ),
    ),
    Answer(
      answered: Answered(
        outcome: Landed(
          descriptions: [description],
          controls: [],
          armor_removed: 0,
          gates_passed: [],
          stack: None,
        ),
        ..,
      ),
      ..,
    ),
    ..
  ] = effects
    as "no shield to change: 0x92f and 0x937 at 0, then the damage taken, then the answer, then the death"
  assert description.damage.killed == 1 && description.damage.overkill == 2
    as "the killed bit, and 2 beyond the 1 health"
  let #(_, later) =
    player_life.struck(
      life:,
      defence: defence_of(1),
      strike: attack(2),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert later
    == [
      Answer(
        unit_id: 7,
        life: 3,
        spell4_id: spawn_support.beast_attack().spell4_id,
        answered: Answered(
          key: Key(
            cast_id: 2,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: 20,
          ),
          outcome: Refused(why: strike_tell.Dead),
        ),
      ),
    ]
    as "a player at 0 takes no strike"
}

pub fn the_first_threat_sets_the_combat_flag_and_the_last_release_clears_it_test() -> Nil {
  use <- owned_test.run(5000)
  let life =
    player_life.new(
      health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
    )
  let #(life, first) =
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new())
  assert first
    == [
      ToClient(OwnCombatState(in_combat: True)),
      ToViewers(unit_news.CombatState(in_combat: True)),
      StreamTo(unit_id: 7, life: 3),
    ]
    as "0x89a (P, 1) to the player and its viewers, then its place to the creature at once"
  let #(life, second) =
    player_life.threatened(life:, unit_id: 9, creature_life: 4, gone: set.new())
  assert second == [StreamTo(unit_id: 9, life: 4)]
    as "the flag is already on: the second fighter only starts its stream"
  assert player_life.fighters(life:) == [#(7, 3), #(9, 4)]
  let #(life, one_left) = player_life.released(life:, unit_id: 7)
  assert one_left == []
    as "a fighter is left: the flag stays on, and no combat is left"
  let #(life, last) = player_life.released(life:, unit_id: 9)
  assert last
    == [
      ToClient(OwnCombatState(in_combat: False)),
      ToViewers(unit_news.CombatState(in_combat: False)),
      player_life.CombatLeft,
    ]
    as "the last release clears 0x89a: no client timer does; the combat left follows the flag's news (Spell4Effects.effectType.14.dataBits00.0_44, kind 44 'leaves combat')"
  assert player_life.fighters(life:) == [] as "no stream after the release"
}

pub fn a_release_of_a_unit_that_is_no_fighter_is_no_combat_left_test() -> Nil {
  use <- owned_test.run(5000)
  let life =
    player_life.new(
      health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
    )
  let #(_, effects) = player_life.released(life:, unit_id: 7)
  assert effects == []
    as "the combat flag was off and stays off: nothing is left"
}

pub fn a_death_with_no_fighter_is_no_combat_left_and_a_death_with_one_is_test() -> Nil {
  use <- owned_test.run(60_000)
  let life =
    player_life.new(
      health: 1,
      shield: 0,
      regeneration: player_life_support.regeneration,
    )
  let #(_, alone) =
    player_life.struck(
      life:,
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert !list.contains(alone, player_life.CombatLeft)
    as "a player whose flag is already off leaves no combat when it dies"
  let #(fighting, _) =
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new())
  let #(_, with_fighter) =
    player_life.struck(
      life: fighting,
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  let combat_flag =
    list.take_while(with_fighter, fn(effect) {
      effect != player_life.TellMap(alive: False)
    })
  assert list.last(combat_flag) == Ok(player_life.CombatLeft)
    as "a player with a fighter leaves combat as it dies, right after the flag's news and before the map is told and its casts end"
  assert list.count(with_fighter, fn(effect) {
      effect == player_life.CombatLeft
    })
    == 1
}

pub fn a_threat_from_a_unit_the_map_reported_gone_is_dropped_test() -> Nil {
  use <- owned_test.run(5000)
  let #(life, effects) =
    player_life.threatened(
      life: player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      unit_id: 7,
      creature_life: 3,
      gone: set.from_list([7]),
    )
  assert effects == [] && player_life.fighters(life:) == []
    as "the creature ended after it sent its threat"
}

// ------------------------------------------- death and coming back
//
// Expected values come from the design of step G (the Design artifact of issue
// 368 and its shape review) and these places: 0x88c sets the unit dead and leaves
// its combat flag, so 0x89a (P, 0) follows (`opcode.0x88c`, `death.combat_flag`);
// the death and the coming back are logged as 0x247 types 22 and 23
// (`opcode.0x247.death`); the ghost is a unit of type 23 for the player's own
// client at the body's place (`0x140096970`), handed control by 0x1b3 and 0x636
// (`opcode.0x1b3`, `opcode.0x636`); 0x15a names the player's own unit, a choice
// of GameLib.RezType and 0 (`opcode.0x15a`, `lua.GameLib.RezType`); the window
// offers Wake Here (1) and Holocrypt (2), and the player comes back at full health
// and full shield (the server's choices, `death.server_choices`).

/// The life struck by the Beast, strike after strike, until it dies: the life
/// and the effects of the strike that killed it.
fn struck_until_dead(
  life: player_life.Life,
  cast_id: Int,
) -> #(player_life.Life, List(player_life.Effect)) {
  let #(life, effects) =
    player_life.struck(
      life:,
      defence: defence_of(1),
      strike: attack(cast_id),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  case player_life.state(life:) {
    player_life.Dead -> #(life, effects)
    player_life.Alive -> struck_until_dead(life, cast_id + 1)
  }
}

/// A level-1 Warrior with the Beast on its threat list, struck until it dies,
/// and the effects of the killing strike after its answer.
fn a_dead_warrior() -> #(player_life.Life, List(player_life.Effect)) {
  let #(life, _) =
    player_life.threatened(
      life: player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      unit_id: 7,
      creature_life: 3,
      gone: set.new(),
    )
  let #(life, effects) = struck_until_dead(life, 1)
  #(
    life,
    list.drop_while(effects, fn(effect) {
      case effect {
        Answer(..) -> False
        ToClient(..)
        | ToViewers(..)
        | StreamTo(..)
        | player_life.StatesLanded(..)
        | player_life.BlowTaken(..)
        | player_life.CombatLeft
        | EndCasts
        | GoToHolocrypt
        | GoOutside
        | player_life.TellMap(..)
        | player_life.AnswerFoe(..)
        | player_life.Yield
        | StartTimer(..)
        | CancelTimer(..) -> True
      }
    })
      |> list.drop(1),
  )
}

/// 0x15a's body: the unit, the choice and the third value.
fn chosen(
  life: player_life.Life,
  body: BitArray,
) -> Result(#(player_life.Life, List(player_life.Effect)), resurrection.Refusal) {
  resurrection.take(
    life:,
    chosen: intent_support.resurrection(body:),
    unit_id: player_life_support.own_unit,
    offered: player_life_support.open_world,
  )
}

/// What coming back writes and tells, as Wake Here and the Holocrypt share it,
/// for a level-1 Warrior: 736 health (`player.level1_base_health`) and 450 shield
/// (`player.level1_gear_properties`), both full.
fn came_back_effects() -> List(player_life.Effect) {
  [
    ToClient(OwnHealth(health: 736)),
    ToViewers(unit_news.Health(health: 736, dead: False)),
    ToClient(OwnShield(shield: 450)),
    ToViewers(unit_news.Shield(shield: 450)),
    ToClient(OwnDeathState(dead: False)),
    ToViewers(unit_news.CameBack),
    ToClient(OwnResurrectionWindow(dead: False)),
    ToClient(GhostRemoved),
    ToClient(ControlGiven(to: ControlBody)),
    ToClient(OwnCameBackLogged),
    ToViewers(unit_news.CameBackLogged),
  ]
}

pub fn a_player_at_0_dies_ends_its_casts_and_sees_its_ghost_and_the_window_in_the_clients_order_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, death) = a_dead_warrior()
  assert death
    == [
      ToClient(OwnDeathState(dead: True)),
      ToViewers(unit_news.Died),
      ToClient(OwnCombatState(in_combat: False)),
      ToViewers(unit_news.CombatState(in_combat: False)),
      player_life.CombatLeft,
      player_life.TellMap(alive: False),
      EndCasts,
      ToClient(OwnDeathLogged),
      ToViewers(unit_news.DeathLogged),
      ToClient(GhostCreated(place: test_place())),
      ToClient(OwnResurrectionWindow(dead: True)),
      ToClient(ControlGiven(to: ControlGhost)),
      CancelTimer(timer: player_life_support.shield_timer),
    ]
    as "0x88c (P, 1) and 0x89a (P, 0) to the player and its viewers, the map told the death before the casts end, its casts ended, 0x247 type 22 to both, then for its own client alone the ghost's 0x262 at the body's place, 0x1b3 and 0x636 for the ghost, and the shield's player_life_support.regeneration timer, armed by the earlier blows, cancelled"
  assert player_life.state(life:) == player_life.Dead
    && player_life.fighters(life:) == []
    as "dead, and fighting no one: its fighters stream nothing more"
}

pub fn a_strike_on_a_dead_player_is_refused_dead_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, _) = a_dead_warrior()
  let #(after, refused) =
    player_life.struck(
      life:,
      defence: defence_of(1),
      strike: attack(9999),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert refused
    == [
      Answer(
        unit_id: 7,
        life: 3,
        spell4_id: spawn_support.beast_attack().spell4_id,
        answered: Answered(
          key: Key(
            cast_id: 9999,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: player_life_support.own_unit,
          ),
          outcome: Refused(why: strike_tell.Dead),
        ),
      ),
    ]
    && after == life
    as "a strike that reaches the player after its death is refused Dead, and the creature's go leaves it out"
  let #(after, threatened) =
    player_life.threatened(life:, unit_id: 9, creature_life: 4, gone: set.new())
  assert threatened == [] && after == life
    as "a threat that reaches the dead is dropped"
}

pub fn a_choice_for_another_unit_one_not_offered_a_nonzero_value_or_one_while_alive_is_refused_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = a_dead_warrior()
  assert chosen(
      dead,
      message_support.choice_body(unit_id: 21, choice: 1, value: 0),
    )
    == Error(resurrection.NotThePlayer(unit_id: 21))
    as "another unit"
  assert chosen(
      dead,
      message_support.choice_body(unit_id: 1_048_596, choice: 1, value: 0),
    )
    == Error(resurrection.NotThePlayer(unit_id: 1_048_596))
    as "the ghost's own id, 2^20 + 20 (the server's choice of a ghost id): the Death addon names the player's unit"
  assert chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 4,
        value: 0,
      ),
    )
    == Error(
      resurrection.NotOffered(choice: resurrection.OtherChoice(value: 4)),
    )
    && chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 32,
        value: 0,
      ),
    )
    == Error(resurrection.NotOffered(choice: resurrection.ExitInstance))
    && chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 0,
        value: 0,
      ),
    )
    == Error(
      resurrection.NotOffered(choice: resurrection.OtherChoice(value: 0)),
    )
    as "a caster's resurrection (4), Exit Instance (32) and 0: the window offered only 1 and 2"
  assert chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 1,
        value: 5,
      ),
    )
    == Error(resurrection.NonzeroValue(value: 5))
    as "the Death addon always sends 0"
  assert chosen(
      player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 1,
        value: 0,
      ),
    )
    == Error(resurrection.NotDead)
    as "the living come back from nothing"
  Nil
}

pub fn a_second_choice_is_refused_unchanged_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = a_dead_warrior()
  let assert Ok(#(alive, _)) =
    chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 1,
        value: 0,
      ),
    )
  assert chosen(
      alive,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 2,
        value: 0,
      ),
    )
    == Error(resurrection.NotDead)
    as "the first choice brought the player back: the second finds it alive"
}

pub fn wake_here_brings_the_player_back_at_full_health_and_full_shield_where_its_body_lies_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = a_dead_warrior()
  let assert Ok(#(life, effects)) =
    chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 1,
        value: 0,
      ),
    )
  assert effects
    == list.append(came_back_effects(), [player_life.TellMap(alive: True)])
    as "0x92f full and the full shield, 0x88c (P, 0) to the player and its viewers, 0x1b3 dead 0, the ghost's 0x355, 0x636 for the body, 0x247 type 23 to both, in that order, then the map told the waking"
  assert player_life.state(life:) == player_life.Alive
    && player_life.health(life:) == 736
    && player_life.shield(life:) == 450
  let #(after, later) =
    player_life.struck(
      life:,
      defence: defence_of(1),
      strike: attack(9999),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  let assert [
    ToClient(OwnShield(shield: 448)),
    ToViewers(unit_news.Shield(shield: 448)),
    ToClient(OwnHealth(health: 735)),
    ..
  ] = later
    as "a later strike lands: Armor 250 takes 3, the shield 2 and the health 1"
  assert player_life.health(life: after) == 735
}

pub fn the_holocrypt_comes_back_as_wake_here_does_then_asks_to_go_to_the_holocrypt_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = a_dead_warrior()
  let assert Ok(#(life, effects)) =
    chosen(
      dead,
      message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 2,
        value: 0,
      ),
    )
  assert effects == list.append(came_back_effects(), [GoToHolocrypt])
    as "the coming back's messages where the body lies, then the move to the Holocrypt place, last"
  assert player_life.state(life:) == player_life.Alive
}

pub fn exit_instance_comes_back_as_wake_here_does_then_asks_to_go_outside_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(dead, _) = a_dead_warrior()
  // 32 is GameLib.RezType.ExitInstance (`lua.GameLib.RezType`); full health is a guess.
  let assert Ok(#(life, effects)) =
    resurrection.take(
      life: dead,
      chosen: intent_support.resurrection(body: message_support.choice_body(
        unit_id: player_life_support.own_unit,
        choice: 32,
        value: 0,
      )),
      unit_id: player_life_support.own_unit,
      offered: [resurrection.Holocrypt, resurrection.ExitInstance],
    )
  assert effects == list.append(came_back_effects(), [GoOutside])
    as "the coming back's messages where the body lies, then the move outside, last"
  assert player_life.state(life:) == player_life.Alive
}

/// Where the struck player stands in these rules: any place in a world serves,
/// since a strike that kills reads it only as the ghost's place.
fn test_place() -> Place {
  let assert Ok(place) =
    start_place.place(
      world_id: 3460,
      world_zone_id: 0,
      x: 0.0,
      y: 0.0,
      z: 0.0,
      facing: start_place.unturned,
    )
    as "world 3460 is a world"
  place
}

pub fn a_player_enters_at_the_health_saved_capped_at_the_maximum_and_at_full_when_none_was_saved_test() -> Nil {
  use <- owned_test.run(10_000)
  let entered = fn(saved) {
    player_life.entering(
      saved:,
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: test_place(),
    ).0
  }
  let below = entered(Some(500))
  assert player_life.health(life: below) == 500
    && player_life.max_health(life: below) == 736
    as "a saved health below the maximum is the health, and the maximum stays the level's"
  assert player_life.shield(life: below) == 450
    && player_life.max_shield(life: below) == 450
    as "the shield enters full"
  assert player_life.health(life: entered(Some(736))) == 736 as "at the maximum"
  assert player_life.health(life: entered(Some(737))) == 736
    as "above it, a planted row: the maximum"
  assert player_life.health(life: entered(Some(1_000_000))) == 736
  assert player_life.health(life: entered(None)) == 736
    as "nothing saved: full, as before"
  assert player_life.fighters(life: below) == []
    && !player_life.in_combat(life: below)
    && player_life.saved_health(life: below) == 500
    as "alive, fighting no one"
  let #(struck, _) =
    player_life.struck(
      life: below,
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert player_life.health(life: struck) == 499
    as "Armor 250: the shield takes 2 and the health 1, from 500"
}

pub fn a_player_entering_at_a_saved_health_of_0_enters_dead_with_its_ghost_at_the_body_and_starts_no_timer_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(dead, effects) =
    player_life.entering(
      saved: Some(0),
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: test_place(),
    )
  assert player_life.state(life: dead) == player_life.Dead
    && player_life.health(life: dead) == 0
    && player_life.max_health(life: dead) == 736
    && player_life.fighters(life: dead) == []
    && !player_life.in_combat(life: dead)
    as "health 0 is dead (0x140457bc5), the maximum stays the level's, and it fights no one"
  assert player_life.shield(life: dead) == 0
    && player_life.max_shield(life: dead) == 450
    as "a death in the world leaves what the killing blow left, which no save keeps: the server's choice is a shield of 0 with the level's maximum"
  assert effects
    == [
      ToClient(GhostCreated(place: test_place())),
      ToClient(OwnResurrectionWindow(dead: True)),
      ToClient(ControlGiven(to: ControlGhost)),
    ]
    as "the ghost at the body's place, 0x1b3 with dead 1, then control of the ghost, in the order of death.enter_dead: no 0x88c, no 0x89a, no player_life_support.regeneration timer"
  assert player_life.left(life: dead) == []
    as "nothing runs to cancel at the leave"
  assert player_life.saved_health(life: dead) == 0
    as "a player that camps again before coming back saves 0 again"
  assert player_life.timer_fired(life: dead, timer: TimerId(8)).1 == []
    && player_life.timer_fired(life: dead, timer: TimerId(9)).1 == []
    as "a player_life_support.regeneration timer that fires anyway changes nothing"
}

pub fn a_player_that_entered_dead_refuses_a_strike_takes_no_threat_and_comes_back_at_full_health_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(dead, _) =
    player_life.entering(
      saved: Some(0),
      max_health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
      place: test_place(),
    )
  let #(after_strike, effects) =
    player_life.struck(
      life: dead,
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert after_strike == dead
    && effects
    == [
      Answer(
        unit_id: 7,
        life: 3,
        spell4_id: spawn_support.beast_attack().spell4_id,
        answered: Answered(
          key: Key(
            cast_id: 1,
            occasion: strike_tell.AtGo(phase: 0),
            unit_id: 20,
          ),
          outcome: Refused(why: strike_tell.Dead),
        ),
      ),
    ]
    as "a dead player is refused the strike Dead and changes nothing"
  let #(threatened, effects) =
    player_life.threatened(
      life: dead,
      unit_id: 7,
      creature_life: 3,
      gone: set.new(),
    )
  assert threatened == dead && effects == []
    as "no combat flag, no stream: a dead player is fought by no one"
  let assert Ok(#(alive, came_back)) =
    resurrection.take(
      life: dead,
      chosen: intent_support.resurrection(body: message_support.choice_body(
        unit_id: 5,
        choice: 1,
        value: 0,
      )),
      unit_id: 5,
      offered: player_life_support.open_world,
    )
    as "the choice the window offers is taken"
  assert player_life.state(life: alive) == player_life.Alive
    && player_life.health(life: alive) == 736
    && player_life.shield(life: alive) == 450
    as "Wake Here brings it back at full health and the maximum shield, as after a death in the world"
  assert list.contains(came_back, ToClient(OwnDeathState(dead: False)))
    && list.contains(came_back, ToClient(ControlGiven(to: ControlBody)))
    as "0x88c (P, 0) and control of the body"
}

pub fn a_save_keeps_the_health_the_player_has_and_0_while_it_is_dead_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(hurt, _) =
    player_life.struck(
      life: player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert player_life.saved_health(life: hurt) == 735
    as "the health now, which the table holds (character_health_is_not_negative)"
  let #(dead, _) =
    player_life.struck(
      life: player_life.new(
        health: 1,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert player_life.health(life: dead) == 0
  assert player_life.saved_health(life: dead) == 0
    as "a dead player keeps 0, the health the client creates a unit dead at (0x140457bc5): the next entry is dead"
}

// ---- the maxima the player's properties give ----

/// A player of 100 health whose health regenerates a quarter of its maximum each tick,
/// the numbers test data of this rule's own.
fn quarter_regeneration() -> player_life.Regeneration {
  player_life.Regeneration(
    health_fraction: 0.25,
    health_multiplier: 1.0,
    health_tick_ms: 500,
    shield: None,
  )
}

/// The properties of a player whose 0x262 lists BaseHealth 100, with 100 more for the
/// source `source`, live or not.
fn base_health_100() -> unit_properties.Properties {
  let bits = float32.to_bits(100.0)
  unit_properties.new(
    defaults: properties_support.defaults(),
    listed: [UnitProperty(property_id: 7, base: bits, value: bits)],
    level: 1,
  )
}

pub fn a_modifier_of_the_maximum_health_raises_it_keeps_the_health_and_its_end_caps_it_test() -> Nil {
  use <- owned_test.run(5000)
  let source =
    unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(99_901))
  let life =
    player_life.new(
      health: 100,
      shield: 0,
      regeneration: quarter_regeneration(),
    )
  // A modifier of BaseHealth (7): x * 1.0 + 100.0.
  let #(raised, _) =
    unit_properties.apply(
      properties: base_health_100(),
      source:,
      modifier: unit_properties.Change(
        property: unit_properties.base_health,
        mode: 3,
        multiplier: 1.0,
        flat: 100.0,
        per_level: 0.0,
      ),
    )
  let #(life, effects) =
    player_life.properties_changed(life:, properties: raised)
  assert player_life.max_health(life:) == 200
    as "the maximum is BaseHealth's value"
  assert player_life.health(life:) == 100 as "the current health is kept"
  assert effects == [player_life.StartTimer(timer: TimerId(8), after_ms: 500)]
    as "the player is now below its maximum, so its health regenerates, and nothing is written for a health that did not change"
  let #(life, _) = player_life.timer_fired(life:, timer: TimerId(8))
  assert player_life.health(life:) == 150
    as "a tick adds floor(200 x 0.25 x 1.0), 50"
  let #(ended, _) = unit_properties.remove(properties: raised, source:)
  let #(life, effects) =
    player_life.properties_changed(life:, properties: ended)
  assert player_life.max_health(life:) == 100
  assert player_life.health(life:) == 100
    as "the end caps the health at the old maximum (the server's choice)"
  assert effects
    == [
      player_life.ToClient(player_life.OwnHealth(health: 100)),
      player_life.ToViewers(unit_news.Health(health: 100, dead: False)),
      player_life.CancelTimer(timer: TimerId(8)),
    ]
    as "the lowered health is written to the player and told to its viewers, and the full player's health clock stops"
}

pub fn a_players_maximum_shield_is_cut_to_a_whole_number_as_the_clients_getter_does_test() -> Nil {
  use <- owned_test.run(5000)
  // `LuaUnitGetShieldCapacityMax` cuts property 41 to a whole number (`creature.shield_max`),
  // and so the maximum the client holds for a shield of 450.6 is 450, not 451.
  let bits = float32.to_bits(450.6)
  let properties =
    unit_properties.new(
      defaults: properties_support.defaults(),
      listed: [UnitProperty(property_id: 41, base: bits, value: bits)],
      level: 1,
    )
  let life =
    player_life.new(
      health: 100,
      shield: 0,
      regeneration: quarter_regeneration(),
    )
  let #(life, _) = player_life.properties_changed(life:, properties:)
  assert player_life.max_shield(life:) == 450
    as "the life's maximum after a property change"
  // The stat 20 a player enters with is the worn shield's capacity, cut the same way.
  let worn = gear.of_items(tables: fixture_tables.shared(), level: 1, items: [])
  let wearing = fn(capacity_max) {
    worn_gear.Gear(
      ..worn,
      properties: item_property.ItemProperties(
        ..worn.properties,
        shield: Some(item_property.Shield(
          capacity_max:,
          mitigation_max: 0.625,
          regen_percent: 0.15,
          reboot_time_ms: 5125,
        )),
      ),
    )
  }
  assert gear.shield_capacity(gear: wearing(450.6)) == Some(450)
    as "the entry's stat 20 for a shield of 450.6"
  assert gear.shield_capacity(gear: wearing(450.4)) == Some(450)
    as "and for 450.4"
}

pub fn the_regeneration_numbers_follow_the_properties_test() -> Nil {
  use <- owned_test.run(5000)
  // HealthRegenMultiplier (8) at 2.0 doubles the share of a tick: floor(100 x 0.25 x
  // 2.0) is 50, where the multiplier 1.0 gives 25. The player entered with 10 health.
  let #(life, _) =
    player_life.entering(
      saved: Some(10),
      max_health: 100,
      shield: 0,
      regeneration: quarter_regeneration(),
      place: test_place(),
    )
  let doubled =
    properties_support.with_modifier(
      properties: base_health_100(),
      source: unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(1)),
      modifier: unit_properties.Change(
        property: unit_properties.health_regen_multiplier,
        mode: 3,
        multiplier: 2.0,
        flat: 0.0,
        per_level: 0.0,
      ),
    )
  let #(plain, _) = player_life.timer_fired(life:, timer: TimerId(8))
  assert player_life.health(life: plain) == 35
    as "the multiplier 1.0 adds 25 to 10"
  let #(life, _) = player_life.properties_changed(life:, properties: doubled)
  let #(life, _) = player_life.timer_fired(life:, timer: TimerId(8))
  assert player_life.health(life:) == 60 as "the multiplier 2.0 adds 50 to 10"
}

pub fn a_creatures_blow_without_a_state_leaves_a_players_interrupt_armor_test() -> Nil {
  use <- owned_test.run(5000)
  // Only a strike's crowd-control state takes a player's Interrupt Armor
  // (`player_life_interrupt_armor_test`): a blow alone leaves what a type 52 row gave.
  let source =
    unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(199_192))
  // The maximum the row raises (property 44) comes first, as the connection does it.
  let raised =
    properties_support.with_modifier(
      properties: base_health_100(),
      source:,
      modifier: unit_properties.interrupt_armor_modifier(points: 1),
    )
  let #(armed, _) =
    player_life.properties_changed(
      life: player_life.new(
        health: 100,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      properties: raised,
    )
  assert player_life.interrupt_armor(life: armed) == 1
    as "the armor follows the raised maximum"
  let #(life, effects) =
    player_life.struck(
      life: armed,
      defence: defence_of(3),
      strike: attack(1),
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  assert player_life.health(life:) < 100
    as "the blow landed: the Esper's health fell"
  assert player_life.interrupt_armor(life:) == 1
    as "and its armor is as the row gave it"
  assert !list.any(effects, writes_armor) as "no stat 21 is written for a blow"
}

/// Whether the effect writes the player's Interrupt Armor, to it or to a viewer.
fn writes_armor(effect: player_life.Effect) -> Bool {
  case effect {
    ToClient(OwnInterruptArmor(..)) -> True
    ToViewers(unit_news.InterruptArmor(..)) -> True
    ToClient(..) -> False
    ToViewers(..) -> False
    Answer(..)
    | StreamTo(..)
    | player_life.StatesLanded(..)
    | player_life.BlowTaken(..)
    | player_life.CombatLeft
    | EndCasts
    | GoToHolocrypt
    | GoOutside
    | player_life.TellMap(..)
    | player_life.AnswerFoe(..)
    | player_life.Yield
    | StartTimer(..)
    | CancelTimer(..) -> False
  }
}

/// A modifier of `property` that makes x into x * `multiplier` + `flat`.
fn changing(
  property property: Int,
  multiplier multiplier: Float,
  flat flat: Float,
) -> unit_properties.Modifier {
  unit_properties.Change(
    property: UnitProperty2Id(property),
    mode: 1,
    multiplier:,
    flat:,
    per_level: 0.0,
  )
}

/// UnitProperty2.damage_heal_multipliers: the multipliers default to 1.0 and the
/// offsets to 0.0, the damage type is the index (Physical 159 and 150, Tech 160 and
/// 151, Magic 161 and 152). A modifier changes a value as a row says, x * multiplier +
/// flat (`Spell4Effects.effectType.11.change`), and the defence reads the live value.
pub fn player_defence_reads_damage_taken_properties_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = character_tables.shared()
  let assert Ok(loadout) =
    loadout.of(tables:, class_id: ClassId(1), faction_id: 166)
    as "a Warrior has a Dominion Novice set"
  let properties = properties_support.wearing(loadout:)
  let defence_of = fn(properties) {
    player_life.defence(
      properties:,
      level: 1,
      formulas: rating.formulas(tables:),
    )
  }
  let plain = defence_of(properties)
  assert plain.physical_taken == hit.as_dealt
    && plain.tech_taken == hit.as_dealt
    && plain.magic_taken == hit.as_dealt
    as "multipliers 1.0 and offsets 0.0 by default"
  let modified =
    list.index_fold(
      [
        changing(property: 159, multiplier: 0.5, flat: 0.0),
        changing(property: 160, multiplier: 2.0, flat: 0.0),
        changing(property: 151, multiplier: 1.0, flat: 3.0),
        changing(property: 161, multiplier: 1.25, flat: 0.0),
        changing(property: 152, multiplier: 1.0, flat: 4.0),
      ],
      properties,
      fn(properties, modifier, index) {
        properties_support.with_modifier(
          properties:,
          source: cast_support.source_of(cast_id: index + 1, effect_id: 1900),
          modifier:,
        )
      },
    )
  let defence = defence_of(modified)
  assert defence.physical_taken == hit.DamageTaken(multiplier: 0.5, offset: 0.0)
    as "159 halved, 150 untouched"
  assert defence.tech_taken == hit.DamageTaken(multiplier: 2.0, offset: 3.0)
    as "160 doubled, 151 plus 3"
  assert defence.magic_taken == hit.DamageTaken(multiplier: 1.25, offset: 4.0)
    as "161 x 1.25, 152 plus 4"
  assert defence.physical_mitigation == plain.physical_mitigation
    as "armor's mitigation is not a damage-taken property"
}

// What a creature's blow tells the cast rule. No client code reads a Proc row
// (`Spell4Effects.effectType.14.client_evaluation`), so what counts as a blow taken is
// a guess marked in `genesis_prime/unit/life/player_life`'s `Took`; these tests pin that reading.

/// The unit 31 and its attack spell 77: a striker no other fixture names, so the tests see
/// the rule carry exactly the striker the strike names.
fn striker_31() -> strike_tell.Striker {
  CreatureStriker(unit_id: 31, spell4_id: Spell4Id(77))
}

/// Creature 31's blow of this offence on the player's `life`, rolled as `rolls` say.
fn blow_by_31(
  life life: player_life.Life,
  defence defence: hit.Defence,
  offence offence: hit.Offence,
  rolls rolls: hit.Rolls,
) -> #(player_life.Life, List(player_life.Effect)) {
  player_life.struck(
    life:,
    defence:,
    strike: Strike(..attack(1), striker: striker_31(), offence:),
    states: [],
    rolls:,
    place: test_place(),
  )
}

/// The blows of the creature Beast: 12 Physical, no critical chance.
fn plain_offence() -> hit.Offence {
  spawn_support.beast_attack().offence
}

/// The same blows, always critical (a roll of 0.5 is below a chance of 1.0).
fn critical_offence() -> hit.Offence {
  hit.Offence(..plain_offence(), crit_chance: 1.0, crit_severity: 1.5)
}

/// What an effect is, for the tests that look only at the blows taken and the answer.
type Mark {
  MarkBlowTaken
  MarkAnswer
  MarkOther
}

fn mark_of(effect: player_life.Effect) -> Mark {
  case effect {
    player_life.BlowTaken(..) -> MarkBlowTaken
    player_life.Answer(..) -> MarkAnswer
    player_life.ToClient(..)
    | player_life.ToViewers(..)
    | player_life.StreamTo(..)
    | player_life.StatesLanded(..)
    | player_life.CombatLeft
    | player_life.EndCasts
    | player_life.GoToHolocrypt
    | player_life.GoOutside
    | player_life.TellMap(..)
    | player_life.AnswerFoe(..)
    | player_life.Yield
    | player_life.StartTimer(..)
    | player_life.CancelTimer(..) -> MarkOther
  }
}

/// The blows taken in an effect list, in order.
fn blows_taken(effects: List(player_life.Effect)) -> List(player_life.Effect) {
  list.filter(effects, fn(effect) { mark_of(effect) == MarkBlowTaken })
}

pub fn a_landed_blow_that_lowers_health_tells_blow_taken_lowered_with_the_striker_and_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, effects) =
    blow_by_31(
      life: player_life.new(
        health: 736,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      offence: plain_offence(),
      rolls: player_life_support.rolls,
    )
  assert player_life.health(life:) < 736
    as "the blow landed and lowered the health"
  assert blows_taken(effects)
    == [
      player_life.BlowTaken(
        striker: CreatureStriker(unit_id: 31, spell4_id: Spell4Id(77)),
        took: player_life.Landed(
          lowered: True,
          critical: False,
          shield_depleted: False,
        ),
      ),
    ]
    as "one blow taken, lowered, no critical, the shield was 0 already, by the striker and its spell"
}

// A guess: that a critical in a description of the blow is a critical taken even when
// the absorbs took all of it.
pub fn a_landed_critical_blow_tells_critical_even_when_absorbs_take_it_all_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, _) =
    player_life.absorb_started(
      life: player_life.new(
        health: 736,
        shield: 450,
        regeneration: player_life_support.regeneration,
      ),
      source: unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(1)),
      amount: 164,
      mask: 7,
    )
  let #(life, effects) =
    blow_by_31(
      life:,
      defence: defence_of(1),
      offence: critical_offence(),
      rolls: player_life_support.rolls,
    )
  assert player_life.health(life:) == 736 && player_life.shield(life:) == 450
    as "the pool of 164 took the whole blow"
  assert blows_taken(effects)
    == [
      player_life.BlowTaken(
        striker: striker_31(),
        took: player_life.Landed(
          lowered: True,
          critical: True,
          shield_depleted: False,
        ),
      ),
    ]
    as "a critical, and lowered because the absorbs fell"
}

pub fn a_blow_that_takes_the_shield_from_above_0_to_0_tells_shield_depleted_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, effects) =
    blow_by_31(
      life: player_life.new(
        health: 736,
        shield: 2,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      offence: plain_offence(),
      rolls: player_life_support.rolls,
    )
  assert player_life.shield(life:) == 0 && player_life.health(life:) == 735
    as "Armor 250: 12 mitigated to 3, the shield takes 2 and is gone, the health 1"
  assert blows_taken(effects)
    == [
      player_life.BlowTaken(
        striker: striker_31(),
        took: player_life.Landed(
          lowered: True,
          critical: False,
          shield_depleted: True,
        ),
      ),
    ]
    as "the shield went from 2 to 0 in this blow"
}

/// The Beast's strike with these `blows` on a player of this health and shield, on a defence
/// that stops nothing and, when `shield_takes_all`, lets the shield take every point it holds.
fn struck_by_blows(
  health health: Int,
  shield shield: Int,
  shield_takes_all shield_takes_all: Bool,
  blows blows: List(hit.Blow),
) -> player_life.Life {
  let defence = case shield_takes_all {
    True -> hit.Defence(..hit.unprotected, shield_mitigation_max: 1.0)
    False -> hit.unprotected
  }
  let #(life, _) =
    player_life_support.struck(
      life: player_life.new(
        health:,
        shield:,
        regeneration: player_life_support.regeneration,
      ),
      defence:,
      offence: hit.Offence(
        ..strike_record_support.offence,
        blows:,
        crit_severity: 1.0,
      ),
      cast_id: 1,
    )
  life
}

/// A blow of magic damage of the client's effect `effect_id` that waits for the struck unit's
/// vitals: the creature (level 10, Magic 50) makes its partial and the player's life finishes
/// it.
fn target_vital_blow(effect_id effect_id: Int) -> hit.Blow {
  let row: spell4_effects.Spell4Effects =
    spell_tables.effect_row_in(tables: fixture_tables.shared(), id: effect_id)
  let assert Ok(formula) = damage.formula_of(effect: row)
    as "the row's dataBits00 is a finite float"
  hit.Blow(
    spell4_effects_id: effect_id,
    damage_type: 3,
    damage: hit.ByTarget(damage.creature_partial(
      formula:,
      creature: damage.Creature(
        level: 10,
        attributes: damage.Attributes(
          strength: 0.0,
          dexterity: 0.0,
          technology: 0.0,
          magic: 50.0,
          wisdom: 0.0,
          stamina: 0.0,
        ),
        assault_power: 0.0,
        support_power: 0.0,
      ),
      scaling: damage.CreatureScaling(
        per_level: 70.0,
        base: 100.0,
        overflow: 1.0,
        divisor: 1.0,
      ),
      multiplier: 1.0,
    )),
    delay_ms: 0,
    threat_multiplier: 1.0,
  )
}

pub fn a_creatures_target_vital_blow_is_finished_with_the_players_maximum_health_at_the_hit_test() -> Nil {
  use <- owned_test.run(60_000)
  [#(1000, 600), #(500, 300), #(2000, 1200)]
  |> list.each(fn(row) {
    let #(max_health, left) = row
    let life =
      struck_by_blows(
        health: max_health,
        shield: 0,
        shield_takes_all: False,
        blows: [target_vital_blow(effect_id: 91_684)],
      )
    let reason =
      "type 7 x 0.4 of the player's maximum health "
      <> int.to_string(max_health)
      <> " is lost, so the health is "
      <> int.to_string(left)
    assert player_life.health(life:) == left as reason
  })
  let on_a_full_shield =
    struck_by_blows(health: 1000, shield: 300, shield_takes_all: True, blows: [
      target_vital_blow(effect_id: 174_006),
    ])
  assert #(
      player_life.health(life: on_a_full_shield),
      player_life.shield(life: on_a_full_shield),
    )
    == #(1000, 230)
    as "Magic 50 x 0.2 is 10 and type 15 x 0.2 of the shield 300 is 60: the shield takes the 70"
  let on_a_spent_shield =
    struck_by_blows(health: 1000, shield: 300, shield_takes_all: True, blows: [
      hit.Blow(
        spell4_effects_id: 62_159,
        damage_type: 3,
        damage: hit.Worked(300),
        delay_ms: 0,
        threat_multiplier: 1.0,
      ),
      target_vital_blow(effect_id: 174_006),
    ])
  assert #(
      player_life.health(life: on_a_spent_shield),
      player_life.shield(life: on_a_spent_shield),
    )
    == #(990, 0)
    as "the first blow takes the shield to 0, so the second reads shield 0 (not the maximum 300): its 10 of Magic falls on the health"
}

pub fn a_blow_on_a_shield_already_at_0_tells_no_shield_depleted_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, effects) =
    blow_by_31(
      life: player_life.new(
        health: 736,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      offence: plain_offence(),
      rolls: player_life_support.rolls,
    )
  let assert [
    player_life.BlowTaken(
      took: player_life.Landed(shield_depleted: depleted, ..),
      ..,
    ),
  ] = blows_taken(effects)
  assert depleted == False
    as "a shield that was at 0 did not go to 0 in this blow"
}

pub fn a_deflected_blow_tells_blow_taken_deflected_and_no_news_test() -> Nil {
  use <- owned_test.run(60_000)
  let life =
    player_life.new(
      health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
    )
  let #(after, effects) =
    blow_by_31(
      life:,
      defence: hit.Defence(..defence_of(1), deflect_chance: 1.0),
      offence: critical_offence(),
      rolls: hit.Rolls(..strike_record_support.rolls, deflect: 0.0, glance: 0.0),
    )
  assert after == life as "a deflected blow changes nothing"
  let assert [
    player_life.BlowTaken(striker:, took: player_life.Deflected),
    Answer(..),
  ] = effects
    as "the blow taken, then the answer, and no news to the client or the viewers"
  assert striker == striker_31()
}

pub fn a_lethal_blow_tells_blow_taken_before_the_answer_and_the_death_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, effects) =
    blow_by_31(
      life: player_life.new(
        health: 1,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      offence: plain_offence(),
      rolls: player_life_support.rolls,
    )
  let before_answer =
    list.take_while(effects, fn(effect) { mark_of(effect) != MarkAnswer })
  let from_answer = list.drop(effects, list.length(before_answer))
  assert list.length(blows_taken(before_answer)) == 1
    as "the blow taken comes before the answer"
  assert blows_taken(from_answer) == []
    as "and is told once, not again with the death"
  assert list.contains(from_answer, EndCasts)
    as "the death's effects come after the answer"
}

pub fn a_dead_player_tells_no_blow_taken_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(life, _) = a_dead_warrior()
  let #(_, effects) =
    blow_by_31(
      life:,
      defence: defence_of(1),
      offence: plain_offence(),
      rolls: player_life_support.rolls,
    )
  assert blows_taken(effects) == []
    as "a dead player answers Refused(Dead) and takes no blow"
  assert list.length(effects) == 1
    as "only the Refused(Dead) answer, which the strike's refusal test pins"
}

/// Thunderfoot's 36283 ("Spell4Effects" row of type 26) starts 36437, "Seismic Tremor", and
/// its strikes carry the child's own spell: the answer names it, which is what a run's
/// "Jump... Jump Around" watches.
pub fn a_follow_up_casts_strike_names_its_own_spell_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    boss_fight_support.fought([
      boss_fight_support.kit_special(24_475, 36_283, 0),
    ])
    |> boss_fight_support.run(until_ms: 30_000)
  let strikes = list.map(boss_fight_support.tells(fight), fn(told) { told.1 })
  // Spell4Effects 75900 is 36437's own damage row, so the strike with that blow is the
  // child's; 36283 also strikes, with its own 75203.
  let assert Ok(strike) =
    list.find(strikes, fn(tell) {
      list.any(tell.offence.blows, fn(blow) { blow.spell4_effects_id == 75_900 })
    })
    as "the child's damage row strikes the player"
  let #(_, effects) =
    player_life.struck(
      life: player_life.new(
        health: 736,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
      defence: defence_of(1),
      strike:,
      states: [],
      rolls: player_life_support.rolls,
      place: test_place(),
    )
  let assert Ok(named) =
    list.find_map(effects, fn(effect) {
      case effect {
        player_life.Answer(spell4_id:, ..) -> Ok(spell4_id)
        _ -> Error(Nil)
      }
    })
    as "the strike is answered"
  assert named == Spell4Id(36_437)
}
