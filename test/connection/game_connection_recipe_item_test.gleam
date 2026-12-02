//// A recipe item used on the game connection over the real store: the press spends the item and
//// saves the recipe in one request, the client is told once the store answers, and the cast's
//// go teaches nothing. Expected values come from these places.
//// - Item2 13025 casts Spell4 36956, whose one type 38 row (Spell4Effects 78310) names
////   TradeskillSchematic2 982 (`table_rows -- Spell4Effects 78310`); the item holds one
////   charge, so its use takes the last of it. Item2 49348 holds no charges (maxCharges 0) and
////   casts Spell4 77545, whose type 38 row 202733 names schematic 3296. The tests give Item2
////   13025 requiredLevel 0 so the level 1 character may use it, and Spell4 36956 the cast time
////   the row names.
//// - `opcode.0x85f`: one 0x085F for the recipe, written when the store has saved it.
//// - The cast starts at the press and the charge is saved after it (`item_charge`), so for a
////   cast time the spend and the recipe are saved when the press is made, and the frame is
////   written then (the client's chat line comes early); the go at the end of the cast time is the
////   unit's own and teaches nothing.
//// - A write whose answer is not seen may have committed: the connection ends with reason 8 and
////   the next login reads the item and the recipe from the same commit.

import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/cancel_cast
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/item_place.{ItemPlace}
import genesis_prime/data/message/schematic_learned
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused
import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{type ConnectionStep, OwnEvent}
import genesis_prime/platform/store/store.{type NewItem, NewItem}
import genesis_prime/unit/exchange.{type Request}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored}
import shared/item/item_charge_support as support_items
import support/character_support
import support/connection_rule_support as rule_support
import support/fixture_tables
import support/game_connection_support as connection_support
import support/planted_table.{Integer}
import tools/owned_test

const recipe_item = 13_025

const recipe_spell = 36_956

const recipe = 982

const chargeless_item = 49_348

const chargeless_recipe = 3296

const the_place = ItemPlace(location: 1, bag_index: 0)

const frame_0x85f = 0x085F

/// The tables with Item2 13025 usable at level 1 and Spell4 36956 cast in `cast_time_ms`.
fn recipe_rows(
  cast_time_ms cast_time_ms: Int,
  body body: fn(table_store.Tables) -> a,
) -> a {
  fixture_tables.changes(
    edits: [
      #("Item2", recipe_item, [#("requiredLevel", Integer(0))]),
      #("Item2", chargeless_item, [#("requiredLevel", Integer(0))]),
      #("Spell4", recipe_spell, [#("castTime", Integer(cast_time_ms))]),
    ],
    body:,
  )
}

fn stored_holding(items items: List(NewItem)) -> Stored {
  account_store_support.stored_holding(
    worn: character_support.row_466_items(),
    items:,
  )
}

fn bag_item(item2 item2: Int, charges charges: Int) -> NewItem {
  NewItem(
    item2_id: Item2Id(item2),
    location: 1,
    bag_index: 0,
    stack_count: 1,
    charges:,
  )
}

/// The items of the bags the store holds now, as a login finds them.
fn bag_items(stored stored: Stored) -> List(store.HeldItem) {
  let #(_, items) = account_store_support.loaded(stored:)
  list.filter(items, fn(item) { item.location == 1 })
}

fn pressed(
  state state: game_connection.State,
  client_cast_id client_cast_id: Int,
  at ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  connection_support.at(
    state:,
    ms:,
    event: OwnEvent(
      step.Read(support_items.press(client_cast_id:, place: the_place)),
    ),
  )
}

/// The step of the store's (or the shell's) answer to the ask the step `taken` ends in, at `ms`.
fn answered_by(
  state state: game_connection.State,
  taken taken: ConnectionStep(Request),
  outcome outcome: step.Outcome(exchange.Answer),
  at ms: Int,
) -> #(game_connection.State, ConnectionStep(Request)) {
  let assert Some(ask) = rule_support.asked(taken) as "the step ends in an ask"
  connection_support.at(
    state:,
    ms:,
    event: OwnEvent(step.Answered(ask: ask.ask, outcome:)),
  )
}

fn recipes_told(taken taken: ConnectionStep(Request)) -> List(Int) {
  connection_support.decoded(
    connection_support.heard(taken, connection_support.keyed()),
    frame_0x85f,
    schematic_learned.decode,
  )
  |> list.map(fn(message) { message.tradeskill_schematic2_id })
}

/// The store request the step's ask holds, whichever kind it is.
fn asked_of(taken taken: ConnectionStep(Request)) -> store.Request {
  store_support.store_request(request: connection_support.ask_request(taken))
}

