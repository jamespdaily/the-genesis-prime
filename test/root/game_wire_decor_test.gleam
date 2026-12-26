//// Housing decor on the whole server, over real sockets and a real database: an owner on its plot
//// buys a decor into the crate, uses a decor item from the bags and destroys a decor; and places,
//// moves and crates decor, turns edit mode on and reports a prop; each logs in again. Expected
//// values come from these places.
//// - `opcode.0x50b`, `opcode.0x4e7` and `opcode.0x4de`: the client's two messages and the
////   server's decor.
//// - `opcode.0x4df`: the entry's residence record gives the realm and the residence id the
////   client names its decor with.
//// - HousingDecorInfo 27 costs 5,000 credits; Item2 15082 is its decor item and stacks to 20.
//// - HousingPropertyInfo 35's place is WorldLocation2 17419.
//// - `opcode.0x53c`, `opcode.0x4ec` and `opcode.0x4e6`: edit mode, Crate All and a prop's report.
//// - `opcode.0x262.plug`, `opcode.0x53a`: the plot's building is a unit of type 15, and a
////   decor's prop stands as a unit the server names to the client by 0x053A. HousingDecorInfo 49
////   is a chair, Creature2 65812, and the place is the one a real client reported for it.
//// - `opcode.0x525`, `opcode.0x508`, `opcode.0x510` and `opcode.0x4e1`: the owner asks the plug
////   list, buys a house and replaces it. HousingPlotInfo 165 is the house plot. HousingPlugItem 295
////   costs 1 copper and loads World 1829, 367 costs 2,500 and loads World 1995, and 531, the
////   Construction Yard, loads World 3281.
//// Every wait is for bytes the server writes, with a deadline a passing test never reaches.

import bots/bot_frames
import bots/game_client.{type Game}
import character/world_entry_support
import genesis_prime/data/message/decor_entry.{type DecorEntry, DecorEntry}
import genesis_prime/data/message/float32
import genesis_prime/data/message/housing_decor
import genesis_prime/data/message/housing_decor_crate_all.{HousingDecorCrateAll}
import genesis_prime/data/message/housing_decor_item_use.{HousingDecorItemUse}
import genesis_prime/data/message/housing_decor_prop_report.{
  HousingDecorPropReport,
}
import genesis_prime/data/message/housing_decor_unit
import genesis_prime/data/message/housing_decor_update
import genesis_prime/data/message/housing_door_use.{HousingDoorUse}
import genesis_prime/data/message/housing_edit_mode.{HousingEditMode}
import genesis_prime/data/message/housing_plots
import genesis_prime/data/message/housing_plug_update
import genesis_prime/data/message/housing_residences
import genesis_prime/data/message/housing_vendor_list
import genesis_prime/data/message/housing_vendor_list_request.{
  HousingVendorListRequest,
}
import genesis_prime/data/message/relayed_movement.{Position}
import genesis_prime/data/message/unit_create_plug
import genesis_prime/data/message/unit_create_static
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/dynamic/decode
import gleam/list
import gleam/result
import platform/store/craft_store_support
import pog
import support/character_support
import support/character_tables
import support/decor_entry_support
import support/decor_rule_support
import support/driven_time
import support/game_wire_support.{await_settled, in_select, send_play}
import support/house_door_support.{type Door}
import support/login_support
import support/path_unlock_support
import tools/owned_test
import unit/cast/cast_support

const decor_item = 15_082

fn ids(frames frames: List(Frame)) -> List(Int) {
  cast_support.ids(frames:)
}

/// The decor of every 0x04DE among the frames.
fn decor_of(frames frames: List(Frame)) -> List(DecorEntry) {
  bot_frames.decoded(frames, housing_decor.message_id, housing_decor.decode)
  |> list.flat_map(fn(message) { message.decor })
}

/// The realm and the residence id of the player's own record in the entry's 0x04DF.
fn residence_of(frames frames: List(Frame)) -> #(Int, Int) {
  let assert [message] =
    bot_frames.decoded(
      frames,
      housing_residences.message_id,
      housing_residences.decode,
    )
    as "the entry names the residence once"
  let assert [record] = message.residences
  #(record.realm, record.residence_id)
}

