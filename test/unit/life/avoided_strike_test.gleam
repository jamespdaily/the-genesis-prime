//// A creature's strike whose row asks for the struck player's own movement: the player judges it as
//// the strike lands. Expected values come from these places.
//// - Seismic Tremor (Spell4 36437) strikes with its damage row 75900, whose target apply
////   prerequisite 26484 nests 12848: type 86, the jump flag, is clear. Pulverize (36283) and
////   Thunder Pound (36341) of Thunderfoot (Creature2 24475) start it.
//// - The jump flag is bit 0x40 of the state flags word the player's client last sent, held from
////   the jump until the landing (`unit.state_flags.jump`), and bit 0x2 is a move asked for.
//// - Goal 942 of Skullcano's event (World 1263) is won when Thunderfoot falls with nobody hit by
////   Seismic Tremor (its text, 303563).

import genesis_prime/data/message/public_event_objective_status.{
  Active, Failed, Succeeded,
}
import genesis_prime/data/table/id.{
  Creature2Id, Faction2Id, Spell4Id, UnitRaceId,
}
import genesis_prime/data/world/public_event
import genesis_prime/data/world/target_group
import genesis_prime/map/message as map_message
import genesis_prime/map/public_event as events
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/boss_ability.{Row}
import genesis_prime/unit/exchange
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/life/player_life
import genesis_prime/unit/movement/movement
import genesis_prime/unit/out
import genesis_prime/unit/state as unit_state
import gleam/list
import gleam/set
import root/unit_take_support
import shared/creature/spawn_support
import support/boss_fight_support
import support/character_tables
import support/fixture_tables
import support/place_support
import support/planted_table.{Integer}
import support/public_event_support as news_of
import tools/owned_test
import unit/life/player_life_support

const thunderfoot = 24_475

const pulverize = 36_283

const thunder_pound = 36_341

const tremor = 36_437

/// The state flags word of a player in the air after a jump, a movement key held.
const jumping = 0x42

/// A player of this health whose client last sent this state flags word.
fn player(health health: Int, flags flags: Int) -> unit_state.State {
  with_flags(
    unit_state.State(
      ..unit_take_support.entered(),
      life: player_life.new(
        health:,
        shield: 0,
        regeneration: player_life_support.regeneration,
      ),
    ),
    flags,
  )
}

fn with_flags(state: unit_state.State, flags: Int) -> unit_state.State {
  let assert Ok(movement) =
    movement.moved(
      state: state.movement,
      moves: movement.Moves(client_clock: 0x1234, commands: [
        movement.StateFlags(flags:),
      ]),
    )
    as "the word is within the client's 18 bits"
  unit_state.State(..state, movement:)
}

/// The player after the strike, and its one answer.
fn struck(
  state: unit_state.State,
  tell: strike_tell.Tell,
) -> #(unit_state.State, strike_tell.Outcome) {
  let #(state, outs) =
    unit_take_support.take(
      state:,
      input: unit_input.Sent(
        address: state.address,
        sent: exchange.SentByFoe(fight: strike_tell.Attacks(tell:)),
      ),
    )
  let assert [outcome] =
    list.filter_map(outs, fn(one) {
      case one {
        out.TellMap(request: connection_exchange.AskGame(exchange.TellMap(told: map_message.TellCreature(
          payload: map_message.StrikeAnswered(answered:, ..),
          ..,
        )))) -> Ok(answered.outcome)
        _ -> Error(Nil)
      }
    })
    as "the strike is answered once"
  #(state, outcome)
}

/// The Spell4Effects rows whose blows landed.
fn landed(outcome: strike_tell.Outcome) -> List(Int) {
  case outcome {
    strike_tell.Landed(descriptions:, ..) ->
      list.map(descriptions, fn(one) { one.spell4_effects_id })
    _ -> []
  }
}

/// The first strike of `spell4_id` in a fight of Thunderfoot, who casts Pulverize alone.
fn first_strike(spell4_id: Int) -> strike_tell.Tell {
  let assert Ok(#(_, tell)) =
    boss_fight_support.fought([
      boss_fight_support.kit_special(thunderfoot, pulverize, 0),
    ])
    |> boss_fight_support.run(until_ms: 30_000)
    |> boss_fight_support.tells
    |> list.find(fn(told) { boss_fight_support.spell_of(told.1) == spell4_id })
    as "the boss strikes with it"
  tell
}

pub fn a_tremor_strikes_a_standing_player_and_not_a_jumping_one_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #("standing", 0, tremor, [75_900]),
      #("walking", 0x2, tremor, [75_900]),
      #("jumping on the spot", 0x40, tremor, []),
      #("jumping ahead", jumping, tremor, []),
      #(
        "jumping at Pulverize itself, whose row has no gate",
        jumping,
        pulverize,
        [
          75_203,
        ],
      ),
    ],
    fn(row) {
      let #(reason, flags, spell4_id, rows) = row
      let before = player(health: 1_000_000, flags:)
      let #(after, outcome) = struck(before, first_strike(spell4_id))
      assert #(reason, landed(outcome)) == #(reason, rows)
      let unhurt =
        player_life.health(life: after.life)
        == player_life.health(life: before.life)
      assert #(reason, unhurt) == #(reason, rows == [])
      let no_deflect = case outcome {
        strike_tell.Landed(controls: [], ..) -> True
        _ -> False
      }
      assert no_deflect as reason
    },
  )
}