/// The press of a charged recipe item at a cast time of 0 and of 2500 ms: the one ask of the
/// press is the spend with the recipe in it (no `LearnSchematic`), the frame comes with the
/// store's answer, and the go, at once or at the end of the cast time, asks the store nothing,
/// writes no 0x085F and sends no `Learn`.
pub fn the_press_spends_once_and_the_go_teaches_nothing_test() -> Nil {
  use <- owned_test.run(120_000)
  list.each([0, 2500], fn(cast_time_ms) {
    use tables <- recipe_rows(cast_time_ms:)
    let stored = stored_holding(items: [bag_item(recipe_item, charges: 1)])
    let state = support_items.seeing_a_shack(tables:, items: bag_items(stored:))
    let #(state, taken) = pressed(state:, client_cast_id: 9, at: 0)
    let assert store.Items(store.DeleteItem(learn:, ..)) = asked_of(taken:)
      as "the press asks the store once: the last charge is spent with the recipe in the same request"
    assert learn == [recipe]
    assert recipes_told(taken:) == []
      as "nothing is told before the store has saved the recipe"
    let #(state, answered) =
      answered_by(
        state:,
        taken: taken,
        outcome: store_support.stored_answer(stored:, taken:),
        at: 0,
      )
    assert recipes_told(taken: answered) == [recipe]
      as "the answer writes the one 0x085F"
    assert rule_support.asked(answered) == None
      as "and asks the store nothing more"
    assert store_support.schematics_found(stored:) == [recipe]
      as "the store holds the recipe"
    assert bag_items(stored:) == []
      as "and the item is gone: one commit saved both"
    // The go: at once for a cast time of 0 (inside the press), at the timer for 2500 ms.
    let pending =
      connection_support.cast_timers(steps: [taken, answered], ms: 0)
    fired_without_effect(state:, pending:)
    assert case cast_time_ms {
      0 -> pending == []
      _ -> pending != []
    }
      as "a cast time of 2500 leaves the go to a timer; a cast time of 0 went with the press"
    account_store_support.stop(stored.store)
  })
}

/// Every cast timer pending, fired in due order at its due time, with the timers each firing
/// starts: none writes a 0x085F or asks the store.
fn fired_without_effect(
  state state: game_connection.State,
  pending pending: List(#(Int, step.TimerId)),
) -> Nil {
  case list.sort(pending, fn(a, b) { int.compare(a.0, b.0) }) {
    [] -> Nil
    [#(due, timer), ..rest] -> {
      let #(state, fired) = connection_support.fired_at(state:, timer:, ms: due)
      assert recipes_told(taken: fired) == []
        && rule_support.asked(fired) == None
        as "a timer of the cast writes no 0x085F and asks the store nothing"
      fired_without_effect(
        state:,
        pending: list.append(
          rest,
          connection_support.cast_timers(steps: [fired], ms: due),
        ),
      )
    }
  }
}

/// A cast cancelled after its press: the item stays spent and the recipe stays learned (the
/// store saved both at the press), the 0x085F was written once with the answer, and the cancel
/// adds none and asks the store nothing.
pub fn cancelling_after_the_press_keeps_item_spent_and_recipe_learned_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- recipe_rows(cast_time_ms: 2500)
  let stored = stored_holding(items: [bag_item(recipe_item, charges: 1)])
  let state = support_items.seeing_a_shack(tables:, items: bag_items(stored:))
  let #(state, taken) = pressed(state:, client_cast_id: 9, at: 0)
  let #(state, answered) =
    answered_by(
      state:,
      taken: taken,
      outcome: store_support.stored_answer(stored:, taken:),
      at: 0,
    )
  assert recipes_told(taken: answered) == [recipe]
    as "the frame was written once, with the store's answer"
  let assert [confirmed] =
    connection_support.decoded(
      connection_support.heard(taken, connection_support.keyed()),
      0x07FD,
      spell_cast_confirmed.decode,
    )
    as "the press confirmed the cast"
  let assert Ok(body) =
    cancel_cast.encode(cancel_cast.CancelCast(
      cast_id: confirmed.server_cast_id,
      reason: cast_result.SpellCancelled,
      cancelled: 1,
    ))
    as "the cancel fits"
  let #(_, cancelled) =
    connection_support.at(
      state:,
      ms: 500,
      event: OwnEvent(
        step.Read(connection_support.world_message(
          message_id: cancel_cast.message_id,
          body:,
        )),
      ),
    )
  assert recipes_told(taken: cancelled) == []
    && rule_support.asked(cancelled) == None
    as "the cancel tells nothing more and asks the store nothing"
  assert store_support.schematics_found(stored:) == [recipe]
    as "the recipe stays learned"
  assert bag_items(stored:) == [] as "and the item stays spent"
  account_store_support.stop(stored.store)
}

