//// The route bot's rule and legs: which row of the rule each state meets, that a route with
//// no progress always moves on or stops, and each leg against the client's own rows.

import bots/route_bot.{
  type Facts, type Leg, type Limits, Dominion, Exile, Facts, FareShort, Hunt,
  HuntOver, KillBound, LegDone, LevelShort, Limits, MinuteBound, NoPrey, Quest,
  QuestBound, Reached, Stop, Travel,
}
import bots/tutorial_bot
import genesis_prime/data/table/id.{TaxiNodeId, WorldLocation2Id}
import genesis_prime/data/table/taxi_node
import genesis_prime/data/table/world_location2
import genesis_prime/shared/player/taxi_access
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/unit/player_faction
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/string
import qcheck
import support/client_tables
import support/place_support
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
      Facts(..facts(), has_quest: False, kills_at_level: 103),
      limits(),
      Stop(LevelShort(KillBound(bound: 100, kills: 103))),
    ),
    #(
      "a level's kill bound not yet spent",
      Facts(..facts(), has_quest: False, kills_in_leg: 250, kills_at_level: 99),
      limits(),
      Hunt,
    ),
    #(
      "a hunt ended by deaths",
      Facts(
        ..facts(),
        has_quest: False,
        hunt_over: Some(tutorial_bot.DiedTooOften),
      ),
      limits(),
      Stop(LevelShort(HuntOver(tutorial_bot.DiedTooOften))),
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
    Travel(..) | Stop(..) -> True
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

pub fn steps_with_no_progress_from_any_state_end_in_travel_or_a_stop_test() -> Nil {
  use <- owned_test.run(60_000)
  qcheck.run(
    qcheck.default_config() |> qcheck.with_test_count(100),
    any_state(),
    fn(generated) {
      let #(state, bounds, quests) = generated
      assert ends(state, bounds, quests, quests + 201)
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
