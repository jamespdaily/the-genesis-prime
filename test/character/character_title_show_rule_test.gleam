//// How a title the player picks in the character window (0x078E) is decided and ends
//// (`character_rule` `title_show_requested` and `title_show_answered`, `title_grant.can_show`,
//// `character_ask` `SavingShownTitle`). Expected values come from these places.
//// - The client sends 0x78E only for a title it holds (`IsOwnedTitleHeld` 0x1403d6d10) or 0 for
////   none, and sets the shown title only from 0x189, so nothing is sent to the client from the
////   character; the unit's copy writes the 0x189 (`title_copy_test`).
//// - A title the character cannot show is a client that sent what its own code would not: it is
////   logged and nothing is asked or changed.
//// - The same title chosen again sends nothing (marked guess 1), and a choice while the player is
////   dead is decided as when alive (marked guess 2): the rule reads no fact of the unit's life.
//// - The save is one fenced store statement (`save_shown_title.sql`), as the owned title's is:
////   the title is the character's shown title only at the answer, and the copy to the unit
////   follows it. One ask is out at a time, so a second choice is decided after the first answer.

import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, SavingShownTitle,
}
import genesis_prime/character/character_out.{type Out, Ask, Ends, ToUnit}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store.{
  ForTitles, HeldTitle, TitleAlreadyStored, TitleNotHeld, TitleRefused,
  TitleSaved,
}
import genesis_prime/shared/unit/copy
import genesis_prime/unit/message as unit_message
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/friendship_support
import support/tradeskill_learn_support
import tools/owned_test

/// A medic in the world that owns the titles 1 and 3 (no lifetime), a revoked 2, and the title 4
/// (its row has a lifetime), and shows `shown`.
fn showing(shown shown: Int) -> #(State, Rules) {
  let #(state, rules) = friendship_support.a_player()
  #(
    State(
      ..state,
      titles: [
        HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0),
        HeldTitle(title_id: 2, revoked: True, received_unix_seconds: 0),
        HeldTitle(title_id: 3, revoked: False, received_unix_seconds: 0),
        HeldTitle(title_id: 4, revoked: False, received_unix_seconds: 0),
      ],
      loaded: store.Character(..state.loaded, shown_title_id: shown),
    ),
    rules,
  )
}

fn chosen(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.TitleShowRequested(title_id:),
  ])
}

fn the_ask(
  rules rules: Rules,
  state state: State,
  title_id title_id: Int,
) -> Out {
  Ask(
    request: store.Titles(store.SaveShownTitle(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      title_id:,
    )),
    kind: SavingShownTitle(title_id:),
  )
}

fn the_store_says(answer answer: store.TitlesAnswer) -> character_ask.Outcome {
  Answered(ForTitles(answer:))
}

pub fn a_title_choice_asks_the_store_only_for_a_held_title_that_is_not_already_shown_test() -> Nil {
  use <- owned_test.run(60_000)
  // (1) A held new title: one ask with the login's epoch, no frame, nothing changed.
  let #(state, rules) = showing(shown: 0)
  let #(asking, outs) = chosen(state:, rules:, title_id: 1)
  assert outs == [the_ask(rules:, state:, title_id: 1)]
    as "one ask: the character's account and id, the epoch of its login and the title, nothing logged"
  assert asking.asking == Some(SavingShownTitle(title_id: 1))
    as "the ask waits for its answer"
  assert driver.written_ids(outs) == []
    as "opcode.0x189: only the unit's copy writes it, so the character writes no frame"
  assert State(..asking, asking: None, barrier: state.barrier) == state
    as "the shown title and the rest of the state are unchanged until the answer"
  // (2) A title the character cannot show: nothing asked, nothing sent, one warning.
  let refused = [
    #(5, "a title the character does not own"),
    #(2, "an owned title that is revoked"),
    #(441, "an owned-looking id with no CharacterTitle row"),
    #(4, "an owned title whose row has a lifetime"),
  ]
  list.each(refused, fn(row) {
    let #(title_id, name) = row
    let #(owned, _) = showing(shown: 0)
    let owned =
      State(..owned, titles: [
        HeldTitle(title_id: 441, revoked: False, received_unix_seconds: 0),
        ..owned.titles
      ])
    let #(after, outs) = chosen(state: owned, rules:, title_id:)
    assert after == owned
      as { name <> ": nothing changed and nothing is waited on" }
    assert !driver.asks_or_ends(outs)
      as { name <> ": the store is asked nothing" }
    assert driver.written_ids(outs) == []
      as { name <> ": the client is sent nothing" }
    assert list.length(driver.warnings(outs)) == 1
      as { name <> ": one warning is logged" }
  })
  // (3) A clear of a nonzero title asks with 0.
  let #(shown, rules) = showing(shown: 3)
  let #(clearing, cleared) = chosen(state: shown, rules:, title_id: 0)
  assert cleared == [the_ask(rules:, state: shown, title_id: 0)]
    as "id 0 is asked when the saved title is not 0"
  assert clearing.asking == Some(SavingShownTitle(title_id: 0))
    as "and its ask is out"
  // (4) A repeated clear when 0 is saved asks nothing.
  let #(none, rules) = showing(shown: 0)
  let #(same_none, none_outs) = chosen(state: none, rules:, title_id: 0)
  assert same_none == none as "a clear of none changes nothing"
  assert none_outs == [] as "and asks and logs nothing"
  // (5) The id saved already asks nothing.
  let #(same, same_outs) = chosen(state: shown, rules:, title_id: 3)
  assert same == shown as "the saved title chosen again changes nothing"
  assert same_outs == [] as "and asks and logs nothing (marked guess 1)"
  // (6) A revoked id equal to the saved one is refused, not read as the same one.
  let #(revoked_shown, rules) = showing(shown: 2)
  let #(after_revoked, revoked_outs) =
    chosen(state: revoked_shown, rules:, title_id: 2)
  assert after_revoked == revoked_shown
    as "a revoked title that is the saved one changes nothing"
  assert list.length(driver.warnings(revoked_outs)) == 1
    as "it is logged as a refusal: eligibility is decided before 'the same'"
  // (7) A second different choice after the first answer is decided on the updated value.
  let #(saved, _) =
    tradeskill_learn_support.answered(
      state: asking,
      rules:,
      outcome: the_store_says(answer: TitleSaved),
    )
  assert saved.loaded.shown_title_id == 1
    as "the first answer made 1 the shown title"
  let #(again, again_outs) = chosen(state: saved, rules:, title_id: 1)
  assert again == saved && again_outs == []
    as "the title the first answer saved is now the same one and asks nothing"
  let #(second, second_outs) = chosen(state: saved, rules:, title_id: 3)
  assert second_outs == [the_ask(rules:, state: saved, title_id: 3)]
    as "a different title asks again, decided on the updated value"
  assert second.asking == Some(SavingShownTitle(title_id: 3))
  // (8) The rule reads no fact of the unit's life, so a request while dead is decided as when
  // alive: the state holds none, and the same request in the same state asks the same.
  let #(_, dead_outs) = chosen(state: saved, rules:, title_id: 3)
  assert dead_outs == second_outs
    as "marked guess 2: a choice made while the player is dead is saved and copied as any other"
}

