//// The character rule's add of an ignore or rival entry by name, the client's 0x03B4: the checks
//// the rule makes before it asks, the find of the name, the write of the entry, and what each
//// answer of the store leaves in the held list and sends (0x03B5 an entry added, 0x03CB its type
//// changed, 0x03C4 a refusal). Expected values come from these places.
//// - `opcode.0x3b4`, `FriendshipLib.AddByName.callers`: the client sends the target's name, a
////   realm name, a type and a note; the context menu sends type 1 (Ignore) or 3 (Rival).
//// - `opcode.0x3b4.type_values`, `lua.FriendshipLib.CharacterFriendshipType`: the 4-bit type holds
////   0 to 15; the server adds types 1 and 3 and logs every other as unhandled.
//// - `0x1403e0b60.rule_12.units` and `.refused_units`: the note's text rule 12, 0 to 32 UTF-16
////   units, none of the refused units.
//// - `FriendshipLib.AddByName.name_bound`: a name over 30 units cannot be a character's.
//// - `opcode.0x3b4.realm`, `opcode.0x3c4.unknown_realm_result`: a realm that is not this one is
////   result 1, a marked guess; the whisper's rule for the realm is `opcode.0x1d4`.
//// - `lua.FriendshipLib.FriendshipResult`: the numbers and texts of the results.
//// - `opcode.0x3b5`, `opcode.0x3b5.same_identity`, `opcode.0x3cb`, `opcode.0x3cb.retype_to_ignore`:
////   an added entry is sent in 0x03B5, an Ignore on a held Rival is a 0x03CB, never a second 0x03B5.
//// - `opcode.0x3c4.empty_name`: the client prints the result's text and ignores the name, so the
////   name a 0x03C4 carries is the request's, as sent.
//// - The list limit of 100 is a marked guess (`GameFormula.friend_list_limit`: the client holds no
////   limit).
//// The choices the client cannot settle are named in each test: the order of the checks, the
//// policy for a stored row the held list lacks, and the answers of the store the rule cannot use.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{
  type Out, type Rules, Ask, AskMap, Ends, Log,
}
import genesis_prime/character/friendship/friendship
import genesis_prime/data/message/friendship_type_changed.{FriendshipTypeChanged}
import genesis_prime/platform/step/step.{LogError, LogWarning}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/friendship_support as support
import tools/owned_test

/// The spelling of the name the client sends, and the spelling the store holds for the same
/// name: they differ in case, so a reply that echoed the stored name shows.
const sent_name = "zed QU"

const stored_name = "Zed Qu"

/// The id of the character the tests add.
const other_number = 1234

/// The result numbers the rule sends, from `lua.FriendshipLib.FriendshipResult`.
const not_found = 0

const unknown_realm = 1

const invalid_note = 10

const max_rivals = 12

const max_ignored = 13

const already_rival = 18

const already_ignored = 20

const on_ignored = 21

const cannot_invite_self = 29

/// The most entries of one type the character holds: a marked guess, the client holds none
/// (`GameFormula.friend_list_limit`).
const list_limit = 100

/// A medic of level 3 holding no entries, and the rules it runs under.
fn a_player() -> #(State, Rules) {
  let #(player, rules) = driver.a_medic_at(level: 3)
  #(player.character, rules)
}

/// The id of the character the state holds.
fn own_number(state state: State) -> Int {
  store.character_id_number(id: state.character_id)
}

/// The result for a list that is full of the row's kind.
fn full_result(row row: support.Row) -> Int {
  case row.mark {
    friendship.Ignore -> max_ignored
    friendship.Rival -> max_rivals
  }
}

/// The result for an entry of the row's kind already held.
fn already_result(row row: support.Row) -> Int {
  case row.mark {
    friendship.Ignore -> already_ignored
    friendship.Rival -> already_rival
  }
}

/// The character after the rule took the add and asked the store to find the name, which the step
/// must do and nothing else.
fn finding(
  state state: State,
  rules rules: Rules,
  row row: support.Row,
  name name: String,
  realm_name realm_name: String,
  note note: String,
) -> State {
  let #(held, outs) =
    support.taken(
      state:,
      rules:,
      message: support.message(name:, realm_name:, number: row.number, note:),
      own_realm: support.realm(),
    )
  let request = support.request(name:, row:, note:)
  assert outs == [support.the_find(request:)]
    as "an add that passes the checks asks the store to find the name, and nothing else"
  assert held.asking
    == Some(character_ask.Finding(then: friendship.AddAs(request:)))
    as "the character holds the find as the ask in flight"
  assert held.friendships == state.friendships
    as "nothing is listed before the store answers"
  held
}

