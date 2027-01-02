//// The fights the route bot picks and where it goes for them, run by the bot over a scripted
//// peer. Expected values come from these places.
//// - The bot stands at the player's vector, (4605.65, 494.996), a level 3 Medic whose strike
////   is made from 10.5 metres; a unit notices a player within 10 (migration 0010).
//// - Quest2 6156 asks for creatures of TargetGroup 6128, Creature2 27376 among them, in the
////   circle of WorldLocation2 21150: 1000 metres round (5577, -11529). Quest2 6444 asks for
////   one Creature2 28743.
//// - Factions 1121 (the beasts of Farside) and 170 (the Dominion guards) are hostile to an
////   Exile, 466 (the trader 27647) is not.
//// - Before it has dealt 100,000 damage the bot counts one taken for two dealt, and pays at
////   most 70 % of its health.
//// - The server's leash is 55 metres (`leash_range`).

import bots/aside_kind
import bots/route_bot/bot_state
import bots/route_bot/stops
import bots/socket_read
import bots/tutorial_bot
import bots/tutorial_bot_test.{type PeerRun, Watching}
import genesis_prime/data/message/choose_resurrection
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import support/fixture_tables
import support/game_wire_support
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const beasts = 1121

const guards = 170

const traders = 466

/// A health the bot pays for, and one it does not: 40,000 at one taken for two dealt.
const weak = 100

const strong = 80_000

const prey = 11_070

/// A hostile creature that is no prey of a hunt.
const neighbour = 27_376

/// The strikes the scripted server's pongs allow.
const presses_ponged = 60

type Point =
  #(Float, Float, Float)

fn on_the_line(x: Float) -> Point {
  #(x, tutorial_bot_support.line_y, tutorial_bot_support.line_z)
}

fn metres(from: Point, to: Point) -> Float {
  let x = from.0 -. to.0
  let z = from.2 -. to.2
  let assert Ok(root) = float.square_root(x *. x +. z *. z)
    as "a sum of squares is not negative"
  root
}

fn unit(
  unit_id: Int,
  creature_id: Int,
  faction_id: Int,
  health: Int,
  x: Float,
) -> List(Frame) {
  tutorial_bot_support.standing_of(
    unit_id:,
    creature_id:,
    faction_id:,
    health:,
    x:,
    z: tutorial_bot_support.line_z,
  )
}

/// What a run over the scripted peer left, and what the bot told of it.
type Ran {
  Ran(run: PeerRun, stood: List(bot_state.Standing), told: List(bot_state.Told))
}

