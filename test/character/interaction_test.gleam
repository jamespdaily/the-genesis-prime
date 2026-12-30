//// A player's request to talk to a unit on the game connection
//// (`genesis_prime/character/interaction`): the client's 0x7EA, which it sends when the
//// player right-clicks a quest giver, and the server's 0x357, which alone opens
//// the unit's dialog. Expected values come from these places.
//// - `opcode.0x7ea` and `opcode.0x357`: the request is a unit id and a kind, 37
////   (TalkTo) for any quest giver, and the answer is 0x357 with the unit id; unit 0
////   with kind 0x65 is the client's own end of an interaction, and kind 0x31 is a
////   vendor.
//// - `opcode.0x90b`, `opcode.0xbc`, `opcode.0x106`, `0x1403add00` (CheckInteractionTarget):
////   a vendor's kind 0x31 is answered with 0x90b (the stock, in position order, price
////   slots of kind 0 so the client prices each item itself, multipliers 1.0, open 1) and
////   0xbc with no entries; a request the client would refuse is answered with 0x106 and
////   a 0x90b that refuses: unit not shown 59; not a creature, no stock or dead 16; gap
////   over 9.0 17; Hostile 62, in that order.
//// - `0x14039d5d0`, `0x140554470`, `0x14047a060`: the client sends the request only
////   for a creature that is alive, not Hostile to the player and a quest giver, and opens the
////   dialog only within 6.0 of the creature edge to edge. `opcode.0x7ea` adds 3.0 to a
////   request's range.
//// - `0x1403ad690`: the gap is the distance less both hit radii. The player's is the
////   Race table's hitRadius, 1.2 (0x3f99999a, every playable race); Dorian Walker's is
////   Creature2DisplayInfo 25510's, 1.1 (0x3f8ccccd), the one entry of the display group
////   28097 of Creature2 74812.
//// - Creature2 74812 (Dorian Walker) gives quest 10528 and receives quest 10520;
////   Creature2 73464, the Virtual Battle Beast, gives and receives none.
//// - Moved: the talk, the vendor window, the sale and the buy back are the rows of
////   `character_rows_c3_test`; the tests here are the vendor window's rule, the buyback list and
////   what the host keeps (the world entry, the random stream) or the unit writes.