/// The rule's step on the store's answer to the find of the name the client sent in an empty
/// realm.
fn after_the_find(
  state state: State,
  rules rules: Rules,
  row row: support.Row,
  note note: String,
  answer answer: store.FriendshipsAnswer,
) -> #(State, List(Out)) {
  let held =
    finding(state:, rules:, row:, name: sent_name, realm_name: "", note:)
  support.answered(state: held, rules:, answer:)
}

/// The character after the find answered the character `other` and the rule asked the store to
/// add the entry, which the step must do and nothing else.
fn writing(
  state state: State,
  rules rules: Rules,
  row row: support.Row,
  note note: String,
  other other: Int,
) -> State {
  let #(held, outs) =
    after_the_find(
      state:,
      rules:,
      row:,
      note:,
      answer: support.found(number: other, name: stored_name),
    )
  let request = support.request(name: sent_name, row:, note:)
  assert outs == [support.the_add(state:, rules:, request:, other:)]
    as "a name found asks the store to add the entry, and nothing else"
  assert held.asking
    == Some(
      character_ask.Listing(change: friendship.Add(
        request:,
        other: store.character_id(number: other),
      )),
    )
    as "the character holds the add as the ask in flight"
  held
}

/// The character after the find answered the character `other`, whose held entry `friendship_id`
/// is a rival, for an Ignore, and the rule asked the store to retype the entry.
fn retyping(
  state state: State,
  rules rules: Rules,
  other other: Int,
  friendship_id friendship_id: Int,
) -> State {
  let row = support.row_of(number: 1)
  let #(held, outs) =
    after_the_find(
      state:,
      rules:,
      row:,
      note: "",
      answer: support.found(number: other, name: stored_name),
    )
  let request = support.request(name: sent_name, row:, note: "")
  assert outs == [support.the_retype(state:, rules:, request:, friendship_id:)]
    as "an Ignore of a held Rival asks the store to retype the entry, and nothing else"
  assert held.asking
    == Some(
      character_ask.Listing(change: friendship.Retype(request:, friendship_id:)),
    )
    as "the character holds the retype as the ask in flight"
  held
}

/// A refusal of the add as the character sees it: the result `result` carrying the name as sent,
/// no ask, no change to the held list, and the ask in flight ended.
fn refused_with(
  before before: State,
  after after: State,
  outs outs: List(Out),
  result result: Int,
  as_well as_well: String,
) -> Nil {
  assert support.results_of(outs:) == [#(sent_name, result)]
    as { as_well <> ": one 0x03C4 with the result and the name as sent" }
  assert driver.written_ids(outs:) == [0x03C4]
    as { as_well <> ": and nothing else is written" }
  assert support.asks_of(outs:) == []
    as { as_well <> ": nothing more is asked" }
  assert after.asking == None as { as_well <> ": the ask in flight is ended" }
  assert after.friendships == before.friendships
    as { as_well <> ": the held list is as it was" }
}

/// Nothing more is asked of the store or the map.
fn asks_nothing(outs outs: List(Out)) -> Bool {
  list.all(outs, fn(out) {
    case out {
      Ask(..) | AskMap(..) -> False
      _ -> True
    }
  })
}

// ---- 1. the find ----

pub fn friendship_rule_find_names_the_folded_name_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    let #(held, outs) =
      support.taken(
        state:,
        rules:,
        message: support.message(
          name: sent_name,
          realm_name: "",
          number: row.number,
          note: "my note",
        ),
        own_realm: support.realm(),
      )
    let assert [
      Ask(
        request: store.Friendships(store.FindCharacterByName(folded_name:)),
        kind: character_ask.Finding(then: friendship.AddAs(request:)),
      ),
    ] = outs
      as "one find of the name"
    // The store's lowercase compare (`character_name.fold`): the name sent in capitals is asked in
    // lowercase, and the request holds it as the client sent it.
    assert folded_name == "zed qu" as "the name is asked folded"
    assert request == support.request(name: sent_name, row:, note: "my note")
      as "the request holds the name and the note as sent, the mark and the realm id of the server"
    assert held.asking
      == Some(character_ask.Finding(then: friendship.AddAs(request:)))
      as "the find is the ask in flight"
    assert held.friendships == []
      as {
        "the add of type " <> int.to_string(row.number) <> " changes no list"
      }
  })
}

