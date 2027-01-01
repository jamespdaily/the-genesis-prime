//// A flight purchase or shuttle request (0x00FF) as the character's rule takes it
//// (`genesis_prime/character/flight_purchase`, the request the unit forwards with its facts and
//// the store's answer to the charge). Expected values come from these places.
//// - `opcode.0xff`, `0x140089490`: the body is a count, then that many TaxiRoute ids, in flying
////   order. The client sends no node id and no price.
//// - `0x1404acfa0` (PurchaseFlightPath), `0x1404ad310` and `0x1404ad660` (the path search): the
////   origin is the vendor's node and must be open or a settler node (`flags` bit 4); the
////   destination must be open unless the origin is a settler node; the search walks routes
////   (source to destination) through nodes that are open and fit the player's faction, and never
////   visits a node twice; the faction is checked on the nodes it passes through, not on the
////   destination. A route is a row of TaxiRoute; a chain is its routes in order.
//// - `0x1404ad9b0` (IsTaxiNodeOpen) and `0x1404adb70` (TaxiNodeFactionFits): a node is open when
////   the player holds it, when its type is below 2 and `flags` has bit 1, or when
////   `autoUnlockLevel` is not 0, its type is 0 or 1 and the player's level reaches it;
////   `taxiNodeFactionEnum` 0 fits every player, 1 an Exile (faction 167), 2 a Dominion (166).
//// - `0x1404ae270` (the taxi graph): a node with no row, no WorldLocation2 row or of type 2 is
////   not in it, so no route ends there.
//// - `0x1404ae170` (TaxiRoutePrice) with GameFormula 952: the fare of a route is the whole
////   number of `contentTier * 132.75 * contentTier` of its destination node; the TaxiRoute
////   `price` column is not read (it is 50 for route 1, where the client's fare is 132).
//// - `0x1404ad250` (TakeShuttle), `0x1404ae1f0` (IsTransferRoute): a shuttle ride is one route
////   whose two nodes are in different worlds, sent alone; only its origin is checked as open.
//// - `opcode.0xff`, `0x1404acfa0`, `0x1404ad250`: the client sends the request only from the
////   window its click on a flight path creature opened, and carries no creature.
//// - `opcode.0x237`: 0x0237 with the unit's id closes that window.
//// - The server's choices, each a marked guess: a refused request answers nothing and is logged
////   (the client has no refusal message for a flight); a player who cannot pay, fights or leaves
////   is logged at the information level, any other refusal at the warning level, because the
////   client's own map sends a request it never checked against the player's credits
////   (`TaxiMap.lua` `PurchaseFlightPath`) and its shuttle's prompt one it never checked against
////   combat (`TaxiMap.combat`). The reach is 9.0, as of the other windows. A flight arrives at
////   once, after the credits and the window's end.
//// The rows (the fixture's TaxiNode and TaxiRoute): nodes 1 to 4 (world 625, type 0, flags 56,
//// faction 0, content tiers 0, 1, 5, 10, so each must be held) with routes 1 (1 to 2), 3 (2 to 3),
//// 4 (3 to 4) and 6 (1 to 3); route 5 is not a row; node 5 (Exile, tier 2, level 3 opens it) and
//// node 6 (type 1, flags 57, open) with routes 7 (5 to 6) and 8 (6 to 5); node 12 (settler,
//// Exile) with route 13 (12 to 13); nodes 8 and 9 (shuttles, flags 1) with transfer routes 11 and
//// 12; nodes 37 (world 1221) and 38 (world 51) with transfer route 53.
//// The window is on a creature of the route's source node: Creature2 3107, 14156, 23382, 23531
//// and 26950 hold their node in the client's rows; the nodes of `planted_taxis` have none in the
//// rows, so a row's `taxiNodeId` is planted for each.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out, AskMap, ToLink, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/interaction
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/client_request
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/flight_purchase_asked
import genesis_prime/data/message/flight_purchase_request.{FlightPurchaseRequest}
import genesis_prime/data/message/generic_error
import genesis_prime/data/message/interaction_ended
import genesis_prime/data/table/id.{TaxiRouteId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/taxi_route
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/platform/step/step.{LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_combat.{Hostile}
import genesis_prime/shared/flight/flight_book
import genesis_prime/shared/player/after_save
import genesis_prime/shared/unit/unit_facts.{type Facts}
import genesis_prime/unit/message as unit_message
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/conversion_support
import support/database_support
import support/dungeon_content
import support/fixture_tables
import support/game_connection_support as connection_support
import support/owned_key
import support/path_unlock_support as path_support
import support/planted_table.{Integer}
import tools/owned_test

const exile = 167

const dominion = 166

/// The credits a player holds when the row's price is not the point.
const plenty = 100_000

/// The number of the purchase's intent in these tests.
const purchase = 7

/// The unit id of the creature the window is on.
const taxi = conversion_support.unit

/// Flight Master Markus, Creature2 3107 of TaxiNode 5.
const markus = 3107

/// Creature2 26950, the shuttle creature of TaxiNode 37.
const shuttle_creature = 26_950

/// The health the unit's facts give.
const health = 137

/// The nodes a route starts at that no creature of the rows holds, each with the row that is
/// given it.
const planted_taxis = [
  #(2, 10_892),
  #(3, 27_337),
  #(6, 35_913),
  #(8, 74_812),
  #(32, 10_956),
  #(111, 26_294),
]

/// The nodes a creature of the rows holds.
const row_taxis = [
  #(1, 23_382),
  #(5, markus),
  #(9, 23_531),
  #(12, 14_156),
  #(37, shuttle_creature),
]

/// The one-time build's name for the book without the routes of `without`.
fn flight_paths_key(without without: List(Int)) -> String {
  "flight_paths_without_" <> string.join(list.map(without, int.to_string), "_")
}

/// `tables` naming a flight book with a path for every route of TaxiRoute but those of `without`.
/// The paths hold no node: the purchase asks only whether a route has one. Tables name one content
/// key, so it holds the built dungeons too, which a player's entry reads. A book is put once for
/// the run.
fn with_paths(
  tables tables: table_store.Tables,
  without without: List(Int),
) -> table_store.Tables {
  let key =
    database_support.once(flight_paths_key(without:), fn() {
      let key = owned_key.new_shared_key()
      dungeon_content.put(key:)
      let paths =
        taxi_route.all(tables)
        |> list.filter(fn(route) { !list.contains(without, route.id) })
        |> list.map(fn(route) {
          #(route.id, flight_book.Path(spline_id: route.id, nodes: []))
        })
        |> dict.from_list
      flight_book.put(
        key:,
        book: flight_book.FlightBook(paths:, left_out: without),
      )
      key
    })
  table_store.with_content(tables:, key:)
}

/// Runs the body on the client's rows with a taxi at each node the tests start a route from,
/// after `edits`, and a path for every route.
fn on_taxis(
  edits edits: List(#(String, Int, List(#(String, planted_table.Cell)))),
  body body: fn(table_store.Tables) -> a,
) -> a {
  let taxis =
    list.map(planted_taxis, fn(planted) {
      #("Creature2", planted.1, [#("taxiNodeId", Integer(planted.0))])
    })
  fixture_tables.changes(edits: list.append(taxis, edits), body: fn(tables) {
    body(with_paths(tables:, without: []))
  })
}

/// The creature of the node the first of the routes starts at; a request that names no route
/// of the table is made at the taxi of node 1.
fn taxi_of(tables tables: table_store.Tables, routes routes: List(Int)) -> Int {
  let node = case routes {
    [first, ..] ->
      case taxi_route.get(tables:, id: TaxiRouteId(first)) {
        Ok(route) -> route.taxi_node_id_source
        Error(Nil) -> 1
      }
    [] -> 1
  }
  let assert Ok(creature) =
    list.key_find(list.append(row_taxis, planted_taxis), node)
    as "the tests hold a taxi for the node"
  creature
}

/// The facts of a living player out of combat, `gap` from the edge of the creature.
fn beside(creature_id creature_id: Int, gap gap: Float) -> Facts {
  let facts = conversion_support.facts(creature_id:, gap:)
  unit_facts.Facts(
    ..facts,
    life: unit_facts.OwnLife(..facts.life, saved_health: health),
  )
}

/// The request for these routes, as the unit forwards it with its facts.
fn request(
  routes routes: List(Int),
  facts facts: Facts,
) -> character_message.Message {
  character_message.Forwarded(
    seq: purchase,
    intent: intent_character.AfterUnit(
      client_request.FlightPurchase(
        flight_purchase_asked.FlightPurchaseRequest(FlightPurchaseRequest(
          route_ids: routes,
        )),
      ),
    ),
    facts:,
  )
}

/// The character with the window of the flight path creature held.
fn at_window(state state: State) -> State {
  character.State(..state, window: Some(interaction.FlightPath(unit_id: taxi)))
}

/// The player of the faction and level, holding these nodes and these credits, over the tables.
fn player_of(
  tables tables: table_store.Tables,
  faction faction: Int,
  level level: Int,
  held held: List(Int),
  credits credits: Int,
) -> #(State, Rules) {
  let #(player, rules) =
    driver.a_player_of_faction(tables:, faction:, level:, quests: [])
  #(
    character.State(
      ..player.character,
      taxi_nodes: held,
      currencies: currency.with_amount(
        currencies: player.character.currencies,
        currency_type_id: currency.credits_type,
        total: credits,
      ),
    ),
    rules,
  )
}

/// The rule's step on the request for these routes, made with the window of the first route's
/// taxi held and the player beside it.
fn bought(
  state state: State,
  rules rules: Rules,
  routes routes: List(Int),
) -> #(State, List(Out)) {
  let creature_id = taxi_of(tables: rules.tables, routes:)
  driver.steps(state: at_window(state:), rules:, messages: [
    request(routes:, facts: beside(creature_id:, gap: 1.0)),
  ])
}