import character/experience_support
import genesis_prime/character/interaction
import genesis_prime/character/vendor/vendor
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/buyback_list.{BuybackList}
import genesis_prime/data/message/currency_changed.{CurrencyChanged}
import genesis_prime/data/message/currency_gained.{CurrencyGained}
import genesis_prime/data/message/dialog_responses_shown.{DialogResponsesShown}
import genesis_prime/data/message/interaction_request.{InteractionRequest}
import genesis_prime/data/message/item_place
import genesis_prime/data/message/item_removed.{ItemRemoved}
import genesis_prime/data/message/unit_item_visuals_changed
import genesis_prime/data/message/unit_properties_changed
import genesis_prime/data/table/id
import genesis_prime/data/world/start_place
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/socket/frame.{Frame}
import genesis_prime/platform/step/step.{
  type ConnectionEvent, type Event, LogWarning,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/creature_combat.{type Hostile, Hostile}
import genesis_prime/shared/creature/creature_unit
import genesis_prime/shared/creature/creature_unit_type.{NonPlayer}
import genesis_prime/shared/item/random_stat_word
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction.{Dominion, Exile}
import genesis_prime/shared/unit/unit_news.{
  CreatureAppeared, LookChanged, PropertiesChanged,
}
import genesis_prime/unit/exchange.{type Answer, type Message}
import genesis_prime/unit/sight/shown
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import gleam/set
import gleam/string
import shared/creature/spawn_support
import support/character_intent_support
import support/character_tables
import support/conversion_support
import support/facts_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/item_builder
import support/trainer_support as trainers
import support/vendor_support
import tools/owned_test
import unitest

/// The edge gap a request is answered up to: 6.0 for a quest kind, plus the 3.0 a
/// request may add (`opcode.0x7ea`).
const reach = 9.0

/// The player's hit radius (Race.hitRadius, 0x3f99999a) and Dorian Walker's
/// (Creature2DisplayInfo 25510's hitRadius, 0x3f8ccccd).
const player_radius = vendor_support.player_radius

const walker_radius = vendor_support.walker_radius

const walker_unit = vendor_support.walker_unit

/// A creature that is Hostile to neither player faction.
const friendly = Hostile(exile: False, dominion: False)

/// The 0x262 news of Dorian Walker, standing `gap` from the player's edge straight
/// ahead of the player, with `health` and `hostile_to`.
fn walker_appears(
  unit_id unit_id: Int,
  gap gap: Float,
  health health: Int,
  hostile_to hostile_to: Hostile,
) -> Event(ConnectionEvent(Message, Answer)) {
  let entry = connection_support.entry_place()
  let place =
    start_place.moved(
      place: entry,
      x: start_place.x(entry),
      y: start_place.y(entry),
      z: start_place.z(entry) -. { gap +. player_radius +. walker_radius },
    )
  let walker = spawn_support.dorian_walker(number: 1, place:)
  connection_support.sent_by_a_peer(connection_support.news_of(
    unit_id:,
    news: CreatureAppeared(
      spawn_id: walker.id,
      unit_type: NonPlayer,
      unit: creature_unit.create(
        spawn: walker,
        unit_id:,
        health:,
        shield: None,
        interrupt_armor: None,
        server_time_estimate_start: 0,
      ),
      life: 4,
      place:,
      hit_radius: walker.combat.hit_radius,
      attackable: walker.combat.attackable,
      hostile_to:,
      area_pickable: True,
    ),
  ))
}

/// What the rule says of the vendor window for a message and its body, over a picture
/// with Dorian Walker in reach who is a vendor and a quest giver.
fn window_after(
  message_id message_id: Int,
  body body: BitArray,
) -> interaction.Window {
  let taken =
    interaction.take(
      asked: character_intent_support.interaction(message_id:, body:),
      player: interaction_player.Player(
        race_id: id.RaceId(1),
        faction: player_faction.Dominion,
        place: connection_support.entry_place(),
        level: 1,
      ),
      facts: facts_support.at(
        picture: vendor_support.picture_with_walker(gap: 1.0),
        now_ms: 0,
      ),
      tables: character_tables.shared(),
      vendors: vendor_support.stocking(creature_ids: [74_812]),
      offers: fn(_) { interaction.Offered },
      talk_targets: fn(_, _) { False },
      tradeskills: [],
      taxi_nodes: [],
      logged: set.new(),
    )
  taken.window
}

fn request_body(unit_id unit_id: Int, kind kind: Int) -> BitArray {
  let assert Ok(body) =
    interaction_request.encode(InteractionRequest(unit_id:, kind:))
    as "a unit id and a 7-bit kind fit the message"
  body
}

pub fn an_opened_vendor_is_held_and_any_other_interaction_answer_clears_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert Ok(walkers) =
    vendor.get(
      vendors: vendor_support.stocking(creature_ids: [74_812]),
      creature_id: id.Creature2Id(74_812),
    )
    as "the vendors of the test hold Dorian Walker"
  assert window_after(
      message_id: interaction_request.message_id,
      body: request_body(unit_id: walker_unit, kind: 0x31),
    )
    == interaction.Opens(
      opened: interaction.Vendor(vendor.Opened(
        unit_id: walker_unit,
        vendor: walkers,
      )),
    )
    as "opcode.0x7ea: a vendor request the client's check accepts opens the window the 0xBE needs"
  let closes = [
    #(
      "a vendor request the client would refuse",
      request_body(unit_id: 99, kind: 0x31),
    ),
    #(
      "a request to talk to a quest giver",
      request_body(unit_id: walker_unit, kind: 37),
    ),
    #("the client's own end", request_body(unit_id: 0, kind: 0x65)),
    #(
      "a kind the server does not take",
      request_body(unit_id: walker_unit, kind: 5),
    ),
  ]
  list.each(closes, fn(closing) {
    assert window_after(
        message_id: interaction_request.message_id,
        body: closing.1,
      )
      == interaction.Closes
      as {
        "opcode.0x7ea: the client closes the vendor window before each request it sends, so "
        <> closing.0
        <> " ends it"
      }
  })
  let assert Ok(shown_body) =
    dialog_responses_shown.encode(DialogResponsesShown)
    as "the message has no fields"
  assert window_after(
      message_id: dialog_responses_shown.message_id,
      body: shown_body,
    )
    == interaction.Keeps
    as "opcode.0x7ea: 0x356 is not an interaction request, so the client's window stays"
}

/// Dorian Walker's window open on a connection that holds 100 credits and, besides the Novice
/// set, 5 of Item2 20791 (guid 500, inventory slot 0).
fn selling_state() -> game_connection.State {
  selling_state_holding(count: 5)
}

/// `selling_state` with `count` of Item2 20791 held.
fn selling_state_holding(count count: Int) -> game_connection.State {
  let #(state, _) =
    connection_support.feed(
      state: connection_support.in_world_stocking_holding(
        vendors: vendor_support.stocking(creature_ids: [74_812]),
        credits: 100,
        items: [
          vendor_support.in_bag(guid: 500, item2_id: 20_791, index: 0, count:),
        ],
      ),
      event: walker_appears(
        unit_id: walker_unit,
        gap: sale_reach -. 0.1,
        health: 52,
        hostile_to: friendly,
      ),
    )
  let #(state, _) =
    connection_support.interaction_requested(
      state:,
      unit_id: walker_unit,
      kind: 0x31,
    )
  state
}

