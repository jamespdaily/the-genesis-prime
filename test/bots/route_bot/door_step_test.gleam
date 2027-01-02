//// The route bot's way through a door (`bots/route_bot/door_step`), run by the bot over a
//// scripted peer. Expected values come from these places.
//// - Creature2 36236 (Unstable Ground) casts Spell4 64956, 2000 ms, and asks nothing.
////   Creature2 46791 (the Widowmaker entry console) casts Spell4 51364, which asks yes or
////   no (interaction type 4); the test plants its exit at the lab's landing.
//// - World 1833, Exo-Lab XC42: WorldLocation2 29589 the landing (WorldZone 4240). Quest2
////   7375 asks for its zone, 7378 is handed in to Creature2 42670 on the ground (flags 0x4).
//// - A move is a 0xAD, the player's own 0x262 and a 0x636 (`opcode.0xad`).
//// - Illium (World 22): Creature2 62188 on the open ground takes the character to the
////   reception (WorldLocation2 45956), 62186 from there to the Enigma Chamber (46291), 62187
////   back (46040) and 62189 out (45976). Each is the same World. Quest2 8873 is handed in to
////   Creature2 61415 in the chamber.
//// - Thayd (World 51): Creature2 50377, a portal with no activate spell, takes a character
////   who holds 8869 to WorldLocation2 38712 of World 2173.

import bots/game_client
import bots/quest_plan
import bots/route_bot
import bots/route_bot/bot_state
import bots/route_bot/doors
import bots/route_bot/stops
import bots/socket_read
import bots/tutorial_bot
import bots/tutorial_bot_test.{type PeerRun, type Watching, Watching}
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_activate_unit
import genesis_prime/data/message/client_side_interaction_result
import genesis_prime/data/message/quest_accept
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/world/cave_pads
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dict
import gleam/erlang/process
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import support/already_there
import support/game_wire_support
import support/message_support
import support/quest_plan_support
import support/tutorial_bot_support
import tools/owned_test

const lab = 1833

/// The sources of the bot on the ground in Malgrave.
fn ground() -> quest_plan.Sources {
  quest_plan_support.malgrave_sources(
    faction: quest_plan_support.exile,
    spawned: quest_plan_support.ground_stands,
  )
}

/// `ground` with these stored exits and pads in place of the migrations'.
fn planted(
  exits exits: List(#(Int, Place)),
  pads pads: List(cave_pads.PlacePad),
) -> quest_plan.Sources {
  quest_plan.Sources(
    ..ground(),
    doors: doors.of(
      side: quest_plan_support.exile,
      exits:,
      pads: list.append(pads, quest_plan_support.stored_pads()),
      stands: dict.from_list([
        #(
          doors.ground(1061),
          set.from_list([46_791, ..quest_plan_support.ground_stands]),
        ),
        #(doors.ground(lab), set.from_list(quest_plan_support.lab_stands)),
      ]),
      rooms: quest_plan_support.rooms(),
      legs: route_bot.door_legs(),
    ),
  )
}

/// The route's answer to a move: the same leg in the world the bot was moved to.
fn same_leg(
  sources sources: quest_plan.Sources,
) -> fn(Int, #(Float, Float, Float)) -> option.Option(bot_state.Onward) {
  fn(world_id, at) {
    let zone = case world_id {
      1833 -> 4240
      _ -> 1928
    }
    tutorial_bot_test.stays_on_the_leg(sources:, zone:)(world_id, at)
  }
}

/// A route that plays its quests until the bot stands in the world.
fn until_in(world: Int) -> fn(bot_state.Standing) -> bot_state.Turn {
  fn(standing: bot_state.Standing) {
    case standing.world == world {
      True -> bot_state.EndRoute
      False -> tutorial_bot_test.quests_only(standing)
    }
  }
}