/// Sends the message and waits for the 0x04DE it answers.
fn answered(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  body body: BitArray,
) -> #(List(Frame), BitArray) {
  sent(
    time:,
    game:,
    have:,
    message_id:,
    body:,
    what: "the 0x04DE",
    found: fn(frames) { list.contains(ids(frames:), housing_decor.message_id) },
  )
}

/// Sends the message and waits until the frames it brings hold what `found` looks for.
fn sent(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  message_id message_id: Int,
  body body: BitArray,
  what what: String,
  found found: fn(List(Frame)) -> Bool,
) -> #(List(Frame), BitArray) {
  game_client.send_world(game:, message_id:, body:)
  await_settled(time:, game:, have:, what:, found:)
}

/// The character plays and reads its entry.
fn enter(
  time time: driven_time.Time,
  game game: Game,
  character character: Int,
) -> #(List(Frame), BitArray) {
  send_play(game:, character_id: character)
  await_settled(
    time:,
    game:,
    have: <<>>,
    what: "the world entry",
    found: game_client.entry_ended,
  )
}

/// The character's credits, its stacks of the decor item and its decor rows.
fn stored(
  pool pool: pog.Connection,
  character character: Int,
) -> #(Int, List(Int), List(#(Int, Int))) {
  let assert [#(credits, _)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select (select amount from character_currency where character_id = $1 and currency_type_id = 1)::int, 0",
    )
  let assert Ok(stacks) =
    pog.query(
      "select stack_count::int from character_item where character_id = $1 and item2_id = $2",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(decor_item))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
  let decor =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select d.decor_id::bigint, d.housing_decor_info_id from residence_decor d join residence r on r.residence_id = d.residence_id where r.character_id = $1 order by d.decor_id",
    )
  #(credits, stacks.rows, decor)
}

/// A server and a new player of it standing on its own plot, holding a residence, 100,000
/// credits and two of the decor item: the server, its pool and port, the connection and the
/// character.
type Owner {
  Owner(
    time: driven_time.Time,
    started: login_support.Started,
    pool: pog.Connection,
    port: Int,
    game: Game,
    character: Int,
  )
}

fn owner_on_its_plot() -> Owner {
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: "test/fixture/world_data_home",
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
  craft_store_support.seed(
    pool:,
    sql: "insert into residence (character_id, housing_property_info_id) values ($1, $2)",
    params: [character, 35],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    params: [character, 100_000],
  )
  craft_store_support.seed(
    pool:,
    sql: "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, 60, 2, 0)",
    params: [character, decor_item],
  )
  Owner(time:, started:, pool:, port:, game:, character:)
}

// Whole server: the three new messages and the new entry message in a client flow no other test walks; the bytes, the real transaction and the relog need a socket and a database
pub fn the_owner_buys_uses_an_item_destroys_and_relogs_test() -> Nil {
  use <- owned_test.run(60_000)
  let Owner(time:, started:, pool:, port:, game:, character:) =
    owner_on_its_plot()
  let #(entry, have) = enter(time:, game:, character:)
  assert decor_of(frames: entry) == [] as "the crate is empty"
  let #(realm, residence_id) = residence_of(frames: entry)

  // Buy decor 27 into the crate.
  let #(bought, have) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_update.message_id,
      body: decor_entry_support.update_body(
        operation: 0,
        entry: decor_entry_support.crate_entry(
          realm:,
          residence_id:,
          decor_id: 0,
          info: 27,
          colour: 0,
        ),
      ),
    )
  let assert [first] = decor_of(frames: bought) as "one decor is told"
  assert first
    == decor_entry_support.crate_entry(
      realm:,
      residence_id:,
      decor_id: first.decor_id,
      info: 27,
      colour: 0,
    )
  assert list.contains(ids(frames: bought), 0x0919) as "the money is told"

  // Use one of the two items.
  let assert [#(guid, _)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select item_guid::bigint, 0 from character_item where character_id = $1 and item2_id = 15082",
    )
  let assert Ok(use_body) =
    housing_decor_item_use.encode(HousingDecorItemUse(item_guid: guid))
  let #(crated, have) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_item_use.message_id,
      body: use_body,
    )
  let assert [second] = decor_of(frames: crated)
  assert second.housing_decor_info_id == 27 && second.decor_id != first.decor_id

  // Destroy the first.
  let #(destroyed, _) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_update.message_id,
      body: decor_entry_support.update_body(operation: 2, entry: first),
    )
  assert decor_of(frames: destroyed)
    == [DecorEntry(..first, housing_decor_info_id: 0)]
    as "info id 0 removes the decor from the client's crate"
  assert stored(pool:, character:) == #(95_000, [1], [#(second.decor_id, 27)])
    as "5,000 credits, one of the stack and one decor left"

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: store.AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(again, _) = enter(time:, game: next, character:)
  assert decor_of(frames: again) == [second]
    as "the login sends the crate as the store holds it"
  game_client.close(game: next)
  login_support.stop(started)
}

