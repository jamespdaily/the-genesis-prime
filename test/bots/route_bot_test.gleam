//// The route bot's rule and legs: which row of the rule each state meets, that a route with
//// no progress always moves on or stops, and each leg against the client's own rows.

import bots/fight_plan
import bots/route_bot.{
  type Facts, type Leg, type Limits, Dominion, Exile, Exit, Facts, FareShort,
  Hunt, HuntOver, KillBound, Leave, Leg, LegDone, LevelShort, Limits,
  MinuteBound, NoPrey, Quest, QuestBound, Reached, Stop, Travel,
}
import bots/route_bot/bot_state
import bots/route_bot/hearing
import bots/tutorial_bot_test
import genesis_prime/data/message/unit_create_creature
import genesis_prime/data/message/unit_create_harvest
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{
  Creature2Id, PrerequisiteId, TaxiNodeId, WorldLocation2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/prerequisite as prerequisite_table
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/world_location2
import genesis_prime/shared/creature/creature_spawn
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/player/taxi_access
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_fields
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import qcheck
import shared/creature/spawn_support
import support/client_tables
import support/fixture_tables
import support/message_support
import support/place_support
import support/tutorial_bot_support
import support/zone_exit_support
import tools/owned_test
import unitest

/// The route's leg of the side at this entry level.
fn leg_at(side: route_bot.Side, level: Int) -> Leg {
  let assert Ok(leg) =
    list.find(route_bot.legs(side:), fn(leg) { leg.level == level })
    as { "the route has a leg at level " <> int.to_string(level) }
  leg
}

/// A state with a quest to play, level 8 in the leg entered at level 6, no fare held.
fn facts() -> Facts {
  let leg = leg_at(Exile, 6)
  Facts(
    level: 8,
    credits: 0,
    has_quest: True,
    has_prey: True,
    kills_in_leg: 0,
    kills_at_level: 0,
    hunt_over: None,
    quests_ended: 0,
    elapsed_ms: 0,
    leg:,
    onward: route_bot.onward(leg:),
    open_exit: None,
  )
}

fn idle(facts: Facts) -> Facts {
  Facts(..facts, has_quest: False, has_prey: False)
}

fn limits() -> Limits {
  Limits(quests: None, minutes: 30, one_leg: False, grant_fare: False)
}

fn start_facts() -> Facts {
  let assert [leg, ..] = route_bot.start_legs(side: Exile)
    as "the side has a start leg"
  Facts(..facts(), level: 4, leg:, onward: route_bot.onward(leg:))
}

/// A plant is a harvest node's 0x262 (`opcode.0x262.harvest`), with a creature's tail: the
/// bot hunts it by its Creature2 id, health and faction, as it hunts a creature.
pub fn the_route_bot_learns_a_harvest_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(beast) =
    unit_create_creature.decode(
      tutorial_bot_support.created_beast(unit_id: 9).body,
    )
    as "the created Beast's 0x262 decodes"
  let node =
    message_support.encoded_frame(
      unit_create_harvest.message_id,
      unit_create_harvest.encode(unit_create_harvest.UnitCreateHarvest(
        unit_id: 9,
        creature_id: 38_681,
        tail: beast.tail,
      )),
    )
  let units = hearing.hear(units: bot_state.no_units(), frames: [node])
  assert dict.get(units.creatures, 9) == Ok(38_681)
  assert dict.get(units.factions, 9) == Ok(beast.tail.faction_id)
  let assert Ok(health) =
    unit_fields.stat(tail: beast.tail, stat_id: unit_fields.health_stat)
    as "the create holds a health"
  assert hearing.health_after(dict.new(), frames: [node])
    == dict.from_list([#(9, health)])
}

/// The server keeps a tool on a unit until the unit leaves the player's picture
/// (`tick.unit_forgotten`), and a respawn is a 0x355 then a 0x262 (`creature_life.gleam`).
pub fn a_unit_keeps_its_tool_until_it_is_removed_test() -> Nil {
  use <- owned_test.run(5000)
  let unit = 0x2500
  let other = 0x2501
  let made =
    tutorial_bot_support.protector(unit_id: unit, health: 500, x: 4600.65)
  let units =
    hearing.hear(
      units: bot_state.no_units(),
      frames: list.append(
        made,
        tutorial_bot_support.protector(unit_id: other, health: 500, x: 4570.0),
      ),
    )
  let pair = #(unit, 43_164)
  let held = bot_state.Units(..units, holding_tool: set.from_list([pair]))
  let cases = [
    #(
      "healed to full",
      [tutorial_bot_support.health_told(unit_id: unit, health: 1000)],
      True,
    ),
    #(
      "out of its fight",
      [tutorial_bot_test.combat(unit_id: unit, in_combat: 0)],
      True,
    ),
    #("dead", [tutorial_bot_support.death(unit_id: unit, dead: 1)], True),
    #("removed", [tutorial_bot_support.destroyed(unit_id: unit)], False),
    #(
      "removed and created again in one read",
      [tutorial_bot_support.destroyed(unit_id: unit), ..made],
      False,
    ),
    #(
      "another unit removed",
      [tutorial_bot_support.destroyed(unit_id: other)],
      True,
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, frames, keeps) = row
    let after = hearing.hear(units: held, frames:)
    assert set.contains(after.holding_tool, pair) == keeps as name
  })
}