/// The entry of a Medic who holds 7375 beside a unit 0x2400 of the creature.
fn beside(creature creature: Int, more more: List(Frame)) -> List(Frame) {
  tutorial_bot_test.ready_entry(
    list.flatten([
      tutorial_bot_support.standing_beside_the_player(
        unit_id: 0x2400,
        creature_id: creature,
      ),
      [quest_plan_support.told(quest: 7375, state: 1)],
      more,
    ]),
  )
}

/// The place in the lab where the player of the entry stands.
fn under_the_player() -> Place {
  let stands =
    tutorial_bot_support.entry_with(
      quest_id: 3480,
      bag: tutorial_bot_support.medic_bag,
    )
  let at =
    game_client.placed_at(unit: game_client.unit_create_player_in(stands))
  let assert Ok(place) =
    start_place.place(
      world_id: lab,
      world_zone_id: 4240,
      x: at.0,
      y: at.1,
      z: at.2,
      facing: start_place.unturned,
    )
    as "World 1833 is a world"
  place
}

/// The client's press count among these messages (0x97).
fn presses(sent sent: List(Frame)) -> Int {
  game_wire_support.count_of(frames: sent, message_id: 0x0097)
}

/// A count of the messages of a kind this process has seen the peer take.
fn counter() -> fn(Int) -> Int {
  let subject = process.new_subject()
  process.send(subject, 0)
  fn(more) {
    let assert Ok(held) =
      already_there.look(
        subject,
        because: "this process left the count here and reads it back",
      )
      as "this process left the count here"
    process.send(subject, held + more)
    held + more
  }
}

fn assert_played(run: PeerRun) -> tutorial_bot.Played {
  let assert tutorial_bot_test.Played(played) = run.ended
    as "the run goes on to its end"
  played
}

pub fn a_door_that_asks_is_answered_with_yes_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  let sources =
    planted(
      exits: [#(46_791, quest_plan_support.place_of(location_id: 29_589))],
      pads: [],
    )
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: beside(creature: 46_791, more: []),
      sources:,
      turn: until_in(lab),
      moved: same_leg(sources:),
      watching: tutorial_bot_test.unwatched(),
      answer: fn(sent) {
        case presses(sent:), tutorial_bot_test.yeses_in(sent) {
          0, 1 -> {
            tutorial_bot_support.write_frames(
              peer:,
              frames: tutorial_bot_test.moved_to(world_id: lab),
            )
            []
          }
          0, _ -> []
          _, _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: 1,
              spell4_id: 51_364,
            ),
          ]
        }
      },
    )
  assert_played(run)
  assert presses(sent: run.sent) == 1
  let assert [answered] =
    tutorial_bot_test.sent_of(
      run:,
      id: client_side_interaction_result.message_id,
    )
    as "one 0x805"
  let assert Ok(answered) = client_side_interaction_result.decode(answered.body)
    as "0x805 decodes"
  assert answered.cast_id == 70 as "the server's cast"
  assert tutorial_bot_test.yeses_in(run.sent) == 1
  assert tutorial_bot_test.zones_loaded(run) == [648, 4240]
}

/// A peer that confirms each press of the door and moves the bot into the lab once the
/// door's cast time has passed.
fn moved_after_the_cast(
  peer peer: tutorial_bot_support.Peer,
) -> #(Watching, fn(List(Frame)) -> List(Frame)) {
  let pressed = counter()
  #(
    Watching(..tutorial_bot_test.unwatched(), passing: fn(ms) {
      case ms == 2000 && pressed(0) > 0 {
        True ->
          tutorial_bot_support.write_frames(
            peer:,
            frames: tutorial_bot_test.moved_to(world_id: lab),
          )
        False -> Nil
      }
    }),
    fn(sent) {
      case presses(sent:) {
        0 -> []
        new -> [
          tutorial_bot_support.confirmed_press(
            client_cast_id: pressed(new),
            spell4_id: 64_956,
          ),
        ]
      }
    },
  )
}