// Whole server: edit mode, Crate All and the prop report in a client flow no other test walks; the bytes, the real transaction and the relog need a socket and a database
pub fn the_owner_places_moves_crates_all_and_relogs_test() -> Nil {
  use <- owned_test.run(60_000)
  let Owner(time:, started:, pool:, port:, game:, character:) =
    owner_on_its_plot()
  let #(entry, have) = enter(time:, game:, character:)
  let #(realm, residence_id) = residence_of(frames: entry)
  let changed = fn(have, operation, entry) {
    let #(frames, have) =
      answered(
        time:,
        game:,
        have:,
        message_id: housing_decor_update.message_id,
        body: decor_entry_support.update_body(operation:, entry:),
      )
    let assert [told] = decor_of(frames:) as "one decor is told"
    #(told, have)
  }
  let #(crated, have) =
    changed(
      have,
      0,
      decor_entry_support.crate_entry(
        realm:,
        residence_id:,
        decor_id: 0,
        info: 27,
        colour: 0,
      ),
    )
  let at = fn(x) {
    decor_entry_support.placed(
      entry: crated,
      decor_type: 4,
      x:,
      y: 5.0,
      z: -3.0,
    )
  }
  let #(placed, have) = changed(have, 1, at(10.0))
  assert placed == at(10.0) as "placed as it was sent"

  // Edit mode on and a prop's report ask for no answer; the move after them is taken.
  let assert Ok(edit) =
    housing_edit_mode.encode(HousingEditMode(
      residence_realm: realm,
      residence_id:,
      enabled: 1,
    ))
  game_client.send_world(
    game:,
    message_id: housing_edit_mode.message_id,
    body: edit,
  )
  let assert Ok(report) =
    housing_decor_prop_report.encode(decor_entry_support.prop_report(
      realm:,
      residence_id:,
      decor_id: residence_id,
      info: 0,
      state: 0,
    ))
  game_client.send_world(
    game:,
    message_id: housing_decor_prop_report.message_id,
    body: report,
  )
  let #(moved, have) = changed(have, 1, at(12.0))
  assert moved == at(12.0)

  let assert Ok(all) =
    housing_decor_crate_all.encode(HousingDecorCrateAll(
      residence_realm: realm,
      residence_id:,
    ))
  let #(emptied, have) =
    answered(
      time:,
      game:,
      have:,
      message_id: housing_decor_crate_all.message_id,
      body: all,
    )
  assert decor_of(frames: emptied) == [crated] as "the plot is in the crate"
  let #(again_placed, _) = changed(have, 1, at(20.0))
  assert again_placed == at(20.0)

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: store.AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(again, _) = enter(time:, game: next, character:)
  assert decor_of(frames: again) == [at(20.0)]
    as "the login sends the plot as the store holds it"
  game_client.close(game: next)
  login_support.stop(started)
}