/// The edge gap a sale is accepted up to: 6.0 (`opcode.0x166`), within the window's `reach`.
const sale_reach = 6.0

/// The player sells `quantity` of its stack of 20791 at slot 0 and the store saves the sale,
/// leaving `credits` credits held.
fn sold(
  state state: game_connection.State,
  quantity quantity: Int,
  credits credits: Int,
) -> game_connection.State {
  let #(state, taken) =
    connection_support.sale_requested(
      state:,
      place: item_place.ItemPlace(location: 1, bag_index: 0),
      quantity:,
    )
  connection_support.answer(
    state:,
    taken:,
    outcome: step.Answer(
      FromStore(
        store.ForItems(
          store.Sold(amount: credits, words: [
            store.SoldWord(item_guid: 500, words: store.plain_words),
          ]),
        ),
      ),
    ),
  ).0
}

/// The entries of the 0xBC the vendor's window opens with, as the id, the Item2, the quantity
/// and the credits of each in the order sent, and the connection after the request.
fn buyback_listed(
  state state: game_connection.State,
) -> #(game_connection.State, List(#(Int, Int, Int, Int))) {
  let #(state, taken) =
    connection_support.interaction_requested(
      state:,
      unit_id: walker_unit,
      kind: 0x31,
    )
  let assert [Frame(message_id: 0x090B, ..), Frame(message_id: 0x00BC, body:)] =
    connection_support.written(taken:)
    as "a vendor within reach is answered with 0x90b, then 0xbc"
  let assert Ok(BuybackList(entries:)) = buyback_list.decode(body)
    as "opcode.0xbc: the list decodes"
  #(
    state,
    list.map(entries, fn(entry) {
      #(entry.buyback_id, entry.item_id, entry.quantity, entry.amount_1)
    }),
  )
}