/// What the rule says of the routes for a player: the state and outs.
fn bought_by(
  tables tables: table_store.Tables,
  faction faction: Int,
  level level: Int,
  held held: List(Int),
  credits credits: Int,
  routes routes: List(Int),
) -> #(State, State, List(Out)) {
  let #(state, rules) = player_of(tables:, faction:, level:, held:, credits:)
  let #(after, outs) = bought(state:, rules:, routes:)
  #(at_window(state:), after, outs)
}

/// Asserts the request is refused: the state kept, nothing asked or written, and one line
/// logged at the warning level that holds every word.
fn assert_refused(
  before before: State,
  after after: State,
  outs outs: List(Out),
  words words: List(String),
  why why: String,
) -> Nil {
  assert after == before as { why <> ": the state is kept" }
  assert path_support.asked(outs:) == []
    as { why <> ": nothing is asked of the store, so nothing is charged" }
  assert driver.link_frames(outs:) == []
    as { why <> ": nothing is written to the client" }
  assert path_support.settled(outs:) == [#(purchase, [])]
    as { why <> ": the intent is settled once, with no frame" }
  let assert [line] = driver.warnings(outs:)
    as { why <> ": the refusal is logged once at the warning level" }
  list.each(words, fn(word) {
    assert string.contains(line, word)
      as { why <> ": the log line names " <> word <> ", it is: " <> line }
  })
}

/// The charge an accepted request asks: the credits held and the credits after.
fn charge_of(outs outs: List(Out), why why: String) -> #(Int, Int) {
  let assert [
    store.Items(store.SetCurrency(currency_type_id:, held:, after:, ..)),
  ] = path_support.asked(outs:)
    as { why <> ": the request asks the store to set the credits, once" }
  assert currency_type_id == currency.credits_type
    as { why <> ": the charge is in credits" }
  #(held, after)
}