pub fn a_door_that_asks_nothing_gets_its_cast_time_and_no_answer_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(watching, answer) = moved_after_the_cast(peer:)
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: beside(creature: 36_236, more: []),
      sources: ground(),
      turn: until_in(lab),
      moved: same_leg(sources: ground()),
      watching:,
      answer:,
    )
  assert_played(run)
  assert presses(sent: run.sent) == 1
  assert list.contains(run.advances, 2000) as "the cast time passes"
  assert tutorial_bot_test.sent_of(
      run:,
      id: client_side_interaction_result.message_id,
    )
    == []
  assert tutorial_bot_test.zones_loaded(run) == [648, 4240]
}

pub fn a_bot_on_the_pad_steps_off_and_on_and_reads_the_move_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The server moves a player who steps onto a pad, by a timer of 0 ms; a player who stands
  // on it already is not stepping on.
  let under_the_player = under_the_player()
  let away = quest_plan_support.place_of(location_id: 29_589)
  use #(pad, on_it) <- list.each([#(under_the_player, True), #(away, False)])
  let landing = quest_plan_support.place_of(location_id: 32_715)
  let sources =
    quest_plan.Sources(
      ..ground(),
      doors: doors.of(
        side: quest_plan_support.exile,
        exits: [],
        pads: [cave_pads.PlacePad(pad:, landing:, side: None)],
        stands: dict.from_list([
          #(doors.ground(1061), set.from_list(quest_plan_support.ground_stands)),
        ]),
        rooms: quest_plan_support.rooms(),
        legs: route_bot.door_legs(),
      ),
    )
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let reads = counter()
  let moved_back = counter()
  let spot = #(start_place.x(pad), start_place.y(pad), start_place.z(pad))
  let #(run, stood) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.told(quest: 7378, state: 2),
      ]),
      sources:,
      turn: until_in(1061),
      moved: same_leg(sources:),
      watching: tutorial_bot_test.unwatched(),
      answer: fn(sent) {
        let stepped =
          list.any(tutorial_bot_test.moves_in(sent:), fn(place) {
            metres(place, spot) <. 0.5
          })
        case reads(1), stepped && moved_back(0) == 0 {
          1, _ -> tutorial_bot_test.moved_to(world_id: lab)
          _, True -> {
            let _count = moved_back(1)
            tutorial_bot_test.moved_to(world_id: 1061)
          }
          _, False -> []
        }
      },
    )
  assert_played(run)
  let assert [first, ..] = tutorial_bot_test.moves_in(sent: run.sent)
    as "the bot moves"
  case on_it {
    True -> {
      assert metres(first, spot) >. 2.0 as "off the pad first"
    }
    False -> {
      assert metres(first, spot) <. 0.5 as "straight onto the pad"
    }
  }
  assert list.any(tutorial_bot_test.moves_in(sent: run.sent), fn(place) {
    metres(place, spot) <. 0.5
  })
  assert list.any(stood, fn(standing) { standing.world == 1061 })
    as "the move is read"
}

pub fn a_portal_is_pressed_with_no_spell_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The portal has no spell to cast: the client uses it (0xB3), and the move (0xAD) follows.
  let sources =
    quest_plan.Sources(
      ..quest_plan_support.capital_sources(
        faction: quest_plan_support.exile,
        world_id: 51,
        zone: 137,
      ),
      only: Some(set.from_list([8869])),
    )
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(run, stood) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.told(quest: 8869, state: 1),
        quest_plan_support.credited(quest: 8869, slot: 0, progress: 1),
        ..tutorial_bot_support.standing_beside_the_player(
          unit_id: 0x2400,
          creature_id: 50_377,
        )
      ]),
      sources:,
      turn: until_in(2173),
      moved: tutorial_bot_test.stays_on_the_leg(sources:, zone: 2598),
      watching: tutorial_bot_test.unwatched(),
      answer: fn(sent) {
        let used =
          list.any(sent, fn(frame) {
            frame.message_id == client_activate_unit.message_id
          })
        case used {
          True -> tutorial_bot_test.moved_onto(location_id: 38_712)
          False -> []
        }
      },
    )
  assert_played(run)
  assert list.length(tutorial_bot_test.sent_of(
      run:,
      id: client_activate_unit.message_id,
    ))
    == 1
    as "one use of the portal"
  assert presses(sent: run.sent) == 0 as "no spell is cast"
  assert list.any(stood, fn(standing) { standing.world == 2173 })
}