pub fn opening_a_vendor_sends_the_buyback_list_oldest_first_test() -> Nil {
  use <- owned_test.run(10_000)
  // Nothing has been sold: the Buyback tab is cleared by an empty 0xBC.
  let #(state, listed) = buyback_listed(state: selling_state())
  assert listed == []
    as "opcode.0xbc: an empty list clears the tab; nothing has been sold"
  // 2 and then 3 of the 5 items of 20791 are sold at the 1 credit each item sells for
  // (`item_price_test`): entries 1 and 2, the credits each sale paid.
  let state = sold(state:, quantity: 2, credits: 102)
  let state = sold(state:, quantity: 3, credits: 105)
  let #(state, listed) = buyback_listed(state:)
  assert listed == [#(1, 20_791, 2, 2), #(2, 20_791, 3, 3)]
    as "opcode.0xbc: every entry held, the oldest sale first, as 0xBA adds the newest last"
  let #(_, again) = buyback_listed(state:)
  assert again == listed
    as "a second opening sends the same list: the list belongs to the player, not the window"
}

/// Kept: the join after a death and the new play entry are the host's world entry; the sales' list itself is the rows of character_rows_c3_test.
pub fn the_buyback_list_survives_a_world_change_and_is_empty_after_entering_the_world_again_test() -> Nil {
  use <- owned_test.run(60_000)
  // The player sells 2 of its 5 (entry 1), is struck dead and chooses the Holocrypt: the
  // world is joined again through `world_entry.Joining`, which carries the list.
  let state = sold(state: selling_state(), quantity: 2, credits: 102)
  let dead =
    connection_support.killed(
      connection_support.watched_by(state:, viewers: [2]),
    ).0
  let #(rejoined, _) = connection_support.at_the_holocrypt_from(dead:)
  // The join removes every unit; the vendor is shown again, in the player's second stay,
  // and opened again.
  let #(rejoined, _) =
    connection_support.feed(
      state: rejoined,
      event: connection_support.in_second_unit(walker_appears(
        unit_id: walker_unit,
        gap: sale_reach -. 0.1,
        health: 52,
        hostile_to: friendly,
      )),
    )
  let #(rejoined, listed) = buyback_listed(state: rejoined)
  assert listed == [#(1, 20_791, 2, 2)]
    as "the Holocrypt's join is a change of world, not a new entry: the entry sold before it is still held"
  // A sale after the join takes the next id, not 1 again.
  let rejoined = sold(state: rejoined, quantity: 3, credits: 105)
  let #(rejoined, listed) = buyback_listed(state: rejoined)
  assert listed == [#(1, 20_791, 2, 2), #(2, 20_791, 3, 3)]
    as "an id is given once in a world entry, also across the join"
  // The player camps out and plays the character again on the same connection: a new play
  // entry, whose store holds the 5 of 20791 and 100 credits again, and in whose picture the
  // vendor is shown again (to the address the map answered this entry).
  let #(camped, _, _) = experience_support.camped(state: rejoined)
  let entered =
    connection_support.entered_stocking_holding(
      in_character_select: camped,
      credits: 100,
      items: [
        vendor_support.in_bag(guid: 500, item2_id: 20_791, index: 0, count: 5),
      ],
    )
  let #(entered, _) =
    connection_support.feed(
      state: entered,
      event: walker_appears(
        unit_id: walker_unit,
        gap: sale_reach -. 0.1,
        health: 52,
        hostile_to: friendly,
      ),
    )
  let #(entered, listed) = buyback_listed(state: entered)
  assert listed == [] as "a play's entry holds no sale of an earlier one"
  let entered = sold(state: entered, quantity: 2, credits: 102)
  let #(_, listed) = buyback_listed(state: entered)
  assert listed == [#(1, 20_791, 2, 2)]
    as "the ids start at 1 on each play entry, on the same connection"
}

/// Kept: the look, the properties and the news to each viewer that a worn item's sale sends are the unit's, and no unit rule test pins them yet.
pub fn selling_a_worn_item_sends_0x148_then_0x933_and_0x93a_and_tells_each_viewer_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    connection_support.watched_by(state: selling_state(), viewers: [2, 3])
  // The Engineer's chest is worn at location 0, bag index 0 (ItemSlot 1), as guid 1.
  let #(state, taken) =
    connection_support.sale_requested(
      state:,
      place: item_place.ItemPlace(location: 0, bag_index: 0),
      quantity: 1,
    )
  let assert AskStore(store.Items(store.SellToVendor(sold:, ..))) =
    connection_support.ask_request(taken)
    as "0x1403d6a10 refuses only a worn bag at location 0: a worn chest is a sale like any other"
  assert sold
    == [
      store.SoldStack(item_guid: 1, location: 0, held_count: 1, sold_count: 1),
    ]
    as "the store is asked to delete the worn stack at location 0"
  let #(_, answered) =
    connection_support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          store.ForItems(
            store.Sold(amount: 150, words: [
              store.SoldWord(item_guid: 1, words: store.plain_words),
            ]),
          ),
        ),
      ),
    )
  assert connection_support.written_ids(answered)
    == [0x0919, 0x00DD, 0x0148, 0x00BA, 0x0933, 0x093A, 0x092F]
    as "the sale's total, opcode.0xdd's gain line, the removal, the buyback entry, then the look and the properties as the delete of a worn item sends them, then the health the lower maximum caps"
  let assert [total] =
    connection_support.decoded(
      connection_support.written(answered),
      0x0919,
      currency_changed.decode,
    )
  assert total == CurrencyChanged(kind: 0, total: 150, field_3: 0, field_4: 0)
    as "opcode.0x919: the total the store left"
  let assert [gain] =
    connection_support.decoded(
      connection_support.written(answered),
      0x00DD,
      currency_gained.decode,
    )
  assert gain
    == CurrencyGained(currency_type_id: 1, amount: 50, signature_amount: 0)
    as "opcode.0xdd: credits are type 1, and the gain is the 150 the store left less the 100 held"
  let assert [removed] =
    connection_support.decoded(
      connection_support.written(answered),
      0x0148,
      item_removed.decode,
    )
  assert removed == ItemRemoved(item_guid: 1, reason: 7)
    as "Item.CodeEnumItemUpdateReason: Vendor is 7; opcode.0x148.model_unchanged: the frame changes no model, so the 0x933 below is the server's"
  let assert [looks] =
    connection_support.decoded(
      connection_support.written(answered),
      0x0933,
      unit_item_visuals_changed.decode,
    )
  assert looks.unit_id == connection_support.own_unit_id
    as "opcode.0x933: the look is the player's own unit's; its content is the gear step's"
  let assert [properties] =
    connection_support.decoded(
      connection_support.written(answered),
      0x093A,
      unit_properties_changed.decode,
    )
  assert properties.unit_id == connection_support.own_unit_id
    as "opcode.0x93a: the properties are the player's own unit's; their values are the gear step's"
  let assert [LookChanged(..), PropertiesChanged(..), ..] =
    connection_support.news_broadcast(answered)
    as "opcode.0x93a.other_unit: each viewer is told the look, then the properties"
  Nil
}