pub fn a_store_answer_to_the_shown_title_save_copies_the_title_only_when_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = showing(shown: 0)
  let #(asking, _) = chosen(state:, rules:, title_id: 3)
  let answered = fn(answer) {
    tradeskill_learn_support.answered(
      state: asking,
      rules:,
      outcome: the_store_says(answer:),
    )
  }
  // The saved title is the character's, then the unit is copied it, and the client is sent
  // nothing by the character.
  let #(saved, outs) = answered(TitleSaved)
  assert saved.loaded.shown_title_id == 3
    as "the character's shown title is the id before the copy goes"
  assert saved.asking == None as "the ask is over"
  assert outs
    == [
      ToUnit(
        unit_message.Copy(
          from: asking.address,
          revision: 1,
          change: copy.TitleChanged(title_id: 3),
          before: [],
        ),
      ),
    ]
    as "one copy of the title, the first of its kind, and nothing else"
  assert driver.written_ids(outs) == []
    as "no frame from the character: the unit writes 0x189"
  assert saved.barrier.sent.title == 1 as "the barrier counts the revision sent"
  assert State(
      ..saved,
      loaded: asking.loaded,
      barrier: asking.barrier,
      asking: asking.asking,
    )
    == asking
    as "nothing else of the character changed"
  // A second save counts the next revision.
  let #(again, _) = chosen(state: saved, rules:, title_id: 0)
  let #(cleared, cleared_outs) =
    tradeskill_learn_support.answered(
      state: again,
      rules:,
      outcome: the_store_says(answer: TitleSaved),
    )
  assert cleared.loaded.shown_title_id == 0
  assert list.any(cleared_outs, fn(out) {
    case out {
      ToUnit(unit_message.Copy(revision: 2, change: copy.TitleChanged(0), ..)) ->
        True
      _ -> False
    }
  })
    as "the clear is the second copy, with id 0"
  // The answers that save nothing change nothing and send no copy.
  let failures = [
    #(
      TitleNotHeld,
      LogWarning,
      "the save of the shown title 3 saved nothing: a later login or a newer save holds the character",
    ),
    #(
      TitleRefused(constraint: "character_shown_title_id_fits_14_bits"),
      LogError,
      "the save of the shown title 3 was refused by the constraint character_shown_title_id_fits_14_bits; nothing was saved",
    ),
    #(
      TitleAlreadyStored,
      LogError,
      "the store answered the save of the shown title 3 as stored already, which it never answers here; nothing changes",
    ),
  ]
  list.each(failures, fn(row) {
    let #(answer, level, text) = row
    let #(after, outs) = answered(answer)
    assert after.loaded == asking.loaded
      as { text <> ": the shown title is unchanged" }
    assert after.barrier == asking.barrier
      as { text <> ": the barrier's sent revision is unchanged" }
    assert after.asking == None as { text <> ": the ask is over" }
    assert driver.logs(outs) == [#(level, text)]
      as { text <> ": one line, at its level" }
    assert !list.any(outs, fn(out) {
      case out {
        ToUnit(..) -> True
        _ -> False
      }
    })
      as { text <> ": no copy goes to the unit" }
    assert driver.written_ids(outs) == []
      as { text <> ": the client is sent nothing" }
  })
  // An unanswered write may have committed: the connection ends.
  let #(_, ended) =
    tradeskill_learn_support.answered(
      state: asking,
      rules:,
      outcome: EndedBeforeAnswer,
    )
  assert ended
    == [
      Ends(
        level: LogError,
        text: "the save of the shown title 3: the store ended before it answered",
      ),
    ]
    as "the connection ends with the words of a lost ask"
}