/// Every message of the frames that this reader takes: several layouts share 0x0262.
fn creates(
  frames frames: List(Frame),
  decode decode: fn(BitArray) -> Result(a, e),
) -> List(a) {
  list.filter_map(frames, fn(frame) {
    case frame.message_id {
      0x0262 -> decode(frame.body) |> result.replace_error(Nil)
      _ -> Error(Nil)
    }
  })
}

// Whole server: a new message and a new order across the connection, the character, the map and the unit
pub fn a_decor_prop_stands_on_the_plot_after_the_client_reports_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let Owner(time:, pool:, game:, character:, ..) = owner_on_its_plot()
  craft_store_support.seed(
    pool:,
    sql: "insert into residence_decor (residence_id, housing_decor_info_id, decor_type, plot_index, scale, position_x, position_y, position_z) select residence_id, $2, 4, 0, 1, 10, 0.5, 20 from residence where character_id = $1",
    params: [character, 49],
  )
  let #(entry, have) = enter(time:, game:, character:)
  let assert [_building] =
    creates(frames: entry, decode: unit_create_plug.decode)
    as "the plot's building stands before the loading ends"
  let #(realm, residence_id) = residence_of(frames: entry)
  let assert [decor] = decor_of(frames: entry) as "the placed chair"
  let report =
    HousingDecorPropReport(
      ..decor_entry_support.prop_report(
        realm:,
        residence_id:,
        decor_id: decor.decor_id,
        info: 49,
        state: 0,
      ),
      position_x: float32.to_bits(1491.9940185546875),
      position_y: float32.to_bits(-715.3342895507812),
      position_z: float32.to_bits(1429.9998779296875),
      rotation_y: float32.to_bits(0.7071065902709961),
      rotation_w: float32.to_bits(0.70710688829422),
    )
  let assert Ok(body) = housing_decor_prop_report.encode(report)
  game_client.send_world(
    game:,
    message_id: housing_decor_prop_report.message_id,
    body:,
  )
  let #(stood, _) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the prop's unit and its 0x053A",
      found: fn(frames) {
        list.contains(ids(frames:), housing_decor_unit.message_id)
        && creates(frames:, decode: unit_create_static.decode) != []
      },
    )
  let assert [attached] =
    bot_frames.decoded(
      stood,
      housing_decor_unit.message_id,
      housing_decor_unit.decode,
    )
  let assert [chair] = creates(frames: stood, decode: unit_create_static.decode)
  assert #(
      attached.residence_realm,
      attached.residence_id,
      attached.decor_id,
      attached.unit_id,
    )
    == #(realm, residence_id, decor.decor_id, chair.unit_id)
  assert chair.creature_id == 65_812
  assert chair.tail.world_object_id == decor.decor_id
}

/// The message 0x0510 that places `plug` on the house plot for `price` copper.
fn placement_of(
  realm realm: Int,
  residence_id residence_id: Int,
  plug plug: Int,
  price price: Int,
) -> BitArray {
  let assert Ok(body) =
    housing_plug_update.encode(decor_rule_support.plug_placement(
      realm:,
      residence_id:,
      plug:,
      price:,
    ))
  body
}

