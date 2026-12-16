//// The development command `!title` on the game connection (`genesis_prime/connection/
//// dev_command`, `character_rule`): a line said on Say in, the ask and the frames out, and with
//// the real store the title a login finds again. Expected values come from these places.
//// - `opcode.0x18a`: the client adds the owned title at this message, so the connection writes
////   the speaker's line (`opcode.0x1c2`), then at the store's answer the title (0x18A) and the
////   command's System line (`opcode.0x1c8`); a title held already is written the line only.
//// - The setting off makes a `!` line an ordinary Say line (`chat_test`); the commands' lines are
////   the design's choice (a System line, ChatChannel row 2).
//// - The no-answer rows are those of the settle command's (`game_connection_settle_test`): an
////   unanswered write may have committed, so the connection ends with reason 8 after the place
////   is saved.

import connection/game_connection_dev_command_store_support as store_support
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/platform/socket/exchange.{AskStore, FromStore} as _
import genesis_prime/platform/step/step
import genesis_prime/platform/store/store.{
  CharacterLoaded, ForTitles, ForWorld, HeldTitle, LoadCharacter, TitleSaved,
  World,
}
import genesis_prime/unit/exchange.{type Request}
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support
import root/game_connection_dev_command_support as dev_support
import support/character_support
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import tools/owned_test

const frame_0x18a = 0x018A

const frame_0x1c2 = 0x01C2

const frame_0x1c8 = 0x01C8

/// The ask of a `!title 1` line of the tests' player: the account, character and epoch the tests'
/// connection holds (account 7, character 42, epoch 1), and the time the line was taken at.
fn title_asked(received_unix_seconds received_unix_seconds: Int) -> Request {
  AskStore(
    store.Titles(store.SaveTitle(
      account_id: store.AccountId(7),
      character_id: store.character_id(42),
      session_epoch: character_support.epoch(1),
      title_id: 1,
      received_unix_seconds:,
    )),
  )
}

pub fn title_with_dev_commands_off_is_an_ordinary_say_and_grants_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, off) =
    support.read(support.in_world(), support.chat_line_message(4, "!title 1"))
  assert rule_support.asked(off) == None
    as "with the setting off the store is asked nothing"
  assert support.written_ids(off) == [frame_0x1c2]
    as "opcode.0x1c2: the speaker's own line is shown, and no title or System line follows it"
  assert list.length(support.told_the_map(off)) == 1
    as "the line is told to the map once, as any Say line is"
  assert rule_support.logs(off) == [] as "and no command is logged"
  let #(_, on) =
    dev_support.said(
      state: support.in_world_with_dev_commands(),
      text: "!title 1",
    )
  assert rule_support.asked(on) != None
    as "with the setting on the same line asks the store"
}

pub fn title_grants_the_title_through_the_character_and_a_second_grant_says_so_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored = account_store_support.stored_holding(worn: [], items: [])
  let state = store_support.entered(stored:)
  let #(state, taken) = dev_support.said(state:, text: "!title 1")
  let assert AskStore(
    store.Titles(store.SaveTitle(title_id:, received_unix_seconds:, ..)) as asked,
  ) =
    support.ask_request(taken)
    as "the line asks the store to save the title"
  assert title_id == 1 as "the title the line names"
  assert support.written_ids(taken) == [frame_0x1c2]
    as "opcode.0x1c2: the speaker's own line, and nothing until the answer"
  let answer = store_support.through_the_store(stored:, request: asked)
  assert answer == ForTitles(TitleSaved) as "the real store saves the title"
  let #(state, told) =
    support.answer(state:, taken:, outcome: step.Answer(FromStore(answer)))
  assert support.written_ids(told) == [frame_0x18a, frame_0x1c8]
    as "opcode.0x18a: the title, then the command's line"
  assert support.decoded(
      support.heard(told, support.keyed()),
      frame_0x18a,
      owned_title_update.decode,
    )
    == [OwnedTitleUpdate(title_id: 1, already_owned: 0, revoked: 0)]
    as "the client is told the title as one entry, not revoked"
  assert support.system_lines(told) == ["title 1 granted"]
    as "one System line says the title was granted"
  assert rule_support.asked(told) == None
    as "the connection goes on in the world"
  let #(_, again) = dev_support.said(state:, text: "!title 1")
  assert rule_support.asked(again) == None
    as "a second `!title 1` asks the store nothing"
  assert support.written_ids(again) == [frame_0x1c2, frame_0x1c8]
    as "opcode.0x18a: nothing is sent on a duplicate grant, only the line"
  assert support.system_lines(again) == ["title 1 is already held"]
    as "and the line says the title is held"
  let assert ForWorld(CharacterLoaded(titles: found, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the next login loads the character"
  assert found
    == [HeldTitle(title_id: 1, revoked: False, received_unix_seconds:)]
    as "and finds the title the command saved"
  account_store_support.stop(stored.store)
}

pub fn title_while_the_store_gives_no_answer_ends_the_connection_with_reason_8_test() -> Nil {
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
          text: "!title 1",
        )
      let assert AskStore(store.Titles(store.SaveTitle(
        received_unix_seconds:,
        ..,
      ))) = support.ask_request(taken)
        as "the line asks the store to save the title"
      assert support.ask_request(taken) == title_asked(received_unix_seconds:)
        as "the line asks the store to save the title, received when the line was taken"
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
        as "opcode.0x18a: no title and no line, as nothing says whether the title was saved"
      let #(_, saved) =
        support.answer(state:, taken: answer, outcome: support.place_saved())
      assert support.disconnect(saved, support.keyed()) == LostUserServer
        as "the place saved, 0x036A reason 8"
    },
  )
}
