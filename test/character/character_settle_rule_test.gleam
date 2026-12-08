//// How a `!settle` ends, from the unit's `Settle` to the player's system line (`character_ask`
//// `Settling`, `character_rule`). Expected values come from these places.
//// - `HousingLib.IsResidenceOwner` (`0x140731aa0`): the client takes a character as owning a
////   residence when its 64-bit residence id is not 0, so a settle holds an id, and the same id
////   again for a second settle. The client is sent nothing: no message carries the id.
//// - HousingPropertyInfo 35 is the client's one Skyplot property (`skyplot_property_test`), so
////   it is the property the store is asked to settle the character on.
//// - The settle is one fenced store statement (`settle_character.sql`): the residence is the
////   character's only at the store's answer, so the state changes at that answer alone. A newer
////   login that holds the character (`ResidenceNotHeld`) or a value the database refused
////   changes nothing and play goes on; an unanswered write may have committed, so the
////   connection ends as it does for a bind (`character_ask.end_saves`), with the shared words of
////   an ask that was lost.
//// - The lines the player reads are the design's choice (a System line, ChatChannel row 2), as
////   the other development commands' are.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, EndedBeforeAnswer, Settling, StoppedWaiting,
}
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, Ends, Log, StopsWaiting,
}
import genesis_prime/character/message as character_message
import genesis_prime/platform/step/step.{LogError}
import genesis_prime/platform/store/store.{
  ForResidence, HeldResidence, ResidenceAlreadySettled, ResidenceNotHeld,
  ResidenceRefused, ResidenceSettled,
}
import gleam/list
import gleam/option.{None, Some}
import support/character_rule_driver_support as driver
import support/character_support
import tools/owned_test

/// HousingPropertyInfo 35, the client's one Skyplot property.
const the_property = 35

const frame_0x1c8 = 0x01C8

/// The residence the store holds in these tests.
fn held() -> store.HeldResidence {
  HeldResidence(residence_id: 12, housing_property_info_id: the_property)
}

/// A medic in the world, holding no residence.
fn holding_none() -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(player.character, rules)
}

fn settled_by(state state: State, rules rules: Rules) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Settle,
  )
}

fn answered(
  state state: State,
  rules rules: Rules,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Answered(outcome),
  )
}

fn the_ask(rules rules: Rules, state state: State) -> character_rule.Out {
  Ask(
    request: store.Residence(store.SettleCharacter(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      housing_property_info_id: the_property,
    )),
    kind: Settling,
  )
}

pub fn settle_asks_the_store_with_the_senders_character_account_and_epoch_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(asking, outs) = settled_by(state:, rules:)
  assert outs
    == [
      Log(level: step.LogInfo, text: "dev command !settle"),
      the_ask(rules:, state:),
    ]
    as "one info line, then one ask: the sender's account and character, the epoch of its login and the Skyplot property"
  assert asking.asking == Some(Settling) as "the ask waits for its answer"
  assert asking.residence == None
    as "the residence is the character's only at the answer"
  assert asking.saves == state.saves
    as "the settle takes no save number: the login's epoch is its fence"
  assert driver.written_ids(outs) == []
    as "HousingLib.IsResidenceOwner: no message carries the id, the client is told nothing yet"
  let other =
    character.State(
      ..state,
      character_id: store.character_id(99),
      saves: character.Saves(
        ..state.saves,
        session_epoch: character_support.epoch(number: 5),
      ),
    )
  let #(_, other_outs) = settled_by(state: other, rules:)
  assert list.last(other_outs) == Ok(the_ask(rules:, state: other))
    as "another character's settle names its own character and the epoch of its login"
  assert the_ask(rules:, state: other) != the_ask(rules:, state:)
    as "so the ask follows the sender: the two differ"
}

pub fn a_settled_answer_tells_the_player_and_keeps_the_residence_id_in_the_state_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(asking, _) = settled_by(state:, rules:)
  let #(after, outs) =
    answered(
      state: asking,
      rules:,
      outcome: Answered(ForResidence(ResidenceSettled(residence: held()))),
    )
  assert after.residence == Some(held())
    as "ResidenceSettled: the state holds the residence id the store made"
  assert after.asking == None as "and the ask is over"
  assert driver.system_lines(outs) == ["residence 12 on property 35 settled"]
    as "one System line gives the id and the property"
  assert driver.written_ids(outs) == [frame_0x1c8]
    as "HousingLib.IsResidenceOwner: the line is all the client is sent, as no message carries the id"
  assert driver.warnings(outs) == [] as "a settle that took is no warning"
  assert !list.any(outs, fn(out) {
    case out {
      Log(level: LogError, ..) | Ends(..) | Ask(..) -> True
      _ -> False
    }
  })
    as "no error is logged, the connection goes on and nothing more is asked"
  assert State(..after, residence: None, asking: None)
    == State(..state, asking: None)
    as "nothing else of the character changed"
}

