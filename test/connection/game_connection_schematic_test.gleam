//// A learned crafting recipe through the connection on the real store: the store is asked first,
//// and the client is told once it answers. Expected values come from these places.
//// - `opcode.0x85f`: one 0x085F with the row's tradeskill (TradeskillSchematic2 row 374 has
////   tradeSkillId 17), the recipe and two floats the server writes 0.0; the client's learned list
////   appends with no check for a duplicate (0x140003460), so a recipe the character holds is told
////   nothing.
//// - The store's contract (`LearnSchematic`, `SchematicsAnswer`): the first learn is `Added`, and
////   `learn_character_schematic.sql` stores the row, which the next login's load gives back.
//// - A write whose answer is not seen may have committed, so the connection tells the client
////   nothing, ends with reason 8 after the place is saved, and the next entry reads the rows (the
////   death table of the learn's design).

import character/world_entry_support
import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/character/message as character_message
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/schematic_learned.{SchematicLearned}
import genesis_prime/platform/socket/exchange.{FromStore} as _
import genesis_prime/platform/step/step.{OwnEvent, Woken}
import genesis_prime/platform/store/store.{ForSchematics}
import genesis_prime/unit/exchange as unit_exchange
import gleam/list
import gleam/option.{None}
import platform/store/account_store_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

const recipe = 374

/// The unit's teaching of the recipe, as the connection takes it from its own unit.
fn learn(
  state state: game_connection.State,
  recipe recipe: Int,
) -> #(game_connection.State, step.ConnectionStep(unit_exchange.Request)) {
  support.feed(
    state:,
    event: OwnEvent(
      Woken(message: unit_exchange.SentToCharacter(
        stamp: world_entry_support.now(),
        from: support.own_address(),
        message: character_message.Learn(
          from: support.own_address(),
          tradeskill_schematic2_id: recipe,
        ),
      )),
    ),
  )
}

fn the_stores_answer(
  stored stored: account_store_support.Stored,
  taken taken: step.ConnectionStep(unit_exchange.Request),
) -> step.Outcome(unit_exchange.Answer) {
  step.Answer(
    FromStore(store_support.through_the_store(
      stored:,
      request: store_support.store_request(request: support.ask_request(taken)),
    )),
  )
}

pub fn a_learn_writes_one_0x85f_and_saves_and_a_second_writes_nothing_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let state = support.in_world()
  let #(state, taken) = learn(state:, recipe:)
  assert support.written_ids(taken) == []
    as "nothing is written until the store has answered"
  let outcome = the_stores_answer(stored:, taken:)
  assert outcome == step.Answer(FromStore(ForSchematics(store.Added)))
    as "the store stores the recipe"
  let #(state, answered) = support.answer(state:, taken:, outcome:)
  let assert [frame] = support.heard(taken: answered, cipher: support.keyed())
    as "one frame is written on the answer"
  assert frame.message_id == 0x085F
  assert schematic_learned.decode(frame.body)
    == Ok(SchematicLearned(
      tradeskill_id: 17,
      tradeskill_schematic2_id: recipe,
      field_3: 0,
      field_4: 0,
    ))
    as "the frame holds the row's tradeskill and the recipe"
  assert store_support.schematics_found(stored:) == [recipe]
    as "the next login's load holds the recipe"
  let #(_, again) = learn(state:, recipe:)
  assert rule_support.asked(again) == None
    as "a recipe the character holds asks nothing"
  assert support.written_ids(again) == []
    as "and writes nothing: the client's list would double the entry"
  account_store_support.stop(stored.store)
}

pub fn a_learn_whose_answer_is_not_seen_tells_the_client_nothing_and_the_next_login_finds_the_recipe_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let #(state, taken) = learn(state: support.in_world(), recipe:)
  assert the_stores_answer(stored:, taken:)
    == step.Answer(FromStore(ForSchematics(store.Added)))
    as "the store ran the request and committed it"
  let #(state, answered) =
    support.answer(state:, taken:, outcome: step.NoAnswerInTime)
  assert support.written_ids(answered) == []
    as "the connection never wrote the recipe: no 0x85F for a learn it was not told of"
  let #(_, saved) =
    support.answer(
      state:,
      taken: answered,
      outcome: step.Answer(
        FromStore(store_support.through_the_store(
          stored:,
          request: store_support.store_request(request: support.ask_request(
            answered,
          )),
        )),
      ),
    )
  assert support.disconnect(saved, support.keyed()) == LostUserServer
    as "the connection ends with reason 8 after the place is saved"
  assert rule_support.stops(saved)
  assert store_support.schematics_found(stored:) == [recipe]
    as "the database holds the committed recipe, which the next login's load gives"
  assert list.length(store_support.schematics_found(stored:)) == 1
  account_store_support.stop(stored.store)
}