pub fn each_route_state_gives_the_output_of_its_first_matching_row_test() -> Nil {
  use <- owned_test.run(5000)
  let galeras = leg_at(Exile, 14)
  let algoroc = leg_at(Exile, 6)
  let start = start_facts()
  let last = leg_at(Exile, 46)
  let farside = leg_at(Exile, 28)
  let cases = [
    #("level 50", Facts(..facts(), level: 50), limits(), Stop(Reached)),
    #(
      "the quest bound",
      Facts(..facts(), quests_ended: 3),
      Limits(..limits(), quests: Some(3)),
      Stop(QuestBound(3)),
    ),
    #(
      "under the quest bound",
      Facts(..facts(), quests_ended: 2),
      Limits(..limits(), quests: Some(3)),
      Quest,
    ),
    #(
      "the minute bound",
      Facts(..facts(), elapsed_ms: 30 * 60_000),
      limits(),
      Stop(MinuteBound(30)),
    ),
    #(
      "one leg, at the next one's level",
      Facts(..facts(), level: 14),
      Limits(..limits(), one_leg: True),
      Stop(LegDone(14)),
    ),
    #(
      "the next level and no fare to pay",
      Facts(..facts(), level: 14),
      limits(),
      Travel(to: galeras, grant: 0),
    ),
    #(
      "the next level and the fare held",
      Facts(..facts(), level: 28, leg: leg_at(Exile, 22), credits: 46_860)
        |> fn(state) { Facts(..state, onward: Some(farside)) },
      limits(),
      Travel(to: farside, grant: 0),
    ),
    #("a quest to play", facts(), limits(), Quest),
    #("prey", Facts(..facts(), has_quest: False), limits(), Hunt),
    #(
      "short of the fare with a quest left",
      Facts(..start, level: 6),
      limits(),
      Quest,
    ),
    #(
      "short of the fare with prey left",
      Facts(..start, level: 6, has_quest: False),
      limits(),
      Hunt,
    ),
    #(
      "short of the fare with no prey",
      idle(Facts(..start, level: 6, credits: 100, kills_in_leg: 12)),
      limits(),
      Stop(FareShort(fare: 7810, credits: 100, kills: 12)),
    ),
    #(
      "short of the fare with the fare granted",
      idle(Facts(..start, level: 6, credits: 100)),
      Limits(..limits(), grant_fare: True),
      Travel(to: algoroc, grant: 7710),
    ),
    #(
      "a start zone's kill bound spent",
      Facts(..start, has_quest: False, kills_in_leg: 205),
      limits(),
      Stop(LevelShort(KillBound(bound: 200, kills: 205))),
    ),
    #(
      "a start zone's kill bound not yet spent",
      Facts(..start, has_quest: False, kills_in_leg: 199, kills_at_level: 150),
      limits(),
      Hunt,
    ),
    #(
      "a level's kill bound spent",
      Facts(..facts(), has_quest: False, kills_at_level: 503),
      limits(),
      Stop(LevelShort(KillBound(bound: 500, kills: 503))),
    ),
    #(
      "a level's kill bound not yet spent",
      Facts(..facts(), has_quest: False, kills_in_leg: 650, kills_at_level: 499),
      limits(),
      Hunt,
    ),
    #(
      "a hunt ended by deaths",
      Facts(
        ..facts(),
        has_quest: False,
        hunt_over: Some(bot_state.DiedTooOften),
      ),
      limits(),
      Stop(LevelShort(HuntOver(bot_state.DiedTooOften))),
    ),
    #(
      "the last leg with nothing left",
      idle(Facts(..facts(), level: 47, leg: last, onward: None)),
      limits(),
      Stop(LevelShort(NoPrey)),
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, state, bounds, wanted) = row
    let got = route_bot.next(facts: state, limits: bounds)
    assert got == wanted as { name <> ": " <> string.inspect(got) }
  })
}