/// The unit id and the plug world of every plot building among the frames.
fn buildings_of(frames frames: List(Frame)) -> List(#(Int, Int)) {
  creates(frames:, decode: unit_create_plug.decode)
  |> list.map(fn(building) { #(building.unit_id, building.world_id) })
}

/// The plug the house plot holds in every 0x04E1 among the frames.
fn house_plot_plugs(frames frames: List(Frame)) -> List(Int) {
  bot_frames.decoded(frames, housing_plots.message_id, housing_plots.decode)
  |> list.flat_map(fn(message) { message.plots })
  |> list.filter(fn(plot) { plot.plot_info_id == 165 })
  |> list.map(fn(plot) { plot.plug_item_id })
}

/// Sends the placement and waits for the new building.
fn built(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  body body: BitArray,
) -> #(List(Frame), BitArray) {
  sent(
    time:,
    game:,
    have:,
    message_id: housing_plug_update.message_id,
    body:,
    what: "the new building",
    found: fn(frames) { buildings_of(frames:) != [] },
  )
}

// Whole server: the new messages 0x0525, 0x0508 and 0x0510 across the connection, the character, the store and the map, and the relog of what they stored
pub fn a_home_owner_buys_a_house_and_sees_it_stand_test() -> Nil {
  use <- owned_test.run(60_000)
  let Owner(time:, started:, pool:, port:, game:, character:) =
    owner_on_its_plot()
  let #(entry, have) = enter(time:, game:, character:)
  let assert [#(yard, 3281)] = buildings_of(frames: entry)
    as "the Construction Yard stands"
  let #(realm, residence_id) = residence_of(frames: entry)

  let assert Ok(body) =
    housing_vendor_list_request.encode(HousingVendorListRequest(
      residence_realm: realm,
      residence_id:,
      kind: 0,
    ))
  let #(listed, have) =
    sent(
      time:,
      game:,
      have:,
      message_id: housing_vendor_list_request.message_id,
      body:,
      what: "the 0x0508",
      found: fn(frames) {
        list.contains(ids(frames:), housing_vendor_list.message_id)
      },
    )
  let assert [menu] =
    bot_frames.decoded(
      listed,
      housing_vendor_list.message_id,
      housing_vendor_list.decode,
    )
  assert list.length(menu.entries) == 18

  let #(bought, have) =
    built(
      time:,
      game:,
      have:,
      body: placement_of(realm:, residence_id:, plug: 295, price: 1),
    )
  let assert [#(house, 1829)] = buildings_of(frames: bought)
  assert house != yard
  assert house_plot_plugs(frames: bought) == [295]
  assert list.contains(ids(frames: bought), 0x0919) as "the money is told"

  let #(replaced, _) =
    built(
      time:,
      game:,
      have:,
      body: placement_of(realm:, residence_id:, plug: 367, price: 2500),
    )
  let assert [#(next_house, 1995)] = buildings_of(frames: replaced)
  assert next_house != house
  let order =
    list.filter(ids(frames: replaced), fn(id) {
      id == unit_destroyed.message_id || id == unit_create_plug.message_id
    })
  assert order == [unit_destroyed.message_id, unit_create_plug.message_id]
    as "the old house goes before the new one stands"
  let assert [gone] =
    bot_frames.decoded(
      replaced,
      unit_destroyed.message_id,
      unit_destroyed.decode,
    )
  assert gone.unit_id == house

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: store.AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(again, _) = enter(time:, game: next, character:)
  assert list.map(buildings_of(frames: again), fn(building) { building.1 })
    == [1995]
  assert house_plot_plugs(frames: again) == [367]
  let assert [#(97_499, _)] =
    craft_store_support.pairs(
      pool:,
      character:,
      sql: "select (select amount from character_currency where character_id = $1 and currency_type_id = 1)::int, 0",
    )
    as "1 and 2,500 copper paid"
  game_client.close(game: next)
  login_support.stop(started)
}

/// Sends the report of the door `decor_id` at `door`.
fn reports_door(
  game game: Game,
  realm realm: Int,
  residence_id residence_id: Int,
  decor_id decor_id: Int,
  door door: Door,
) -> Nil {
  let assert Ok(body) =
    housing_decor_prop_report.encode(house_door_support.report(
      realm:,
      residence_id:,
      decor_id:,
      info: house_door_support.house_295().door_decor,
      state: 0,
      door:,
    ))
  game_client.send_world(
    game:,
    message_id: housing_decor_prop_report.message_id,
    body:,
  )
}

/// The door each unit of a house door among the frames claims: its world object and socket.
fn doors_of(frames frames: List(Frame)) -> List(#(Int, Int)) {
  creates(frames:, decode: unit_create_static.decode)
  |> list.filter(fn(unit) { unit.creature_id == 72_338 })
  |> list.map(fn(unit) {
    #(unit.tail.world_object_id, unit.tail.world_socket_id)
  })
}

/// Where the 0x0638 among the frames puts the player.
fn moves_to(frames frames: List(Frame)) -> List(#(Float, Float, Float)) {
  bot_frames.decoded(frames, unit_movement.message_id, unit_movement.decode)
  |> list.filter_map(fn(movement) {
    case movement.commands {
      [Position(position), ..] -> Ok(game_client.standing(position))
      _ -> Error(Nil)
    }
  })
}

/// Presses a door of the residence and waits for the move.
fn uses_door(
  time time: driven_time.Time,
  game game: Game,
  have have: BitArray,
  realm realm: Int,
  residence_id residence_id: Int,
  to door: Door,
) -> BitArray {
  let assert Ok(body) =
    housing_door_use.encode(HousingDoorUse(
      residence_realm: realm,
      residence_id:,
    ))
  let #(frames, have) =
    sent(
      time:,
      game:,
      have:,
      message_id: housing_door_use.message_id,
      body:,
      what: "the move through the door",
      found: fn(frames) { moves_to(frames:) != [] },
    )
  let assert [place] = moves_to(frames:)
  assert game_wire_support.is_near(left: place, right: #(door.x, door.y, door.z))
    as "the player is at the other door's place"
  have
}

// Whole server: a new message (0x052F) across the connection, the character, the map and the unit, and the relog of the place it leaves the player at
pub fn a_home_owner_walks_into_the_house_and_out_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let Owner(time:, started:, pool:, port:, game:, character:) =
    owner_on_its_plot()
  let house = house_door_support.house_295()
  craft_store_support.seed(
    pool:,
    sql: "insert into residence_plug (residence_id, plot_index, housing_plug_item_id) select residence_id, 0, $2 from residence where character_id = $1",
    params: [character, house.plug],
  )
  // The player stands at the outside door.
  let plot = world_entry_support.skyplot_place()
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: start_place.world_id(plot),
    world_zone_id: start_place.world_zone_id(plot),
    position: #(house.outside.x, house.outside.y, house.outside.z),
  )
  let #(entry, have) = enter(time:, game:, character:)
  let #(realm, residence_id) = residence_of(frames: entry)
  let plain = house_door_support.plain_id(residence_id:)
  let top = house_door_support.top_bit_id(residence_id:)
  reports_door(
    game:,
    realm:,
    residence_id:,
    decor_id: plain,
    door: house.outside,
  )
  reports_door(game:, realm:, residence_id:, decor_id: top, door: house.inside)
  let #(stood, have) =
    await_settled(
      time:,
      game:,
      have:,
      what: "the two doors' units",
      found: fn(frames) { list.length(doors_of(frames:)) == 2 },
    )
  assert list.contains(doors_of(frames: stood), #(plain, 1159))
    && list.contains(doors_of(frames: stood), #(top, 1159))
  assert !list.contains(ids(frames: stood), housing_decor_unit.message_id)
    as "a door needs no 0x053A"

  let use_door = fn(game, have, to) {
    uses_door(time:, game:, have:, realm:, residence_id:, to:)
  }
  let have = use_door(game, have, house.inside)
  let have = use_door(game, have, house.outside)
  let _inside = use_door(game, have, house.inside)

  game_client.close(game:)
  login_support.await_no_game_connection(started)
  let next =
    in_select(
      started:,
      port:,
      account: store.AccountId(path_unlock_support.account_of(pool:, character:)),
    )
  let #(_, have) = enter(time:, game: next, character:)
  // Inside at the login, so the door leads out.
  reports_door(
    game: next,
    realm:,
    residence_id:,
    decor_id: top,
    door: house.inside,
  )
  let #(_, have) =
    await_settled(
      time:,
      game: next,
      have:,
      what: "the inside door's unit",
      found: fn(frames) { doors_of(frames:) != [] },
    )
  let _outside = use_door(next, have, house.outside)
  game_client.close(game: next)
  login_support.stop(started)
}