/// A route of a level 3 Medic in the Northern Wilds beside these units, with the spawns of
/// these creatures, their places and the turns `turn` takes; `answer` is the server's.
fn ran(
  units units: List(Frame),
  spawned spawned: List(Int),
  places places: List(#(Int, List(Point))),
  turn turn: fn(bot_state.Standing) -> bot_state.Turn,
  answer answer: fn(List(Frame)) -> List(Frame),
) -> Ran {
  ran_waiting(units:, spawned:, places:, turn:, answer:, passing: fn(_) { Nil })
}

/// `ran` that tells `passing` of each move of the run's clock.
fn ran_waiting(
  units units: List(Frame),
  spawned spawned: List(Int),
  places places: List(#(Int, List(Point))),
  turn turn: fn(bot_state.Standing) -> bot_state.Turn,
  answer answer: fn(List(Frame)) -> List(Frame),
  passing passing: fn(Int) -> Nil,
) -> Ran {
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  tutorial_bot_test.pongs(peer:, presses: presses_ponged)
  let told = process.new_subject()
  let #(run, stood) =
    tutorial_bot_test.route_run_at(
      level: 3,
      peer:,
      entry: tutorial_bot_test.ready_entry(units),
      sources: quest_plan_support.zone_sources_over(
        tables: fixture_tables.shared(),
        spawned: set.from_list(spawned),
      ),
      turn:,
      moved: fn(_, _) { None },
      watching: Watching(
        ..tutorial_bot_test.raw_socket(),
        places: dict.from_list(places),
        told: fn(one) { process.send(told, one) },
        passing:,
      ),
      answer:,
    )
  Ran(run:, stood:, told: tutorial_bot_support.recorded(in: told))
}

/// One hunt after another until this many kills, or until the hunt is over.
fn hunting(kills: Int) -> fn(bot_state.Standing) -> bot_state.Turn {
  fn(standing: bot_state.Standing) {
    case standing.hunt_over, standing.kills_in_leg < kills {
      None, True -> bot_state.HuntOne([prey])
      _, _ -> bot_state.EndRoute
    }
  }
}

fn silent(_sent: List(Frame)) -> List(Frame) {
  []
}

fn strikes(sent: List(Frame)) -> List(Frame) {
  game_wire_support.of_id(frames: sent, id: 0x009A)
}

/// Answers each strike with the death of the next of `units`.
fn killing(
  units units: List(Int),
  struck struck: Subject(Nil),
  with more: List(Frame),
) -> fn(List(Frame)) -> List(Frame) {
  fn(sent) {
    list.flat_map(strikes(sent), fn(frame) {
      let nth = tutorial_bot_support.count(of: struck)
      process.send(struck, Nil)
      case list.drop(units, nth) {
        [unit_id, ..] ->
          list.append(
            tutorial_bot_support.strike_leaving(frame:, unit_id:, health: 0),
            case nth {
              0 -> more
              _ -> []
            },
          )
        [] -> []
      }
    })
  }
}

fn finished(ran: Ran) -> Nil {
  let _played = played(ran)
  Nil
}

fn played(ran: Ran) -> tutorial_bot.Played {
  let assert tutorial_bot_test.Played(played) = ran.run.ended
    as string.inspect(ran.run.ended)
  played
}

fn moves(ran: Ran) -> List(Point) {
  tutorial_bot_test.moves_in(sent: ran.run.sent)
}

fn first_move(ran: Ran) -> Point {
  let assert [first, ..] = moves(ran) as "the bot moved"
  first
}

/// Where the bot stood at the strike of this number, from 0.
fn stand_at_strike(ran: Ran, nth: Int) -> Point {
  let before =
    list.fold_until(ran.run.sent, #([], 0), fn(held, frame) {
      let #(sent, seen) = held
      case frame.message_id == 0x009A {
        True if seen == nth -> list.Stop(#(sent, seen + 1))
        True -> list.Continue(#([frame, ..sent], seen + 1))
        False -> list.Continue(#([frame, ..sent], seen))
      }
    })
  assert before.1 == nth + 1 as "the bot struck that often"
  let assert Ok(stand) =
    list.last(tutorial_bot_test.moves_in(sent: list.reverse(before.0)))
    as "the bot moved before its strike"
  stand
}

/// Each time a unit was passed over, as (Creature2, level).
fn judged_dear(ran: Ran) -> List(#(Int, Int)) {
  list.filter_map(ran.told, fn(one) {
    case one {
      bot_state.PassedOver(creature_id:, level:) -> Ok(#(creature_id, level))
      _ -> Error(Nil)
    }
  })
}

fn passed(ran: Ran) -> List(#(Int, Int)) {
  list.unique(judged_dear(ran))
}

pub fn a_hunt_passes_over_prey_beside_its_killer_and_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  // The neighbour stands 1 metre behind the near prey, in every strike at it.
  let struck = process.new_subject()
  let ran =
    ran(
      units: list.flatten([
        unit(0x2400, prey, beasts, weak, 4600.65),
        unit(0x2500, neighbour, beasts, strong, 4599.65),
        unit(0x2401, prey, beasts, weak, 4540.0),
      ]),
      spawned: [],
      places: [],
      turn: hunting(1),
      answer: killing(units: [0x2401], struck:, with: []),
    )
  finished(ran)
  let off = metres(stand_at_strike(ran, 0), on_the_line(4540.0))
  assert off <. 11.0
    as { "struck from beside the far prey " <> string.inspect(off) }
  assert passed(ran) == [#(prey, 3)]
}

pub fn a_hunt_where_every_prey_is_too_dear_ends_with_that_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran =
    ran(
      units: unit(0x2400, prey, beasts, strong, 4600.65),
      spawned: [],
      places: [],
      turn: hunting(1),
      answer: silent,
    )
  finished(ran)
  assert strikes(ran.run.sent) == [] as "no press"
  let assert Ok(last) = list.last(ran.stood) as "the route took a turn"
  assert last.hunt_over
    == Some(
      bot_state.CouldNotFight(
        words: stops.describe(stop: stops.TooDear([prey])),
      ),
    )
}

pub fn a_quest_whose_prey_is_all_too_dear_is_set_aside_without_a_death_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran =
    ran(
      units: [
        quest_plan_support.told(quest: 6444, state: 1),
        ..unit(0x2400, 28_743, beasts, strong, 4600.65)
      ],
      spawned: [28_743],
      places: [],
      turn: tutorial_bot_test.quests_only,
      answer: silent,
    )
  let aside =
    list.filter(played(ran).aside, fn(aside) { aside.quest_id == 6444 })
  assert list.map(aside, fn(aside) { aside.kind }) == [aside_kind.TooDear]
    as string.inspect(aside)
  assert strikes(ran.run.sent) == [] as "no press, so no death"
}

pub fn prey_passed_over_is_judged_again_at_the_next_level_test() -> Nil {
  use <- owned_test.run(60_000)
  // The strong unit costs 40,000: too dear at level 3, and paid at level 4 out of 200,000.
  let struck = process.new_subject()
  let ran =
    ran(
      units: list.flatten([
        unit(0x2400, prey, beasts, strong, 4600.65),
        unit(0x2401, prey, beasts, weak, 4500.0),
      ]),
      spawned: [],
      places: [],
      turn: hunting(2),
      answer: killing(units: [0x2401, 0x2400], struck:, with: [
        quest_plan_support.level_told(
          unit: tutorial_bot_support.player,
          level: 4,
        ),
        tutorial_bot_support.max_health_told(health: 200_000),
      ]),
    )
  finished(ran)
  assert metres(stand_at_strike(ran, 0), on_the_line(4500.0)) <. 11.0
    as "the weak unit first"
  assert metres(stand_at_strike(ran, 1), on_the_line(4600.65)) <. 11.0
    as "the strong one at the next level"
  assert passed(ran) == [#(prey, 3)]
}

/// A place inside the circle of quest 6156, far from the bot, and one outside it, near.
const inside_the_circle = #(5000.0, -7.571, -11_000.0)

const outside_the_circle = #(4400.0, -7.571, 494.996)

pub fn stands_inside_the_goals_circle_are_tried_first_test() -> Nil {
  use <- owned_test.run(60_000)
  let ran =
    ran(
      units: [quest_plan_support.told(quest: 6156, state: 1)],
      spawned: [neighbour],
      places: [#(neighbour, [outside_the_circle, inside_the_circle])],
      turn: tutorial_bot_test.quests_only,
      answer: silent,
    )
  let off = metres(first_move(ran), inside_the_circle)
  assert off >. 24.9 && off <. 25.1
    as { "25 metres short of the place inside " <> string.inspect(off) }
}

pub fn a_goal_with_no_circle_tries_the_nearest_stand_first_test() -> Nil {
  use <- owned_test.run(60_000)
  // A hunt has no goal, so no circle.
  let near = on_the_line(4400.0)
  let ran =
    ran(
      units: [],
      spawned: [],
      places: [#(prey, [on_the_line(4000.0), near])],
      turn: hunting(1),
      answer: silent,
    )
  let off = metres(first_move(ran), near)
  assert off >. 24.9 && off <. 25.1
    as { "25 metres short of the near place " <> string.inspect(off) }
}

pub fn the_bot_stops_short_of_a_stand_and_looks_test() -> Nil {
  use <- owned_test.run(60_000)
  // Another creature's spawn stands at the side of the place nearest the bot. The unit of the
  // prey is shown once the bot has moved.
  let place = on_the_line(4400.0)
  let beside = on_the_line(4425.0)
  let shown = process.new_subject()
  let struck = process.new_subject()
  let kill = killing(units: [0x2400], struck:, with: [])
  let ran =
    ran(
      units: [],
      spawned: [],
      places: [#(prey, [place]), #(neighbour, [beside])],
      turn: hunting(1),
      answer: fn(sent) {
        let moved = tutorial_bot_test.moves_in(sent:)
        let first_look = case moved, tutorial_bot_support.count(of: shown) {
          [_, ..], 0 -> {
            process.send(shown, Nil)
            unit(0x2400, prey, beasts, weak, 4400.0)
          }
          _, _ -> []
        }
        list.append(first_look, kill(sent))
      },
    )
  finished(ran)
  let first = first_move(ran)
  let off = metres(first, place)
  assert off >. 24.9 && off <. 25.1 as { "short of it " <> string.inspect(off) }
  assert metres(first, beside) >. 10.0 as "on the side that is empty"
  assert metres(stand_at_strike(ran, 0), place) <. 11.0 as "then it fights"
}

pub fn a_trader_beside_a_guard_is_left_for_the_next_stand_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 10528, achieved, is turned in at Creature2 53532. The guard 29827 stands 7.65
  // metres from the near one.
  let guard = on_the_line(4593.0)
  let far = on_the_line(4405.0)
  let ran =
    ran(
      units: list.flatten([
        [quest_plan_support.told(quest: 10_528, state: 2)],
        unit(0x2400, 53_532, traders, 1000, 4600.65),
        unit(0x2600, 29_827, guards, 51_803_844, 4593.0),
        unit(0x2401, 53_532, traders, 1000, 4405.0),
      ]),
      spawned: [53_532],
      places: [],
      turn: tutorial_bot_test.quests_only,
      answer: silent,
    )
  let moved = moves(ran)
  assert list.all(moved, fn(at) { metres(at, guard) >. 10.0 })
    as string.inspect(moved)
  assert list.any(moved, fn(at) { metres(at, far) <. 1.5 })
    as string.inspect(#(moved, played(ran).aside))
}

pub fn an_attacker_beyond_the_leash_is_not_gone_back_to_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first kill's answer leaves a unit 400 metres away in a fight that struck the bot.
  let far = on_the_line(4200.0)
  let struck = process.new_subject()
  let ran =
    ran(
      units: list.flatten([
        unit(0x2400, prey, beasts, weak, 4600.65),
        unit(0x2401, prey, beasts, weak, 4590.0),
        unit(0x2600, neighbour, beasts, weak, 4200.0),
      ]),
      spawned: [],
      places: [],
      turn: hunting(2),
      answer: killing(units: [0x2400, 0x2401], struck:, with: [
        tutorial_bot_test.combat(unit_id: 0x2600, in_combat: 1),
        ..tutorial_bot_test.blow_from(
          caster: 0x2600,
          own: tutorial_bot_support.player,
        )
      ]),
    )
  finished(ran)
  let moved = moves(ran)
  assert list.length(strikes(ran.run.sent)) == 2 as "both prey"
  assert list.all(moved, fn(at) { metres(at, far) >. 55.0 })
    as string.inspect(moved)
}

pub fn a_woken_bot_leaves_the_place_it_died_at_test() -> Nil {
  use <- owned_test.run(60_000)
  let turns = process.new_subject()
  let ran =
    ran(
      units: unit(0x2400, prey, beasts, weak, 4600.65),
      spawned: [],
      places: [],
      turn: fn(_) {
        let nth = tutorial_bot_support.count(of: turns)
        process.send(turns, Nil)
        case nth {
          0 -> bot_state.HuntOne([prey])
          _ -> bot_state.EndRoute
        }
      },
      answer: fn(sent) {
        let chose =
          list.any(sent, fn(frame) {
            frame.message_id == choose_resurrection.message_id
          })
        case chose, strikes(sent) {
          True, _ ->
            tutorial_bot_test.coming_back(own: tutorial_bot_support.player)
          False, [] -> []
          False, struck ->
            list.flatten([
              tutorial_bot_test.the_killing_blow(
                own: tutorial_bot_support.player,
              ),
              tutorial_bot_test.dying(
                own: tutorial_bot_support.player,
                cooldown_ms: 0,
              ),
              list.map(
                tutorial_bot_support.killer_cast_ids(struck),
                tutorial_bot_test.refused_as_dead,
              ),
            ])
        }
      },
    )
  finished(ran)
  let died_at = stand_at_strike(ran, 0)
  let after =
    list.drop_while(ran.run.sent, fn(frame) {
      frame.message_id != choose_resurrection.message_id
    })
  let assert [woken, ..] = tutorial_bot_test.moves_in(sent: after)
    as "the bot moved once it woke"
  assert metres(woken, died_at) >. 99.0 as string.inspect(woken)
}

pub fn a_creature_that_never_fights_is_no_part_of_the_price_test() -> Nil {
  use <- owned_test.run(60_000)
  // 58265 is refused as a target (uiFlags 0x4000) and 29903 is drawn as a lying body
  // (0x100): neither notices a player. Both stand beside the prey.
  let struck = process.new_subject()
  let ran =
    ran(
      units: list.flatten([
        unit(0x2400, prey, beasts, weak, 4600.65),
        unit(0x2500, 58_265, beasts, strong, 4599.65),
        unit(0x2501, 29_903, beasts, strong, 4601.65),
      ]),
      spawned: [],
      places: [],
      turn: hunting(1),
      answer: killing(units: [0x2400], struck:, with: []),
    )
  finished(ran)
  assert list.length(strikes(ran.run.sent)) == 1 as "the prey is fought"
  assert passed(ran) == []
}

pub fn a_hunt_waits_a_respawn_when_only_dear_prey_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  // The weak unit is killed and comes back 60 s later. The strong one stands on.
  let struck = process.new_subject()
  let waited = process.new_subject()
  let back = process.new_subject()
  let weak_one = unit(0x2401, prey, beasts, weak, 4500.0)
  let kill = killing(units: [0x2401, 0x2401], struck:, with: [])
  let ran =
    ran_waiting(
      units: list.append(unit(0x2400, prey, beasts, strong, 4600.65), weak_one),
      spawned: [],
      places: [],
      turn: hunting(2),
      answer: fn(sent) {
        let returned = case
          tutorial_bot_support.count(of: waited),
          tutorial_bot_support.count(of: back)
        {
          1, 0 -> {
            process.send(back, Nil)
            [tutorial_bot_support.destroyed(unit_id: 0x2401), ..weak_one]
          }
          _, _ -> []
        }
        list.append(returned, kill(sent))
      },
      passing: fn(ms) {
        case ms == 60_000 {
          True -> process.send(waited, Nil)
          False -> Nil
        }
      },
    )
  finished(ran)
  assert list.length(strikes(ran.run.sent)) == 2 as "the prey that came back"
}

/// Where the trader's near stand is, beside the guard, and a place with nothing at it, out
/// of sight of the near one.
const beside_the_guard = 4600.65

const empty_stand = 3000.0

pub fn a_turn_in_with_no_payable_stand_takes_the_nearest_as_the_last_try_test() -> Nil {
  use <- owned_test.run(60_000)
  // Quest 10528, achieved, is turned in at Creature2 53532, whose stands the guard 29827
  // watches. Each row: the stored places of the receiver.
  let rows = [
    #("the only stand", []),
    #("another place with nothing at it", [
      on_the_line(beside_the_guard),
      on_the_line(empty_stand),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(why, places) = row
    let ran =
      ran(
        units: list.flatten([
          [quest_plan_support.told(quest: 10_528, state: 2)],
          unit(0x2400, 53_532, traders, 1000, beside_the_guard),
          unit(0x2600, 29_827, guards, 51_803_844, 4593.0),
        ]),
        spawned: [53_532],
        places: [#(53_532, places)],
        turn: tutorial_bot_test.quests_only,
        answer: silent,
      )
    let moved = moves(ran)
    let assert Ok(last) = list.last(moved) as why
    assert metres(last, on_the_line(beside_the_guard)) <. 1.5
      as { why <> " " <> string.inspect(moved) }
    let given_up =
      list.filter(played(ran).aside, fn(aside) {
        aside.kind == aside_kind.TooDear
        || aside.kind == aside_kind.NoUnitStands
      })
    assert given_up == [] as why
  })
}

/// A place along the line and across it.
fn placed(x: Float, z: Float) -> Point {
  #(x, tutorial_bot_support.line_y, z)
}

pub fn the_fight_that_draws_a_neighbour_out_is_priced_test() -> Nil {
  use <- owned_test.run(60_000)
  // Three neighbours of 10 health 10.5 metres from the prey, so that every side of the prey is in
  // the ring of one. A guard stands 15 metres beyond each, where a stand on the far side of
  // the neighbour from the prey would be.
  let line = tutorial_bot_support.line_z
  let neighbours = [
    #(0x2500, 4611.15, line, 4626.15, line),
    #(0x2501, 4593.23, line +. 7.42, 4582.62, line +. 18.03),
    #(0x2502, 4593.23, line -. 7.42, 4582.62, line -. 18.03),
  ]
  let standing = fn(unit_id, creature_id, faction_id, health, x, z) {
    tutorial_bot_support.standing_of(
      unit_id:,
      creature_id:,
      faction_id:,
      health:,
      x:,
      z:,
    )
  }
  let struck = process.new_subject()
  let ran =
    ran(
      units: list.flatten([
        unit(0x2400, prey, beasts, weak, 4600.65),
        ..list.index_map(neighbours, fn(one, index) {
          let #(unit_id, x, z, guard_x, guard_z) = one
          list.append(
            standing(unit_id, neighbour, beasts, 10, x, z),
            standing(
              0x2600 + index,
              29_827,
              guards,
              51_803_844,
              guard_x,
              guard_z,
            ),
          )
        })
      ]),
      spawned: [],
      places: [],
      turn: hunting(1),
      answer: killing(
        units: [0x2500, 0x2501, 0x2502, 0x2400],
        struck:,
        with: [],
      ),
    )
  finished(ran)
  let stand = stand_at_strike(ran, 0)
  list.each(neighbours, fn(one) {
    let guard = placed(one.3, one.4)
    assert metres(stand, guard) >. 10.0 as string.inspect(#(stand, guard))
  })
}

pub fn a_stand_with_few_spawns_about_is_tried_before_a_crowded_one_test() -> Nil {
  use <- owned_test.run(60_000)
  // The near place has three other spawns within 10 metres, the far one none.
  let far = on_the_line(4000.0)
  let ran =
    ran(
      units: [],
      spawned: [],
      places: [
        #(prey, [on_the_line(4400.0), far]),
        #(neighbour, [
          on_the_line(4401.0),
          on_the_line(4402.0),
          on_the_line(4403.0),
        ]),
      ],
      turn: hunting(1),
      answer: silent,
    )
  let off = metres(first_move(ran), far)
  assert off >. 24.9 && off <. 25.1
    as { "25 metres short of the far place " <> string.inspect(off) }
}

pub fn a_route_tries_24_places_test() -> Nil {
  use <- owned_test.run(60_000)
  // 30 places 100 metres apart, nearest first.
  let place = fn(index) { on_the_line(4500.0 -. int.to_float(index) *. 100.0) }
  let ran =
    ran(
      units: [],
      spawned: [],
      places: [
        #(
          prey,
          list.repeat(Nil, 30) |> list.index_map(fn(_, index) { place(index) }),
        ),
      ],
      turn: hunting(1),
      answer: silent,
    )
  let assert [twenty_fourth, twenty_fifth, ..] = list.drop(moves(ran), 23)
    as "the bot moved that often"
  assert metres(twenty_fourth, place(23)) <. 26.0 as "the 24th place"
  assert metres(twenty_fifth, place(24)) >. 26.0
    as "no 25th: after a respawn's wait it looks again from there"
}

pub fn prey_passed_over_is_judged_again_on_new_ground_test() -> Nil {
  use <- owned_test.run(60_000)
  // The weak unit stands 155 metres from where the strong one is judged.
  let struck = process.new_subject()
  let ran =
    ran(
      units: list.flatten([
        unit(0x2400, prey, beasts, strong, 4600.65),
        unit(0x2401, prey, beasts, weak, 4450.0),
      ]),
      spawned: [],
      places: [],
      turn: hunting(2),
      answer: killing(units: [0x2401], struck:, with: []),
    )
  finished(ran)
  assert judged_dear(ran) == [#(prey, 3), #(prey, 3)]
    as "once before the kill and once after it"
}
