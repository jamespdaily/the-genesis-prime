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
//// - A title with a lifetime is granted as any other: the 0x18A the client reads sets its remaining
////   time from the row (`opcode.0x18a.alert_text`), so the server keeps only the time of the grant.
//// - A title the character holds already is neither asked of the store nor sent: nothing is sent
////   on a duplicate grant (a marked guess), and the player is told.
//// - The lines the player reads are the design's choice (a System line, ChatChannel row 2), as
////   the other development commands' are.

import character/world_entry_support
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask.{
  Answered, ByDevCommand, EndedBeforeAnswer, RevokingTitle, SavingTitle,
}
import genesis_prime/character/character_out.{type Out, Ask, Ends, Log}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/message as character_message
import genesis_prime/data/message/owned_title_update.{OwnedTitleUpdate}
import genesis_prime/platform/step/step.{LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store.{
  ForTitles, HeldTitle, TitleAlreadyStored, TitleNotHeld, TitleNotOwned,
  TitleRefused, TitleSaved,
}
import gleam/list
import gleam/option.{None, Some}
import support/achievement_title_support as titled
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

/// The tests' entry time in Unix seconds: the time every step of the driver is taken at.
fn entered_at() -> Int {
  world_entry_support.saved_at_entry() / 1000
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
      received_unix_seconds: entered_at(),
    )),
    kind: SavingTitle(
      title_id:,
      received_unix_seconds: entered_at(),
      source: ByDevCommand,
    ),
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
  assert asking.asking
    == Some(SavingTitle(
      title_id: 1,
      received_unix_seconds: entered_at(),
      source: ByDevCommand,
    ))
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
    assert after.titles
      == [
        HeldTitle(
          title_id: 1,
          revoked: False,
          received_unix_seconds: entered_at(),
        ),
      ]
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
    assert !driver.asks_or_ends(outs)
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
  let owned =
    State(..state, titles: [
      HeldTitle(title_id: 1, revoked: False, received_unix_seconds: 0),
    ])
  let #(same, owned_outs) = granted(state: owned, rules:, title_id: 1)
  assert same == owned as "a grant of an owned title changes nothing"
  assert driver.written_ids(owned_outs) == [frame_0x1c8]
    as "nothing is sent on a duplicate grant, only the line"
  assert driver.system_lines(owned_outs) == ["title 1 is already held"]
    as "and the line says the title is held"
  assert !driver.asks_or_ends(owned_outs) as "the store is asked nothing"
  let revoked =
    State(..state, titles: [
      HeldTitle(title_id: 1, revoked: True, received_unix_seconds: 0),
    ])
  let #(_, revoked_outs) = granted(state: revoked, rules:, title_id: 1)
  assert driver.system_lines(revoked_outs) == ["title 1 is already held"]
    as "a revoked entry is an owned one: the grant says it is held"
  // An id the tables refuse is told and asked of nothing.
  list.each(
    [
      #(0, "title 0 is no title"),
      #(441, "title 441 is no title"),
    ],
    fn(row) {
      let #(title_id, line) = row
      let #(refused_state, refused_outs) = granted(state:, rules:, title_id:)
      assert refused_state == state as "the grant changes nothing"
      assert driver.system_lines(refused_outs) == [line]
        as "one System line says why"
      assert driver.written_ids(refused_outs) == [frame_0x1c8]
        as "opcode.0x18a: nothing is sent but the line"
      assert !driver.asks_or_ends(refused_outs) as "the store is asked nothing"
    },
  )
}

/// Two achievements of one input name the titles 1 and 9, which the character does not hold: the
/// ask for the first, the second waiting behind it.
fn two_titles_asked() -> #(State, Rules) {
  use tables <- titled.with_titles(
    listed: [
      titled.of_creature(id: titled.first, creature: titled.bot),
      titled.of_creature(id: titled.second, creature: titled.dagun),
    ],
    titled: [#(titled.first, 1), #(titled.second, 9)],
  )
  let #(state, rules, outs) =
    titled.earned(tables:, titles: [], creatures: [titled.bot, titled.dagun])
  assert titled.title_asks(outs:)
    == [titled.title_ask(state:, rules:, title_id: 1, then: [9])]
    as "the earn asks for the first title, the second behind it"
  #(state, rules)
}

pub fn a_title_ask_with_a_stale_epoch_or_a_refused_save_grants_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = two_titles_asked()
  // A later login holds the character: the epoch fence refused the write.
  let #(not_held, not_held_outs) =
    driver.steps(state:, rules:, messages: [
      titled.a_titles_answer(answer: TitleNotHeld),
    ])
  assert not_held.titles == [] as "TitleNotHeld: no title is held"
  assert not_held.asking == None
    as "and no second ask follows: a later login holds the character, so the next write would be refused too"
  assert not_held_outs
    == [
      Log(
        level: LogWarning,
        text: "the grant of the title 1 changed nothing: a later login holds the character",
      ),
    ]
    as "one warning names the grant and the cause, and nothing is written"
  // The table refused the value: the next title of the earn is still asked.
  let #(refused, refused_outs) =
    driver.steps(state:, rules:, messages: [
      titled.a_titles_answer(answer: TitleRefused(
        constraint: "character_title_id_fits_14_bits",
      )),
    ])
  assert refused.titles == [] as "TitleRefused: no title is held"
  assert driver.logs(refused_outs)
    == [
      #(
        LogError,
        "the database refused the grant of the title 1 by the constraint character_title_id_fits_14_bits; nothing was saved",
      ),
    ]
    as "one error line names the constraint the table named"
  assert titled.title_asks(outs: refused_outs)
    == [titled.title_ask(state: refused, rules:, title_id: 9, then: [])]
    as "a refusal of one title leaves the next one of the earn to be asked"
  assert driver.written_ids(refused_outs) == []
    as "opcode.0x18a: nothing is sent for a title the store did not keep"
  let #(last, last_outs) =
    driver.steps(state: refused, rules:, messages: [
      titled.a_titles_answer(answer: TitleNotHeld),
    ])
  assert last.titles == [] && last.asking == None
    as "the second title, refused as the first, leaves nothing held and nothing asked"
  assert driver.written_ids(last_outs) == [] as "and nothing is sent"
}

