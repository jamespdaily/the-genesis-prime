//// The development command `!settle` on the game connection (`genesis_prime/connection/
//// dev_command`, `character_rule`): a line said on Say in, the ask and the frames out, and with
//// the real store the residence a login finds again. Expected values come from these places.
//// - `HousingLib.IsResidenceOwner` (`0x140731aa0`): the client takes a character as owning a
////   residence when its 64-bit residence id is not 0; no message carries the id, so the client
////   is sent the speaker's line (`opcode.0x1c2`) and the command's System line (`opcode.0x1c8`)
////   and nothing else.
//// - HousingPropertyInfo 35 is the client's one Skyplot property (`skyplot_property_test`).
//// - The setting off makes a `!` line an ordinary Say line (`chat_test`); the commands' lines are
////   the design's choice (a System line, ChatChannel row 2).
//// - The no-answer rows are those of the currency command's
////   (`game_connection_dev_command_test`): an unanswered write may have committed, so the
////   connection ends with reason 8 after the place is saved.

import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForResidence, ForWorld, HeldResidence, LoadCharacter,
  ResidenceAlreadySettled, ResidenceSettled, World,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import root/game_connection_dev_command_support as dev_support
import support/character_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

const frame_0x1c2 = 0x01C2

const frame_0x1c8 = 0x01C8

/// The ask of a `!settle` line of the tests' player: the account, character and epoch the tests'
/// connection holds (account 7, character 42, epoch 1).
fn settle_asked() -> Request {
  AskStore(
    store.Residence(store.SettleCharacter(
      account_id: store.AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      housing_property_info_id: the_property,
    )),
  )
}

pub fn settle_with_dev_commands_off_is_an_ordinary_say_and_asks_the_store_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, off) =
    support.read(support.in_world(), support.chat_line_message(4, "!settle"))
  assert rule_support.asked(off) == None
    as "with the setting off the store is asked nothing"
  assert support.written_ids(off) == [frame_0x1c2]
    as "opcode.0x1c2: the speaker's own line is shown, and no System line follows it"
  assert list.length(support.told_the_map(off)) == 1
    as "the line is told to the map once, as any Say line is"
  assert rule_support.logs(off) == [] as "and no command is logged"
  let #(_, on) =
    dev_support.said(
      state: support.in_world_with_dev_commands(),
      text: "!settle",
    )
  assert rule_support.asked(on) != None
    as "with the setting on the same line asks the store"
}

pub fn settle_in_the_world_saves_a_residence_and_tells_the_player_test() -> Nil {
  use <- owned_test.run(120_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let state = store_support.entered(stored:)
  let #(state, taken) = dev_support.said(state:, text: "!settle")
  let assert AskStore(
    store.Residence(store.SettleCharacter(housing_property_info_id:, ..)) as asked,
  ) = support.ask_request(taken)
    as "the line asks the store to settle the character"
  assert housing_property_info_id == the_property as "on the Skyplot property"
  assert support.written_ids(taken) == [frame_0x1c2]
    as "opcode.0x1c2: the speaker's own line, and nothing until the answer"
  let answer = store_support.through_the_store(stored:, request: asked)
  let assert ForResidence(ResidenceSettled(residence:)) = answer
    as "the real store saves the residence"
  assert residence.housing_property_info_id == the_property
    && residence.residence_id > 0
    as "HousingLib.IsResidenceOwner: its id is not 0"
  let #(state, told) =
    support.answer(state:, taken:, outcome: step.Answer(FromStore(answer)))
  assert support.system_lines(told)
    == [
      "residence "
      <> int.to_string(residence.residence_id)
      <> " on property 35 settled",
    ]
    as "one System line gives the id and the property"
  assert support.written_ids(told) == [frame_0x1c8]
    as "opcode.0x1c8: the line is all the client is sent"
  assert rule_support.asked(told) == None
    as "the connection goes on in the world"
  let #(state, again) = dev_support.said(state:, text: "!settle")
  let assert AskStore(asked_again) = support.ask_request(again)
  let second = store_support.through_the_store(stored:, request: asked_again)
  assert second == ForResidence(ResidenceAlreadySettled(residence:))
    as "a second `!settle` answers the same id"
  let #(_, told_again) =
    support.answer(
      state:,
      taken: again,
      outcome: step.Answer(FromStore(second)),
    )
  assert support.system_lines(told_again)
    == [
      "residence "
      <> int.to_string(residence.residence_id)
      <> " on property 35 was already settled",
    ]
    as "and says it was already settled"
  let assert ForWorld(CharacterLoaded(residence: found, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the next login loads the character"
  assert found == Some(residence) as "and finds the residence the command saved"
  account_store_support.stop(stored.store)
}

pub fn settle_while_the_store_gives_no_answer_ends_the_connection_with_reason_8_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(step.Answer(FromStore(store.Unavailable)), 1),
      #(step.NotRunning, 1),
      #(step.NoAnswerInTime, 1),
      #(step.EndedBeforeAnswer, 1),
      #(step.StoppedWaiting, 0),
    ],
    fn(row) {
      let #(outcome, errors) = row
      let #(state, taken) =
        dev_support.said(
          state: support.in_world_with_dev_commands(),
          text: "!settle",
        )
      assert support.ask_request(taken) == settle_asked()
        as "the line asks the store to settle"
      let #(state, answer) = support.answer(state:, taken:, outcome:)
      assert support.ask_request(answer)
        == support.save_asked(1, support.entry_place())
        as "one SavePlace ask, as in the world"
      let assert Some(ask) = rule_support.asked(answer)
      assert ask.deadline_ms == rule_support.now_ms + 4000
        as "the settings' ask deadline, not a stop's"
      assert list.length(rule_support.logs_of(
          step: answer,
          level: step.LogError,
        ))
        == errors
        as "an error line for a store that failed, none for a stop"
      assert support.written_ids(answer) == []
        as "no frame and no line: nothing says whether the residence was saved"
      let #(_, saved) =
        support.answer(state:, taken: answer, outcome: support.place_saved())
      assert support.disconnect(saved, support.keyed()) == LostUserServer
        as "the place saved, 0x036A reason 8"
    },
  )
}

pub fn settle_logs_once_at_info_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, taken) =
    dev_support.said(
      state: support.in_world_with_dev_commands(),
      text: "!settle",
    )
  assert list.map(
      rule_support.logs_of(step: taken, level: step.LogInfo),
      fn(line) { line.text },
    )
    == ["dev command !settle"]
    as "the accepted command is logged once at info, with its name"
  let #(_, told) =
    support.answer(
      state:,
      taken:,
      outcome: step.Answer(
        FromStore(
          ForResidence(
            ResidenceSettled(residence: HeldResidence(
              residence_id: 12,
              housing_property_info_id: the_property,
            )),
          ),
        ),
      ),
    )
  assert rule_support.logs_of(step: told, level: step.LogInfo) == []
    as "its answer logs no second info line"
}