/// What a route does at a turn of a scripted run: play the quests, or this turn.
type Step {
  Quests
  Then(bot_state.Turn)
}

/// A route that takes these turns and then plays its quests, and how many turns it took.
fn turns(
  steps: List(Step),
) -> #(fn(bot_state.Standing) -> bot_state.Turn, fn() -> Int) {
  let taken = counter()
  #(
    fn(standing) {
      case list.drop(steps, taken(1) - 1) {
        [Then(turn), ..] -> turn
        [Quests, ..] | [] -> tutorial_bot_test.quests_only(standing)
      }
    },
    fn() { taken(0) },
  )
}

pub fn a_0xad_of_the_same_world_puts_the_bot_in_the_room_it_landed_in_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // Each 0xAD here is of World 22. Which door the bot presses next tells the room it takes
  // itself to be in.
  let ground = tutorial_bot_test.ground_door
  let inward = tutorial_bot_test.chamber_door
  let outward = tutorial_bot_test.exit_door
  let back = tutorial_bot_test.chamber_exit
  let through = tutorial_bot_test.through_an_illium_door
  let usual = fn(unit, _nth) { through(unit) }
  // A Holocrypt's join: the move after the reception's door is to the open ground.
  let holocrypt = fn(unit, nth) {
    case nth {
      2 ->
        list.append(
          tutorial_bot_test.moved_onto(location_id: 40_027),
          tutorial_bot_test.illium_ground(),
        )
      _ -> through(unit)
    }
  }
  // The move of the ground's door is not written at either yes.
  let late = fn(unit, nth) {
    case nth {
      1 | 2 -> []
      _ -> through(unit)
    }
  }
  use #(row, steps, landing, pressed) <- list.each([
    #("door in and back", [], usual, [ground, inward, back, outward]),
    #(
      "door out",
      [
        Quests,
        Then(bot_state.HuntOne([1])),
        Then(bot_state.EndRoute),
      ],
      usual,
      [ground, outward],
    ),
    #("a Holocrypt", [], holocrypt, [
      ground,
      inward,
      ground,
      inward,
      back,
      outward,
    ]),
    #(
      "a late move",
      [
        Quests,
        Then(bot_state.AskCredits(total: 1)),
        Then(bot_state.HuntOne([1])),
        Then(bot_state.EndRoute),
      ],
      late,
      [ground, ground, outward],
    ),
  ])
  let sources = tutorial_bot_test.takigurians_sources()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let doors = tutorial_bot_test.at_illiums_doors(peer:, landing:)
  let #(turn, turned) = turns(steps)
  let moved_late = counter()
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.told(quest: 8873, state: 2),
        ..tutorial_bot_test.illium_ground()
      ]),
      sources:,
      turn:,
      moved: tutorial_bot_test.stays_on_the_leg(sources:, zone: 1402),
      watching: tutorial_bot_test.unwatched(),
      answer: fn(sent) {
        // The late move comes in answer to the next thing the bot sends, its chat line.
        case row, turned(), presses(sent:), moved_late(0) {
          "a late move", 2, 0, 0 -> {
            let _count = moved_late(1)
            list.append(
              tutorial_bot_test.moved_onto(location_id: 45_956),
              tutorial_bot_test.illium_reception(),
            )
          }
          _, _, _, _ -> doors(sent)
        }
      },
    )
  assert_played(run)
  assert tutorial_bot_test.pressed_units(sent: run.sent) == pressed as row
}

