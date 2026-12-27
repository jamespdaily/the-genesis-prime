//// A circuit craft on the whole server: a level 10 Weaponsmith clicks a crafting station, starts
//// a circuit recipe (0x0852 with cast id 0), is told the element of its socket (0x0854),
//// finishes it with a property of that element and no charge (0x084F) and wears the weapon,
//// over real sockets, a real database and the content load's spawn. The station is Creature2
//// 21793 (station -1, any tradeskill), the world database's spawn 2516 in World 51, area 21
//// (`test/fixture/world_data_station`). Expected values come from these places.
//// - `opcode.0x852`, `opcode.0x84f` and `opcode.0x854`: the messages, the finish being a cast
////   of Spell4 70386 (castTime 2500 ms) of the client's own.
//// - `opcode.0x854.circuit_words`: the rune word holds the version 1 and from bit 8 the group of
////   the socket: 1 Air, 2 Water, 3 Earth, 4 Fire, 5 Logic, 6 Life.
//// - `UnitProperty2.itemCraftingGroupFlagBitMask`: properties 32, 29, 47, 34, 37 and 5 are of
////   those groups.
//// - TradeskillSchematic2 5599: tradeskill 1, tier 1, 4 of 81821 (material 165) and 2 of 81866
////   (material 248) for Item2 81281, of one socket. TradeskillTier gives craftXp 10. Item2 84106
////   is a power core of level 8 (material 127).
//// - The client learns 5599 by itself at tier 1 (flags bit 0), which would change what every
////   test that learns tradeskill 1 is told, so the shared fixtures do not hold it: this test
////   plants it as a copy of the fixture row 5617.
//// - With no charge and a property of its element the failure chance is 0 (`0x140592140`), and
////   the cost is an eighth of the output's vendor price at the core's level (`0x1405a0660`).
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/character/tradeskill/circuit_craft
import genesis_prime/data/message/item_move.{ItemMove}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/tradeskill_circuit_finish.{
  type TradeskillCircuitFinish, TradeskillCircuitFinish,
}
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_current_craft
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{HeldTradeskill}
import genesis_prime/shared/tradeskill/circuit
import genesis_prime/shared/tradeskill/talent_bonus
import gleam/dict
import gleam/int
import gleam/list
import platform/store/account_store_support
import platform/store/craft_store_support
import pog
import support/character_support
import support/driven_time
import support/fixture_tables
import support/game_wire_support.{
  await_settled, only_object_unit, read_settled, send_play,
}
import support/login_support
import support/planted_table.{Integer}
import tools/owned_test
import unit/cast/cast_support

const folder = "test/fixture/world_data_station"

/// The station's place, the world database's spawn 2516: World 51, area 21.
const station_place = #(4205.015, -1041.89, -3980.783)

/// The kind of the click on a crafting station (`0x140479560.station_kind`).
const station_kind = 44

const schematic = 5599

const output_item = 81_281

const core_item = 84_106

const tradeskill = 1

/// Spell4 70386's castTime.
const cast_ms = 2500

const starting_credits = 100_000

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

/// The character's satchel counts, its credits and its craft rows.
fn stored(
  pool pool: pog.Connection,
  character character: Int,
) -> #(List(#(Int, Int)), Int, Int) {
  let satchel = craft_store_support.satchel(pool:, character:)
  let assert [#(credits, crafts)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select (select amount from character_currency where character_id = $1 and currency_type_id = 1)::int, (select count(*) from character_current_craft where character_id = $1)::int",
    )
  #(satchel, credits, crafts)
}

/// The finish of the recipe with a property of the socket group `group` and no charge.
fn finish_press(
  station station: Int,
  group group: Int,
) -> TradeskillCircuitFinish {
  let assert Ok(property) =
    dict.get(
      dict.from_list([
        #(1, 32),
        #(2, 29),
        #(3, 47),
        #(4, 34),
        #(5, 37),
        #(6, 5),
      ]),
      group,
    )
    as "one of the six groups"
  TradeskillCircuitFinish(
    client_cast_id: 7,
    station_unit_id: station,
    schematic_id: schematic,
    property_word: 0x0100000000000000 + property + 1,
    core_item2_id: core_item,
    split_step: 0,
    charges: [0, 0, 0, 0, 0],
  )
}

