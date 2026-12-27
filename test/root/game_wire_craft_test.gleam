//// A plain craft on the whole server: a level 10 player with Weaponsmithing clicks a crafting
//// station (0x07EA of kind 44), presses Craft for a recipe it knows (0x0852), waits out the
//// cast and is told the made item, over real sockets, a real database and the content load's
//// spawn. The station is Creature2 21793 (station -1, any tradeskill), the world database's spawn
//// 2516 in World 51, area 21 (`test/fixture/world_data_station`). Expected values come from these
//// places.
//// - `opcode.0x852`: the client casts Spell4 70386 (castTime 2500 ms) itself and sends its cast
////   id, the station's unit id, the schematic and the count; the server answers the press with
////   the cast's 0x07FD and takes nothing before the cast has run.
//// - `opcode.0x853` (reader 0x1400a4560): pass 1, the schematic, the output item and the
////   experience, sent once after the item frames, which a craft that ends without its go
////   replaces with pass 0.
//// - TradeskillSchematic2 1243: tradeskill 16, tier 1, flags 8 (plain), 10 metal and 4 cloth
////   (the satchel's materials 11 and 107) for 5 of Item2 14892; the tier 1 row of TradeskillTier
////   (tradeskill 16) gives craftXp 10.
//// - The satchel is taken first (the player holds 6 metal and 2 cloth there) and the bags give the
////   rest: this is a marked guess, as the character's rule test states.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client
import genesis_prime/data/message/achievement_update
import genesis_prime/data/message/item_added
import genesis_prime/data/message/professions_list
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/tradeskill_craft.{TradeskillCraft}
import genesis_prime/data/message/tradeskill_craft_result
import genesis_prime/data/message/tradeskill_update
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store.{AccountId, HeldTradeskill}
import gleam/list
import platform/store/account_store_support
import platform/store/craft_store_support
import pog
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  await_settled, only_object_unit, read_settled, send_play,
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

/// The client's id of its craft cast.
const craft_cast_id = 7

/// Spell4 70386's castTime.
const cast_ms = 2500

const schematic = 1243

const output_item = 14_892

const metal_item = 14_781

const cloth_item = 14_982

const tradeskill = 16

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

/// A new player of the level beside a station on the whole server, on the world the station
/// spawns in, not yet played.
fn at_a_station(
  folder folder: String,
  place place: #(Float, Float, Float),
  level level: Int,
) -> #(
  driven_time.Time,
  login_support.Started,
  pog.Connection,
  game_client.Game,
  Int,
) {
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder:,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: "Zed Qu",
      class_id: 4,
      level:,
    )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 21,
    position: #(place.0 +. 3.0, place.1, place.2),
  )
  #(time, started, pool, game, character)
}

/// The character played into the world until it settles: the station's unit id and the bytes
/// read past.
fn played(
  time time: driven_time.Time,
  game game: game_client.Game,
  character character: Int,
) -> #(Int, BitArray) {
  send_play(game:, character_id: character)
  let #(entry, have) =
    game_client.read_until(game:, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, have) = read_settled(time:, game:, have:)
  #(only_object_unit(frames: list.append(entry, settled)), have)
}

/// The press of Craft for one of `schematic_id` at the station (0x0852).
fn press_craft(
  game game: game_client.Game,
  station station: Int,
  schematic_id schematic_id: Int,
) -> Nil {
  let assert Ok(press) =
    tradeskill_craft.encode(TradeskillCraft(
      client_cast_id: craft_cast_id,
      station_unit_id: station,
      schematic_id:,
      count: 1,
    ))
    as "the 0x0852 encodes"
  game_client.send_world(
    game:,
    message_id: tradeskill_craft.message_id,
    body: press,
  )
}

