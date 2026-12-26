//// A visit of another player's home on the whole server, over two real sockets and a real
//// database: an owner places a chair, a second player visits by the owner's name, sees the chair
//// and sits on it, the owner leaves, and the visitor takes Teleport Home. Expected values come
//// from these places.
//// - `opcode.0x531`, `opcode.0x52e`: the visit names its one target; the way home has no body.
//// - `opcode.0x4df`, `opcode.0x4df.foreign`: the residence record names whose home the client
////   is shown.
//// - `opcode.0x4e6.visitor`, `opcode.0x53a`: a visitor's client reports the props it loads, and
////   the unit stands for every player of the plot.
//// - HousingDecorInfo 49 is a chair, Creature2 65812, at the place a real client reported for
////   it (`opcode.0x14e`: the sit's answer is a 0x08CF with the chair's unit).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import character/world_entry_support
import genesis_prime/data/message/chair_sit_request.{ChairSitRequest}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor_prop_report.{
  HousingDecorPropReport,
}
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/take_me_home_request.{TakeMeHomeRequest}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_seat_set.{UnitSeatSet}
import genesis_prime/data/message/visit_home_request.{VisitHomeRequest}
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/list
import gleam/result
import platform/store/craft_store_support
import pog
import support/character_support
import support/character_tables
import support/decor_entry_support
import support/driven_time
import support/game_wire_support.{
  await_settled, destroyed_units, read_settled, send_play,
}
import support/login_support
import tools/owned_test
import unit/cast/cast_support

/// Where the client reported the chair's prop, beside which the visitor stands to sit.
const chair_at = #(1491.9940185546875, -715.3342895507812, 1429.9998779296875)

/// A new player of the server saved on its own plot, holding a residence: the connection, the
/// character and the residence id.
fn on_its_plot(
  started started: login_support.Started,
  pool pool: pog.Connection,
  number number: Int,
  name name: String,
) -> #(Game, Int, Int) {
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number:,
      character_name: name,
      class_id: 4,
      level: 14,
    )
  let plot = world_entry_support.skyplot_place()
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: start_place.world_id(plot),
    world_zone_id: start_place.world_zone_id(plot),
    position: game_wire_support.skyplot_entry,
  )
  let residence_id =
    character_support.give_residence(
      pool:,
      character_id: character,
      housing_property_info_id: 35,
    )
  #(game, character, residence_id)
}

/// The residence ids of the 0x04DF records among the frames.
fn residences_of(frames frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(
    frames,
    housing_residences.message_id,
    housing_residences.decode,
  )
  |> list.flat_map(fn(message) { message.residences })
  |> list.map(fn(record) { record.residence_id })
}

/// The unit ids of the chairs the frames create.
fn chairs_of(frames frames: List(Frame)) -> List(Int) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0262 ->
        unit_create_static.decode(frame.body) |> result.replace_error(Nil)
      _ -> Error(Nil)
    }
  })
  |> list.filter(fn(created) { created.creature_id == 65_812 })
  |> list.map(fn(created) { created.unit_id })
}

/// The report a client sends once it has loaded the chair's prop.
fn reports_chair(
  game game: Game,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
) -> Nil {
  let report =
    HousingDecorPropReport(
      ..decor_entry_support.prop_report(
        realm: 1,
        residence_id:,
        decor_id:,
        info: 49,
        state: 0,
      ),
      position_x: float32.to_bits(chair_at.0),
      position_y: float32.to_bits(chair_at.1),
      position_z: float32.to_bits(chair_at.2),
      rotation_y: float32.to_bits(0.7071065902709961),
      rotation_w: float32.to_bits(0.70710688829422),
    )
  let assert Ok(body) = housing_decor_prop_report.encode(report)
  game_client.send_world(
    game:,
    message_id: housing_decor_prop_report.message_id,
    body:,
  )
}

