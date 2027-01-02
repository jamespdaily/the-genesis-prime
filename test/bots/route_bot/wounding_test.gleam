//// The route bot's round of a tool that asks for a wounded target (`presses.use_tool`), run
//// by the bot over a scripted peer. Expected values come from these places.
//// - Quest2 8604 asks 8 presses of its tool (Spell4 43164) on Creature2 41884. The tool takes
////   a target at half health or less that is not under Spell4 43164 (Prerequisite 17071), and
////   the server refuses either with cast result 281.
//// - The server keeps the tool on a unit until the unit leaves the player's picture.
//// - A unit's aggro range is 10 (migration 0010).
//// The scripted server counts 2 or 3 presses, so that the quest stays short.

import bots/aside_kind
import bots/tutorial_bot_test.{type PeerRun, type Watching, Played, Watching}
import genesis_prime/data/message/cast_result
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict
import gleam/erlang/process.{type Subject}
import gleam/list
import gleam/string
import shared/creature/spawn_support
import support/tutorial_bot_support
import tools/owned_test

/// The strikes the scripted server's pongs allow, past four fights given up.
const presses_ponged = 700

const first = 0x2500

const second = 0x2501

/// Where the two stands are along x, on the line of the player.
const first_stand = 4600.65

const second_stand = 4570.0

/// A stand out of the player's sight.
const far_stand = 3000.0

/// Past the strikes a fight takes to give a unit up whose health never falls, and short of
/// twice that.
const healed_strikes = 150

/// What the scripted server saw of the bot and did, in order.
type Saw {
  Moved(x: Float, z: Float)
  Struck
  Pressed(unit_id: Int)
  Saved
  Healed
  Waited
}

/// What the scripted server writes to one message of the bot: a strike, by its number from 0,
/// or a press of the tool, by its number, cast id and unit.
type Script {
  Script(
    strike: fn(Frame, Int) -> List(Frame),
    press: fn(Int, Int, Int) -> List(Frame),
    moved: fn(Float) -> List(Frame),
    read: fn() -> List(Frame),
  )
}

/// A script that writes nothing.
fn silent() -> Script {
  Script(
    strike: fn(_, _) { [] },
    press: fn(_, _, _) { [] },
    moved: fn(_) { [] },
    read: fn() { [] },
  )
}

/// A run of quest 8604 that begins with these units in sight, and what the server saw of it.
fn run(
  units units: List(Frame),
  watching watching: Watching,
  saw saw: Subject(Saw),
  script script: Script,
) -> PeerRun {
  let strikes = process.new_subject()
  let presses = process.new_subject()
  tutorial_bot_test.protectors_run(
    presses: presses_ponged,
    units:,
    watching:,
    answer: fn(sent) {
      let read = script.read()
      let answered =
        list.flat_map(sent, fn(frame) {
          case frame.message_id {
            0x009A -> {
              let nth = tutorial_bot_support.count(of: strikes)
              process.send(strikes, Nil)
              process.send(saw, Struck)
              script.strike(frame, nth)
            }
            0x009D ->
              list.flat_map(
                tutorial_bot_support.tool_messages(sent: [frame]),
                fn(press) {
                  let nth = tutorial_bot_support.count(of: presses)
                  process.send(presses, Nil)
                  process.send(saw, Pressed(unit_id: press.target_unit_id))
                  script.press(nth, press.client_cast_id, press.target_unit_id)
                },
              )
            0x00B1 -> {
              process.send(saw, Saved)
              []
            }
            _ ->
              list.flat_map(tutorial_bot_support.moved_places(frame), fn(at) {
                process.send(saw, Moved(x: at.0, z: at.1))
                script.moved(at.0)
              })
          }
        })
      list.append(read, answered)
    },
  )
}

fn pressed(saw saw: List(Saw)) -> List(Int) {
  list.filter_map(saw, fn(one) {
    case one {
      Pressed(unit_id:) -> Ok(unit_id)
      _ -> Error(Nil)
    }
  })
}

fn strikes(saw saw: List(Saw)) -> Int {
  list.count(saw, fn(one) { one == Struck })
}

/// The refusal of a press whose target the tool does not take.
fn refused(client_cast_id client_cast_id: Int) -> List(Frame) {
  [
    tutorial_bot_support.refused_with(
      client_cast_id:,
      spell4_id: 43_164,
      result: cast_result.to_value(cast_result.PrereqTargetCast),
    ),
  ]
}