/// An item with no charge to spend sends `Learn` for each recipe and no spend; a charged one
/// sends the spend and no `Learn`.
pub fn a_charge_less_teaching_item_sends_learn_and_no_spend_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- recipe_rows(cast_time_ms: 0)
  let stored = stored_holding(items: [bag_item(chargeless_item, charges: 0)])
  let state = support_items.seeing_a_shack(tables:, items: bag_items(stored:))
  let #(state, taken) = pressed(state:, client_cast_id: 9, at: 0)
  let assert store.Schematics(store.LearnSchematic(
    tradeskill_schematic2_id:,
    ..,
  )) = asked_of(taken:)
    as "the press asks the store to learn the recipe and spends nothing"
  assert tradeskill_schematic2_id == chargeless_recipe
  let #(_, answered) =
    answered_by(
      state:,
      taken: taken,
      outcome: store_support.stored_answer(stored:, taken:),
      at: 0,
    )
  assert recipes_told(taken: answered) == [chargeless_recipe]
    as "the answer tells the recipe"
  assert list.length(bag_items(stored:)) == 1
    as "the item stays: nothing is spent for an item with no charge"
  account_store_support.stop(stored.store)
  // A charged item: the spend carries the recipe and no learn is asked.
  let stored = stored_holding(items: [bag_item(recipe_item, charges: 1)])
  let state = support_items.seeing_a_shack(tables:, items: bag_items(stored:))
  let #(_, taken) = pressed(state:, client_cast_id: 9, at: 0)
  let assert store.Items(store.DeleteItem(..)) = asked_of(taken:)
    as "a charged item is spent, not learned"
  account_store_support.stop(stored.store)
}

/// A commit whose answer is lost: the store saved the spend and the recipe, the ask ends
/// without an answer, the connection ends with reason 8 after saving the place, and the next
/// login finds the item spent and the recipe held.
pub fn a_committed_spend_with_a_lost_answer_reloads_item_and_recipe_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- recipe_rows(cast_time_ms: 0)
  let stored = stored_holding(items: [bag_item(recipe_item, charges: 1)])
  let state = support_items.seeing_a_shack(tables:, items: bag_items(stored:))
  let #(state, taken) = pressed(state:, client_cast_id: 9, at: 0)
  assert store_support.stored_answer(stored:, taken:)
    == step.Answer(
      connection_exchange.FromStore(store.ForItems(store.ItemsSaved)),
    )
    as "the store ran the request and committed it"
  let #(state, lost) =
    answered_by(state:, taken: taken, outcome: step.NoAnswerInTime, at: 0)
  assert recipes_told(taken: lost) == []
    as "no 0x085F for a write the connection was not told of"
  let #(_, saved) =
    answered_by(
      state:,
      taken: lost,
      outcome: store_support.stored_answer(stored:, taken: lost),
      at: 0,
    )
  assert connection_support.disconnect(saved, connection_support.keyed())
    == LostUserServer
    as "the connection ends with reason 8"
  assert store_support.schematics_found(stored:) == [recipe]
    as "the next login's load holds the recipe"
  assert bag_items(stored:) == []
    as "and the item spent: both came from the one commit"
  account_store_support.stop(stored.store)
}

/// A second copy of the item, pressed after the recipe is held, is refused 180 and spends
/// nothing: the character's set reaches the unit with the answer's copy.
pub fn a_second_copy_is_refused_180_and_spends_nothing_test() -> Nil {
  use <- owned_test.run(120_000)
  use tables <- recipe_rows(cast_time_ms: 0)
  let stored =
    stored_holding(items: [
      bag_item(recipe_item, charges: 1),
      NewItem(
        item2_id: Item2Id(recipe_item),
        location: 1,
        bag_index: 1,
        stack_count: 1,
        charges: 1,
      ),
    ])
  let state = support_items.seeing_a_shack(tables:, items: bag_items(stored:))
  let #(state, taken) = pressed(state:, client_cast_id: 9, at: 0)
  let #(state, _) =
    answered_by(
      state:,
      taken: taken,
      outcome: store_support.stored_answer(stored:, taken:),
      at: 0,
    )
  let #(_, again) =
    connection_support.at(
      state:,
      ms: 100,
      event: OwnEvent(
        step.Read(support_items.press(
          client_cast_id: 10,
          place: ItemPlace(location: 1, bag_index: 1),
        )),
      ),
    )
  let assert [refusal] =
    connection_support.heard(again, connection_support.keyed())
    as "the second press is answered with one frame"
  let assert Ok(refused) = spell_cast_refused.decode(refusal.body) as "a 0x7fc"
  assert cast_result.to_value(refused.result) == 180
    as "SchematicAlreadyKnown (Spell4CastResult row 180)"
  assert rule_support.asked(again) == None
    as "a refused press asks the store for nothing: the item keeps its charge"
  assert list.length(bag_items(stored:)) == 1
  account_store_support.stop(stored.store)
}