/// Kept: the draws advance the connection's own random stream, which the host keeps.
/// Dorian Walker sells Item2 48169, a bracer with three kind-2 random stat entries in the
/// first position. Two buys on one connection draw their entropy one after the other from
/// the connection's seed, so the two stacks are made with different words: the connection
/// keeps the link its draw advanced.
pub fn two_buys_of_a_random_stat_item_on_one_connection_make_different_words_test() -> Nil {
  use <- owned_test.run(10_000)
  let state =
    connection_support.in_world_stocking_holding_credits(
      vendors: vendor_support.stocking_items(creature_ids: [74_812], items: [
        fixture_tables.root("Item2", 48_169),
      ]),
      credits: 1_000_000,
    )
  let #(state, _) =
    connection_support.feed(
      state:,
      event: walker_appears(
        unit_id: walker_unit,
        gap: reach -. 0.1,
        health: 52,
        hostile_to: friendly,
      ),
    )
  let #(state, _) =
    connection_support.interaction_requested(
      state:,
      unit_id: walker_unit,
      kind: 0x31,
    )
  let buy = fn(state, guid) {
    let #(state, taken) =
      connection_support.purchase_requested(state:, unique_id: 1, quantity: 1)
    let assert AskStore(store.Items(store.BuyFromVendor(make: [stack], ..))) =
      connection_support.ask_request(taken)
      as "position 1 is Item2 48169, one unit, one stack"
    let #(state, _) =
      connection_support.answer(
        state:,
        taken:,
        outcome: step.Answer(
          FromStore(
            store.ForItems(
              store.Bought(amount: 900_000, made: [
                store.HeldItem(
                  ..item_builder.made(
                    item_guid: guid,
                    item2_id: id.Item2Id(48_169),
                    stack:,
                  ),
                  words: store.ItemWords(
                    ..store.plain_words,
                    random_stats: stack.words.random_stats,
                  ),
                ),
              ]),
            ),
          ),
        ),
      )
    #(state, stack.words.random_stats)
  }
  let #(state, first) = buy(state, 900)
  let #(_, second) = buy(state, 901)
  assert random_stat_word.has_data(word: first)
    && random_stat_word.has_data(word: second)
    as "each stack is made with a rolled word the client reads"
  assert first != second
    as "the second buy drew its own bytes, not the first's again"
}

/// The checks of a vendor's request that the server leaves to the client are entries:
/// the control states (60, 61) and the combat refusal.
pub fn the_vendor_checks_left_to_the_client_have_entries_test() -> Nil {
  use <- owned_test.run(10_000)
  use <- unitest.tag("gaps")
  let sentences = list.map(interaction.gaps(), fn(entry) { entry.missing })
  assert list.any(sentences, string.contains(_, "a player in combat"))
    as "the refusal for a player in combat is an entry"
}

/// What one row of the click check's table sets up: the creature `unit_id` shows, the
/// player's faction, the gap, whether it is alive, whether the vendor table holds it, and
/// whether the kind's own row check (a quest, a stock, a trainer column) passes. `object` shows
/// the unit as a static object and not a creature.
type Setup {
  Setup(
    creature_id: Int,
    unit_id: Int,
    faction: player_faction.PlayerFaction,
    gap: Float,
    alive: Bool,
    stocked: Bool,
    quest: Bool,
    object: Bool,
  )
}

/// The picture the setup shows: its unit as a creature, or as a static object.
fn picture_of(setup: Setup) -> shown.Picture {
  case setup.object {
    True ->
      trainers.object_picture(creature_id: setup.creature_id, gap: setup.gap)
    False ->
      trainers.picture(
        creature_id: setup.creature_id,
        gap: setup.gap,
        alive: setup.alive,
      )
  }
}

/// Crafting Trainer Thorpe, a trainer of faction 171 that is Friendly to an Exile and Hostile to
/// a Dominion player (Faction2Relationship 685), alive and in reach, with stock, a quest to talk
/// to and a trainer column.
fn thorpe_in_reach() -> Setup {
  Setup(
    creature_id: trainers.thorpe,
    unit_id: trainers.unit,
    faction: Exile,
    gap: 1.0,
    alive: True,
    stocked: True,
    quest: True,
    object: False,
  )
}

/// What the rule answers a request of `kind` with for the setup: the answer `take` gives.
fn clicked_by_kind(kind kind: Int, setup setup: Setup) -> interaction.Taken {
  interaction.take(
    asked: interaction.RequestAsked(InteractionRequest(
      unit_id: setup.unit_id,
      kind:,
    )),
    player: trainers.player(faction: setup.faction, level: 10),
    facts: facts_support.at(picture: picture_of(setup), now_ms: 0),
    tables: character_tables.shared(),
    vendors: vendor_support.stocking(creature_ids: case setup.stocked {
      True -> [setup.creature_id]
      False -> []
    }),
    offers: fn(_) { interaction.Offered },
    talk_targets: fn(_, _) { setup.quest },
    tradeskills: [],
    taxi_nodes: [],
    logged: set.new(),
  )
}