// ---- 2. the write ----

pub fn friendship_rule_found_name_is_written_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    let held = writing(state:, rules:, row:, note: "n", other: other_number)
    // The write names the state's account, character and epoch, the other character, the type
    // and the note (`writing` asserted the whole ask); no frame goes out before it is answered.
    assert held.friendships == []
      as "no entry is listed until the store has written it"
  })
}

// ---- 3. the saved write ----

pub fn friendship_rule_saved_write_lists_and_sends_0x3b5_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let unrelated =
    support.entry(id: support.first_id + 1, other: 7001, number: 1, note: "")
  let state = support.holding(state:, entries: [unrelated])
  list.each(support.marks(), fn(row) {
    let held = writing(state:, rules:, row:, note: "Hello", other: other_number)
    let new_id = support.first_id + 10
    let #(done, outs) =
      support.answered(
        state: held,
        rules:,
        answer: store.FriendshipSaved(friendship_id: new_id),
      )
    let entry =
      support.entry(
        id: new_id,
        other: other_number,
        number: row.number,
        note: "Hello",
      )
    assert done.friendships == [unrelated, entry]
      as "the entry the store wrote is listed after the others, with the id the store gave"
    assert support.added_of(outs:)
      == [support.listed_as(held: entry, realm_id: support.realm())]
      as "0x1405dfab0.fields: one 0x03B5 with the entry, the character id, the note, the type and the realm id of the server"
    assert driver.written_ids(outs:) == [0x03B5]
      as "and nothing else is written"
    assert done.asking == None && asks_nothing(outs) as "the add ends there"
  })
}

// ---- 4 and 5. the note ----

/// The note rows that pass text rule 12 (`0x1403e0b60.rule_12.units`): 0 to 32 UTF-16 units.
fn notes_within_the_limit() -> List(#(String, String)) {
  [
    #("an empty note", ""),
    #("32 units", string.repeat("a", 32)),
    #("16 emoji, 32 units in 16 code points", string.repeat("😀", 16)),
    #("three spaces", "   "),
  ]
}

pub fn friendship_rule_note_within_limit_is_written_as_sent_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    list.each(notes_within_the_limit(), fn(note_row) {
      let #(what, note) = note_row
      // `writing` asserts the add holds the note as sent.
      let held = writing(state:, rules:, row:, note:, other: other_number)
      assert held.asking != None as what
    })
  })
}

/// The notes text rule 12 refuses: past 32 units, and each refused unit
/// (`0x1403e0b60.rule_12.refused_units`).
fn notes_past_the_rule() -> List(#(String, String)) {
  let units = [
    0x09,
    0x0a,
    0x0d,
    0x1e,
    0x7f,
    0x80,
    0x9f,
    0xa0,
    0xad,
    0x2028,
    0xfeff,
    0xfdd0,
    0xfffe,
  ]
  [
    #("33 units", string.repeat("a", 33)),
    #("17 emoji, 34 units", string.repeat("😀", 17)),
    ..list.map(units, fn(unit) {
      #("the unit 0x" <> int.to_base16(unit), support.text(units: [unit]))
    })
  ]
}

pub fn friendship_rule_note_past_the_rule_gives_10_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    list.each(notes_past_the_rule(), fn(note_row) {
      let #(what, note) = note_row
      let #(done, outs) =
        support.taken(
          state:,
          rules:,
          message: support.message(
            name: sent_name,
            realm_name: "",
            number: row.number,
            note:,
          ),
          own_realm: support.realm(),
        )
      refused_with(
        before: state,
        after: done,
        outs:,
        result: invalid_note,
        as_well: what,
      )
    })
    // The units next to the refused ones pass: 0x1f, 0xfdf0 and 0xfffd are not in the rule's list.
    list.each([0x1f, 0xfdf0, 0xfffd], fn(unit) {
      let note = support.text(units: [unit])
      let held =
        finding(state:, rules:, row:, name: sent_name, realm_name: "", note:)
      assert held.asking != None
        as { "the unit 0x" <> int.to_base16(unit) <> " passes the rule" }
    })
  })
}

// ---- 6. the types the server does not handle ----

