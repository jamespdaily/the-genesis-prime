//// How a `!title` grant ends, from the character's `TitleGranted` to the client's 0x18A and the
//// player's system line (`character_ask` `SavingTitle`, `character_rule`, `title_grant`).
//// Expected values come from these places.
//// - `opcode.0x18a`: the client adds the entry to its owned set at this message, so a grant sends
////   one {title id, already owned 0, revoked 0}; with already owned 0 the client's own text is
////   "You have earned the title" (text 95656, `opcode.0x18a.alert_text`).
//// - The grant is one fenced store statement (`save_character_titles.sql`), as the achievements'
////   save is: the title is the character's, and the client is sent it, only at the store's
////   answer. A saved title and one an earlier unseen save stored (`TitleAlreadyStored`) are held
////   alike. A later login that holds the character (`TitleNotHeld`) or a value the table refused
////   changes nothing and play goes on; an unanswered write may have committed, so the connection
////   ends as it does for an achievement save (`character_ask.end_saves`).
//// - A title the character holds already is neither asked of the store nor sent: nothing is sent
////   on a duplicate grant (a marked guess), and the player is told.
//// - The lines the player reads are the design's choice (a System line, ChatChannel row 2), as
////   the other development commands' are.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, SavingTitle,
}
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, Ends, Log,
}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/platform/step/step.{LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store.{
  ForTitles, HeldTitle, TitleAlreadyStored, TitleNotHeld, TitleRefused,
  TitleSaved,
}
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/friendship_support
import support/tradeskill_learn_support
import tools/owned_test

const frame_0x18a = 0x018A

const frame_0x1c8 = 0x01C8

/// A medic in the world, holding no title.
fn holding_none() -> #(State, Rules) {
  friendship_support.a_player()
}

fn granted(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.TitleGranted(title_id:),
  ])
}

fn the_ask(
  rules rules: Rules,
  state state: State,
  title_id title_id: Int,
) -> Out {
  Ask(
    request: store.Titles(store.SaveTitle(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      title_id:,
    )),
    kind: SavingTitle(title_id:),
  )
}

fn the_store_says(answer answer: store.TitlesAnswer) -> character_ask.Outcome {
  Answered(ForTitles(answer:))
}