pub fn an_inner_door_that_fails_sets_the_quest_aside_and_the_last_way_back_stops_the_run_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The bot starts in the reception. A door that moves nobody is tried twice.
  let inward = tutorial_bot_test.chamber_door
  let outward = tutorial_bot_test.exit_door
  let shut = fn(door) {
    fn(unit, _nth) {
      case unit == door {
        True -> []
        False -> tutorial_bot_test.through_an_illium_door(unit:)
      }
    }
  }
  use #(row, steps, door, pressed, aside, stopped) <- list.each([
    #(
      "the door into the chamber",
      [],
      inward,
      [inward, inward, outward],
      [
        #(8873, "Creature2 62186 moved the bot nowhere: nobody was moved"),
      ],
      None,
    ),
    #(
      "the last door back to the open ground",
      [Then(bot_state.HuntOne([1]))],
      outward,
      [outward, outward],
      [],
      Some(stops.StuckAfterTheLanding(
        step: "the way back",
        reason: "nobody was moved",
      )),
    ),
  ])
  let sources = tutorial_bot_test.takigurians_sources()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(turn, _) = turns(steps)
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.landed(45_956),
        quest_plan_support.told(quest: 8873, state: 2),
        ..tutorial_bot_test.illium_reception()
      ]),
      sources:,
      turn:,
      moved: tutorial_bot_test.stays_on_the_leg(sources:, zone: 1402),
      watching: tutorial_bot_test.unwatched(),
      answer: tutorial_bot_test.at_illiums_doors(peer:, landing: shut(door)),
    )
  let played = assert_played(run)
  assert tutorial_bot_test.pressed_units(sent: run.sent) == pressed as row
  assert list.map(played.aside, fn(aside) { #(aside.quest_id, aside.reason) })
    == aside
    as row
  assert played.stopped == stopped as row
}

/// The distance over the ground.
fn metres(from: #(Float, Float, Float), to: #(Float, Float, Float)) -> Float {
  tutorial_bot_test.metres(#(from.0, from.2), #(to.0, to.2))
}

pub fn a_fight_is_waited_out_and_a_broken_cast_tried_once_more_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The bot's unit is in a fight (0x89a) until its first rest step, and the server refuses
  // the first press (0x7fc).
  let own = tutorial_bot_test.exile_unit()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(watching, confirm) = moved_after_the_cast(peer:)
  let pressed = counter()
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: beside(creature: 36_236, more: [tutorial_bot_test.combat(own, 1)]),
      sources: ground(),
      turn: until_in(lab),
      moved: same_leg(sources: ground()),
      watching: Watching(..watching, passing: fn(ms) {
        case ms == 1000 && pressed(0) == 0 {
          True ->
            tutorial_bot_support.write_frames(peer:, frames: [
              tutorial_bot_test.combat(own, 0),
            ])
          False -> watching.passing(ms)
        }
      }),
      answer: fn(sent) {
        case presses(sent:), pressed(0) {
          0, _ -> []
          new, 0 -> {
            let _count = pressed(new)
            [
              message_support.encoded_frame(
                0x07FC,
                spell_cast_refused.encode(SpellCastRefused(
                  client_cast_id: 1,
                  spell4_id: 64_956,
                  result: cast_result.from_value(5),
                )),
              ),
            ]
          }
          new, _ -> {
            // The second press carries the second client cast id, which the watch's own
            // count does not: its answer only arms the move.
            let client_cast_id = pressed(new)
            let _count = confirm(sent)
            [
              tutorial_bot_support.confirmed_press(
                client_cast_id:,
                spell4_id: 64_956,
              ),
            ]
          }
        }
      },
    )
  assert_played(run)
  assert list.first(run.advances) == Ok(1000) as "a rest step in the fight"
  assert presses(sent: run.sent) == 2 as "the broken cast is tried once more"
  assert tutorial_bot_test.zones_loaded(run) == [648, 4240]
}

