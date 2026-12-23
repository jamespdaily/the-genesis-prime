//// A grid craft on the whole server: a level 10 Technologist clicks a crafting station, starts a
//// craft of a grid recipe (0x0851), adds an additive (0x084A), logs out and in again, is told the
//// craft it holds (0x0854) and finishes it (0x0850), then starts another and abandons it (0x084D),
//// over real sockets, a real database and the content load's spawn. The station is Creature2 21793
//// (station -1, any tradeskill), the world database's spawn 2516 in World 51, area 21
//// (`test/fixture/world_data_station`). Expected values come from these places.
//// - `opcode.0x851`, `opcode.0x84a`, `opcode.0x850`, `opcode.0x84d` and `opcode.0x854`: the
////   messages, the finish being a cast of Spell4 70386 (castTime 2500 ms) of the client's own.
//// - `opcode.0x854.resume`: a new login holds no craft until 0x854 gives it one.
//// - Text 729059 and 581643: the materials leave at the start and do not come back.
//// - TradeskillSchematic2 272: tradeskill 16, tier 1, 4 of 14781 (material 11) and 4 of 14974
////   (material 100) for 4 of Item2 14840; its variants' circles (centres (2.5, -1.0) and (1.0,
////   -3.5), radius 1.0) hold no point within 0.4 of (1, 0), where additive 39 (Item2 18022,
////   radius 0.4) lands the marker, so the finish makes the base recipe. TradeskillTier gives
////   craftXp 10.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/float32
import genesis_prime/data/message/tradeskill_additive_add.{TradeskillAdditiveAdd}
import genesis_prime/data/message/tradeskill_craft_abandon.{
  TradeskillCraftAbandon,
}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_current_craft
import genesis_prime/data/message/tradeskill_grid_craft.{TradeskillGridCraft}
import genesis_prime/data/message/tradeskill_grid_finish.{TradeskillGridFinish}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldTradeskill}
import gleam/dynamic/decode
import gleam/float
import gleam/list
import platform/store/account_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  await_settled, in_select, only_object_unit, read_settled, send_play,
}
import support/login_support
import support/path_unlock_support
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data_station"

/// The station's place, the world database's spawn 2516: World 51, area 21.
const station_place = #(4205.015, -1041.89, -3980.783)

/// The kind of the click on a crafting station (`0x140479560.station_kind`).
const station_kind = 44

const schematic = 272

const output_item = 14_840

const additive_item = 18_022

const tradeskill = 16

/// Spell4 70386's castTime.
const cast_ms = 2500

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

fn run(
  pool pool: pog.Connection,
  sql sql: String,
  params params: List(Int),
) -> Nil {
  let assert Ok(_) =
    list.fold(params, pog.query(sql), fn(query, param) {
      pog.parameter(query, pog.int(param))
    })
    |> pog.execute(pool)
    as "the seed row was stored"
  Nil
}

/// The character's satchel counts, its bags' Item2 and counts, its credits and its craft rows.
fn stored(
  pool pool: pog.Connection,
  character character: Int,
) -> #(List(#(Int, Int)), List(#(Int, Int)), Int, Int) {
  let rows = fn(sql: String) {
    let assert Ok(returned) =
      pog.query(sql)
      |> pog.parameter(pog.int(character))
      |> pog.returning({
        use first <- decode.field(0, decode.int)
        use second <- decode.field(1, decode.int)
        decode.success(#(first, second))
      })
      |> pog.execute(pool)
      as "the rows were read"
    returned.rows
  }
  let satchel =
    rows(
      "select material_id, count from character_supply_satchel where character_id = $1 and count > 0 order by 1",
    )
  let bags =
    rows(
      "select item2_id, stack_count from character_item where character_id = $1 and location = 1 order by bag_index",
    )
  let assert [#(credits, crafts)] =
    rows(
      "select (select amount from character_currency where character_id = $1 and currency_type_id = 1)::int, (select count(*) from character_current_craft where character_id = $1)::int",
    )
  #(satchel, bags, credits, crafts)
}

/// The 0x854s among the frames: the recipe, the additive count and the marker.
fn crafts(frames frames: List(Frame)) -> List(#(Int, Int, Float, Float)) {
  list.map(
    bot_frames.decoded(
      frames,
      tradeskill_current_craft.message_id,
      tradeskill_current_craft.decode,
    ),
    fn(message) {
      let assert Ok(x) = float32.bits(number: message.marker_x)
      let assert Ok(y) = float32.bits(number: message.marker_y)
      let assert Ok(x) = float32.value(bits: x)
      let assert Ok(y) = float32.value(bits: y)
      #(message.schematic_id, message.additive_count, x, y)
    },
  )
}

/// Sends the message and waits for the 0x854 it answers.
fn answered(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  message_id message_id: Int,
  body body: BitArray,
) -> #(List(Frame), BitArray) {
  game_client.send_world(game:, message_id:, body:)
  await_settled(time:, game:, have:, what: "the 0x0854", found: fn(frames) {
    list.contains(ids(frames:), tradeskill_current_craft.message_id)
  })
}

fn start_body(station station: Int) -> BitArray {
  let assert Ok(body) =
    tradeskill_grid_craft.encode(TradeskillGridCraft(
      client_cast_id: 0,
      station_unit_id: station,
      schematic_id: schematic,
      count: 1,
      catalyst_item2_id: 0,
    ))
    as "the 0x0851 encodes"
  body
}