/// A script of one protector that counts its first press and heals to full, and refuses any
/// later press on it. Its strikes leave it at `healed` of the strike's number after the press.
fn heals_after_its_count(healed healed: fn(Int) -> Int) -> Script {
  Script(
    ..silent(),
    strike: fn(frame, nth) {
      let health = case nth {
        0 -> 500
        _ -> healed(nth)
      }
      tutorial_bot_support.strike_leaving(frame:, unit_id: first, health:)
    },
    press: fn(nth, client_cast_id, unit_id) {
      case nth {
        0 ->
          list.append(
            tutorial_bot_support.counted_tool(
              client_cast_id:,
              progress: 1,
              of: 2,
            ),
            [
              tutorial_bot_support.health_told(unit_id:, health: 1000),
            ],
          )
        _ -> refused(client_cast_id:)
      }
    },
  )
}

pub fn a_healed_unit_that_holds_the_tool_is_killed_and_not_pressed_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit counts, heals and outlives the kill that follows the count. The bot comes back
  // to it and kills it with no second press: then no unit is left.
  let saw = process.new_subject()
  let ran =
    run(
      units: tutorial_bot_support.protector(
        unit_id: first,
        health: 1000,
        x: first_stand,
      ),
      watching: tutorial_bot_test.raw_socket(),
      saw:,
      script: heals_after_its_count(healed: fn(nth) {
        case nth <= healed_strikes {
          True -> 1000
          False ->
            case nth == healed_strikes + 1 {
              True -> 500
              False -> 0
            }
        }
      }),
    )
  let assert Played(played) = ran.ended as string.inspect(ran.ended)
  let saw = tutorial_bot_support.recorded(in: saw)
  assert pressed(saw:) == [first] as "one press in all"
  assert strikes(saw:) == healed_strikes + 3 as "then the kill"
  assert list.map(played.aside, fn(aside) { aside.kind })
    == [aside_kind.NoUnitStands]
    as string.inspect(played.aside)
}

pub fn a_unit_that_holds_the_tool_and_will_not_die_costs_one_try_test() -> Nil {
  use <- owned_test.run(60_000)
  // The unit counts, heals and never dies. Each kill of it that fails costs one try.
  let saw = process.new_subject()
  let ran =
    run(
      units: tutorial_bot_support.protector(
        unit_id: first,
        health: 1000,
        x: first_stand,
      ),
      watching: tutorial_bot_test.raw_socket(),
      saw:,
      script: heals_after_its_count(healed: fn(_) { 1000 }),
    )
  let assert Played(played) = ran.ended as string.inspect(ran.ended)
  assert pressed(saw: tutorial_bot_support.recorded(in: saw)) == [first]
  let assert [aside] = played.aside as string.inspect(played.aside)
  assert aside.quest_id == 8604
  assert string.contains(aside.reason, "3 tries")
    && string.contains(aside.reason, "holds the tool")
    as string.inspect(aside)
}

pub fn the_bot_rests_before_it_walks_to_the_next_wounded_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  // The first unit counts with the bot nearly dead. The next stand is out of sight, and each
  // wait of a rest brings some health back, all of it by the fourth.
  let saw = process.new_subject()
  let rests = process.new_subject()
  let told = process.new_subject()
  let made = process.new_subject()
  let watching =
    Watching(
      ..tutorial_bot_test.raw_socket(),
      places: dict.from_list([
        #(41_884, [
          #(far_stand, tutorial_bot_support.line_y, tutorial_bot_support.line_z),
        ]),
      ]),
      passing: fn(ms) {
        case ms == 1000 {
          True -> process.send(rests, Nil)
          False -> Nil
        }
      },
    )
  let ran =
    run(
      units: tutorial_bot_support.protector(
        unit_id: first,
        health: 1000,
        x: first_stand,
      ),
      watching:,
      saw:,
      script: Script(
        strike: fn(frame, nth) {
          let #(unit_id, health) = case nth {
            0 -> #(first, 500)
            1 -> #(first, 0)
            2 -> #(second, 500)
            _ -> #(second, 0)
          }
          tutorial_bot_support.strike_leaving(frame:, unit_id:, health:)
        },
        press: fn(nth, client_cast_id, _) {
          let counted =
            tutorial_bot_support.counted_tool(
              client_cast_id:,
              progress: nth + 1,
              of: 2,
            )
          case nth {
            0 ->
              list.append(counted, [tutorial_bot_support.own_health(health: 1)])
            _ -> counted
          }
        },
        moved: fn(x) {
          case
            x <. far_stand +. 500.0 && tutorial_bot_support.count(of: made) == 0
          {
            True -> {
              process.send(made, Nil)
              tutorial_bot_support.protector(
                unit_id: second,
                health: 1000,
                x: far_stand,
              )
            }
            False -> []
          }
        },
        read: fn() {
          let waits = tutorial_bot_support.count(of: rests)
          case tutorial_bot_support.count(of: told) < waits {
            False -> []
            True -> {
              process.send(told, Nil)
              case tutorial_bot_support.count(of: told) {
                4 -> {
                  process.send(saw, Healed)
                  [tutorial_bot_support.own_health(health: 1_000_000)]
                }
                nth -> [tutorial_bot_support.own_health(health: 1 + nth)]
              }
            }
          }
        },
      ),
    )
  let assert Played(played) = ran.ended as string.inspect(ran.ended)
  assert played.aside == [] as string.inspect(played.aside)
  let #(before, after) =
    list.split_while(tutorial_bot_support.recorded(in: saw), fn(one) {
      one != Healed
    })
  assert after != [] as "the bot rests to full health"
  assert list.all(before, fn(one) {
    case one {
      Moved(x:, ..) -> x >. far_stand +. 500.0
      _ -> True
    }
  })
    as string.inspect(before)
}