pub fn behind_a_door_the_landings_zone_is_reported_and_the_leg_stays_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // Behind the door 7375 is counted at the landing and handed in over the communicator, and
  // 7384 is taken from Creature2 36606, which stands in the lab alone.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let pressed = counter()
  let accepted = counter()
  let turn = fn(standing) {
    case accepted(0) {
      0 -> tutorial_bot_test.quests_only(standing)
      _ -> bot_state.EndRoute
    }
  }
  let #(run, stood) =
    tutorial_bot_test.route_run_at(
      // Quest2 7384 asks level 42.
      level: 45,
      peer:,
      entry: beside(creature: 36_236, more: []),
      sources: ground(),
      turn:,
      moved: same_leg(sources: ground()),
      watching: Watching(..tutorial_bot_test.unwatched(), passing: fn(ms) {
        case ms == 2000 && pressed(0) == 1 {
          True -> {
            let _count = pressed(1)
            tutorial_bot_support.write_frames(
              peer:,
              frames: list.flatten([
                tutorial_bot_test.moved_to(world_id: lab),
                tutorial_bot_support.standing_beside_the_player(
                  unit_id: 0x2500,
                  creature_id: 36_606,
                ),
                [
                  quest_plan_support.credited(quest: 7375, slot: 0, progress: 1),
                  quest_plan_support.told(quest: 7375, state: 2),
                ],
              ]),
            )
          }
          False -> Nil
        }
      }),
      answer: fn(sent) {
        let sent_message = fn(id) {
          list.any(sent, fn(frame) { frame.message_id == id })
        }
        case
          presses(sent:),
          sent_message(0x035D),
          sent_message(quest_accept.message_id)
        {
          0, True, _ -> [quest_plan_support.told(quest: 7375, state: 3)]
          0, False, True -> {
            let _count = accepted(1)
            [quest_plan_support.told(quest: 7384, state: 1)]
          }
          0, False, False -> []
          new, _, _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: pressed(new),
              spell4_id: 64_956,
            ),
          ]
        }
      },
    )
  assert_played(run)
  assert list.map(stood, fn(standing) { standing.leg })
    == list.map(stood, fn(_) { 0 })
    as "the leg stays"
  assert list.any(stood, fn(standing) { standing.world == lab })
  assert tutorial_bot_test.zones_loaded(run) == [648, 4240]
    as "the landing's zone is loaded"
  assert tutorial_bot_test.echoes_of(run:) == [5, 9]
    as "the new world's 0x636 is answered"
  assert list.length(tutorial_bot_test.sent_of(
      run:,
      id: quest_accept.message_id,
    ))
    == 1
    as "the quest of the creature that stands in the lab is taken"
}

pub fn a_move_after_the_wait_ran_out_is_still_followed_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The 0xAD comes in a read after the bot gave the door up.
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let pressed = counter()
  let asked = counter()
  let turn = fn(standing: bot_state.Standing) {
    case standing.world == lab, standing.has_quest, asked(0) {
      True, _, _ -> bot_state.EndRoute
      False, True, _ -> bot_state.PlayQuest
      False, False, 0 -> {
        let _count = asked(1)
        bot_state.AskCredits(total: 1)
      }
      False, False, _ -> bot_state.EndRoute
    }
  }
  let #(run, stood) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: beside(creature: 36_236, more: []),
      sources: ground(),
      turn:,
      moved: same_leg(sources: ground()),
      watching: tutorial_bot_test.unwatched(),
      answer: fn(sent) {
        case presses(sent:), asked(0) {
          0, 1 -> {
            let _count = asked(1)
            tutorial_bot_test.moved_to(world_id: lab)
          }
          0, _ -> []
          new, _ -> [
            tutorial_bot_support.confirmed_press(
              client_cast_id: pressed(new),
              spell4_id: 64_956,
            ),
          ]
        }
      },
    )
  assert_played(run)
  assert presses(sent: run.sent) == 2 as "the door is given up after two tries"
  assert list.any(stood, fn(standing) { standing.world == lab })
    as "the late move is followed"
  assert tutorial_bot_test.zones_loaded(run) == [648, 4240]
}