pub fn an_unavailable_answer_says_the_settle_was_not_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(asking, _) = settled_by(state:, rules:)
  let #(after, outs) =
    answered(state: asking, rules:, outcome: Answered(store.Unavailable))
  assert outs
    == [
      Ends(
        level: LogError,
        text: "dev command !settle: the store is unavailable",
      ),
    ]
    as "an unanswered write may have committed: the connection ends with the words of a lost ask, as a bind's does"
  assert after.residence == None
    as "a settle that was not answered is not taken as held"
  let #(_, ended) = answered(state: asking, rules:, outcome: EndedBeforeAnswer)
  assert ended
    == [
      Ends(
        level: LogError,
        text: "dev command !settle: the store ended before it answered",
      ),
    ]
    as "a store that ended before it answered ends the connection the same way"
  let #(stopped, stopping) =
    answered(state: asking, rules:, outcome: StoppedWaiting)
  assert stopped.residence == None && stopping == [StopsWaiting]
    as "a stopping server ends the wait with no line"
}

pub fn a_not_held_answer_logs_a_warning_and_says_nothing_was_saved_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(asking, _) = settled_by(state:, rules:)
  let #(after, outs) =
    answered(
      state: asking,
      rules:,
      outcome: Answered(ForResidence(ResidenceNotHeld)),
    )
  assert driver.warnings(outs)
    == [
      "dev command !settle saved nothing: a later login or a newer save holds the character",
    ]
    as "ResidenceNotHeld: one warning that names the cause"
  assert driver.system_lines(outs) == ["!settle saved nothing"]
    as "and one System line that says nothing was saved"
  assert after.residence == None && after.asking == None
    as "nothing changed and the ask is over"
  assert !list.any(outs, fn(out) {
    case out {
      Log(level: LogError, ..) | Ends(..) | Ask(..) -> True
      _ -> False
    }
  })
    as "the connection goes on: no error, no end, no ask"
  let #(_, saved) =
    answered(
      state: asking,
      rules:,
      outcome: Answered(ForResidence(ResidenceSettled(residence: held()))),
    )
  assert driver.warnings(saved) == []
    as "a settle that took logs no warning, so the warning above is the answer's"
}

pub fn a_refused_answer_logs_the_constraint_name_as_an_error_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(asking, _) = settled_by(state:, rules:)
  list.each(["residence_property_id_is_positive", "a_check"], fn(constraint) {
    let #(after, outs) =
      answered(
        state: asking,
        rules:,
        outcome: Answered(ForResidence(ResidenceRefused(constraint:))),
      )
    assert list.filter(outs, fn(out) {
        case out {
          Log(level: LogError, ..) -> True
          _ -> False
        }
      })
      == [
        Log(
          level: LogError,
          text: "dev command !settle was refused by the constraint "
            <> constraint
            <> "; nothing was saved",
        ),
      ]
      as "ResidenceRefused: one error line that names the constraint the database named"
    assert driver.system_lines(outs) == ["!settle saved nothing"]
      as "and one System line that says nothing was saved"
    assert after.residence == None && after.asking == None
      as "nothing changed and the ask is over"
    assert !list.any(outs, fn(out) {
      case out {
        Ends(..) | Ask(..) -> True
        _ -> False
      }
    })
      as "the connection goes on"
  })
}

pub fn an_already_settled_answer_says_so_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_none()
  let #(first, _) = settled_by(state:, rules:)
  let #(settled, told) =
    answered(
      state: first,
      rules:,
      outcome: Answered(ForResidence(ResidenceSettled(residence: held()))),
    )
  let #(second, asked) = settled_by(state: settled, rules:)
  assert list.last(asked) == Ok(the_ask(rules:, state: settled))
    as "the second settle asks the store again: the store is what holds the residence"
  let #(after, outs) =
    answered(
      state: second,
      rules:,
      outcome: Answered(
        ForResidence(ResidenceAlreadySettled(residence: held())),
      ),
    )
  assert after == settled
    as "ResidenceAlreadySettled: the character, its residence id and all, is as it was after the first settle"
  assert driver.system_lines(outs)
    == ["residence 12 on property 35 was already settled"]
    as "one System line that says it was already settled, with the same id"
  assert driver.system_lines(outs) != driver.system_lines(told)
    as "and is not the line of the first settle"
  assert driver.warnings(outs) == [] as "a second settle is no warning"
  assert !list.any(outs, fn(out) {
    case out {
      Log(level: LogError, ..) | Ends(..) | Ask(..) -> True
      _ -> False
    }
  })
    as "no error, no end, no ask"
  let #(taken, _) =
    answered(
      state: first,
      rules:,
      outcome: Answered(
        ForResidence(ResidenceAlreadySettled(residence: held())),
      ),
    )
  assert taken.residence == Some(held())
    as "a character that did not know its residence (an earlier settle's answer was lost) holds the store's row"
}