/// A level 10 Weaponsmith beside the station, holding the materials, the core, the recipe and
/// the credits.
fn crafter(
  started started: login_support.Started,
  pool pool: pog.Connection,
) -> #(game_client.Game, Int) {
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 1,
      level: 10,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 21,
    position: #(station_place.0 +. 3.0, station_place.1, station_place.2),
  )
  list.each([#(165, 4), #(248, 2), #(127, 1)], fn(material) {
    craft_store_support.seed(
      pool:,
      sql: "insert into character_supply_satchel (character_id, material_id, count) values ($1, $2, $3)",
      params: [character, material.0, material.1],
    )
  })
  craft_store_support.seed(
    pool:,
    sql: "insert into character_schematic (character_id, tradeskill_schematic2_id) values ($1, $2)",
    params: [character, schematic],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, $2, 0, true)",
    params: [character, tradeskill],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    params: [character, starting_credits],
  )
  #(game, character)
}

/// Plays the character: what the entry writes, the station's unit and the bytes not read.
fn entered(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(List(Frame), Int, BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  let frames = list.append(entry, settled)
  #(frames, only_object_unit(frames:), have)
}

/// Starts the recipe at the station: the element group of its socket, and the bytes not read.
fn start_circuit(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  station station: Int,
) -> #(Int, BitArray) {
  let assert Ok(start) =
    tradeskill_craft.encode(TradeskillCraft(
      client_cast_id: 0,
      station_unit_id: station,
      schematic_id: schematic,
      count: 1,
    ))
    as "the 0x0852 encodes"
  game_client.send_world(
    game:,
    message_id: tradeskill_craft.message_id,
    body: start,
  )
  let #(begun, have) =
    await_settled(time:, game:, have:, what: "the 0x0854", found: fn(frames) {
      list.contains(ids(frames:), tradeskill_current_craft.message_id)
    })
  let assert [current] =
    bot_frames.decoded(
      begun,
      tradeskill_current_craft.message_id,
      tradeskill_current_craft.decode,
    )
    as "one 0x0854"
  assert current.schematic_id == schematic
  assert current.circuit_rune_word % 256 == 1 as "the version"
  let group = current.circuit_rune_word / 256
  assert group >= 1 && group <= 6 as "one socket, one element"
  #(group, have)
}

/// Finishes the craft held to the end of its cast: what the server writes up to the result.
fn finish_circuit(
  time time: driven_time.Time,
  game game: game_client.Game,
  have have: BitArray,
  station station: Int,
  group group: Int,
) -> #(List(Frame), BitArray) {
  let assert Ok(finish) =
    tradeskill_circuit_finish.encode(finish_press(station:, group:))
    as "the 0x084F encodes"
  game_client.send_world(
    game:,
    message_id: tradeskill_circuit_finish.message_id,
    body: finish,
  )
  let #(_, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the finish cast's 0x07FD",
      found: fn(frames) { list.contains(ids(frames:), 0x07FD) },
    )
  driven_time.advance(time:, ms: cast_ms)
  await_settled(
    time:,
    game:,
    have:,
    what: "the finish's 0x0853",
    found: fn(frames) { list.contains(ids(frames:), 0x0853) },
  )
}