pub fn friendship_rule_types_the_server_does_not_handle_are_logged_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let unhandled =
    list.filter(
      int.range(from: 0, to: 16, with: [], run: fn(numbers, number) {
        [number, ..numbers]
      }),
      fn(number) { number != 1 && number != 3 },
    )
  assert list.length(unhandled) == 14
    as "the 4-bit type holds 16 values and the server handles two"
  // The type gate runs first: a note the rule refuses, a realm that is not this one and a name of
  // 31 units are still only logged.
  let variants = [
    #("a plain add", sent_name, "", ""),
    #("a note the rule refuses", sent_name, "", "\n"),
    #("a foreign realm", sent_name, "Other Realm", ""),
    #("a name of 31 units", string.repeat("a", 31), "", ""),
  ]
  list.each(unhandled, fn(number) {
    list.each(variants, fn(variant) {
      let #(what, name, realm_name, note) = variant
      let as_well = "type " <> int.to_string(number) <> ", " <> what
      let #(done, outs) =
        support.taken(
          state:,
          rules:,
          message: support.message(name:, realm_name:, number:, note:),
          own_realm: support.realm(),
        )
      let assert [Log(level: LogWarning, text:)] = outs
        as { as_well <> ": one warning, nothing asked or written" }
      assert string.contains(text, "unhandled")
        as { as_well <> ": the line says the type is unhandled" }
      assert done.asking == None && done.friendships == state.friendships
        as { as_well <> ": the connection goes on, nothing changes" }
    })
  })
}

// ---- 7 and 8. the realm ----

pub fn friendship_rule_foreign_realm_gives_1_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    list.each(["Other Realm", "Test Realm 2", "x"], fn(realm_name) {
      let #(done, outs) =
        support.taken(
          state:,
          rules:,
          message: support.message(
            name: sent_name,
            realm_name:,
            number: row.number,
            note: "",
          ),
          own_realm: support.realm(),
        )
      refused_with(
        before: state,
        after: done,
        outs:,
        result: unknown_realm,
        as_well: "the realm " <> realm_name,
      )
    })
  })
}

pub fn friendship_rule_own_realm_and_empty_realm_ask_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    // The realm rule is the whisper's (`opcode.0x1d4`): empty, this realm's name in any case.
    list.each(["", "Test Realm", "TEST REALM", "test realm"], fn(realm_name) {
      let held =
        finding(state:, rules:, row:, name: sent_name, realm_name:, note: "")
      assert held.asking != None
    })
  })
}

// ---- 9. the name ----

pub fn friendship_rule_name_past_30_units_gives_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    // 30 units ask: 30 letters, and 15 emoji of two units each.
    list.each([string.repeat("a", 30), string.repeat("😀", 15)], fn(name) {
      let held = finding(state:, rules:, row:, name:, realm_name: "", note: "")
      assert held.asking != None
    })
    // Past 30 units is not a character's name (`FriendshipLib.AddByName.name_bound`): 31 letters,
    // 16 emoji (32 units in 16 code points) and the 32,767 units the wide text's count holds.
    list.each(
      [
        #("31 units", string.repeat("a", 31)),
        #("16 emoji, 32 units", string.repeat("😀", 16)),
        #("32,767 units", string.repeat("a", 32_767)),
      ],
      fn(name_row) {
        let #(what, name) = name_row
        let #(done, outs) =
          support.taken(
            state:,
            rules:,
            message: support.message(
              name:,
              realm_name: "",
              number: row.number,
              note: "",
            ),
            own_realm: support.realm(),
          )
        assert support.results_of(outs:) == [#(name, not_found)]
          as { what <> ": result 0 with the name as sent" }
        assert support.asks_of(outs:) == [] && done.asking == None
          as { what <> ": the store is not asked" }
      },
    )
  })
}

// ---- 10. the order of the checks ----

pub fn friendship_rule_checks_before_the_ask_run_in_order_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let long_name = string.repeat("a", 31)
  // The order is the server's choice: the note, then the realm, then the name, after the type
  // gate (test 6).
  let rows = [
    #("note, realm and name all fail", "\n", "Other Realm", invalid_note),
    #("realm and name fail", "", "Other Realm", unknown_realm),
    #("only the name fails", "", "Test Realm", not_found),
  ]
  list.each(support.marks(), fn(row) {
    list.each(rows, fn(check) {
      let #(what, note, realm_name, result) = check
      let #(_, outs) =
        support.taken(
          state:,
          rules:,
          message: support.message(
            name: long_name,
            realm_name:,
            number: row.number,
            note:,
          ),
          own_realm: support.realm(),
        )
      assert support.results_of(outs:) == [#(long_name, result)]
        as { what <> ": the first check that fails answers" }
    })
  })
}

// ---- 11. a stored row the held list lacks ----