/// The store's answer that the credits are set to `total`.
fn answered_with(total total: Int) -> character_message.Message {
  character_message.Answered(
    outcome: character_ask.Answered(
      answer: store.ForItems(answer: store.CurrencySet(amount: total)),
    ),
  )
}

pub fn flight_purchase_rejects_path_not_in_taxi_route_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  let held = [1, 2, 3, 4]
  // Every node is held and the credits are plenty, so only the routes can refuse.
  let rows = [
    #([9999], ["9999"], "a route id TaxiRoute does not hold"),
    #([5], ["5"], "route 5, the gap between the ids 4 and 6"),
    #([1, 9999], ["9999"], "a good route then an id TaxiRoute does not hold"),
    #(
      [1, 4],
      ["1", "4"],
      "route 1 (1 to 2) then route 4 (3 to 4): the second does not start where the first ends",
    ),
    #(
      [3, 1],
      ["3", "1"],
      "route 3 (2 to 3) then route 1 (1 to 2): the edge from 3 to 1 is not a route",
    ),
    #(
      [1, 2],
      ["1", "2"],
      "routes 1 (1 to 2) and 2 (2 to 1) back to node 1: the client's search never visits a node twice",
    ),
  ]
  list.each(rows, fn(row) {
    let #(routes, words, why) = row
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held:,
        credits: plenty,
        routes:,
      )
    assert_refused(before:, after:, outs:, words:, why:)
  })
  // The control: the chain 1 to 2 to 3 is two routes of the table, and it is asked for.
  let #(_, _, outs) =
    bought_by(
      tables:,
      faction: dominion,
      level: 10,
      held:,
      credits: plenty,
      routes: [1, 3],
    )
  assert list.length(path_support.asked(outs:)) == 1
    as "a chain of two routes of the table is accepted and charged"
}

pub fn flight_purchase_rejects_locked_node_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // Nodes 1 to 3 have flags 56 and no level, so only a held node is open (`0x1404ad9b0`).
  let refused = [
    #([2], [1], "the origin node 1 is not held", ["1"]),
    #([1], [1], "the destination node 2 is not held", ["2"]),
    #([1, 3], [1, 3], "the node 2 between the routes is not held", ["2"]),
  ]
  list.each(refused, fn(row) {
    let #(held, routes, why, words) = row
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held:,
        credits: plenty,
        routes:,
      )
    assert_refused(before:, after:, outs:, words:, why:)
  })
  let accepted = [
    #([1, 2, 3], dominion, 10, [1, 3], "every node of the chain is held"),
    #([5], exile, 10, [7], "node 6 is open by its flags with the type below 2"),
    #([], exile, 3, [8], "node 5 is open at its level 3: node 6 opens by flags"),
    #(
      [],
      exile,
      1,
      [13],
      "a settler origin (node 12) needs no open destination",
    ),
  ]
  list.each(accepted, fn(row) {
    let #(held, faction, level, routes, why) = row
    let #(_, _, outs) =
      bought_by(tables:, faction:, level:, held:, credits: plenty, routes:)
    assert list.length(path_support.asked(outs:)) == 1
      as { why <> ": the request is accepted and charged" }
  })
  // Node 5 opens by level 3 only: a level 2 player holding nothing is refused.
  let #(before, after, outs) =
    bought_by(
      tables:,
      faction: exile,
      level: 2,
      held: [],
      credits: plenty,
      routes: [8],
    )
  assert_refused(
    before:,
    after:,
    outs:,
    words: ["5"],
    why: "node 5 opens at level 3, and the player is level 2",
  )
}