// Whole server: a click on a Crafting Station and the client's 0x0852 are answered with a 0x07FD and then, after the 2500 ms cast, a 0x0853 last, with the bags and the satchel as the store saved them, over one real connection, which no layer below holds
pub fn a_player_clicks_a_station_and_crafts_a_plain_recipe_on_the_whole_server_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(time, started, pool, game, character) =
    at_a_station(folder:, place: station_place, level: 10)
  // 6 metal and 2 cloth in the satchel, 4 metal and 2 cloth in the bags (the recipe needs 10 and
  // 4), the recipe known, and Weaponsmithing (16) active with no experience.
  craft_store_support.seed(
    pool:,
    sql: "insert into character_supply_satchel (character_id, material_id, count) values ($1, 11, $2)",
    params: [character, 6],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_supply_satchel (character_id, material_id, count) values ($1, 107, $2)",
    params: [character, 2],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 0, 4, 0)",
    params: [character, metal_item],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 1, 2, 0)",
    params: [character, cloth_item],
  )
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
  let #(station, have) = played(time:, game:, character:)
  let held_before = craft_store_support.bags(pool:, character:)
  assert held_before == [#(metal_item, 4), #(cloth_item, 2)]
    as "the bags hold the seeded metal and cloth only"
  // The click opens the client's own window: the server writes nothing.
  game_client.click(game:, unit_id: station, kind: station_kind)
  let #(opened, have) = read_settled(time:, game:, have:)
  assert opened == []
    as "opcode.0x7ea: the client opens its own crafting window, so nothing is written"
  // The press of Craft: one 0x07FD under the client's own cast id, and nothing taken yet.
  press_craft(game:, station:, schematic_id: schematic)
  let #(started_cast, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the craft cast's 0x07FD",
      found: fn(frames) { list.contains(ids(frames:), 0x07FD) },
    )
  let assert [confirmed] =
    bot_frames.decoded(started_cast, 0x07FD, spell_cast_confirmed.decode)
    as "opcode.0x852: one 0x07FD answers the press"
  assert confirmed.client_cast_id == craft_cast_id
    as "it answers under the client's own cast id"
  assert !list.contains(ids(frames: started_cast), 0x0853)
    as "no result before the cast has run"
  driven_time.advance(time:, ms: cast_ms - 1)
  let #(early, have) = read_settled(time:, game:, have:)
  assert !list.contains(ids(frames: early), 0x0853)
    && craft_store_support.bags(pool:, character:) == held_before
    && craft_store_support.satchel(pool:, character:) == [#(11, 6), #(107, 2)]
    as "Spell4 70386's castTime is 2500: nothing is taken or told before it has run"
  driven_time.advance(time:, ms: 1)
  let #(crafted, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the craft's 0x0853",
      found: fn(frames) { list.contains(ids(frames:), 0x0853) },
    )
  let assert [result] =
    bot_frames.decoded(crafted, 0x0853, tradeskill_craft_result.decode)
    as "opcode.0x853: one result for the craft"
  assert #(result.pass, result.schematic_id, result.item2_id, result.experience)
    == #(1, schematic, output_item, 10)
    as "pass 1, for the recipe, the output Item2 14892 and the tier 1 row's experience 10"
  assert list.last(ids(frames: crafted)) == Ok(0x0853)
    as "the 0x0853 is the last of the craft's frames"
  assert list.contains(ids(frames: crafted), tradeskill_update.message_id)
    as "the experience is told in the tradeskill's 0x0860"
  assert craft_store_support.bags(pool:, character:) == [#(output_item, 5)]
    as "the bags' metal and cloth were taken and 5 of the output were given"
  assert craft_store_support.satchel(pool:, character:) == []
    as "the satchel's 6 metal and 2 cloth were taken first"
  assert account_store_support.tradeskills_of(pool:, character_id: character)
    == [
      account_store_support.cooking,
      HeldTradeskill(tradeskill_id: tradeskill, experience: 10, active: True),
    ]
    as "the tradeskill holds the experience of the craft"
  game_client.close(game:)
  login_support.stop(started)
}

/// Recipe 270 (tradeskill 16, flags 9) makes Item2 14838 from 4 of Item2 14781; achievement 1471
/// is craft 3 of it, and reward row 162 gives it recipe 2954.
const third_recipe = 270

// Whole server: the third craft of an item is told by three saves in order, the craft's 0x0853, then the 0x00AF of achievement 1471, then the 0x085F of its reward recipe, over one real connection and database, which no layer below holds
pub fn a_third_craft_completes_and_teaches_over_the_wire_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(time, started, pool, game, character) =
    at_a_station(folder:, place: station_place, level: 10)
  craft_store_support.seed(
    pool:,
    sql: "insert into character_supply_satchel (character_id, material_id, count) values ($1, 11, $2)",
    params: [character, 4],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_tradeskill (character_id, tradeskill_id, experience, active) values ($1, $2, 0, true)",
    params: [character, tradeskill],
  )
  // Two crafts counted already.
  craft_store_support.seed(
    pool:,
    sql: "insert into character_achievement (character_id, achievement_id, word_a, word_b, completed_filetime) values ($1, 1471, $2, 0, 0)",
    params: [character, 2],
  )
  let #(station, have) = played(time:, game:, character:)
  game_client.click(game:, unit_id: station, kind: station_kind)
  let #(_, have) = read_settled(time:, game:, have:)
  press_craft(game:, station:, schematic_id: third_recipe)
  let #(_, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the craft cast's 0x07FD",
      found: fn(frames) { list.contains(ids(frames:), 0x07FD) },
    )
  driven_time.advance(time:, ms: cast_ms)
  let #(crafted, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the reward recipe's 0x085F",
      found: fn(frames) { list.contains(ids(frames:), 0x085F) },
    )
  assert list.filter(ids(frames: crafted), fn(id) {
      list.contains([0x0853, 0x00AF, 0x085F], id)
    })
    == [0x0853, 0x00AF, 0x085F]
    as "the craft, then the achievement, then the recipe"
  let assert [update] =
    bot_frames.decoded(crafted, 0x00AF, achievement_update.decode)
    as "one 0x00AF"
  assert list.any(update.entries, fn(entry) {
    entry.achievement_id == 1471
    && entry.word_a == 3
    && entry.completed_filetime != 0
  })
    as "achievement 1471 is complete at three crafts"
  let assert [taught] =
    bot_frames.decoded(crafted, 0x085F, schematic_learned.decode)
    as "one 0x085F"
  assert taught.tradeskill_schematic2_id == 2954 as "of recipe 2954"
  assert list.any(
    account_store_support.achievements_of(pool:, character_id: character),
    fn(row) { row.achievement_id == 1471 && row.word_a == 3 },
  )
    as "the achievement is stored"
  assert list.contains(
    account_store_support.recipes_of(pool:, character_id: character),
    2954,
  )
    as "and the recipe"
  game_client.close(game:)
  login_support.stop(started)
}

