//// Drusera's portals on the whole server, over real sockets, a real database, the content
//// load and the portals' place file: a story quest is taken beside its portal, the press of
//// the portal, the goal counted on arrival, a logout in the story world and the pod back.
//// Expected values come from these places.
//// - Quest2 8872 (Exile, after 8869) and 8870 (Dominion, after 10097), given by the
////   communicator. Their first two goals are the capital's marker, WorldLocation2 40023
////   (World 51, WorldZone 2957) or 40027 (World 22, WorldZone 2191), and the third is done
////   in the story world: 8872's by a stored place, 8870's by its zone, as that of the other
////   seven quests.
//// - Creature2 50431 and 50402, their portals, with no activate spell.
//// - World 2189: WorldLocation2 38927 the landing (WorldZone 2661). World 2173: 38712
////   (WorldZone 2598).
//// - Quest state 1 is accepted and 2 achieved.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/game_client
import bots/quest_bot
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_portal
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import support/character_tables
import support/game_wire_support.{read_settled}
import support/login_support
import support/played_wire_support.{type Play}
import support/quest_plan_support
import tools/owned_test
import unitest

/// A side's quest, the one before it, its portal, the capital's marker the portal stands on,
/// and the story world with its landing.
type Side {
  Side(
    faction: Int,
    name: String,
    quest_id: Int,
    before: Int,
    portal: Int,
    marker: Int,
    world_id: Int,
    world_zone_id: Int,
    story_world: Int,
    story_zone: Int,
    landing: Int,
  )
}

// Whole server: the accept, the press, two changes of world, a relog and the goals cross the unit, the character, three maps and the store
pub fn a_player_goes_through_druseras_portal_and_comes_back_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  played(
    Side(
      faction: 167,
      name: "Story Walker",
      quest_id: 8872,
      before: 8869,
      portal: 50_431,
      marker: 40_023,
      world_id: 51,
      world_zone_id: 2957,
      story_world: 2189,
      story_zone: 2661,
      landing: 38_927,
    ),
    character_tables.shared(),
  )
}

// Whole server: the same walk, where the zone the client reports after the change of world is what counts the goal
pub fn a_story_quest_with_a_zone_goal_is_done_on_arrival_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  played(
    Side(
      faction: 166,
      name: "Story Runner",
      quest_id: 8870,
      before: 10_097,
      portal: 50_402,
      marker: 40_027,
      world_id: 22,
      world_zone_id: 2191,
      story_world: 2173,
      story_zone: 2598,
      landing: 38_712,
    ),
    character_tables.shared(),
  )
}

fn played(side: Side, tables: table_store.Tables) -> Nil {
  let marker = quest_plan_support.place_of(side.marker)
  let #(play, started) =
    played_wire_support.entered(
      tables:,
      setup: played_wire_support.Setup(
        name: side.name,
        faction: side.faction,
        level: 45,
        held: [],
        completed: [side.before],
        world_id: side.world_id,
        world_zone_id: side.world_zone_id,
        position: #(
          start_place.x(marker) +. 3.0,
          start_place.y(marker),
          start_place.z(marker),
        ),
        places: ["drusera_portals"],
        stands: [],
      ),
    )
  assert portals(play.seen, side.portal) == [] as "no portal before the accept"

  // The communicator's call, and the accept beside the portal.
  let #(_, have) =
    quest_bot.mention(
      game: play.game,
      have: play.have,
      read: played_wire_support.reading(play.time),
      quest_id: side.quest_id,
    )
  let #(accepted, have) =
    quest_bot.accept(
      game: play.game,
      have:,
      read: played_wire_support.reading(play.time),
      quest_id: side.quest_id,
    )
  let play =
    played_wire_support.read_on(
      played_wire_support.Play(
        ..play,
        have:,
        seen: list.append(play.seen, accepted.frames),
      ),
    )
  assert played_wire_support.told_state(play.seen, side.quest_id, 1)
    as "the quest is accepted"
  assert !played_wire_support.told_state(play.seen, side.quest_id, 2)
    as "it is not done beside the portal"
  let assert [portal] = portals(play.seen, side.portal)
    as "the accept shows the portal"

  // Two presses before the move starts give one change of world.
  let assert Ok(press) =
    client_activate_unit.encode(ClientActivateUnit(unit_id: portal))
    as "the 0x00B3 encodes"
  list.each([1, 2], fn(_) {
    game_client.send_world(
      game: play.game,
      message_id: client_activate_unit.message_id,
      body: press,
    )
  })
  let #(play, arrived) = crossed(play, to: side.story_world, at: side.landing)
  game_client.send_world(
    game: play.game,
    message_id: terrain_loaded.message_id,
    body: loaded(side.story_zone),
  )
  let play =
    played_wire_support.read_on(played_wire_support.Play(..play, seen: arrived))
  assert played_wire_support.told_state(play.seen, side.quest_id, 2)
    as "the arrival counts the last goal, with no move sent"

  // A logout in the story world: the login is at the saved place, on the pod.
  game_client.close(play.game)
  login_support.await_no_game_connection(started)
  let game =
    game_wire_support.connected_again(
      started:,
      port: login_support.ports(started).game_port,
      number: 1,
      character_id: play.character,
    )
  game_wire_support.send_play(game:, character_id: play.character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: game_client.entry_ended)
  let #(settled, have) = read_settled(time: play.time, game:, have:)
  let seen = list.append(entry, settled)
  let own = game_client.unit_create_player_in(frames: seen)
  assert game_wire_support.player_stands_at(
    frames: seen,
    place: quest_plan_support.place_of(side.landing),
  )
    as "the login is where the player left"
  let play =
    played_wire_support.Play(..play, game:, have:, seen:, player: own.unit_id)
  game_client.send_world(
    game: play.game,
    message_id: terrain_loaded.message_id,
    body: loaded(side.story_zone),
  )
  let play = played_wire_support.read_on(play)

  // A step off the pod and on again leads to the side's own capital.
  let pod = quest_plan_support.place_of(side.landing)
  let #(play, _) =
    played_wire_support.moved(
      play,
      #(start_place.x(pod) +. 5.0, start_place.y(pod), start_place.z(pod)),
      4000,
    )
  game_client.move_to(
    game: play.game,
    clock: 5000,
    x: start_place.x(pod),
    y: start_place.y(pod),
    z: start_place.z(pod),
  )
  let #(_, _) = crossed(play, to: side.world_id, at: side.marker)
  login_support.stop(started)
}

/// The one change of world the server writes next, to `to`, and the frames from it on: the
/// player stands at the WorldLocation2 row `at`.
fn crossed(play: Play, to to: Int, at at: Int) -> #(Play, List(Frame)) {
  let #(arrived, have) =
    game_wire_support.changed_to(
      world_id: to,
      time: play.time,
      game: play.game,
      have: play.have,
    )
  assert game_wire_support.player_stands_at(
    frames: arrived,
    place: quest_plan_support.place_of(at),
  )
    as "at the place"
  #(played_wire_support.Play(..play, have:), arrived)
}

fn loaded(story_zone: Int) -> BitArray {
  let assert Ok(body) =
    terrain_loaded.encode(TerrainLoaded(world_zone_id: story_zone))
    as "the 0x00F2 encodes"
  body
}

/// The unit ids of the creates of the portal among the frames.
fn portals(frames: List(Frame), creature: Int) -> List(Int) {
  game_wire_support.creates(frames:, decode: unit_create_portal.decode)
  |> list.filter(fn(unit) { unit.creature_id == creature })
  |> list.map(fn(unit) { unit.unit_id })
}