/// Creature2 34600, "Target Dummy - Celestion T2 - JGP", with the 100,000,248 health its
/// retail page gives, and 29903, the Firestorm Scout, scenery with flags bit 0 and uiFlags bits
/// 0x100 and 0x4000 (`0x14055b0e0`).
fn nobody_can_kill() -> List(creature_spawn.Spawn) {
  [standing(1, 34_600, 100_000_248), standing(2, 29_903, 922)]
}

/// A spawn of the creature at level 5 in faction 170, which an Exile may attack.
fn standing(
  number: Int,
  creature_id: Int,
  max_health: Int,
) -> creature_spawn.Spawn {
  creature_spawn.Spawn(
    ..spawn_support.battle_beast(number:, x: 0.0),
    creature_id: Creature2Id(creature_id),
    level: 5,
    health: max_health,
    max_health:,
    faction_id: 170,
    base_faction_id: 170,
  )
}

fn prey_of(spawns: List(creature_spawn.Spawn)) -> List(Int) {
  route_bot.prey(
    spawns: spawn.world_spawns(spawns:, objects: []),
    tables: fixture_tables.shared(),
    faction_id: faction_level.exile_faction,
    level: 5,
    damage_a_second: fight_plan.damage_a_second_guess,
  )
}

pub fn a_creature_nobody_can_kill_is_never_hunted_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 12526 is a Solo creature (Creature2Difficulty 5).
  assert prey_of([standing(3, 12_526, 1139), ..nobody_can_kill()]) == [12_526]
}

pub fn a_hunt_with_only_such_creatures_finds_no_prey_test() -> Nil {
  use <- owned_test.run(60_000)
  let prey = prey_of(nobody_can_kill())
  assert prey == []
  assert route_bot.next(
      facts: Facts(..facts(), has_quest: False, has_prey: prey != []),
      limits: limits(),
    )
    == Stop(LevelShort(NoPrey))
}

/// Any state of a route that gains no level and no credit.
fn any_state() -> qcheck.Generator(#(Facts, Limits, Int)) {
  let legs =
    list.flatten([
      route_bot.start_legs(side: Exile),
      route_bot.legs(side: Exile),
      route_bot.legs(side: Dominion),
    ])
  let assert [first, ..rest] = legs as "there are legs"
  qcheck.map3(
    qcheck.tuple3(
      qcheck.from_generators(
        qcheck.return(first),
        list.map(rest, qcheck.return),
      ),
      qcheck.bounded_int(1, 49),
      qcheck.bounded_int(0, 60_000),
    ),
    qcheck.tuple3(qcheck.bool(), qcheck.bool(), qcheck.bool()),
    qcheck.bounded_int(0, 40),
    fn(place, switches, quests) {
      let #(leg, level, credits) = place
      let #(has_prey, one_leg, grant_fare) = switches
      #(
        Facts(
          ..facts(),
          level:,
          credits:,
          has_quest: quests > 0,
          has_prey:,
          leg:,
          onward: route_bot.onward(leg:),
        ),
        Limits(..limits(), one_leg:, grant_fare:),
        quests,
      )
    },
  )
}

/// Whether the route leaves its state (a move to another zone, or a stop) within `steps`
/// steps, where a quest step uses up one of `quests` actions and a hunt step one kill.
fn ends(state: Facts, bounds: Limits, quests: Int, steps: Int) -> Bool {
  case route_bot.next(facts: state, limits: bounds) {
    Travel(..) | Leave(..) | Stop(..) -> True
    _ if steps == 0 -> False
    Quest ->
      ends(Facts(..state, has_quest: quests > 1), bounds, quests - 1, steps - 1)
    Hunt ->
      ends(
        Facts(
          ..state,
          kills_in_leg: state.kills_in_leg + 1,
          kills_at_level: state.kills_at_level + 1,
        ),
        bounds,
        quests,
        steps - 1,
      )
  }
}