/// The tremor's 0x7f4 lists the units it struck, and a unit that no row struck is none.
pub fn a_player_who_avoids_a_tremor_is_not_listed_in_its_go_test() -> Nil {
  use <- owned_test.run(60_000)
  // The support answers each strike as one that landed nothing.
  let fight =
    boss_fight_support.fought([
      boss_fight_support.kit_special(thunderfoot, pulverize, 0),
    ])
    |> boss_fight_support.run(until_ms: 30_000)
  let cast = boss_fight_support.one_cast(fight, tremor)
  let gos = boss_fight_support.went(fight, cast.cast_id)
  assert gos != [] as "the tremor goes"
  assert list.flat_map(gos, fn(go) { { go.1 }.targets }) == []
}

/// Spell4 5649's damage row for a creature of difficulty 7 or more, 184777, with the jump gate
/// planted: no stored auto-attack is known to hold one, and the rule is every creature's.
pub fn an_auto_attack_carries_the_gate_of_its_row_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 184_777,
    with: [#("prerequisiteIdTargetApply", Integer(12_848))],
  )
  let fight =
    boss_fight_support.fought_by(
      spawn: spawn_support.boss_started(
        tables: character_tables.content_over(tables),
        rows: [boss_fight_support.kit_auto(thunderfoot, 5649, 0)],
      ),
    )
    |> boss_fight_support.run(until_ms: 5000)
  let assert [#(_, tell), ..] = boss_fight_support.tells(fight)
    as "the boss strikes"
  let outcome = fn(flags) { struck(player(1_000_000, flags), tell).1 }
  assert landed(outcome(0)) == [184_777]
  assert landed(outcome(jumping)) == []
}

/// How goal 942 ends in 70 s of Thunderfoot's fight, whose stored kit first casts Thunder Pound
/// after 8 s and Pulverize after 17 s, for a player in a jump at each tremor but those of
/// `missed`, counted from 1.
fn goal_after(
  missed: List(Int),
) -> List(public_event_objective_status.PublicEventObjectiveStatus) {
  let special = fn(spell4_id, first_ms, every_ms, order_index) {
    Row(
      creature_id: thunderfoot,
      spell4_id:,
      slot: boss_ability.Special(
        first_ms:,
        every_ms:,
        health_above: 0,
        health_at_most: 100,
      ),
      order_index:,
    )
  }
  let strikes =
    boss_fight_support.fought([
      boss_fight_support.kit_auto(thunderfoot, 5649, 0),
      special(pulverize, 17_000, 30_000, 0),
      special(thunder_pound, 8000, 17_000, 1),
    ])
    |> boss_fight_support.run(until_ms: 70_000)
    |> boss_fight_support.tells
  let #(#(_, tremors), hits) =
    list.map_fold(strikes, #(player(1_000_000_000, 0), 0), fn(before, told) {
      let #(state, tremors) = before
      let #(at_ms, tell) = told
      let spell4_id = boss_fight_support.spell_of(tell)
      let tremors = case spell4_id == tremor {
        True -> tremors + 1
        False -> tremors
      }
      let flags = case spell4_id == tremor && !list.contains(missed, tremors) {
        True -> jumping
        False -> 0
      }
      let #(state, outcome) = struck(with_flags(state, flags), tell)
      #(#(state, tremors), #(at_ms, spell4_id, landed(outcome) != []))
    })
  assert tremors >= 3 as "the fight holds several tremors"
  assert list.any(hits, fn(hit) { hit.1 != tremor && hit.2 })
    as "the boss's other blows land"
  let boss = fn(creature_id) {
    target_group.Unit(
      creature_id: Creature2Id(creature_id),
      faction_id: Faction2Id(978),
      unit_race_id: UnitRaceId(0),
      set_id: 0,
    )
  }
  let tables = fixture_tables.shared()
  let place =
    place_support.at(world_id: 1263, world_zone_id: 1, x: 0.0, y: 0.0, z: 0.0)
  let inputs =
    list.flatten([
      [#(0, news_of.loaded(1, place))],
      list.filter_map(hits, fn(hit) {
        case hit.2 {
          True -> Ok(#(hit.0, events.Hit(Spell4Id(hit.1), 0)))
          False -> Error(Nil)
        }
      }),
      [#(70_000, events.Dead([boss(thunderfoot)]))],
    ])
  let #(_, told) =
    list.fold(
      inputs,
      #(
        events.new(
          tables:,
          events: public_event.of_world(tables:, world_id: 1263),
          records: [],
          stored: news_of.stored(list.map([24_475, 24_486, 24_489], boss)),
          found: set.new(),
        ),
        [],
      ),
      fn(taken, input) {
        let #(state, news) = news_of.run(taken.0, [input])
        #(state, list.append(taken.1, news))
      },
    )
  news_of.told_of(told, number: 1, id: 942)
  |> list.map(fn(one) { one.status })
}

pub fn a_jump_at_each_tremor_wins_the_goal_and_one_missed_jump_loses_it_test() -> Nil {
  use <- owned_test.run(60_000)
  assert goal_after([]) == [Active, Succeeded]
  assert goal_after([2]) == [Active, Failed]
}