pub fn flight_purchase_rejects_middle_node_of_other_faction_test() -> Nil {
  use <- owned_test.run(20_000)
  // Chain [1, 3] runs node 1, node 2, node 3. The search checks the faction of a node it passes
  // through, so the rows change the faction of the middle node 2 (0 fits all, 1 an Exile, 2 a
  // Dominion) and the player's faction (`0x1404ad660`, `0x1404adb70`).
  let rows = [
    #(0, dominion, True),
    #(0, exile, True),
    #(1, exile, True),
    #(1, dominion, False),
    #(2, dominion, True),
    #(2, exile, False),
  ]
  list.each(rows, fn(row) {
    let #(node_faction, faction, accepted) = row
    let why =
      "middle node 2 of faction "
      <> int.to_string(node_faction)
      <> " for the player of faction "
      <> int.to_string(faction)
    use tables <- on_taxis(edits: [
      #("TaxiNode", 2, [#("taxiNodeFactionEnum", Integer(node_faction))]),
    ])
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction:,
        level: 10,
        held: [1, 2, 3],
        credits: plenty,
        routes: [1, 3],
      )
    case accepted {
      True -> {
        assert list.length(path_support.asked(outs:)) == 1
          as { why <> ": the node fits, the request is charged" }
        Nil
      }
      False -> assert_refused(before:, after:, outs:, words: ["2"], why: why)
    }
  })
}

pub fn flight_purchase_accepts_destination_of_other_faction_test() -> Nil {
  use <- owned_test.run(20_000)
  // The search checks no faction on the destination (`0x1404ad310`: the destination itself is
  // not checked inside the search; `0x1404acfa0` checks it only as open). Route 1 ends at node 2,
  // and chain [1, 3] at node 3; each takes the other faction's node.
  let rows = [
    #(2, [1], dominion, 1),
    #(2, [1], exile, 2),
    #(3, [1, 3], dominion, 1),
    #(3, [1, 3], exile, 2),
  ]
  list.each(rows, fn(row) {
    let #(node, routes, faction, node_faction) = row
    let why =
      "destination node "
      <> int.to_string(node)
      <> " of faction "
      <> int.to_string(node_faction)
      <> " for the player of faction "
      <> int.to_string(faction)
    use tables <- on_taxis(edits: [
      #("TaxiNode", node, [#("taxiNodeFactionEnum", Integer(node_faction))]),
    ])
    let #(_, _, outs) =
      bought_by(
        tables:,
        faction:,
        level: 10,
        held: [1, 2, 3],
        credits: plenty,
        routes:,
      )
    assert list.length(path_support.asked(outs:)) == 1
      as { why <> ": the request is charged" }
  })
}

pub fn flight_purchase_takes_the_clients_rows_into_a_node_of_the_other_faction_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // Route 52 is a shuttle from node 32 (faction 0, held) to node 35 (Exile, world 1229): a
  // Dominion player sends [52] (`0x1404ad250` checks only the origin).
  let #(_, _, outs) =
    bought_by(
      tables:,
      faction: dominion,
      level: 10,
      held: [32],
      credits: plenty,
      routes: [52],
    )
  assert list.length(path_support.asked(outs:)) == 1
    as "a Dominion player takes the shuttle of route 52 into the Exile node 35"
  // Route 144 flies from node 111 (faction 0) to node 109 (Exile, opens at level 20): a level 20
  // Dominion player sends [144] (`0x1404ad9b0` opens it, `0x1404acfa0` checks it only as open).
  let #(_, _, outs) =
    bought_by(
      tables:,
      faction: dominion,
      level: 20,
      held: [111],
      credits: plenty,
      routes: [144],
    )
  assert list.length(path_support.asked(outs:)) == 1
    as "a level 20 Dominion player flies route 144 into the Exile node 109"
}

pub fn flight_purchase_charges_the_clients_price_of_the_destination_tier_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // The fare is trunc(tier * 132.75 * tier) of the destination (`0x1404ae170`, GameFormula 952);
  // the table's price column (50, 75, 100, 150, 531 for these routes) is not it.
  let rows = [
    #(dominion, [1, 2, 3, 4], [1], 132, "route 1 ends at node 2 of tier 1"),
    #(dominion, [1, 2, 3, 4], [3], 3318, "route 3 ends at node 3 of tier 5"),
    #(dominion, [1, 2, 3, 4], [4], 13_275, "route 4 ends at node 4 of tier 10"),
    #(dominion, [1, 2, 3, 4], [6], 3318, "route 6 ends at node 3 of tier 5"),
    #(
      exile,
      [5],
      [7],
      132,
      "route 7 ends at node 6 of tier 1, its column says 531",
    ),
    #(exile, [6], [8], 531, "route 8 ends at node 5 of tier 2"),
    #(dominion, [1, 2, 3, 4], [1, 3], 3450, "routes 1 and 3: 132 and 3318"),
  ]
  list.each(rows, fn(row) {
    let #(faction, held, routes, price, why) = row
    let #(state, rules) =
      player_of(tables:, faction:, level: 10, held:, credits: plenty)
    let #(asked, outs) = bought(state:, rules:, routes:)
    let #(held_credits, after) = charge_of(outs:, why:)
    assert held_credits == plenty
      as { why <> ": the ask is fenced by the credits held" }
    assert plenty - after == price
      as {
        why
        <> ": the fare is "
        <> int.to_string(price)
        <> ", the ask took "
        <> int.to_string(plenty - after)
      }
    // Until the store answers, the player keeps the credits.
    assert currency.credits(currencies: asked.currencies) == plenty
      as { why <> ": the credits are kept until the store answers" }
    let #(done, outs) =
      driver.steps(state: asked, rules:, messages: [answered_with(total: after)])
    assert currency.credits(currencies: done.currencies) == after
      as { why <> ": the credits the store holds are the player's" }
    let assert [changed] =
      connection_support.decoded(
        driver.all_frames(outs:),
        currency_changed.message_id,
        currency_changed.decode,
      )
      as { why <> ": the answer writes the new total, once" }
    assert changed.total == after
      as { why <> ": the total written is the credits left" }
    assert list.map(driver.all_frames(outs:), fn(sent) { sent.message_id })
      == [currency_changed.message_id, interaction_ended.message_id]
      as {
        why
        <> ": a spend writes the total and the window's end, and no notice of a gain"
      }
  })
}