/// What the shared check says of the setup for the click, with the kind's own row check
/// failing when `own_fails`.
fn checked_by_click(
  click click: interaction.Click,
  setup setup: Setup,
  own_fails own_fails: Bool,
) -> Result(Nil, interaction.ClickRefused(Nil)) {
  interaction.click_check(
    click:,
    unit_id: setup.unit_id,
    player: trainers.player(faction: setup.faction, level: 10),
    facts: facts_support.at(picture: picture_of(setup), now_ms: 0),
    tables: character_tables.shared(),
    reach: interaction.CheckReach,
    own: fn(_) {
      case own_fails {
        True -> Error(Nil)
        False -> Ok(Nil)
      }
    },
  )
  |> result.replace(Nil)
}

/// One row: what the shared check refuses with, and what `take` answered before the check was
/// shared: a warning that holds `words`, and for the vendor the client's `code` as well.
type Row {
  Row(
    refused: interaction.ClickRefused(Nil),
    own_fails: Bool,
    setup: Setup,
    words: String,
    code: Int,
  )
}

/// Asserts `take`'s answer for a refused request of `kind`: one warning that holds `words`, no
/// window, and for the vendor the refusing 0x090B's code.
fn assert_answer(
  kind kind: Int,
  taken taken: interaction.Taken,
  row row: Row,
) -> Nil {
  let what = "kind " <> int.to_string(kind) <> ", " <> row.words
  assert taken.window == interaction.Closes
    as { what <> ": a refused click leaves no window open" }
  case kind == 0x31, taken.effects {
    True,
      [
        interaction.Log(level: LogWarning, text:),
        interaction.RefuseVendor(unit_id:, code:),
      ]
    -> {
      assert string.contains(text, row.words)
        as { what <> ": the log says why" }
      assert unit_id == row.setup.unit_id
        as { what <> ": the refusal names the unit" }
      assert code == row.code as { what <> ": the client's code" }
    }
    False, [interaction.Log(level: LogWarning, text:)] -> {
      assert string.contains(text, row.words)
        as { what <> ": the log says why" }
    }
    _, _ -> panic as { what <> ": an unexpected answer" }
  }
}