pub fn the_bar_is_saved_before_the_walk_to_the_first_wounded_unit_test() -> Nil {
  use <- owned_test.run(60_000)
  let saw = process.new_subject()
  let made = process.new_subject()
  let watching =
    Watching(
      ..tutorial_bot_test.raw_socket(),
      places: dict.from_list([
        #(41_884, [
          #(far_stand, tutorial_bot_support.line_y, tutorial_bot_support.line_z),
        ]),
      ]),
    )
  let ran =
    run(
      units: [],
      watching:,
      saw:,
      script: Script(
        ..silent(),
        strike: fn(frame, nth) {
          let health = case nth {
            0 -> 500
            _ -> 0
          }
          tutorial_bot_support.strike_leaving(frame:, unit_id: first, health:)
        },
        press: fn(_, client_cast_id, _) {
          tutorial_bot_support.counted_tool(client_cast_id:, progress: 1, of: 1)
        },
        moved: fn(_) {
          case tutorial_bot_support.count(of: made) {
            0 -> {
              process.send(made, Nil)
              tutorial_bot_support.protector(
                unit_id: first,
                health: 1000,
                x: far_stand,
              )
            }
            _ -> []
          }
        },
      ),
    )
  let assert Played(played) = ran.ended as string.inspect(ran.ended)
  assert played.aside == [] as string.inspect(played.aside)
  let first_of_both =
    list.find(tutorial_bot_support.recorded(in: saw), fn(one) {
      case one {
        Saved | Moved(..) -> True
        _ -> False
      }
    })
  assert first_of_both == Ok(Saved) as "the save goes out before the first move"
}