// Whole server: two clients, one map and the store; the visit, the home read after the join, the visitor's report, the sit and the way home cross both connections, the store and two maps
pub fn a_player_visits_an_owner_sits_on_their_chair_and_goes_home_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_home",
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(owner, owner_character, owners_home) =
    on_its_plot(started:, pool:, number: 1, name: "Bea Owner")
  let #(visitor, visiting_character, own_home) =
    on_its_plot(started:, pool:, number: 2, name: "Zed Qu")
  craft_store_support.seed(
    pool:,
    sql: "insert into residence_decor (residence_id, housing_decor_info_id, decor_type, plot_index, scale, position_x, position_y, position_z) select residence_id, $2, 4, 0, 1, 10, 0.5, 20 from residence where residence_id = $1",
    params: [owners_home, 49],
  )
  let assert [#(chair_decor, _)] =
    craft_store_support.pairs(
      pool:,
      character: owner_character,
      sql: "select d.decor_id::bigint, 0 from residence_decor d join residence r on r.residence_id = d.residence_id where r.character_id = $1",
    )

  // The owner plays on its plot and its client stands the chair.
  send_play(game: owner, character_id: owner_character)
  let #(_, owner_have) =
    await_settled(
      time:,
      game: owner,
      have: <<>>,
      what: "the owner's entry",
      found: game_client.entry_ended,
    )
  reports_chair(game: owner, residence_id: owners_home, decor_id: chair_decor)
  let #(_, _) =
    await_settled(
      time:,
      game: owner,
      have: owner_have,
      what: "the chair's unit",
      found: fn(frames) { chairs_of(frames:) != [] },
    )

  send_play(game: visitor, character_id: visiting_character)
  let #(entry, have) =
    await_settled(
      time:,
      game: visitor,
      have: <<>>,
      what: "the visitor's entry",
      found: game_client.entry_ended,
    )
  assert residences_of(frames: entry) == [own_home]
    as "the visitor starts on its own plot"

  let assert Ok(visit) =
    visit_home_request.encode(VisitHomeRequest(
      unused: 0,
      character_realm: 0,
      character_id: 0,
      character_name: "bea owner",
      community_realm: 0,
      community_id: 0,
      community_name: "",
    ))
  game_client.send_world(
    game: visitor,
    message_id: visit_home_request.message_id,
    body: visit,
  )
  let #(arrived, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the entry onto the owner's plot",
      found: game_client.entry_ended,
    )
  assert residences_of(frames: arrived) == []
    as "the entry's burst names no residence: the home is read once the player is in it"
  // The read's timer is due at once.
  driven_time.advance(time:, ms: 1)
  let #(visited, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the owner's home and its chair",
      found: fn(frames) { list.contains(residences_of(frames:), owners_home) },
    )
  assert residences_of(frames: visited) == [owners_home]
    as "the visitor is sent the owner's home alone"
  let assert [chair] = chairs_of(frames: list.append(arrived, visited))
    as "one chair stands"

  reports_chair(game: visitor, residence_id: owners_home, decor_id: chair_decor)
  let assert Ok(loaded) =
    terrain_loaded.encode(
      TerrainLoaded(
        world_zone_id: start_place.world_zone_id(
          world_entry_support.skyplot_place(),
        ),
      ),
    )
  game_client.send_world(
    game: visitor,
    message_id: terrain_loaded.message_id,
    body: loaded,
  )
  game_client.move_to(
    game: visitor,
    clock: 1000,
    x: chair_at.0 +. 1.0,
    y: chair_at.1,
    z: chair_at.2,
  )
  let #(_, have) = read_settled(time:, game: visitor, have:)
  let assert Ok(sit) =
    chair_sit_request.encode(ChairSitRequest(
      chair_unit_id: chair,
      always_zero: 0,
    ))
  game_client.send_world(
    game: visitor,
    message_id: chair_sit_request.message_id,
    body: sit,
  )
  let #(sat, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the sit's 0x08CF",
      found: fn(frames) { list.contains(cast_support.ids(frames:), 0x08CF) },
    )
  let assert [UnitSeatSet(chair_unit_id:, ..)] =
    bot_frames.decoded(sat, 0x08CF, unit_seat_set.decode)
  assert chair_unit_id == chair as "the visitor sits in the owner's chair"

  game_client.close(game: owner)
  let #(left, have) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the owner's unit leaving",
      found: fn(frames) { destroyed_units(frames:) != [] },
    )
  assert !list.contains(destroyed_units(frames: left), chair)
    as "the props stay while a player is on the plot"

  let assert Ok(home) = take_me_home_request.encode(TakeMeHomeRequest)
  game_client.send_world(
    game: visitor,
    message_id: take_me_home_request.message_id,
    body: home,
  )
  let #(back, _) =
    await_settled(
      time:,
      game: visitor,
      have:,
      what: "the visitor's own home",
      found: fn(frames) { list.contains(residences_of(frames:), own_home) },
    )
  assert chairs_of(frames: back) == [] as "the own plot has no chair"
  game_client.close(game: visitor)
  login_support.stop(started)
}