// Whole server: a circuit weapon started by 0x852, finished by 0x84f and worn, over real connections and a real database, which no layer below holds
pub fn a_player_makes_and_wears_a_circuit_weapon_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.added(
    table: "TradeskillSchematic2",
    copy_of: 5617,
    id: schematic,
    with: [
      #("tier", Integer(1)),
      #("item2IdOutput", Integer(output_item)),
      #("item2IdMaterial00", Integer(81_821)),
      #("item2IdMaterial01", Integer(81_866)),
    ],
  )
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(folder:, tables:, time:, tutorial: False)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) = crafter(started:, pool:)
  let #(_, station, have) = entered(time:, game:, character:)
  game_client.click(game:, unit_id: station, kind: station_kind)
  let #(_, have) = read_settled(time:, game:, have:)
  let #(group, have) = start_circuit(time:, game:, have:, station:)
  assert stored(pool:, character:) == #([#(127, 1)], starting_credits, 1)
    as "the materials left, the core and the credits stay"
  let press = finish_press(station:, group:)
  let assert Ok(shown) =
    circuit_craft.figures(
      tables:,
      output_item2_id: output_item,
      press:,
      socket_groups: group,
      entitlements: dict.new(),
      values: untalented(tables),
    )
    as "the window shows figures for the finish"
  assert shown.chance == 0.0 && shown.cost > 0
  let #(finished, have) = finish_circuit(time:, game:, have:, station:, group:)
  let assert [result] =
    bot_frames.decoded(finished, 0x0853, tradeskill_craft_result.decode)
    as "one result for the finish"
  assert #(result.pass, result.schematic_id, result.item2_id, result.experience)
    == #(1, schematic, output_item, 10)
  assert stored(pool:, character:) == #([], starting_credits - shown.cost, 0)
    as "the core and the cost are gone and no craft is stored"
  assert account_store_support.tradeskills_of(pool:, character_id: character)
    |> list.sort(fn(a, b) { int.compare(a.tradeskill_id, b.tradeskill_id) })
    == [
      HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True),
      account_store_support.cooking,
    ]
  let assert [#(bag_index, _)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select bag_index::int, item_guid::int from character_item where character_id = $1 and location = 1 and item2_id = 81281",
    )
    as "the weapon is in the bags"
  let assert Ok(wear) =
    item_move.encode(ItemMove(
      from: ItemPlace(location: 1, bag_index:),
      to: ItemPlace(location: 0, bag_index: 16),
    ))
    as "the 0x0182 encodes"
  game_client.send_world(game:, message_id: item_move.message_id, body: wear)
  let #(_, _) = read_settled(time:, game:, have:)
  assert craft_store_support.pairs(
      pool:,
      character:,
      sql: "select i.item2_id::int, c.core_item2_id::int from character_item i join crafted_item c using (item_guid) where i.character_id = $1 and i.location = 0 and i.bag_index = 16",
    )
    == [#(output_item, core_item)]
    as "the weapon is worn and keeps what it was made with"
  game_client.close(game:)
  login_support.stop(started)
}

/// A Weaponsmith's figures for its weapon with no talent.
fn untalented(tables tables: table_store.Tables) -> circuit.Values {
  circuit.values(
    tables: tables,
    bonuses: talent_bonus.none(),
    tradeskill_id: 1,
    output_type_id: 51,
  )
}

/// The id of the client's 0x84C.
const bonus_list = 0x084C

/// Weaponsmith's bonus 303 (kind 1, field damping), which the second tier offers and which holds
/// no maker's mark.
const field_damping = 303

// Whole server: a new order across the character, the store and the connection (the bonus list before the held craft, the craft saved with no maker), over real connections and a real database
pub fn a_player_crafts_with_picked_talents_test() -> Nil {
  use <- owned_test.run(60_000)
  use tables <- fixture_tables.added(
    table: "TradeskillSchematic2",
    copy_of: 5617,
    id: schematic,
    with: [
      #("tier", Integer(1)),
      #("item2IdOutput", Integer(output_item)),
      #("item2IdMaterial00", Integer(81_821)),
      #("item2IdMaterial01", Integer(81_866)),
    ],
  )
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(folder:, tables:, time:, tutorial: False)
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) = crafter(started:, pool:)
  craft_store_support.seed(
    pool:,
    sql: "insert into character_tradeskill_talent (character_id, tradeskill_id, tier_index, bonus_id) values ($1, $2, 1, $3)",
    params: [character, tradeskill, field_damping],
  )
  // The pick's list at the login, and a start at the station.
  let #(entry, station, have) = entered(time:, game:, character:)
  assert list.contains(ids(frames: entry), bonus_list)
    as "the list is told at login"
  game_client.click(game:, unit_id: station, kind: station_kind)
  let #(_, have) = read_settled(time:, game:, have:)
  let group = start_circuit(time:, game:, have:, station:).0
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  // The next login: the list comes before the held craft.
  let game =
    game_wire_support.connected_again(
      started:,
      port: login_support.ports(started).game_port,
      number: 1,
      character_id: character,
    )
  let #(entry, station, have) = entered(time:, game:, character:)
  assert list.filter(ids(frames: entry), list.contains(
      [bonus_list, tradeskill_current_craft.message_id],
      _,
    ))
    == [bonus_list, tradeskill_current_craft.message_id]
    as "0x084C, then 0x0854"
  game_client.click(game:, unit_id: station, kind: station_kind)
  let #(_, have) = read_settled(time:, game:, have:)
  let #(_, _) = finish_circuit(time:, game:, have:, station:, group:)
  assert craft_store_support.pairs(
      pool:,
      character:,
      sql: "select i.item2_id::int, c.crafter_character_id::int from character_item i join crafted_item c using (item_guid) where i.character_id = $1",
    )
    == [#(output_item, 0)]
    as "the weapon is saved with no maker"
  game_client.close(game:)
  login_support.stop(started)
}