/// The character plays and the station's unit id is read from its entry.
fn enter(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(Int, List(Frame), BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let frames = list.append(entry, settled)
  #(only_object_unit(frames:), frames, have)
}

// Whole server: a grid craft started, moved by an additive, resumed after a logout and finished, and a second one abandoned, over real connections and a real database, which no layer below holds
pub fn a_player_resumes_a_grid_craft_after_a_relog_and_abandons_another_on_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let port = login_support.ports(started).game_port
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 21,
    position: #(station_place.0 +. 3.0, station_place.1, station_place.2),
  )
  // The materials of two crafts, the recipe known, the tradeskill active and 100 credits.
  run(
    pool:,
    sql: "insert into character_supply_satchel (character_id, material_id, count) values ($1, 11, $2)",
    params: [character, 8],
  )
  run(
    pool:,
    sql: "insert into character_supply_satchel (character_id, material_id, count) values ($1, 100, $2)",
    params: [character, 8],
  )
  run(
    pool:,
    sql: "insert into character_schematic (character_id, tradeskill_schematic2_id) values ($1, $2)",
    params: [character, schematic],
  )
  run(
    pool:,
    sql: "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, $2, 0, true)",
    params: [character, tradeskill],
  )
  run(
    pool:,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    params: [character, 100],
  )
  let #(station, entry, have) = enter(time:, game:, character:)
  assert crafts(frames: entry) == [] as "no craft is held yet"
  game_client.click(game:, unit_id: station, kind: station_kind)
  let #(_, have) = read_settled(time:, game:, have:)
  let #(begun, have) =
    answered(
      time:,
      game:,
      have:,
      message_id: tradeskill_grid_craft.message_id,
      body: start_body(station:),
    )
  assert crafts(frames: begun) == [#(schematic, 0, 0.0, 0.0)]
    as "the craft begins with its marker in the middle"
  assert stored(pool:, character:) == #([#(11, 4), #(100, 4)], [], 100, 1)
    as "the materials left and the craft is stored"
  let assert Ok(add) =
    tradeskill_additive_add.encode(TradeskillAdditiveAdd(
      station_unit_id: station,
      additive_item2_id: additive_item,
      catalyst_item2_id: 0,
    ))
    as "the 0x084A encodes"
  let #(moved, _) =
    answered(
      time:,
      game:,
      have:,
      message_id: tradeskill_additive_add.message_id,
      body: add,
    )
  let assert [#(id, 1, x, y)] = crafts(frames: moved)
    as "one additive added to the craft"
  assert id == schematic
  let dx = x -. 1.0
  let assert Ok(distance) = float.square_root(dx *. dx +. y *. y)
  assert distance <=. 0.4001 as "within the additive's radius of its vector"
  assert stored(pool:, character:).2 == 93 as "the additive's price left"
  // A logout and a login again: the craft is told, at the same place.
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: store.AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(station, again, have) = enter(time:, game: next, character:)
  assert crafts(frames: again) == [#(schematic, 1, x, y)]
    as "the login tells the craft it holds"
  game_client.click(game: next, unit_id: station, kind: station_kind)
  let #(_, have) = read_settled(time:, game: next, have:)
  let assert Ok(finish) =
    tradeskill_grid_finish.encode(TradeskillGridFinish(
      client_cast_id: 7,
      station_unit_id: station,
      schematic_id: schematic,
    ))
    as "the 0x0850 encodes"
  game_client.send_world(
    game: next,
    message_id: tradeskill_grid_finish.message_id,
    body: finish,
  )
  let #(_, have) =
    await_settled(
      time:,
      game: next,
      have:,
      what: "the finish cast's 0x07FD",
      found: fn(frames) { list.contains(ids(frames:), 0x07FD) },
    )
  driven_time.advance(time:, ms: cast_ms)
  let #(finished, have) =
    await_settled(
      time:,
      game: next,
      have:,
      what: "the finish's 0x0853",
      found: fn(frames) { list.contains(ids(frames:), 0x0853) },
    )
  let assert [result] =
    bot_frames.decoded(finished, 0x0853, tradeskill_craft_result.decode)
    as "one result for the finish"
  assert #(result.pass, result.schematic_id, result.item2_id, result.experience)
    == #(1, schematic, output_item, 10)
    as "pass 1 of the base recipe and its tier's experience"
  assert stored(pool:, character:)
    == #([#(11, 4), #(100, 4)], [#(output_item, 4)], 93, 0)
    as "the item is given, no material leaves and no craft is stored"
  assert account_store_support.tradeskills_of(pool:, character_id: character)
    == [HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True)]
    as "the experience is saved"
  // A second craft, abandoned.
  let #(second, have) =
    answered(
      time:,
      game: next,
      have:,
      message_id: tradeskill_grid_craft.message_id,
      body: start_body(station:),
    )
  assert crafts(frames: second) == [#(schematic, 0, 0.0, 0.0)]
  let assert Ok(abandon) =
    tradeskill_craft_abandon.encode(TradeskillCraftAbandon)
    as "the 0x084D encodes"
  let #(cleared, _) =
    answered(
      time:,
      game: next,
      have:,
      message_id: tradeskill_craft_abandon.message_id,
      body: abandon,
    )
  assert crafts(frames: cleared) == [#(0, 0, 0.0, 0.0)]
    as "0x854 with schematic 0 clears the client's craft"
  assert stored(pool:, character:) == #([], [#(output_item, 4)], 93, 0)
    as "the second craft's materials do not come back"
  game_client.close(game: next)
  login_support.stop(started)
}