/// Level 49 takes 2,498,080 experience (`minXpForLevel` of XpPerLevel 49 and 50): 311 kills
/// at a guess of about 8,000 for each.
pub fn a_hunt_may_make_the_kills_that_level_49_takes_test() -> Nil {
  use <- owned_test.run(5000)
  let leg = leg_at(Exile, 46)
  let hunting =
    Facts(
      ..facts(),
      level: 49,
      has_quest: False,
      leg:,
      onward: route_bot.onward(leg:),
    )
  assert route_bot.next(
      facts: Facts(..hunting, kills_at_level: 311),
      limits: limits(),
    )
    == Hunt
}

pub fn steps_with_no_progress_from_any_state_end_in_travel_or_a_stop_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    any_state(),
    fn(generated) {
      let #(state, bounds, quests) = generated
      assert ends(state, bounds, quests, quests + 501)
        as { "the route goes on for ever from " <> string.inspect(state) }
      Nil
    },
  )
}

/// The faction the client's node checks read for a side.
fn faction_of(side: route_bot.Side) -> player_faction.PlayerFaction {
  case side {
    Exile -> player_faction.Exile
    Dominion -> player_faction.Dominion
  }
}

/// A world that holds no leg's node, so the fare is the one from another world.
const no_legs_world = 3460

fn rider(level level: Int) -> prerequisite.Player {
  prerequisite.Player(
    open_sets: [],
    race_id: 1,
    class_id: 1,
    level:,
    true_level: level,
    path: 0,
    gender: 0,
    world_id: no_legs_world,
    zones: [],
    planes: prerequisite.starting_planes,
    zone_flags: [],
  )
}

/// A leg's node is in its world and zone, open to its side, recommends its entry
/// level, and costs the leg's fare from another world.
/// The Ellevar and Celestion legs are entered below the level that would open them, so the
/// open test is made at the leg's level.
pub fn each_legs_zone_world_node_and_entry_level_agree_with_the_tables_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  list.each([Exile, Dominion], fn(side) {
    let legs = list.append(route_bot.legs(side:), route_bot.lone_legs(side:))
    assert list.length(route_bot.legs(side:)) == 7
    assert list.length(route_bot.lone_legs(side:)) >= 2
    list.each(legs, fn(leg) {
      let name = leg.name <> " (" <> int.to_string(leg.zone) <> ")"
      assert leg.side == side as name
      case leg.node {
        None -> Nil
        Some(node_id) -> {
          let assert Ok(node) = taxi_node.get(tables:, id: TaxiNodeId(node_id))
            as { name <> " has its TaxiNode row" }
          let assert Ok(location) =
            world_location2.get(
              tables:,
              id: WorldLocation2Id(node.world_location2_id),
            )
            as { name <> " has its node's place" }
          assert node.recommended_min_level == leg.level as name
          assert location.world_id == leg.world as name
          assert list.contains(
            top_zone.zones_under(tables:, world_zone_id: leg.zone),
            location.world_zone_id,
          )
            as name
          assert taxi_access.transport_open(
            node:,
            faction: faction_of(side),
            level: leg.level,
          )
            as name
          case leg.fare {
            // No ride: the leg is in the world of the one before it, or is played alone.
            0 -> Nil
            fare -> {
              assert result.map(
                  rapid_transport.decide(
                    tables:,
                    node_id:,
                    place: place_support.at(
                      world_id: no_legs_world,
                      world_zone_id: 1,
                      x: 0.0,
                      y: 0.0,
                      z: 0.0,
                    ),
                    faction: faction_of(side),
                    player: rider(level: leg.level),
                    in_combat: False,
                  ),
                  fn(ride) { ride.fare },
                )
                == Ok(fare)
                as name
            }
          }
        }
      }
    })
  })
}

