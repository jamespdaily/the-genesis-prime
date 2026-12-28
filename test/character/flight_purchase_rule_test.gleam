//// A flight purchase or shuttle request (0x00FF) as the character's rule takes it
//// (`genesis_prime/character/flight_purchase`, the rule's `FlightPurchased` and the store's answer
//// to the charge). Expected values come from these places.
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
//// - The server's choices, each a marked guess: a refused request answers nothing and is logged
////   (the client has no refusal message for a flight); a player who cannot pay is logged at the
////   information level, any other refusal at the warning level, because the client's own map
////   sends a request it never checked against the player's credits (`TaxiMap.lua`
////   `PurchaseFlightPath`).
//// The rows (the fixture's TaxiNode and TaxiRoute): nodes 1 to 4 (world 625, type 0, flags 56,
//// faction 0, content tiers 0, 1, 5, 10, so each must be held) with routes 1 (1 to 2), 3 (2 to 3),
//// 4 (3 to 4) and 6 (1 to 3); route 5 is not a row; node 5 (Exile, tier 2, level 3 opens it) and
//// node 6 (type 1, flags 57, open) with routes 7 (5 to 6) and 8 (6 to 5); node 12 (settler,
//// Exile) with route 13 (12 to 13); nodes 8 and 9 (shuttles, flags 1) with transfer routes 11 and
//// 12.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{type Out}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/flight_purchase
import genesis_prime/character/item/currency
import genesis_prime/character/message as character_message
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/flight_purchase_request.{FlightPurchaseRequest}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{LogInfo}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/fixture_tables
import support/game_connection_support as connection_support
import support/path_unlock_support as path_support
import support/planted_table.{Integer}
import tools/owned_test
import unitest

const exile = 167

const dominion = 166

/// The credits a player holds when the row's price is not the point.
const plenty = 100_000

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

/// The rule's step on the request for these routes.
fn bought(
  state state: State,
  rules rules: Rules,
  routes routes: List(Int),
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.FlightPurchased(request: FlightPurchaseRequest(
      route_ids: routes,
    )),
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
  #(state, after, outs)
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
  let tables = character_tables.shared()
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
  let tables = character_tables.shared()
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
    use tables <- fixture_tables.changed(table: "TaxiNode", id: 2, with: [
      #("taxiNodeFactionEnum", Integer(node_faction)),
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
    use tables <- fixture_tables.changed(table: "TaxiNode", id: node, with: [
      #("taxiNodeFactionEnum", Integer(node_faction)),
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
  let tables = character_tables.shared()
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
  let tables = character_tables.shared()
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
        driver.link_frames(outs:),
        currency_changed.message_id,
        currency_changed.decode,
      )
      as { why <> ": the answer writes the new total, once" }
    assert changed.total == after
      as { why <> ": the total written is the credits left" }
    assert driver.written_ids(outs:) == [currency_changed.message_id]
      as { why <> ": a spend writes the total and no notice of a gain" }
  })
}

pub fn flight_purchase_refuses_a_route_to_a_type_two_node_test() -> Nil {
  use <- owned_test.run(20_000)
  // Node 2 changed to type 2 is left out of the client's graph (`0x1404ae270`): route 1 (1 to 2)
  // ends there and route 3 (2 to 3) starts there; both are refused though every node is held.
  use tables <- fixture_tables.changed(table: "TaxiNode", id: 2, with: [
    #("taxiNodeTypeEnum", Integer(2)),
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
  let tables = character_tables.shared()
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
  let tables = character_tables.shared()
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
  let tables = character_tables.shared()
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
    use tables <- fixture_tables.changed(table: "TaxiNode", id: 8, with: [
      #("flags", Integer(0)),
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

pub fn flight_purchase_accepted_request_states_the_ride_gap_test() -> Nil {
  use <- owned_test.run(20_000)
  use <- unitest.tag("gaps")
  let tables = character_tables.shared()
  let assert [ride, ..] = flight_purchase.gaps()
    as "the flight purchase lists the ride as a gap"
  assert ride.area == "Flight purchase" as "the gap names the area"
  assert string.contains(ride.missing, "ride")
    as "the gap says the ride is not built"
  let #(state, rules) =
    player_of(
      tables:,
      faction: dominion,
      level: 10,
      held: [1, 2],
      credits: plenty,
    )
  let #(asked, outs) = bought(state:, rules:, routes: [1])
  let #(_, after) = charge_of(outs:, why: "the accepted request")
  assert list.all(driver.logs(outs:), fn(line) {
    !string.contains(line.1, ride.missing)
  })
    as "the gap is stated once the charge is saved, not when it is asked for"
  let #(_, outs) =
    driver.steps(state: asked, rules:, messages: [answered_with(total: after)])
  assert list.contains(
    list.map(driver.logs(outs:), fn(line) { line.1 }),
    ride.missing,
  )
    as "the saved charge logs the gap in the gap's own words"
}