const engraving_folder = "test/fixture/world_data_engraving"

/// The Runecrafting Station's place, the world database's spawn 3740: World 51, area 21.
const engraving_place = #(4183.755, -1046.012, -4024.429)

/// The kind of the click on an engraving station (`0x140479560.engraving_kind`).
const engraving_kind = 79

/// Recipe 3516 of Runecrafting: 1 of Item2 78240 from 2 of the sign 78089 and 1 of the
/// fragment 78096.
const rune_recipe = 3516

const rune_item = 78_240

/// Whether the frames of an entry list the rune (0x111) and Runecrafting (0x856).
fn holds_the_rune_and_runecrafting(frames frames: List(Frame)) -> Bool {
  let runecrafting =
    bot_frames.decoded(
      frames,
      professions_list.message_id,
      professions_list.decode,
    )
    |> list.any(fn(listed) {
      list.any(listed.professions, fn(entry) {
        entry.tradeskill_id == 22 && entry.active == 1
      })
    })
  let rune =
    bot_frames.decoded(frames, item_added.message_id, item_added.decode)
    |> list.any(fn(added) { added.held_item.item.item_id == rune_item })
  runecrafting && rune
}

// Whole server: a level 15 player's click on a Runecrafting Station, the craft cast, the 0x0852 and the store give a rune that is there after a new login, over real sockets and a real database, which no layer below joins
pub fn a_player_makes_a_rune_at_an_engraving_station_and_keeps_it_over_a_new_login_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(time, started, pool, game, character) =
    at_a_station(folder: engraving_folder, place: engraving_place, level: 15)
  craft_store_support.seed(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 0, 2, 0)",
    params: [character, 78_089],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 1, 1, 0)",
    params: [character, 78_096],
  )
  let #(station, have) = played(time:, game:, character:)
  game_client.click(game:, unit_id: station, kind: engraving_kind)
  let #(opened, have) = read_settled(time:, game:, have:)
  assert opened == [] as "the client opens its own engraving window"
  press_craft(game:, station:, schematic_id: rune_recipe)
  let #(_, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the craft cast's 0x07FD",
      found: fn(frames) { list.contains(ids(frames:), 0x07FD) },
    )
  driven_time.advance(time:, ms: cast_ms)
  let #(crafted, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the craft's 0x0853",
      found: fn(frames) { list.contains(ids(frames:), 0x0853) },
    )
  let assert [result] =
    bot_frames.decoded(crafted, 0x0853, tradeskill_craft_result.decode)
    as "opcode.0x853: one result for the craft"
  assert #(result.pass, result.schematic_id, result.item2_id, result.experience)
    == #(1, rune_recipe, rune_item, 0)
    as "pass 1, the rune, and no experience"
  assert craft_store_support.bags(pool:, character:) == [#(rune_item, 1)]
    as "the sign and the fragment are gone and the rune is in the bags"
  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let again =
    game_wire_support.in_select(
      started:,
      port: login_support.ports(started).game_port,
      account: AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  send_play(game: again, character_id: character)
  let #(entry, have) =
    game_client.read_until(game: again, have: <<>>, found: fn(frames) {
      game_client.entry_ended(frames)
    })
  let #(settled, _) = read_settled(time:, game: again, have:)
  assert holds_the_rune_and_runecrafting(list.append(entry, settled))
    as "after a new login the rune and Runecrafting are there"
  assert craft_store_support.bags(pool:, character:) == [#(rune_item, 1)]
  game_client.close(game: again)
  login_support.stop(started)
}