pub fn flight_purchase_refuses_a_route_to_a_type_two_node_test() -> Nil {
  use <- owned_test.run(20_000)
  // Node 2 changed to type 2 is left out of the client's graph (`0x1404ae270`): route 1 (1 to 2)
  // ends there and route 3 (2 to 3) starts there; both are refused though every node is held.
  use tables <- on_taxis(edits: [
    #("TaxiNode", 2, [#("taxiNodeTypeEnum", Integer(2))]),
  ])
  let rows = [
    #([1], "route 1 ends at the type 2 node 2"),
    #([3], "route 3 starts at the type 2 node 2"),
    #([1, 3], "a chain through the type 2 node 2"),
  ]
  list.each(rows, fn(row) {
    let #(routes, why) = row
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held: [1, 2, 3],
        credits: plenty,
        routes:,
      )
    assert_refused(before:, after:, outs:, words: ["2"], why:)
  })
  // The control: route 4 (3 to 4) touches no type 2 node.
  let #(_, _, outs) =
    bought_by(
      tables:,
      faction: dominion,
      level: 10,
      held: [3, 4],
      credits: plenty,
      routes: [4],
    )
  assert list.length(path_support.asked(outs:)) == 1
    as "a route between two nodes of type 0 is accepted"
}

pub fn flight_purchase_refused_when_player_cannot_pay_charges_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // Route 1 costs 132. The client sends the request without asking whether the player can pay.
  list.each([0, 1, 100, 131], fn(credits) {
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held: [1, 2],
        credits:,
        routes: [1],
      )
    let why =
      "the player holds " <> int.to_string(credits) <> " and the fare is 132"
    assert after == before as { why <> ": the state is kept" }
    assert path_support.asked(outs:) == []
      as { why <> ": nothing is asked of the store, so nothing is charged" }
    assert driver.link_frames(outs:) == []
      as { why <> ": nothing is written to the client" }
    assert driver.warnings(outs:) == []
      as {
        why
        <> ": a player who cannot pay is not a request the client would refuse"
      }
    assert path_support.settled(outs:) == [#(purchase, [])]
      as { why <> ": the intent is settled once" }
    let assert [#(LogInfo, line)] = driver.logs(outs:)
      as { why <> ": the refusal is logged once at the information level" }
    assert string.contains(line, "132")
      && string.contains(line, int.to_string(credits))
      as { why <> ": the line names the fare and the credits held: " <> line }
  })
  // The player holding the fare exactly pays it and is left with none.
  let #(state, rules) =
    player_of(tables:, faction: dominion, level: 10, held: [1, 2], credits: 132)
  let #(_, outs) = bought(state:, rules:, routes: [1])
  assert charge_of(outs:, why: "the player holds the fare exactly") == #(132, 0)
}

pub fn flight_purchase_count_zero_is_refused_test() -> Nil {
  use <- owned_test.run(20_000)
  // The client sends the routes of a path it found: it never sends none (`0x1404acfa0`).
  use tables <- on_taxis(edits: [])
  let #(before, after, outs) =
    bought_by(
      tables:,
      faction: dominion,
      level: 10,
      held: [1, 2, 3, 4],
      credits: plenty,
      routes: [],
    )
  assert_refused(
    before:,
    after:,
    outs:,
    words: ["no route"],
    why: "a request that names no route",
  )
}