pub fn a_move_read_before_the_next_press_or_step_is_followed_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The 0xAD of a move that was under way comes while the bot rests out a fight: it presses
  // nothing in the new world.
  let own = tutorial_bot_test.exile_unit()
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let moved = counter()
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: beside(creature: 36_236, more: [tutorial_bot_test.combat(own, 1)]),
      sources: ground(),
      turn: until_in(lab),
      moved: same_leg(sources: ground()),
      watching: Watching(..tutorial_bot_test.unwatched(), passing: fn(ms) {
        case ms == 1000 && moved(0) == 0 {
          True -> {
            let _count = moved(1)
            tutorial_bot_support.write_frames(
              peer:,
              frames: list.append(
                [tutorial_bot_test.combat(own, 0)],
                tutorial_bot_test.moved_to(world_id: lab),
              ),
            )
          }
          False -> Nil
        }
      }),
      answer: fn(_) { [] },
    )
  assert_played(run)
  assert presses(sent: run.sent) == 0 as "no press after the move"
  assert tutorial_bot_test.zones_loaded(run) == [648, 4240]

  // It comes as the bot steps off the pad it stands on: it does not step on again.
  let pad = under_the_player()
  let sources =
    planted(exits: [], pads: [
      cave_pads.PlacePad(
        pad:,
        landing: quest_plan_support.place_of(location_id: 32_715),
        side: None,
      ),
    ])
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let reads = counter()
  let stepped = counter()
  let spot = #(start_place.x(pad), start_place.y(pad), start_place.z(pad))
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.told(quest: 7378, state: 2),
      ]),
      sources:,
      turn: until_in(1061),
      moved: same_leg(sources:),
      watching: tutorial_bot_test.unwatched(),
      answer: fn(sent) {
        case reads(1), tutorial_bot_test.moves_in(sent:), stepped(0) {
          1, _, _ -> tutorial_bot_test.moved_to(world_id: lab)
          _, [_, ..], 0 -> {
            let _count = stepped(1)
            tutorial_bot_test.moved_to(world_id: 1061)
          }
          _, _, _ -> []
        }
      },
    )
  assert_played(run)
  assert !list.any(tutorial_bot_test.moves_in(sent: run.sent), fn(place) {
    metres(place, spot) <. 0.5
  })
    as "no step onto the pad after the move"
}

pub fn a_door_on_the_way_out_that_fails_stops_the_run_and_sets_no_quest_aside_test() -> Nil {
  // deadline: 20 s measured
  use <- owned_test.run(60_000)
  // The bot starts in the Enigma Chamber, and its door back (Creature2 62187) moves nobody.
  // 7378 is handed in to Creature2 42670, planted on Illium's ground.
  let back = tutorial_bot_test.chamber_exit
  let takigurians = tutorial_bot_test.takigurians_sources()
  let assert Some(family) = takigurians.zone_family
    as "the sources have a family"
  let sources =
    quest_plan.Sources(
      ..takigurians,
      zone_family: Some(
        quest_plan.Family(..family, spawned: set.insert(family.spawned, 42_670)),
      ),
    )
  use #(row, steps) <- list.each([
    #("a quest of the ground", []),
    #("a hunt", [Then(bot_state.HuntOne([1]))]),
  ])
  let peer = tutorial_bot_support.scripted_peer(limit: socket_read.Open)
  let #(turn, _) = turns(steps)
  let #(run, _) =
    tutorial_bot_test.route_run_moved(
      peer:,
      entry: tutorial_bot_test.ready_entry([
        quest_plan_support.landed(46_291),
        quest_plan_support.told(quest: 7378, state: 2),
        ..tutorial_bot_support.standing_beside_the_player(
          unit_id: back,
          creature_id: 62_187,
        )
      ]),
      sources:,
      turn:,
      moved: tutorial_bot_test.stays_on_the_leg(sources:, zone: 1402),
      watching: tutorial_bot_test.unwatched(),
      answer: tutorial_bot_test.at_illiums_doors(peer:, landing: fn(_, _) { [] }),
    )
  let played = assert_played(run)
  assert tutorial_bot_test.pressed_units(sent: run.sent) == [back, back] as row
  assert played.aside == [] as row
  assert played.stopped
    == Some(stops.StuckAfterTheLanding(
      step: "the way back",
      reason: "nobody was moved",
    ))
    as row
}