/// The client's CheckInteractionTarget order for the vendor kind (`opcode.0x7ea`, which the
/// vendor branch records): not shown 59, not a creature 16, no stock 16, dead 16, too far 17,
/// Hostile 62. The quest kind and the trainer kind are checked in the order the click makes
/// before any kind's own (`0x1403e85d0.interaction_check`): dead and Hostile, then the row,
/// then the reach. The client sends no click of those kinds that fails a check, so only the
/// reason that is logged follows the order; the rows with two failing conditions hold it. Each
/// answer is what `take` answered for the kind before the check was shared, from the
/// existing tests of the three kinds.
pub fn interaction_click_check_table_test() -> Nil {
  use <- owned_test.run(60_000)
  let base = thorpe_in_reach()
  let one = fn(refused, own_fails, setup, words, code) {
    Row(refused:, own_fails:, setup:, words:, code:)
  }
  let alike = [
    one(
      interaction.ClickNotShown,
      False,
      Setup(..base, unit_id: 99),
      "not shown",
      59,
    ),
    one(
      interaction.ClickNotACreature,
      False,
      Setup(..base, unit_id: trainers.another_player),
      "not a creature",
      16,
    ),
    one(interaction.ClickDead, False, Setup(..base, alive: False), "dead", 16),
    one(
      interaction.ClickHostile,
      False,
      Setup(..base, faction: Dominion),
      "Hostile",
      62,
    ),
    one(interaction.ClickTooFar, False, Setup(..base, gap: 20.0), "too far", 17),
  ]
  // The row's flag column unset, one for each kind: no quest, no stock, no trainer column
  // (Dorian Walker's column is 0). The Virtual Battle Beast (Creature2 73464, Hostile to an Exile
  // only) gives and receives no quest.
  let flag_unset = fn(kind: Int) {
    case kind {
      37 ->
        one(
          interaction.ClickOwn(Nil),
          True,
          Setup(..base, creature_id: 73_464, faction: Dominion, quest: False),
          "no quest to give or receive",
          16,
        )
      0x31 ->
        one(
          interaction.ClickOwn(Nil),
          True,
          Setup(..base, stocked: False),
          "has no stock",
          16,
        )
      _ ->
        one(
          interaction.ClickOwn(Nil),
          True,
          Setup(..base, creature_id: 74_812),
          "not a tradeskill trainer",
          16,
        )
    }
  }
  // Two failing conditions, where the vendor's order differs from the other kinds'.
  let far_and_hostile = Setup(..base, faction: Dominion, gap: 20.0)
  let dead_and_far = Setup(..base, alive: False, gap: 20.0)
  let dead_and_flag_unset = fn(kind: Int) {
    let row = flag_unset(kind)
    Setup(..row.setup, alive: False)
  }
  let kinds = [
    #(37, interaction.TalkClick),
    #(0x31, interaction.VendorClick),
    #(43, interaction.TrainerClick),
  ]
  list.each(kinds, fn(entry) {
    let #(kind, click) = entry
    let vendor = kind == 0x31
    let rows =
      list.flatten([
        alike,
        [flag_unset(kind)],
        [
          case vendor {
            True ->
              one(
                interaction.ClickTooFar,
                False,
                far_and_hostile,
                "too far",
                17,
              )
            False ->
              one(
                interaction.ClickHostile,
                False,
                far_and_hostile,
                "Hostile",
                62,
              )
          },
          // Alive is checked before the reach for every kind: the vendor's code is 16 and not 17.
          one(interaction.ClickDead, False, dead_and_far, "dead", 16),
          case vendor {
            True ->
              one(
                interaction.ClickOwn(Nil),
                True,
                dead_and_flag_unset(kind),
                "has no stock",
                16,
              )
            False ->
              one(
                interaction.ClickDead,
                True,
                dead_and_flag_unset(kind),
                "dead",
                16,
              )
          },
        ],
      ])
    list.each(rows, fn(row) {
      let what = "kind " <> int.to_string(kind) <> ", " <> row.words
      assert checked_by_click(
          click:,
          setup: row.setup,
          own_fails: row.own_fails,
        )
        == Error(row.refused)
        as { what <> ": the shared check refuses with this reason" }
      assert_answer(
        kind:,
        taken: clicked_by_kind(kind:, setup: row.setup),
        row:,
      )
    })
    // The control: the unit in reach, alive, friendly, with its row flag set is clicked.
    assert checked_by_click(click:, setup: base, own_fails: False) == Ok(Nil)
      as {
        "kind "
        <> int.to_string(kind)
        <> ": the shared check lets a good click by"
      }
    assert_opens(kind:, setup: base)
    // A static object: the shared check passes it on to the kind's own check for talk and
    // trainer, and the vendor refuses it as not a creature (the client's CheckInteractionTarget
    // asks for a creature, `opcode.0x7ea`).
    let object = Setup(..base, object: True)
    case vendor {
      True -> {
        assert checked_by_click(click:, setup: object, own_fails: False)
          == Error(interaction.ClickNotACreature)
          as "the vendor's click on a static object is refused as not a creature"
        assert_answer(
          kind:,
          taken: clicked_by_kind(kind:, setup: object),
          row: one(
            interaction.ClickNotACreature,
            False,
            object,
            "not a creature",
            16,
          ),
        )
      }
      False -> {
        assert checked_by_click(click:, setup: object, own_fails: False)
          == Ok(Nil)
          as {
            "kind "
            <> int.to_string(kind)
            <> ": a static object goes on to the kind's own check"
          }
        assert checked_by_click(click:, setup: object, own_fails: True)
          == Error(interaction.ClickOwn(Nil))
          as {
            "kind "
            <> int.to_string(kind)
            <> ": a static object is held to the kind's own check"
          }
        assert_opens(kind:, setup: object)
      }
    }
  })
}

/// Asserts that a click of `kind` for the setup opens the kind's window on the unit.
fn assert_opens(kind kind: Int, setup setup: Setup) -> Nil {
  let opened = clicked_by_kind(kind:, setup:)
  case kind, opened.effects, opened.window {
    37, [interaction.OpenDialog(unit_id:), ..], interaction.Closes -> {
      assert unit_id == trainers.unit
    }
    0x31, [interaction.OpenVendor(unit_id:, ..)], interaction.Opens(..) -> {
      assert unit_id == trainers.unit
    }
    43, [], interaction.Opens(opened: interaction.Trainer(..)) -> Nil
    _, _, _ ->
      panic as { "kind " <> int.to_string(kind) <> ": a good click opens" }
  }
}