pub fn shuttle_takes_the_transfer_destination_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // Route 11 takes node 8 to node 9, two shuttle nodes of different worlds: a transfer route,
  // sent alone (`0x1404ad250`). Node 8 is open by its flags, so the player holds nothing.
  let #(state, rules) =
    player_of(tables:, faction: dominion, level: 10, held: [], credits: plenty)
  let #(_, outs) = bought(state:, rules:, routes: [11])
  let #(held, after) = charge_of(outs:, why: "the shuttle of route 11")
  assert #(held, plenty - after) == #(plenty, 132)
    as "the shuttle costs the destination node 9's tier price, 132, though its column says 0"
  // The origin of a shuttle is checked as open: node 8 with no flags and not held is closed.
  {
    use tables <- on_taxis(edits: [
      #("TaxiNode", 8, [#("flags", Integer(0))]),
    ])
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held: [],
        credits: plenty,
        routes: [11],
      )
    assert_refused(
      before:,
      after:,
      outs:,
      words: ["8"],
      why: "the shuttle origin node 8 is not open",
    )
    // The same node held opens it.
    let #(_, _, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held: [8],
        credits: plenty,
        routes: [11],
      )
    assert list.length(path_support.asked(outs:)) == 1
      as "a shuttle from a held node is accepted"
  }
  // A transfer route inside a longer chain is not a chain the client builds: the shuttle is sent
  // alone, and a flight path never crosses worlds.
  let rows = [
    #([11, 12], "the transfer route 11 then 12 back to node 8"),
    #([1, 11], "a flight route then a transfer route"),
  ]
  list.each(rows, fn(row) {
    let #(routes, why) = row
    let #(before, after, outs) =
      bought_by(
        tables:,
        faction: dominion,
        level: 10,
        held: [1, 2, 8, 9],
        credits: plenty,
        routes:,
      )
    assert_refused(before:, after:, outs:, words: ["11"], why:)
  })
}

/// What a row of the window's table expects: the fare asked of the store, or a refusal logged
/// at this level.
type Expected {
  Charged
  Refused(level: step.LogLevel)
}

/// A purchase of route 7 (node 5 to 6): the window held, the facts, and what is expected.
type Purchase {
  Purchase(
    why: String,
    window: Option(interaction.OpenWindow),
    facts: Facts,
    expected: Expected,
  )
}

/// The facts with the taxi's creature changed.
fn with_creature(
  facts facts: Facts,
  change change: fn(unit_facts.Talkable) -> unit_facts.Talkable,
) -> Facts {
  let assert Ok(unit_facts.Creature(talkable:)) = dict.get(facts.units, taxi)
    as "the facts hold the taxi's creature"
  unit_facts.Facts(
    ..facts,
    units: dict.insert(
      facts.units,
      taxi,
      unit_facts.Creature(talkable: change(talkable)),
    ),
  )
}

