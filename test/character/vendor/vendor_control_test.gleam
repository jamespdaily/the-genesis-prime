//// The vendor's requests of a player or vendor under a no-action crowd-control state. Expected
//// values come from these places.
//// - `CCStates.flags`: a state whose row holds bit 2 (value 4) takes away the actions; Fear
////   (CCStates 6) holds it and Root (2) does not.
//// - `0x1403d3a60`: the client refuses with 60 while the player holds such a state and with 61
////   while the vendor does. It is CheckVendorSell, and its order is the player's state (60), the
////   dead player (2), the dead vendor (23), the vendor's state (61) and then the quantity (24).
//// - The client's buy and buy back senders test the player's states and not the vendor's
////   (`opcode.0xbe`, `opcode.0xbb`), so 61 on those two is the server's guess.

import genesis_prime/character/interaction
import genesis_prime/character/vendor/vendor_purchase
import genesis_prime/character/vendor/vendor_sale
import genesis_prime/character/vendor/vendor_trade.{type Effect, Refuse}
import genesis_prime/data/message/crowd_control_state.{
  type CrowdControlState, Fear, Root,
}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/vendor_buyback
import genesis_prime/data/message/vendor_purchase as vendor_purchase_message
import genesis_prime/data/message/vendor_sale as vendor_sale_message
import genesis_prime/data/message/vendor_sell_junk
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{type HeldItem}
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/item/buyback.{Buyback, BuybackEntry}
import genesis_prime/shared/unit/interaction_player.{type Player, Player}
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/unit_facts.{
  type Facts, type OwnLife, OwnControl,
}
import genesis_prime/unit/life/player_life
import genesis_prime/unit/sight/held_state
import genesis_prime/unit/sight/shown
import gleam/dict
import gleam/list
import gleam/set
import support/character_intent_support
import support/character_tables
import support/facts_support
import support/game_connection_support as connection_support
import support/item_builder
import support/vendor_support
import tools/owned_test
import unit/life/player_life_support

/// Who is held and dead in a request.
type Scene {
  Scene(
    player: List(CrowdControlState),
    vendor: List(CrowdControlState),
    dead: Bool,
    vendor_dead: Bool,
    quantity: Int,
  )
}

const free =
  Scene(player: [], vendor: [], dead: False, vendor_dead: False, quantity: 1)

/// The facts of the scene: the walker in reach, holding its states, and the player holding
/// its own.
fn facts(scene scene: Scene) -> Facts {
  let picture = vendor_support.picture_with_walker(gap: 1.0)
  let assert Ok(shown.ShownCreature(..) as walker) =
    dict.get(picture, vendor_support.walker_unit)
    as "the picture holds the walker"
  let picture =
    dict.insert(
      picture,
      vendor_support.walker_unit,
      shown.ShownCreature(
        ..walker,
        held: list.map(scene.vendor, held_state.HeldState(_, instance_id: 1)),
        alive: !scene.vendor_dead,
      ),
    )
  let facts = facts_support.at(picture:, now_ms: 0)
  unit_facts.Facts(
    ..facts,
    control: OwnControl(client_moves: True, held_states: scene.player),
  )
}

fn life(scene scene: Scene) -> OwnLife {
  player_life.own(life: case scene.dead {
    True -> player_life_support.dead()
    False -> player_life_support.alive()
  })
}

fn player() -> Player {
  Player(
    race_id: id.RaceId(1),
    faction: player_faction.Dominion,
    place: connection_support.entry_place(),
    level: 1,
  )
}

fn held() -> HeldItem {
  item_builder.made(
    item_guid: 11,
    item2_id: Item2Id(20_791),
    stack: store.NewStack(
      location: 1,
      bag_index: 0,
      stack_count: 3,
      words: store.plain_words,
    ),
  )
}

fn sold(asked asked: vendor_sale.Asked, scene scene: Scene) -> List(Effect) {
  let assert Ok(taken) =
    vendor_sale.take(
      asked:,
      items: [held()],
      currencies: vendor_support.credits(total: 100),
      opened: vendor_support.walkers_window(),
      life: life(scene:),
      player: player(),
      facts: facts(scene:),
      tables: character_tables.shared(),
      vendors: vendor_support.stocking(creature_ids: [74_812]),
      now_unix_ms: 0,
      logged: set.new(),
    )
    as "every item has a row"
  case taken {
    vendor_sale.Refused(effects:, ..) -> effects
    vendor_sale.Asks(..) -> []
  }
}

fn stack_sale(scene scene: Scene) -> List(Effect) {
  let assert Ok(body) =
    vendor_sale_message.encode(vendor_sale_message.VendorSale(
      place: ItemPlace(location: 1, bag_index: 0),
      quantity: scene.quantity,
    ))
    as "a place and a quantity of 32 bits fit the message"
  sold(asked: character_intent_support.stack_sale(body:), scene:)
}

fn junk_sale(scene scene: Scene) -> List(Effect) {
  let assert Ok(body) = vendor_sell_junk.encode(vendor_sell_junk.VendorSellJunk)
    as "the message has no field to refuse"
  sold(asked: character_intent_support.junk_sale(body:), scene:)
}