/// A vendor's purchase recheck skips the reach (`SkipReach`) where the purchase has a range of
/// its own, and a click checks it as 6.0 plus the 3.0 a request may add (`0x140c48150`,
/// entry 0x31; `opcode.0x7ea`), measured between the two edges. The shared check keeps the
/// switch.
pub fn interaction_vendor_purchase_recheck_keeps_its_reach_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = character_tables.shared()
  let vendors = vendor_support.stocking(creature_ids: [74_812])
  let player = trainers.player(faction: Exile, level: 10)
  let facts = fn(gap) {
    facts_support.at(
      picture: vendor_support.picture_with_walker(gap:),
      now_ms: 0,
    )
  }
  let opened = fn(gap, reach) {
    interaction.vendor_opened(
      unit_id: walker_unit,
      player:,
      facts: facts(gap),
      tables:,
      vendors:,
      reach:,
    )
  }
  let shared = fn(gap, reach) {
    interaction.click_check(
      click: interaction.VendorClick,
      unit_id: walker_unit,
      player:,
      facts: facts(gap),
      tables:,
      reach:,
      own: fn(_) { Ok(Nil) },
    )
  }
  let assert Ok(_) = opened(reach -. 0.1, interaction.CheckReach)
    as "a gap just inside 9.0 passes the recheck"
  let assert Ok(_) = shared(reach -. 0.1, interaction.CheckReach)
    as "the shared check passes a gap just inside 9.0"
  let assert Error(interaction.VendorRefusal(
    code: 17,
    reason: interaction.VendorTooFar,
    ..,
  )) = opened(reach +. 0.1, interaction.CheckReach)
    as "a gap just over 9.0 is refused with 17"
  let assert Error(interaction.ClickTooFar) =
    shared(reach +. 0.1, interaction.CheckReach)
    as "the shared check refuses a gap just over 9.0"
  let assert Ok(_) = opened(40.0, interaction.SkipReach)
    as "a purchase with a range of its own is not checked for the reach"
  let assert Ok(_) = shared(40.0, interaction.SkipReach)
    as "the shared check skips the reach when asked"
  Nil
}

/// What the rule says of a click of `kind` on the creature `creature_id`, standing within
/// reach, by a player of this faction and level who holds no node.
fn flight_path_click(
  creature_id creature_id: Int,
  kind kind: Int,
  faction faction: player_faction.PlayerFaction,
  level level: Int,
) -> interaction.Taken {
  interaction.take(
    asked: interaction.RequestAsked(InteractionRequest(
      unit_id: conversion_support.unit,
      kind:,
    )),
    player: interaction_player.Player(
      race_id: id.RaceId(1),
      faction:,
      place: connection_support.entry_place(),
      level:,
    ),
    facts: conversion_support.facts(creature_id:, gap: 1.0),
    tables: character_tables.shared(),
    vendors: vendor_support.stocking(creature_ids: [74_812]),
    offers: fn(_) { interaction.Offered },
    talk_targets: fn(_, _) { False },
    tradeskills: [],
    taxi_nodes: [],
    logged: set.new(),
  )
}

pub fn a_click_on_a_flight_path_creature_holds_its_window_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x140479560.taxi_kinds`: 45 for a shuttle node (Creature2 23531, TaxiNode 9), 46 for a
  // settler node (14156, node 12), 47 for a node not open (Flight Master Markus 3107, the
  // Exile node 5 that opens at level 3) and 48 for one that is open.
  let rows = [
    #("a shuttle's click, 45", 23_531, 45, Dominion, 1, []),
    #("a settler node's, 46", 14_156, 46, Exile, 1, []),
    #("a node not open, 47", 3107, 47, Exile, 1, [interaction.UnlockTaxiNode(5)]),
    #("an open node, 48", 3107, 48, Exile, 3, []),
  ]
  list.each(rows, fn(row) {
    let #(why, creature_id, kind, faction, level, effects) = row
    let taken = flight_path_click(creature_id:, kind:, faction:, level:)
    let opened = interaction.FlightPath(unit_id: conversion_support.unit)
    assert taken.window == interaction.Opens(opened:)
      as { why <> ": the client opens its window, which the server holds" }
    assert taken.effects == effects
      as { why <> ": only the click of a node not open saves it" }
    // The client holds one interaction: this click replaces the window of the one before.
    assert interaction.after(
        window: taken.window,
        held: Some(interaction.Banker(unit_id: 77)),
      )
      == Some(opened)
      as { why <> ": it replaces another window" }
  })
  // Another click replaces the flight path's window: the client's own end, or a talk.
  let held = Some(interaction.FlightPath(unit_id: conversion_support.unit))
  let ends =
    window_after(
      message_id: interaction_request.message_id,
      body: request_body(unit_id: 0, kind: 0x65),
    )
  assert interaction.after(window: ends, held:) == None
    as "the client's own end closes the flight path's window"
}