pub fn a_grant_saves_then_sends_0x18a_when_the_store_answers_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(asking, outs) = granted(state:, rules:, title_id: 1)
  assert outs
    == [
      Log(level: LogInfo, text: "dev command !title"),
      the_ask(rules:, state:, title_id: 1),
    ]
    as "one info line, then one ask: the sender's account and character, the epoch of its login and the title"
  assert asking.asking == Some(SavingTitle(title_id: 1))
    as "the ask waits for its answer"
  assert asking.titles == []
    as "the title is the character's only at the answer"
  assert driver.written_ids(outs) == []
    as "opcode.0x18a: the client is sent nothing before the store answers"
  // The two answers that leave the row in the table.
  list.each([TitleSaved, TitleAlreadyStored], fn(answer) {
    let #(after, outs) =
      tradeskill_learn_support.answered(
        state: asking,
        rules:,
        outcome: the_store_says(answer:),
      )
    assert after.titles == [HeldTitle(title_id: 1, revoked: False)]
      as "the set gains the title, not revoked"
    assert after.asking == None as "and the ask is over"
    assert driver.written_ids(outs) == [frame_0x18a, frame_0x1c8]
      as "opcode.0x18a: the one message that adds the entry, then the command's line"
    assert world_entry_support.owned_title_updates(frames: driver.link_frames(
        outs:,
      ))
      == [OwnedTitleUpdate(title_id: 1, already_owned: 0, revoked: 0)]
      as "opcode.0x18a.alert_text: already owned 0 is the client's 'You have earned the title', revoked 0"
    assert driver.system_lines(outs) == ["title 1 granted"]
      as "one System line says the title was granted"
    assert driver.logs(outs) == [] as "a grant that took logs nothing more"
    assert !list.any(outs, fn(out) {
      case out {
        Ends(..) | Ask(..) -> True
        _ -> False
      }
    })
      as "the connection goes on and nothing more is asked"
    assert State(..after, titles: [], asking: None)
      == State(..state, asking: None)
      as "nothing else of the character changed"
  })
  // A later login that holds the character.
  let #(not_held, not_held_outs) =
    tradeskill_learn_support.answered(
      state: asking,
      rules:,
      outcome: the_store_says(TitleNotHeld),
    )
  assert not_held.titles == [] && not_held.asking == None
    as "TitleNotHeld: nothing changed and the ask is over"
  assert driver.written_ids(not_held_outs) == [frame_0x1c8]
    as "opcode.0x18a: no title is added, so only the line is written"
  assert driver.system_lines(not_held_outs) == ["title 1 was not saved"]
    as "one System line says nothing was saved"
  assert driver.logs(not_held_outs)
    == [
      #(
        LogWarning,
        "dev command !title saved nothing: a later login or a newer save holds the character",
      ),
    ]
    as "one warning that names the cause"
  // A value the table refused.
  let #(refused, refused_outs) =
    tradeskill_learn_support.answered(
      state: asking,
      rules:,
      outcome: the_store_says(TitleRefused(
        constraint: "character_title_id_fits_14_bits",
      )),
    )
  assert refused.titles == [] && refused.asking == None
    as "TitleRefused: nothing changed and the ask is over"
  assert driver.written_ids(refused_outs) == [frame_0x1c8]
    as "opcode.0x18a: no title is added, so only the line is written"
  assert driver.system_lines(refused_outs) == ["title 1 was not saved"]
    as "one System line says nothing was saved"
  assert driver.logs(refused_outs)
    == [
      #(
        LogError,
        "dev command !title was refused by the constraint character_title_id_fits_14_bits; nothing was saved",
      ),
    ]
    as "one error line that names the constraint the table named"
  // An unanswered write may have committed.
  let #(unanswered, ended) =
    tradeskill_learn_support.answered(
      state: asking,
      rules:,
      outcome: EndedBeforeAnswer,
    )
  assert ended
    == [
      Ends(
        level: LogError,
        text: "the save of the title 1: the store ended before it answered",
      ),
    ]
    as "the connection ends with the words of a lost ask, as an achievement save's does"
  assert unanswered.titles == []
    as "a grant that was not answered is not taken as held"
  // A title the character holds is neither asked of the store nor sent.
  let owned = State(..state, titles: [HeldTitle(title_id: 1, revoked: False)])
  let #(same, owned_outs) = granted(state: owned, rules:, title_id: 1)
  assert same == owned as "a grant of an owned title changes nothing"
  assert driver.written_ids(owned_outs) == [frame_0x1c8]
    as "nothing is sent on a duplicate grant, only the line"
  assert driver.system_lines(owned_outs) == ["title 1 is already held"]
    as "and the line says the title is held"
  assert !list.any(owned_outs, fn(out) {
    case out {
      Ask(..) | Ends(..) -> True
      _ -> False
    }
  })
    as "the store is asked nothing"
  let revoked = State(..state, titles: [HeldTitle(title_id: 1, revoked: True)])
  let #(_, revoked_outs) = granted(state: revoked, rules:, title_id: 1)
  assert driver.system_lines(revoked_outs) == ["title 1 is already held"]
    as "a revoked entry is an owned one: the grant says it is held"
  // An id the tables refuse is told and asked of nothing.
  list.each(
    [
      #(0, "title 0 is no title"),
      #(441, "title 441 is no title"),
      #(4, "title 4 has a lifetime and is not granted"),
    ],
    fn(row) {
      let #(title_id, line) = row
      let #(refused_state, refused_outs) = granted(state:, rules:, title_id:)
      assert refused_state == state as "the grant changes nothing"
      assert driver.system_lines(refused_outs) == [line]
        as "one System line says why"
      assert driver.written_ids(refused_outs) == [frame_0x1c8]
        as "opcode.0x18a: nothing is sent but the line"
      assert !list.any(refused_outs, fn(out) {
        case out {
          Ask(..) | Ends(..) -> True
          _ -> False
        }
      })
        as "the store is asked nothing"
    },
  )
}