fn holding_title_1(revoked revoked: Bool) -> #(State, Rules) {
  let #(state, rules) = holding_none()
  #(
    State(..state, titles: [
      HeldTitle(title_id: 1, revoked:, received_unix_seconds: 100),
    ]),
    rules,
  )
}

fn revoked_by_the_command(
  state state: State,
  rules rules: Rules,
  title_id title_id: Int,
) -> #(State, List(Out)) {
  driver.steps(state:, rules:, messages: [
    character_message.TitleRevoked(title_id:),
  ])
}

pub fn a_revoke_sets_the_flag_and_sends_the_revoked_entry_only_for_an_owned_title_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(state, rules) = holding_title_1(revoked: False)
  let #(asking, outs) = revoked_by_the_command(state:, rules:, title_id: 1)
  assert outs
    == [
      Log(level: LogInfo, text: "dev command !title revoke"),
      Ask(
        request: store.Titles(store.RevokeTitle(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          title_id: 1,
        )),
        kind: RevokingTitle(title_id: 1),
      ),
    ]
    as "an owned title is asked of the store, with the epoch of the login as the fence"
  assert asking.titles == state.titles as "the flag is set only at the answer"
  assert driver.written_ids(outs) == []
    as "opcode.0x18a: the client is sent nothing before the store answers"
  // The two answers that leave the flag set in the table.
  list.each([TitleSaved, TitleAlreadyStored], fn(answer) {
    let #(after, sent) =
      tradeskill_learn_support.answered(
        state: asking,
        rules:,
        outcome: the_store_says(answer:),
      )
    assert after.titles
      == [HeldTitle(title_id: 1, revoked: True, received_unix_seconds: 100)]
      as "the entry is revoked and keeps its time"
    assert after.asking == None as "and the ask is over"
    assert driver.written_ids(sent) == [frame_0x18a, frame_0x1c8]
      as "opcode.0x18a: the message that marks the entry, then the command's line"
    assert world_entry_support.owned_title_updates(frames: driver.link_frames(
        outs: sent,
      ))
      == [OwnedTitleUpdate(title_id: 1, already_owned: 1, revoked: 1)]
      as "opcode.0x18a.alert_text: revoked 1 marks the entry the client holds and shows 'You have lost the title'; the client's reader never reads already_owned of a revoke, so 1 is the server's marked guess (open: the client reads any value the same)"
    assert driver.system_lines(sent) == ["title 1 revoked"]
      as "one System line says so"
  })
  // The store did not set it: nothing changes and nothing is sent but the line.
  list.each(
    [
      #(TitleNotHeld, "title 1 was not revoked"),
      #(TitleNotOwned, "title 1 was not revoked"),
      #(
        TitleRefused(constraint: "character_title_id_fits_14_bits"),
        "title 1 was not revoked",
      ),
    ],
    fn(row) {
      let #(answer, line) = row
      let #(after, sent) =
        tradeskill_learn_support.answered(
          state: asking,
          rules:,
          outcome: the_store_says(answer:),
        )
      assert after.titles == state.titles && after.asking == None
        as "nothing changes and the ask is over"
      assert driver.written_ids(sent) == [frame_0x1c8]
        as "opcode.0x18a: no entry is marked, so only the line is written"
      assert driver.system_lines(sent) == [line] as "one System line says so"
      assert list.length(driver.logs(sent)) == 1
        as "and one line is logged with the cause"
    },
  )
  // A title the character does not hold, or holds revoked already: nothing asked, nothing sent.
  let #(none, none_rules) = holding_none()
  let #(unowned, unowned_outs) =
    revoked_by_the_command(state: none, rules: none_rules, title_id: 1)
  assert unowned == none as "a revoke of a title not owned changes nothing"
  assert driver.written_ids(unowned_outs) == [frame_0x1c8]
    as "opcode.0x18a: the revoked bit marks only an entry the client holds, so only the line is sent"
  assert driver.system_lines(unowned_outs) == ["title 1 is not held"]
    as "and the line says the title is not held"
  assert !driver.asks_or_ends(unowned_outs) as "the store is asked nothing"
  let #(done, done_rules) = holding_title_1(revoked: True)
  let #(again, again_outs) =
    revoked_by_the_command(state: done, rules: done_rules, title_id: 1)
  assert again == done as "a revoke of a revoked title changes nothing"
  assert driver.system_lines(again_outs) == ["title 1 is already revoked"]
    as "and the line says so"
  assert driver.written_ids(again_outs) == [frame_0x1c8]
    as "nothing is sent but the line"
  assert !driver.asks_or_ends(again_outs) as "the store is asked nothing"
}