/// The metres along the ground from the place on the player's line at `x`.
fn metres_from(x x: Float, at at: #(Float, Float)) -> Float {
  tutorial_bot_test.metres(#(x, tutorial_bot_support.line_z), at)
}

pub fn the_wait_for_a_wounded_units_respawn_is_outside_the_ring_of_its_stands_test() -> Nil {
  use <- owned_test.run(60_000)
  // Both stands count once, then no unit stands: the bot waits, and both come back.
  let saw = process.new_subject()
  let waits = process.new_subject()
  let back = process.new_subject()
  let moves = process.new_subject()
  let stands = [#(first, first_stand), #(second, second_stand)]
  let told =
    list.flat_map(stands, fn(stand) {
      tutorial_bot_support.protector(unit_id: stand.0, health: 1000, x: stand.1)
    })
  let watching =
    Watching(..tutorial_bot_test.raw_socket(), passing: fn(ms) {
      case ms == 60_000 {
        True -> {
          process.send(waits, Nil)
          process.send(saw, Waited)
        }
        False -> Nil
      }
    })
  let ran =
    run(
      units: told,
      watching:,
      saw:,
      script: Script(
        strike: fn(frame, nth) {
          // The unit nearest the bot's last move takes the strike. The fourth press of
          // the ability wounds the third unit: the second has died with no kill.
          let unit_id =
            tutorial_bot_support.beside(
              units: stands,
              moves: tutorial_bot_support.recorded(in: moves),
            )
          let health = case nth {
            0 | 2 | 3 -> 500
            _ -> 0
          }
          tutorial_bot_support.strike_leaving(frame:, unit_id:, health:)
        },
        press: fn(nth, client_cast_id, unit_id) {
          let counted =
            tutorial_bot_support.counted_tool(
              client_cast_id:,
              progress: nth + 1,
              of: 3,
            )
          // The second unit dies as its tool counts: the bot stands at the tool's
          // distance from its stand with nothing left to fight.
          case nth {
            1 ->
              list.append(counted, [
                tutorial_bot_support.health_told(unit_id:, health: 0),
                tutorial_bot_support.death(unit_id:, dead: 1),
              ])
            _ -> counted
          }
        },
        moved: fn(x) {
          process.send(moves, x)
          []
        },
        read: fn() {
          case
            tutorial_bot_support.count(of: waits)
            > tutorial_bot_support.count(of: back)
          {
            False -> []
            True -> {
              process.send(back, Nil)
              list.append(
                list.map(stands, fn(stand) {
                  tutorial_bot_support.destroyed(unit_id: stand.0)
                }),
                told,
              )
            }
          }
        },
      ),
    )
  let assert Played(played) = ran.ended as string.inspect(ran.ended)
  assert played.aside == [] as string.inspect(played.aside)
  // The moves of the read that follows the wait were all sent before it.
  let #(before, after) =
    list.split_while(tutorial_bot_support.recorded(in: saw), fn(one) {
      one != Waited
    })
  let #(late, after) =
    list.split_while(list.drop(after, 1), fn(one) {
      case one {
        Moved(..) -> True
        _ -> False
      }
    })
  let last_move = fn(seen: List(Saw)) {
    let assert Ok(at) =
      list.fold(seen, Error(Nil), fn(at, one) {
        case one {
          Moved(x:, z:) -> Ok(#(x, z))
          _ -> at
        }
      })
      as "the bot moved"
    at
  }
  let waited_at = last_move(list.append(before, late))
  assert list.all(stands, fn(stand) {
    metres_from(x: stand.1, at: waited_at) >. spawn_support.numbers.aggro_range
  })
    as { "the bot waited at " <> string.inspect(waited_at) }
  let #(to_the_strike, _) = list.split_while(after, fn(one) { one != Struck })
  let struck_from = last_move(list.flatten([before, late, to_the_strike]))
  assert list.any(stands, fn(stand) {
    metres_from(x: stand.1, at: struck_from) <. 30.0
  })
    as { "the next strike is from " <> string.inspect(struck_from) }
}

pub fn a_refused_unit_without_the_tool_is_wounded_further_and_not_killed_test() -> Nil {
  use <- owned_test.run(60_000)
  // The refusal finds the bot nearly dead and the unit in its fight. A start of a round there
  // would rest, which brings no health here and sets the quest aside.
  let saw = process.new_subject()
  let ran =
    run(
      units: tutorial_bot_support.protector(
        unit_id: first,
        health: 1000,
        x: first_stand,
      ),
      watching: tutorial_bot_test.raw_socket(),
      saw:,
      script: Script(
        ..silent(),
        strike: fn(frame, nth) {
          let health = case nth {
            0 -> 500
            1 -> 400
            _ -> 0
          }
          tutorial_bot_support.strike_leaving(frame:, unit_id: first, health:)
        },
        press: fn(nth, client_cast_id, unit_id) {
          case nth {
            0 ->
              list.append(refused(client_cast_id:), [
                tutorial_bot_test.combat(unit_id:, in_combat: 1),
                tutorial_bot_support.own_health(health: 1),
              ])
            _ ->
              tutorial_bot_support.counted_tool(
                client_cast_id:,
                progress: 1,
                of: 1,
              )
          }
        },
      ),
    )
  let assert Played(played) = ran.ended as string.inspect(ran.ended)
  assert played.aside == [] as string.inspect(played.aside)
  assert list.filter(tutorial_bot_support.recorded(in: saw), fn(one) {
      case one {
        Struck | Pressed(..) -> True
        _ -> False
      }
    })
    == [Struck, Pressed(first), Struck, Pressed(first), Struck]
}

pub fn a_wounding_round_stands_on_the_side_that_wakes_no_neighbour_test() -> Nil {
  use <- owned_test.run(60_000)
  // A beast of Farside (faction 1121) stands 14 metres past the unit along x, in the ring of
  // the stand on that side.
  let neighbour = first_stand +. 14.0
  let saw = process.new_subject()
  let ran =
    run(
      units: list.append(
        tutorial_bot_support.protector(
          unit_id: first,
          health: 1000,
          x: first_stand,
        ),
        tutorial_bot_support.standing_of(
          unit_id: 0x2600,
          creature_id: 27_376,
          faction_id: 1121,
          health: 100,
          x: neighbour,
          z: tutorial_bot_support.line_z,
        ),
      ),
      watching: tutorial_bot_test.raw_socket(),
      saw:,
      script: heals_after_its_count(healed: fn(_) { 500 }),
    )
  let assert Played(_) = ran.ended as string.inspect(ran.ended)
  let before_the_strike =
    tutorial_bot_support.recorded(in: saw)
    |> list.take_while(fn(one) { one != Struck })
  let assert Ok(Moved(x:, z:)) =
    list.filter(before_the_strike, fn(one) {
      case one {
        Moved(..) -> True
        _ -> False
      }
    })
    |> list.last
    as "the bot moved before its strike"
  assert metres_from(x: neighbour, at: #(x, z)) >. 10.0
    as string.inspect(#(x, z))
}
