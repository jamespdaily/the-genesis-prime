//// The route bot's play of one of Drusera's quests, on a whole server. Expected values come
//// from these places.
//// - Quest2 8873 comes by a call (CommunicatorMessages 4998: level 28, 8870 completed). Its
////   goals are at Illium's marker (WorldLocation2 40027), through the portal (Creature2
////   50439) at WorldLocation2 38927, and its receiver is Takigurian (61415) in the Enigma
////   Chamber under Illium.
//// - The pad at 38927 returns a Dominion player to 40027 (migration 0210).
//// - Illium's door into the reception (62188) is the world database's spawn row 70299; the
////   other stands are the place files' `receiver_rooms` and `drusera_portals`.
//// - WorldLocation2 46291 is the chamber's landing.

import bots/route_bot
import bots/route_bot/report
import genesis_prime/data/message/quest_state
import gleam/erlang/process
import gleam/float
import gleam/list
import gleam/option.{None, Some}
import gleam/set
import gleam/string
import pog
import simplifile
import support/already_there
import support/client_tables
import support/quest_plan_support
import support/quest_walk_support
import support/route_bot_support
import tools/owned_test
import unitest

/// Stands Illium's door and what the two place files hold.
fn stand_the_capital(db db: pog.Connection) -> Nil {
  list.each(
    [
      "insert into content.spawn (source, entity_type, creature_id, world_id, area_id, x, y, z, rotation_x, rotation_y, rotation_z, display_info_id, outfit_info_id, faction_id, base_faction_id, active_prop_id, world_socket_id, page_url, captured, facing_guess) values ('client', 10, 62188, 22, 2196, -3458.512, -879.9229, -1054.016, -1.317141, 0, 0, 29763, 0, 219, 219, 5703882, 0, null, null, false)",
      place_file("receiver_rooms"),
      place_file("drusera_portals"),
    ],
    fn(sql) {
      let assert Ok(_) = pog.query(sql) |> pog.execute(db)
        as "the stand goes in"
      Nil
    },
  )
}

/// A place file's one statement.
fn place_file(name: String) -> String {
  let assert Ok(text) = simplifile.read("priv/places/" <> name <> ".sql")
    as "the place file is read"
  text
}

// Whole server: the quest is accepted by call, counted by the server's own placement in another world and handed in behind two doors, and only a started server moves the character and counts
pub fn the_route_bot_plays_a_story_quest_and_hands_it_in_to_takigurian_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let assert Ok(wilderrun) =
    list.find(route_bot.legs(side: route_bot.Dominion), fn(leg) {
      leg.zone == 1402
    })
    as "the Dominion's route has its Wilderrun leg"
  let stood = process.new_subject()
  let completed = process.new_subject()
  let world =
    quest_walk_support.start_adding(
      folder: quest_walk_support.fixture_folder,
      add: stand_the_capital,
    )
  let ending =
    route_bot_support.play(
      world:,
      play: route_bot_support.Play(
        creation_id: 489,
        name: "Zed Qu",
        prepared: Some(#(wilderrun, 34)),
        onward: fn(_) { None },
        limits: route_bot.Limits(
          quests: Some(1),
          minutes: 5,
          one_leg: True,
          grant_fare: False,
        ),
        done: [8870],
        only: Some(set.from_list([8873])),
      ),
      tell: fn(note) {
        case note {
          report.Heard(frames:, ..) ->
            list.each(frames, fn(frame) {
              case frame.message_id == quest_state.message_id {
                False -> Nil
                True ->
                  case quest_state.decode(frame.body) {
                    Ok(told) if told.state == 3 ->
                      process.send(completed, told.quest_id)
                    _ -> Nil
                  }
              }
            })
          _ -> Nil
        }
      },
      stood: fn(standing) { process.send(stood, standing) },
    )
  quest_walk_support.stop(world:)
  assert ending == report.RuleStopped(route_bot.QuestBound(quests: 1))
    as string.inspect(ending)
  let turns =
    already_there.drained(
      from: stood,
      because: "the route's turns were taken in this process",
    )
  let completed =
    already_there.drained(
      from: completed,
      because: "the route told its notes in this process",
    )
  assert list.contains(completed, 8873) as "8873 is handed in"
  let chamber = quest_plan_support.position_of(46_291)
  let in_the_rooms = fn(at: #(Float, Float, Float)) {
    let squared = fn(a: Float, b: Float) { { a -. b } *. { a -. b } }
    let assert Ok(metres) =
      float.square_root(
        squared(at.0, chamber.0)
        +. squared(at.1, chamber.1)
        +. squared(at.2, chamber.2),
      )
      as "a sum of squares"
    metres <. 150.0
  }
  let assert Ok(handed_in) =
    list.find(turns, fn(standing) { standing.quests_ended == 1 })
    as "a turn after the hand-in"
  assert handed_in.world == 22 && in_the_rooms(handed_in.at)
    as { "handed in under Illium: " <> string.inspect(handed_in.at) }
  let assert Ok(last) = list.last(turns) as "the run took turns"
  assert last.world == 22 && !in_the_rooms(last.at)
    as { "and back to the open ground: " <> string.inspect(last.at) }
}