pub fn friendship_rule_already_stored_lists_the_stored_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  // The asked kind, the stored kind, and the result after the 0x03B5: the same kind answers 20 or
  // 18, the other kind only a warning.
  let rows = [
    #(1, 1, Some(already_ignored)),
    #(3, 3, Some(already_rival)),
    #(1, 3, None),
    #(3, 1, None),
  ]
  list.each(rows, fn(row) {
    let #(asked, stored, then) = row
    let asked_row = support.row_of(number: asked)
    let as_well =
      "asked " <> int.to_string(asked) <> ", stored " <> int.to_string(stored)
    let held =
      writing(
        state:,
        rules:,
        row: asked_row,
        note: "asked",
        other: other_number,
      )
    let stored_id = support.first_id + 4
    let stored_entry =
      support.entry(
        id: stored_id,
        other: other_number,
        number: stored,
        note: "stored",
      )
    let #(done, outs) =
      support.answered(
        state: held,
        rules:,
        answer: store.FriendshipAlreadyStored(
          friendship_id: stored_id,
          friendship_type: stored,
          note: "stored",
        ),
      )
    assert done.friendships == [stored_entry]
      as { as_well <> ": the stored row is listed, as the store holds it" }
    assert support.added_of(outs:)
      == [support.listed_as(held: stored_entry, realm_id: support.realm())]
      as { as_well <> ": and sent in a 0x03B5, since the client lacks it too" }
    assert support.results_of(outs:)
      == case then {
        Some(result) -> [#(sent_name, result)]
        None -> []
      }
      as { as_well <> ": the same kind answers 18 or 20, the other none" }
    assert driver.written_ids(outs:)
      == case then {
        Some(_) -> [0x03B5, 0x03C4]
        None -> [0x03B5]
      }
      as { as_well <> ": the entry is sent before the result" }
    assert asks_nothing(outs) && done.asking == None
      as { as_well <> ": no third ask" }
    assert list.length(driver.warnings(outs:))
      == case then {
        Some(_) -> 0
        None -> 1
      }
      as { as_well <> ": the other kind is a warning, the same kind a result" }
    // A second request goes from the held list. The same kind is refused again, 20 or 18; an
    // Ignore on the stored Rival retypes it, and a Rival on the stored Ignore is result 21.
    case asked_row.mark, then {
      friendship.Ignore, None -> {
        let again =
          retyping(
            state: done,
            rules:,
            other: other_number,
            friendship_id: stored_id,
          )
        assert again.asking != None
          as { as_well <> ": a second request retypes" }
      }
      _, _ -> {
        let #(after, second) =
          after_the_find(
            state: done,
            rules:,
            row: asked_row,
            note: "",
            answer: support.found(number: other_number, name: stored_name),
          )
        refused_with(
          before: done,
          after:,
          outs: second,
          result: case then {
            Some(result) -> result
            None -> on_ignored
          },
          as_well: as_well <> ": a second request",
        )
      }
    }
  })
}

// ---- 12 to 14. the checks that follow the find ----

pub fn friendship_rule_unknown_name_gives_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    let #(done, outs) =
      after_the_find(
        state:,
        rules:,
        row:,
        note: "",
        answer: store.CharacterNotFound,
      )
    refused_with(
      before: state,
      after: done,
      outs:,
      result: not_found,
      as_well: "a name no character holds",
    )
  })
}

pub fn friendship_rule_self_gives_29_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    let #(done, outs) =
      after_the_find(
        state:,
        rules:,
        row:,
        note: "",
        answer: support.found(number: own_number(state:), name: stored_name),
      )
    refused_with(
      before: state,
      after: done,
      outs:,
      result: cannot_invite_self,
      as_well: "the character's own name",
    )
  })
}

pub fn friendship_rule_already_listed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  list.each(support.marks(), fn(row) {
    let listed =
      support.holding(state:, entries: [
        support.entry(
          id: support.first_id + 2,
          other: other_number,
          number: row.number,
          note: "",
        ),
      ])
    let #(done, outs) =
      after_the_find(
        state: listed,
        rules:,
        row:,
        note: "",
        answer: support.found(number: other_number, name: stored_name),
      )
    refused_with(
      before: listed,
      after: done,
      outs:,
      result: already_result(row:),
      as_well: "an entry of the kind held already",
    )
  })
}

// ---- 15. the list limit ----