/// Asserts what the outs of a purchase say of it.
fn assert_expected(
  outs outs: List(Out),
  expected expected: Expected,
  why why: String,
) -> Nil {
  case expected {
    Charged -> {
      let #(held, after) = charge_of(outs:, why:)
      assert held - after == 132
        as { why <> ": the fare of route 7 is asked of the store" }
      assert path_support.settled(outs:) == []
        as { why <> ": the intent waits for the store's answer" }
    }
    Refused(level:) -> {
      assert path_support.asked(outs:) == []
        as { why <> ": nothing is asked of the store, so nothing is charged" }
      assert driver.all_frames(outs:) == []
        as { why <> ": nothing is written to the client" }
      assert path_support.settled(outs:) == [#(purchase, [])]
        as { why <> ": the intent is settled once" }
      let assert [#(logged, _)] = driver.logs(outs:)
        as { why <> ": the refusal is logged once" }
      assert logged == level as { why <> ": at its level" }
    }
  }
}

pub fn a_flight_is_bought_only_at_its_taxi_test() -> Nil {
  use <- owned_test.run(30_000)
  use tables <- on_taxis(edits: [])
  let #(state, rules) =
    player_of(tables:, faction: exile, level: 3, held: [], credits: plenty)
  let held_window = Some(interaction.FlightPath(unit_id: taxi))
  let near = beside(creature_id: markus, gap: 1.0)
  let rows = [
    Purchase("at the taxi", held_window, near, Charged),
    Purchase(
      "9.0 from the taxi",
      held_window,
      beside(creature_id: markus, gap: 9.0),
      Charged,
    ),
    Purchase(
      "just over 9.0 from the taxi",
      held_window,
      beside(creature_id: markus, gap: 9.01),
      Refused(LogWarning),
    ),
    Purchase("no window", None, near, Refused(LogWarning)),
    Purchase(
      "another window on the creature",
      Some(interaction.Banker(unit_id: taxi)),
      near,
      Refused(LogWarning),
    ),
    Purchase(
      "a window on a creature the picture no longer holds",
      Some(interaction.FlightPath(unit_id: taxi + 1)),
      near,
      Refused(LogWarning),
    ),
    Purchase(
      "the taxi of another node, 12",
      held_window,
      beside(creature_id: 14_156, gap: 1.0),
      Refused(LogWarning),
    ),
    Purchase(
      "the taxi dead",
      held_window,
      with_creature(facts: near, change: fn(talkable) {
        unit_facts.Talkable(..talkable, alive: False)
      }),
      Refused(LogWarning),
    ),
    Purchase(
      "the taxi hostile",
      held_window,
      with_creature(facts: near, change: fn(talkable) {
        unit_facts.Talkable(
          ..talkable,
          hostile_to: Hostile(exile: True, dominion: True),
        )
      }),
      Refused(LogWarning),
    ),
    Purchase(
      "the player dead",
      held_window,
      unit_facts.Facts(
        ..near,
        life: unit_facts.OwnLife(..near.life, dead: True),
      ),
      Refused(LogWarning),
    ),
    Purchase(
      "the player in combat",
      held_window,
      unit_facts.Facts(
        ..near,
        life: unit_facts.OwnLife(..near.life, in_combat: True),
      ),
      Refused(LogInfo),
    ),
  ]
  list.each(rows, fn(row) {
    let #(_, outs) =
      driver.steps(
        state: character.State(..state, window: row.window),
        rules:,
        messages: [request(routes: [7], facts: row.facts)],
      )
    assert_expected(outs:, expected: row.expected, why: row.why)
  })
  // A level 1 Exile has node 5 not open: the click is kind 47, which saves the node, and the
  // window it opened takes the purchase.
  let #(state, rules) =
    player_of(tables:, faction: exile, level: 1, held: [], credits: plenty)
  let #(_, outs) =
    driver.steps(state:, rules:, messages: [
      conversion_support.click(kind: 47, facts: near),
      character_message.Answered(
        outcome: character_ask.Answered(answer: store.ForTaxiNodes(
          answer: store.TaxiNodeSaved,
        )),
      ),
      request(routes: [7], facts: near),
    ])
  assert_expected(
    outs:,
    expected: Charged,
    why: "clicked as 47, the node saved, then bought",
  )
}

/// The index of the first out that matches.
fn place_in(outs outs: List(Out), matches matches: fn(Out) -> Bool) -> Int {
  let assert Ok(#(_, at)) =
    list.index_map(outs, fn(out, at) { #(out, at) })
    |> list.find(fn(pair) { matches(pair.0) })
    as "the outs hold it"
  at
}

/// Asserts what a paid fare sends: the intent settled once with the credits left then the
/// window's end, the unit's leave after it, and the map asked to take the player out to join
/// at the place with the health.
fn assert_arrives(
  outs outs: List(Out),
  total total: Int,
  world_id world_id: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> Nil {
  let assert [#(seq, frames)] = path_support.settled(outs:)
    as "the intent is settled once"
  assert seq == purchase as "under the request's number"
  let assert [changed, ended] = frames as "the credits, then the window's end"
  assert connection_support.decoded(
      [changed],
      currency_changed.message_id,
      currency_changed.decode,
    )
    |> list.map(fn(sent) { sent.total })
    == [total]
    as "opcode.0x919: the credits left"
  assert connection_support.decoded(
      [ended],
      interaction_ended.message_id,
      interaction_ended.decode,
    )
    == [interaction_ended.InteractionEnded(unit_id: taxi)]
    as "opcode.0x237: the end of the interaction with the taxi's unit"
  let assert [#(place, moved_health)] =
    list.filter_map(outs, fn(out) {
      case out {
        AskMap(kind: character_ask.LeavingMap(then:), ..) ->
          case then {
            character_ask.JoinAt(place:, health:, ..) -> Ok(#(place, health))
            character_ask.ToCharacterSelect -> Error(Nil)
          }
        _ -> Error(Nil)
      }
    })
    as "the map is asked once to take the player out and join it elsewhere"
  assert start_place.world_id(place) == world_id
    as "the destination node's world"
  assert start_place.world_zone_id(place) == world_zone_id as "and zone"
  assert #(start_place.x(place), start_place.y(place), start_place.z(place))
    == position
    as "the position of the node's WorldLocation2 row"
  assert moved_health == Some(health) as "with the health the facts gave"
  let settled_at =
    place_in(outs:, matches: fn(out) {
      case out {
        ToLink(link_message.Settled(..)) -> True
        _ -> False
      }
    })
  let left_at =
    place_in(outs:, matches: fn(out) {
      case out {
        ToUnit(unit_message.Leave(..)) -> True
        _ -> False
      }
    })
  assert settled_at < left_at
    as "the credits and the window's end go out before the move"
}

pub fn a_shuttle_is_bought_like_a_flight_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // Route 53 takes node 37 (world 1221) to node 38 (WorldLocation2 1329 in world 51), whose
  // tier is 1, so it costs 132.
  let #(state, rules) =
    player_of(tables:, faction: exile, level: 3, held: [], credits: plenty)
  let #(asked, outs) = bought(state:, rules:, routes: [53])
  let #(_, after) = charge_of(outs:, why: "the shuttle of route 53")
  assert after == plenty - 132 as "the fare of node 38's tier"
  let #(done, outs) =
    driver.steps(state: asked, rules:, messages: [answered_with(total: after)])
  assert_arrives(
    outs:,
    total: after,
    world_id: 51,
    world_zone_id: 21,
    position: #(4210.8740234375, -1044.3443603515625, -4006.817138671875),
  )
  assert done.window == None as "the window the client closed is not held"
}

pub fn a_paid_flight_closes_the_window_and_moves_the_player_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  // Routes 1, 3 and 4 run node 1, 2, 3, 4: 132, 3318 and 13275 credits. Node 4's place is
  // WorldLocation2 16835, in world 625.
  let #(state, rules) =
    player_of(
      tables:,
      faction: dominion,
      level: 10,
      held: [1, 2, 3, 4],
      credits: plenty,
    )
  let #(asked, outs) = bought(state:, rules:, routes: [1, 3, 4])
  let #(_, after) = charge_of(outs:, why: "the chain of three routes")
  assert after == plenty - 16_725 as "the sum of the three fares"
  assert driver.moves(outs:) == [] as "nobody moves before the store answers"
  let #(done, outs) =
    driver.steps(state: asked, rules:, messages: [answered_with(total: after)])
  assert currency.credits(currencies: done.currencies) == after
    as "the credits the store holds are the player's"
  assert_arrives(
    outs:,
    total: after,
    world_id: 625,
    world_zone_id: 262,
    position: #(159.692138671875, -952.591552734375, 287.9985046386719),
  )
  assert done.window == None as "the window the client closed is not held"
}

pub fn a_fare_that_is_not_saved_moves_nobody_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  let #(state, rules) =
    player_of(
      tables:,
      faction: dominion,
      level: 10,
      held: [1, 2],
      credits: plenty,
    )
  let #(asked, _) = bought(state:, rules:, routes: [1])
  let rows = [
    #("not saved", store.ItemsNotSaved),
    #("refused by the database", store.SaveRefused(constraint: "a_constraint")),
  ]
  list.each(rows, fn(row) {
    let #(why, answer) = row
    let #(done, outs) =
      driver.steps(state: asked, rules:, messages: [
        character_message.Answered(
          outcome: character_ask.Answered(answer: store.ForItems(answer:)),
        ),
      ])
    assert currency.credits(currencies: done.currencies) == plenty
      as { why <> ": the credits are kept" }
    assert driver.moves(outs:) == [] as { why <> ": nobody is moved" }
    assert driver.all_frames(outs:) == []
      as { why <> ": nothing is written to the client" }
    assert path_support.settled(outs:) == [#(purchase, [])]
      as { why <> ": the intent is settled once" }
    let assert [_] = driver.logs(outs:) as { why <> ": one line is logged" }
  })
}

pub fn a_flight_asked_for_during_a_leave_or_a_camp_costs_nothing_test() -> Nil {
  use <- owned_test.run(20_000)
  use tables <- on_taxis(edits: [])
  let #(state, rules) =
    player_of(tables:, faction: exile, level: 3, held: [], credits: plenty)
  let state = at_window(state:)
  let rows = [
    #("paused", character.State(..state, paused: True)),
    #(
      "leaving its map",
      character.State(
        ..state,
        leaving: Some(character.Leaving(
          unit: state.unit,
          then: character_ask.ToCharacterSelect,
          left: False,
          ended: False,
        )),
      ),
    ),
    #(
      "camping",
      character.State(
        ..state,
        pulling: Some(character.Pulling(request: 1, then: after_save.Camped)),
      ),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, state) = row
    let #(_, outs) =
      driver.steps(state:, rules:, messages: [
        request(routes: [7], facts: beside(creature_id: markus, gap: 1.0)),
      ])
    assert_expected(outs:, expected: Refused(LogInfo), why:)
    assert driver.moves(outs:) == [] as { why <> ": nobody is moved" }
  })
}

pub fn a_flight_with_no_path_is_refused_before_the_fare_test() -> Nil {
  use <- owned_test.run(20_000)
  // `0x1403cc530`: the client's code 46 of 0x0106 is "No Spline for Taxi". `TaxiMap.generic_error`: it floats
  // over the character and the taxi window stays open, so the server writes no 0x0237 and keeps the window. The
  // refusal is the server's own choice.
  use tables <- on_taxis(edits: [])
  let rows = [
    #([1], 1, "the only route has no path"),
    #([1, 3, 4], 3, "the route in the middle of a chain has no path"),
  ]
  list.each(rows, fn(row) {
    let #(routes, missing, why) = row
    let #(before, after, outs) =
      bought_by(
        tables: with_paths(tables:, without: [missing]),
        faction: dominion,
        level: 10,
        held: [1, 2, 3, 4],
        credits: plenty,
        routes:,
      )
    assert after == before as { why <> ": the window and the credits are kept" }
    assert path_support.asked(outs:) == []
      as { why <> ": nothing is asked of the store, so nothing is charged" }
    let assert [#(seq, frames)] = path_support.settled(outs:)
      as { why <> ": the intent is settled once" }
    assert seq == purchase as { why <> ": under the request's number" }
    assert list.map(frames, fn(sent) { sent.message_id })
      == [generic_error.message_id]
      as { why <> ": one 0x0106 and no 0x0237" }
    assert connection_support.decoded(
        frames,
        generic_error.message_id,
        generic_error.decode,
      )
      == [generic_error.GenericError(code: 46)]
      as { why <> ": the code of No Spline for Taxi" }
    assert driver.all_frames(outs:) == frames
      as { why <> ": nothing else is written" }
    let assert [#(_, line)] = driver.logs(outs:)
      as { why <> ": the refusal is logged once" }
    assert string.contains(line, int.to_string(missing))
      as { why <> ": the line names the route: " <> line }
  })
  // A shuttle's route crosses worlds and is not looked up: route 53 with no path is charged.
  let #(_, _, outs) =
    bought_by(
      tables: with_paths(tables:, without: [53]),
      faction: exile,
      level: 3,
      held: [],
      credits: plenty,
      routes: [53],
    )
  assert list.length(path_support.asked(outs:)) == 1
    as "a shuttle is accepted and charged though the book holds no path for it"
}