fn bought(scene scene: Scene) -> List(Effect) {
  let assert Ok(body) =
    vendor_purchase_message.encode(vendor_purchase_message.VendorPurchase(
      unique_id: 1,
      quantity: 1,
    ))
    as "two 32-bit values fit the message"
  let assert Ok(taken) =
    vendor_purchase.take(
      buy: character_intent_support.purchase(body:),
      items: [],
      currencies: vendor_support.credits(total: 100_000),
      materials: [],
      opened: vendor_support.walkers_window(),
      life: life(scene:),
      player: player(),
      facts: facts(scene:),
      tables: character_tables.shared(),
      vendors: vendor_support.stocking(creature_ids: [74_812]),
      logged: set.new(),
      now_unix_ms: 0,
      refund_window_ms: 1000,
    )
    as "every item has a row"
  case taken {
    vendor_purchase.Refused(effects:, ..) -> effects
    vendor_purchase.Asks(..) -> []
  }
}

fn bought_back(scene scene: Scene) -> List(Effect) {
  let assert Ok(body) =
    vendor_buyback.encode(vendor_buyback.VendorBuyback(buyback_id: 1))
    as "a 32-bit id fits the message"
  let assert Ok(taken) =
    vendor_purchase.take_back(
      back: character_intent_support.buy_back(body:),
      items: [],
      currencies: vendor_support.credits(total: 100),
      materials: [],
      opened: vendor_support.walkers_window(),
      buyback: Buyback(next_id: 2, entries: [
        BuybackEntry(
          buyback_id: 1,
          item2_id: Item2Id(20_791),
          item_guid: 21,
          quantity: 1,
          currency_type_id: 1,
          amount: 1,
          words: store.plain_words,
        ),
      ]),
      life: life(scene:),
      player: player(),
      facts: facts(scene:),
      tables: character_tables.shared(),
      vendors: vendor_support.stocking(creature_ids: [74_812]),
      logged: set.new(),
      now_unix_ms: 0,
    )
    as "every item has a row"
  case taken {
    vendor_purchase.Refused(effects:, ..) -> effects
    vendor_purchase.Asks(..) -> []
  }
}

/// The codes the open click (0x07EA kind 0x31) is refused with.
fn opened(scene scene: Scene) -> List(Int) {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(
      unit_id: vendor_support.walker_unit,
      kind: 0x31,
    ))
    as "a unit id and a 7-bit kind fit the message"
  let taken =
    interaction.take(
      asked: character_intent_support.interaction(message_id: 0x07EA, body:),
      player: player(),
      facts: facts(scene:),
      tables: character_tables.shared(),
      sets: creature_set.none(),
      vendors: vendor_support.stocking(creature_ids: [74_812]),
      offers: fn(_) { interaction.Offered },
      talk_targets: fn(_, _) { False },
      tradeskills: [],
      taxi_nodes: [],
      logged: set.new(),
    )
  list.filter_map(taken.effects, fn(effect) {
    case effect {
      interaction.RefuseVendor(code:, ..) -> Ok(code)
      _ -> Error(Nil)
    }
  })
}

/// The codes among the effects of a sale or a buy.
fn codes(effects effects: List(Effect)) -> List(Int) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Refuse(code:) -> Ok(code)
      _ -> Error(Nil)
    }
  })
}

pub fn a_player_or_vendor_under_a_no_action_state_is_refused_60_or_61_test() -> Nil {
  use <- owned_test.run(60_000)
  let afraid = Scene(..free, player: [Fear])
  let vendor_afraid = Scene(..free, vendor: [Fear])
  [
    #("the player", afraid, [60]),
    #("the player, dead too", Scene(..afraid, dead: True), [60]),
    #("the player, the vendor dead", Scene(..afraid, vendor_dead: True), [60]),
    #("a dead player at a held vendor", Scene(..vendor_afraid, dead: True), [2]),
    #("a held vendor that is dead", Scene(..vendor_afraid, vendor_dead: True), [
      23,
    ]),
    #("the vendor", vendor_afraid, [61]),
    #("the vendor, no quantity", Scene(..vendor_afraid, quantity: 0), [61]),
    #("a state that leaves the actions", Scene(..free, player: [Root]), []),
  ]
  |> list.each(fn(row) {
    let #(name, scene, expected) = row
    assert codes(effects: stack_sale(scene:)) == expected
      as { "sell: " <> name }
  })
  [#(afraid, [60]), #(vendor_afraid, [61])]
  |> list.each(fn(row) {
    let #(scene, expected) = row
    assert codes(effects: junk_sale(scene:)) == expected as "sell junk"
    assert codes(effects: bought(scene:)) == expected as "buy"
    assert codes(effects: bought_back(scene:)) == expected as "buy back"
    assert opened(scene:) == expected as "open"
  })
  assert opened(scene: free) == [] as "a free player opens a free vendor"
  assert codes(effects: bought(scene: free)) == [] as "and buys of it"
}