pub fn friendship_rule_list_full_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let someone = support.found(number: other_number, name: stored_name)
  list.each(support.marks(), fn(row) {
    // One short of the limit: the entry is written.
    let almost =
      support.holding(
        state:,
        entries: support.entries(count: list_limit - 1, number: row.number),
      )
    let held =
      writing(state: almost, rules:, row:, note: "", other: other_number)
    assert held.asking != None as "99 entries of the kind: one more is written"
    // At the limit: refused.
    let full =
      support.holding(
        state:,
        entries: support.entries(count: list_limit, number: row.number),
      )
    let #(done, outs) =
      after_the_find(state: full, rules:, row:, note: "", answer: someone)
    refused_with(
      before: full,
      after: done,
      outs:,
      result: full_result(row:),
      as_well: "100 entries of the kind",
    )
  })
  // A full list of ignored names does not block a rival: the lists are counted apart.
  let ignored =
    support.holding(
      state:,
      entries: support.entries(count: list_limit, number: 1),
    )
  let held =
    writing(
      state: ignored,
      rules:,
      row: support.row_of(number: 3),
      note: "",
      other: other_number,
    )
  assert held.asking != None as "100 ignored do not block a rival"
  // An Ignore on a listed Rival retypes it, which adds one to the ignored count.
  let rival =
    support.entry(
      id: support.first_id + 1,
      other: other_number,
      number: 3,
      note: "",
    )
  let one_short =
    support.holding(state:, entries: [
      rival,
      ..support.entries(count: list_limit - 1, number: 1)
      |> list.drop(1)
      |> list.append(support.entries(count: 1, number: 1))
    ])
  assert list.length(one_short.friendships) == list_limit
    as "the rival and 99 ignored are 100 entries"
  let retyped =
    retyping(
      state: one_short,
      rules:,
      other: other_number,
      friendship_id: rival.friendship_id,
    )
  assert retyped.asking != None
    as "99 ignored and the rival: the retype makes 100 and is written"
  let blocked =
    support.holding(state:, entries: [
      rival,
      ..support.entries(count: list_limit, number: 1)
    ])
  let #(done, outs) =
    after_the_find(
      state: blocked,
      rules:,
      row: support.row_of(number: 1),
      note: "",
      answer: someone,
    )
  refused_with(
    before: blocked,
    after: done,
    outs:,
    result: max_ignored,
    as_well: "100 ignored and a listed Rival: the retype would make 101",
  )
}

// ---- 16 and 17. a rival and an ignore of one character ----

pub fn friendship_rule_ignore_flips_rival_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let rival_id = support.first_id + 3
  let rival =
    support.entry(id: rival_id, other: other_number, number: 3, note: "rival")
  let other =
    support.entry(id: support.first_id + 1, other: 7001, number: 1, note: "")
  let listed = support.holding(state:, entries: [other, rival])
  let held =
    retyping(
      state: listed,
      rules:,
      other: other_number,
      friendship_id: rival_id,
    )
  let #(done, outs) =
    support.answered(
      state: held,
      rules:,
      answer: store.FriendshipSaved(friendship_id: rival_id),
    )
  assert done.friendships
    == [
      other,
      support.entry(id: rival_id, other: other_number, number: 1, note: "rival"),
    ]
    as "the held entry has the type 1 and keeps its id and note; the count is as it was"
  assert driver.written_ids(outs:) == [0x03CB]
    as "opcode.0x3cb.retype_to_ignore: one 0x03CB, never a second 0x03B5 (opcode.0x3b5.same_identity)"
  assert support.changed_in(frames: support.written(outs:))
    == [FriendshipTypeChanged(friendship_id: rival_id, friendship_type: 1)]
    as "it names the entry and the type 1"
  assert done.asking == None && asks_nothing(outs) as "the flip ends there"
}

pub fn friendship_rule_rival_on_ignored_gives_21_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let listed =
    support.holding(state:, entries: [
      support.entry(
        id: support.first_id + 2,
        other: other_number,
        number: 1,
        note: "",
      ),
    ])
  let #(done, outs) =
    after_the_find(
      state: listed,
      rules:,
      row: support.row_of(number: 3),
      note: "",
      answer: support.found(number: other_number, name: stored_name),
    )
  refused_with(
    before: listed,
    after: done,
    outs:,
    result: on_ignored,
    as_well: "a Rival on an ignored name",
  )
}

// ---- 18 to 21. the answers of a write that are not a save ----