/// Northern Wilds' exit: Creature2 27196, opened by achievement 1296 (Prerequisite 12979),
/// landing in Algoroc.
pub fn a_start_leg_leaves_by_its_exit_once_it_is_open_and_no_quest_is_left_test() -> Nil {
  use <- owned_test.run(5000)
  let algoroc = leg_at(Exile, 6)
  let exit = Exit(creature: 27_196, achievement: 1296, lands_in: algoroc)
  let start = start_facts()
  let shut = Facts(..start, leg: Leg(..start.leg, exit: Some(exit)))
  let open = Facts(..shut, open_exit: Some(exit))
  let held = fn(state) { Facts(..state, level: 6, credits: 7810) }
  let no_quest = fn(state) { Facts(..state, has_quest: False) }
  let cases = [
    #("open with a quest left", held(open), limits(), Quest),
    #("open with no quest", no_quest(held(open)), limits(), Leave(by: exit)),
    #("open below the next level", no_quest(open), limits(), Leave(by: exit)),
    #("shut, the fare held, with a quest", held(shut), limits(), Quest),
    #(
      "shut, the fare held, no quest",
      no_quest(held(shut)),
      limits(),
      Travel(to: algoroc, grant: 0),
    ),
    #("shut, the fare short", no_quest(Facts(..shut, level: 6)), limits(), Hunt),
    #(
      "one leg, at the next one's level",
      no_quest(held(open)),
      Limits(..limits(), one_leg: True),
      Stop(LegDone(6)),
    ),
    #(
      "a leg with no exit rides before its quests",
      Facts(..facts(), level: 14),
      limits(),
      Travel(to: leg_at(Exile, 14), grant: 0),
    ),
  ]
  list.each(cases, fn(row) {
    let #(name, state, bounds, wanted) = row
    let got = route_bot.next(facts: state, limits: bounds)
    assert got == wanted as { name <> ": " <> string.inspect(got) }
  })
}

/// The achievement the client's click gate of the creature asks: the first condition (type 7)
/// of the Prerequisite in its `prerequisiteIdAnimState`.
fn asked_achievement(
  tables: table_store.Tables,
  creature_id: Int,
) -> Result(Int, Nil) {
  let assert Ok(creature) = creature2.get(tables:, id: Creature2Id(creature_id))
    as "the exit's Creature2 row is in the tables"
  use gate <- result.try(prerequisite_table.get(
    tables:,
    id: PrerequisiteId(creature.prerequisite_id_anim_state),
  ))
  case gate.prerequisite_type_id0 {
    7 -> Ok(gate.object_id0)
    _ -> Error(Nil)
  }
}

/// Each start leg's exit is the object the stored `content.zone_exit` rows name
/// (`0177_zone_exits.sql`), its achievement is the one the object's activate spell asks
/// (its click gate's Prerequisite), and the row's landing (WorldLocation2) is in the world and zone of the leg
/// it lands in.
pub fn each_start_legs_exit_agrees_with_the_stored_exit_and_the_clients_gate_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let stored = zone_exit_support.migrated_rows()
  let cases = [
    #(Exile, 35, 27_196, 1296, 13),
    #(Exile, 1414, 32_269, 1724, 248),
    #(Dominion, 622, 39_962, 1730, 483),
    #(Dominion, 1304, 46_980, 1523, 37),
  ]
  list.each(cases, fn(row) {
    let #(side, zone, creature, achievement, lands_zone) = row
    let name = "the exit of zone " <> int.to_string(zone)
    let assert Ok(leg) =
      list.find(route_bot.start_legs(side:), fn(leg) { leg.zone == zone })
      as name
    let assert Ok(landing_leg) =
      list.append(route_bot.legs(side:), route_bot.lone_legs(side:))
      |> list.find(fn(leg) { leg.zone == lands_zone })
      as name
    assert leg.exit
      == Some(Exit(creature:, achievement:, lands_in: landing_leg))
      as name
    assert asked_achievement(tables, creature) == Ok(achievement) as name
    let assert Ok(exit) =
      list.find(stored, fn(exit) { exit.creature_id == creature })
      as name
    let assert Ok(location) =
      world_location2.get(
        tables:,
        id: WorldLocation2Id(exit.world_location2_id),
      )
      as name
    assert location.world_id == landing_leg.world as name
    assert list.contains(
      top_zone.zones_under(tables:, world_zone_id: landing_leg.zone),
      location.world_zone_id,
    )
      as name
  })
}