/// The characters in a write in flight: an add and a retype.
fn writes() -> List(#(String, State, Rules)) {
  let #(state, rules) = a_player()
  let rival_id = support.first_id + 3
  let rival =
    support.entry(id: rival_id, other: other_number, number: 3, note: "")
  let listed = support.holding(state:, entries: [rival])
  [
    #(
      "an add",
      writing(
        state:,
        rules:,
        row: support.row_of(number: 1),
        note: "",
        other: other_number,
      ),
      rules,
    ),
    #(
      "a retype",
      retyping(
        state: listed,
        rules:,
        other: other_number,
        friendship_id: rival_id,
      ),
      rules,
    ),
  ]
}

pub fn friendship_rule_not_held_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(writes(), fn(write) {
    let #(what, held, rules) = write
    let #(done, outs) =
      support.answered(state: held, rules:, answer: store.FriendshipNotHeld)
    assert support.written(outs:) == []
      as { what <> ": no frame, the player is told nothing" }
    assert list.length(driver.warnings(outs:)) == 1
      as { what <> ": one warning" }
    assert done.friendships == held.friendships && done.asking == None
      as { what <> ": the held list is as it was and the ask is ended" }
    assert asks_nothing(outs) as { what <> ": nothing more is asked" }
  })
}

pub fn friendship_rule_refused_other_character_gives_0_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(writes(), fn(write) {
    let #(what, held, rules) = write
    let #(done, outs) =
      support.answered(
        state: held,
        rules:,
        answer: store.FriendshipRefused(
          constraint: "character_friendship_other_character_exists",
        ),
      )
    refused_with(
      before: held,
      after: done,
      outs:,
      result: not_found,
      as_well: what <> " of a character that is gone",
    )
  })
}

pub fn friendship_rule_refused_other_constraint_logs_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(writes(), fn(write) {
    let #(what, held, rules) = write
    list.each(
      [
        "character_friendship_not_self",
        "character_friendship_note_fits_the_client",
        "another_constraint",
      ],
      fn(constraint) {
        let as_well = what <> ", " <> constraint
        let #(done, outs) =
          support.answered(
            state: held,
            rules:,
            answer: store.FriendshipRefused(constraint:),
          )
        let assert [Log(level: LogError, text:)] = outs
          as { as_well <> ": one error line, no frame, nothing asked" }
        assert string.contains(text, constraint)
          as { as_well <> ": the line names the constraint" }
        assert done.friendships == held.friendships && done.asking == None
          as { as_well <> ": nothing changes and the ask is ended" }
      },
    )
  })
}

pub fn friendship_rule_answer_the_kind_cannot_see_ends_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  // A find answered by a write's answer, and a write answered by a find's.
  let finding =
    finding(
      state:,
      rules:,
      row: support.row_of(number: 1),
      name: sent_name,
      realm_name: "",
      note: "",
    )
  let for_a_find = [
    store.FriendshipSaved(friendship_id: support.first_id),
    store.FriendshipAlreadyStored(
      friendship_id: support.first_id,
      friendship_type: 1,
      note: "",
    ),
    store.FriendshipMissing,
    store.FriendshipNotHeld,
    store.FriendshipRefused(constraint: "another_constraint"),
  ]
  list.each(for_a_find, fn(answer) {
    let #(_, outs) = support.answered(state: finding, rules:, answer:)
    let assert [Ends(level: LogError, text:)] = outs
      as "a write's answer to a find ends the connection with an error"
    assert text != "" as "the end says why"
  })
  list.each(writes(), fn(write) {
    let #(what, held, rules) = write
    list.each(
      [
        support.found(number: other_number, name: stored_name),
        store.CharacterNotFound,
      ],
      fn(answer) {
        let #(_, outs) = support.answered(state: held, rules:, answer:)
        let assert [Ends(level: LogError, text:)] = outs
          as {
            what
            <> ": a find's answer to a write ends the connection with an error"
          }
        assert text != "" as { what <> ": the end says why" }
      },
    )
  })
}

// ---- 23. no third ask ----

pub fn friendship_rule_two_asks_at_most_test() -> Nil {
  use <- owned_test.run(10_000)
  let answers = [
    support.found(number: other_number, name: stored_name),
    store.CharacterNotFound,
    store.FriendshipSaved(friendship_id: support.first_id + 9),
    store.FriendshipAlreadyStored(
      friendship_id: support.first_id + 9,
      friendship_type: 1,
      note: "stored",
    ),
    store.FriendshipAlreadyStored(
      friendship_id: support.first_id + 9,
      friendship_type: 3,
      note: "stored",
    ),
    store.FriendshipMissing,
    store.FriendshipNotHeld,
    store.FriendshipRefused(
      constraint: "character_friendship_other_character_exists",
    ),
    store.FriendshipRefused(constraint: "another_constraint"),
  ]
  // `connection.longest_wait_ms` counts two asks in a row: the find and the write.
  list.each(writes(), fn(write) {
    let #(what, held, rules) = write
    list.each(answers, fn(answer) {
      let #(_, outs) = support.answered(state: held, rules:, answer:)
      assert asks_nothing(outs)
        as {
          what
          <> ": no answer to the write is followed by a third ask: "
          <> string.inspect(answer)
        }
    })
  })
}

// ---- 25. a retype of an entry the store lost ----

pub fn friendship_rule_retype_of_a_removed_entry_drops_it_and_gives_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let rival_id = support.first_id + 3
  let rival =
    support.entry(id: rival_id, other: other_number, number: 3, note: "")
  let other =
    support.entry(id: support.first_id + 1, other: 7001, number: 1, note: "")
  let held =
    retyping(
      state: support.holding(state:, entries: [other, rival]),
      rules:,
      other: other_number,
      friendship_id: rival_id,
    )
  let #(done, outs) =
    support.answered(state: held, rules:, answer: store.FriendshipMissing)
  assert done.friendships == [other]
    as "the entry the store no longer holds is dropped from the held list"
  assert support.results_of(outs:) == [#(sent_name, not_found)]
    as "one 0x03C4 of result 0 with the name as sent"
  assert support.changed_in(frames: support.written(outs:)) == []
    && support.added_of(outs:) == []
    as "and no 0x03CB or 0x03B5"
  assert done.asking == None && asks_nothing(outs) as "the request ends there"
}

// ---- 26. every reply carries the request ----

pub fn friendship_rule_every_reply_carries_the_request_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player()
  let own_realm = 9
  let rival_id = support.first_id + 3
  let ignored =
    support.entry(
      id: support.first_id + 2,
      other: other_number,
      number: 1,
      note: "",
    )
  let someone = support.found(number: other_number, name: stored_name)
  let ignore = support.row_of(number: 1)
  let rival_row = support.row_of(number: 3)
  // Each row: the held entries, the kind added, the answers of the store in order.
  let rows = [
    #("a name not found", [], ignore, [store.CharacterNotFound]),
    #("the character itself", [], ignore, [
      support.found(number: own_number(state:), name: stored_name),
    ]),
    #("an entry listed", [ignored], ignore, [someone]),
    #("a rival on an ignored name", [ignored], rival_row, [someone]),
    #("a full list", support.entries(count: list_limit, number: 1), ignore, [
      someone,
    ]),
    #("an add of a stored pair", [], ignore, [
      someone,
      store.FriendshipAlreadyStored(
        friendship_id: rival_id,
        friendship_type: 1,
        note: "",
      ),
    ]),
    #("an add of a character that is gone", [], ignore, [
      someone,
      store.FriendshipRefused(
        constraint: "character_friendship_other_character_exists",
      ),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(what, entries, kind, answers) = row
    let #(_, outs) =
      list.fold(
        answers,
        support.taken(
          state: support.holding(state:, entries:),
          rules:,
          message: support.message(
            name: sent_name,
            realm_name: "",
            number: kind.number,
            note: "",
          ),
          own_realm:,
        ),
        fn(so_far, answer) {
          support.answered(state: so_far.0, rules:, answer:)
        },
      )
    let results = support.results_of(outs:)
    assert results != [] as { what <> ": a result is sent" }
    list.each(results, fn(result) {
      assert result.0 == sent_name
        as {
          what
          <> ": the 0x03C4 carries the name as sent, not the stored spelling"
        }
    })
  })
  // A saved add carries the realm id of the request.
  let #(held, _) =
    support.taken(
      state:,
      rules:,
      message: support.message(
        name: sent_name,
        realm_name: "",
        number: 1,
        note: "n",
      ),
      own_realm:,
    )
  let #(held, _) = support.answered(state: held, rules:, answer: someone)
  let #(_, outs) =
    support.answered(
      state: held,
      rules:,
      answer: store.FriendshipSaved(friendship_id: support.first_id + 5),
    )
  let assert [entry] = support.added_of(outs:) as "a saved add sends one 0x03B5"
  assert entry.realm_id == own_realm
    as "the entry carries the realm id the request was made in, not a default"
}
