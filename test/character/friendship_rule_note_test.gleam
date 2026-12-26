//// The character rule's note, retype, add by identity and removal of a friend entry: the client's
//// 0x03C7 (set the note of the entry of a character), 0x03B3 (add a character by its realm and
//// id: the client's `/friend` slash command with a target sends it with the type 0, and the
//// friends window's own code never sends it), and 0x03C1 and 0x03C2 for a friend entry. Expected
//// values come from these places.
//// - `opcode.0x3c7`: the client sends the realm, the character id and the note, and checks the
////   note against text rule 12 first (`0x1403e0b60.rule_12.units`: 0 to 32 UTF-16 units, none of
////   `.refused_units`), so a note past it is result 10.
//// - `opcode.0x3c9`: the server's answer to a set note is the friendship id and the note; the
////   client stores the note on the entry with that id and raises FriendshipUpdate.
//// - `opcode.0x3b3`: the realm, the character id, the type in 4 bits and the note; the client's
////   own character list knows an offline character, so the server asks no presence.
//// - `opcode.0x3cb`: an entry of the held type 0 or 4 asked with the type 1 is retyped in place by
////   the client (`opcode.0x3cb.retype_to_ignore`); the message is the id and the new type. The
////   client has the type 4 for a friend and rival at once, which the server does not write, so a
////   rival asked of a held friend and a friend asked of a held rival are not retyped.
//// - `opcode.0x3c3`: a removed entry is sent as its friendship id.
//// - `lua.FriendshipLib.FriendshipResult`: the numbers and texts of the results (3 PlayerAlreadyFriend,
////   5 FriendshipNotFound, 10 InvalidNote, 11 MaxFriends, 13 MaxIgnored).
//// The choices the client cannot settle are marked `[guess]` in each test: the result of a note
//// on a character the player does not list (5), the realm of a message by identity that is not
//// this server's (1), the limit of 100 entries of a type, and that a removal changes only the
//// player's own entry.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_name
import genesis_prime/character/character_rule.{type Out, type Rules, Ask, Log}
import genesis_prime/character/friendship/friendship
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/message as character_message
import genesis_prime/data/message/friend_window_asked
import genesis_prime/data/message/friendship_note_changed.{FriendshipNoteChanged}
import genesis_prime/data/message/friendship_set_note_by_name.{
  FriendshipSetNoteByName,
}
import genesis_prime/data/message/friendship_type_changed.{FriendshipTypeChanged}
import genesis_prime/link/message as link_message
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/facts_support
import support/friendship_support as support
import tools/owned_test

/// The id of the character the tests hold an entry about.
const other_number = 1234

/// The name the client sends in a removal by name, and the spelling the store holds.
const sent_name = "zed QU"

const stored_name = "Zed Qu"

/// The result numbers the rule sends, from `lua.FriendshipLib.FriendshipResult`.
const not_found = 0

const unknown_realm = 1

const already_friend = 3

const friendship_not_found = 5

const invalid_note = 10

const max_friends = 11

const max_ignored = 13

const on_ignored = 21

const cannot_invite_self = 29

/// The note the held entries keep through a retype.
const kept_note = "keep me"

/// A player holding one entry of the type `number` about the character `other_number`, with the
/// note `note`, and the entry's id.
fn holding_one(
  number number: Int,
  note note: String,
) -> #(State, Rules, store.HeldFriendship) {
  let #(state, rules) = support.a_player()
  let entry =
    support.entry(id: support.first_id + 1, other: other_number, number:, note:)
  #(support.holding(state:, entries: [entry]), rules, entry)
}

// ---- 14. the note ----

pub fn friendship_rule_set_note_stores_and_answers_test() -> Nil {
  use <- owned_test.run(10_000)
  // A note is set on an entry of each type the server lists: friend, ignore and rival.
  list.each([0, 1, 3], fn(number) {
    let #(state, rules, entry) = holding_one(number:, note: "old")
    let what = "the entry of the type " <> int.to_string(number)
    let #(held, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.sets_note(
          realm_id: support.realm(),
          character_id: other_number,
          note: "Hello",
        ),
        own_realm: support.realm(),
      )
    assert outs
      == [
        support.the_set_note(
          state:,
          rules:,
          note: "Hello",
          friendship_id: entry.friendship_id,
        ),
      ]
      as {
        what
        <> ": a note on a listed entry asks the store to set it, and nothing else"
      }
    assert held.asking
      == Some(
        character_ask.Listing(change: friendship.SetNote(
          note: "Hello",
          friendship_id: entry.friendship_id,
        )),
      )
      as { what <> ": the character holds the set as the ask in flight" }
    assert held.friendships == state.friendships
      as { what <> ": the held list is as it was until the store answers" }
    let #(done, outs) =
      support.answered(
        state: held,
        rules:,
        answer: store.FriendshipSaved(friendship_id: entry.friendship_id),
      )
    assert done.friendships == [store.HeldFriendship(..entry, note: "Hello")]
      as {
        what
        <> ": the entry keeps its id, its type and its character and holds the note"
      }
    assert support.note_changes_in(frames: support.written(outs:))
      == [
        FriendshipNoteChanged(friendship_id: entry.friendship_id, note: "Hello"),
      ]
      as { what <> ": opcode.0x3c9: one 0x03C9 with the id and the note" }
    assert driver.written_ids(outs:) == [0x03C9]
      as { what <> ": and nothing else is written" }
    assert done.asking == None && support.asks_nothing(outs)
      as { what <> ": the set ends there" }
  })
  // The note may be cleared and may be 32 units, the most the client's rule takes.
  let #(state, rules, entry) = holding_one(number: 0, note: "old")
  list.each(["", string.repeat("a", 32)], fn(note) {
    let #(held, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.sets_note(
          realm_id: support.realm(),
          character_id: other_number,
          note:,
        ),
        own_realm: support.realm(),
      )
    assert outs
      == [
        support.the_set_note(
          state:,
          rules:,
          note:,
          friendship_id: entry.friendship_id,
        ),
      ]
      as "a note the rule takes is written as sent"
    assert held.asking != None as "and its set is in flight"
  })
  // A note the client's rule refuses is result 10, with no ask and no change.
  list.each(support.notes_past_the_rule(), fn(row) {
    let #(what, note) = row
    let #(done, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.sets_note(
          realm_id: support.realm(),
          character_id: other_number,
          note:,
        ),
        own_realm: support.realm(),
      )
    support.refused_with(
      before: state,
      after: done,
      outs:,
      name: "",
      result: invalid_note,
      as_well: what,
    )
  })
  // The store's other answers: the entry is gone (its character was deleted), or a later login
  // holds the character.
  let #(held, _) =
    support.taken_asked(
      state:,
      rules:,
      asked: support.sets_note(
        realm_id: support.realm(),
        character_id: other_number,
        note: "Hello",
      ),
      own_realm: support.realm(),
    )
  let #(gone, outs) =
    support.answered(state: held, rules:, answer: store.FriendshipMissing)
  assert gone.friendships == []
    as "an entry the store lost leaves the held list"
  assert support.removed_of(outs:) == [entry.friendship_id]
    as "and the client's window, as a 0x03C3"
  assert support.results_of(outs:) == [#("", not_found)]
    as "and the set is told as a character no one has"
  let #(same, outs) =
    support.answered(state: held, rules:, answer: store.FriendshipNotHeld)
  assert same.friendships == state.friendships
    as "a character another login holds keeps its entries"
  assert outs
    == [
      Log(
        level: LogWarning,
        text: "the write of an entry changed nothing: a later login holds the character",
      ),
    ]
    as "and the set is logged, with no frame"
}

// ---- 15. the note on a character the player does not list ----

pub fn friendship_rule_set_note_on_an_unlisted_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one(number: 0, note: "old")
  // [guess] The client's reader and Lua show no result for a note on an entry the player does not
  // hold, so the server sends result 5 (FriendshipNotFound, "Friends_NotFound"): nothing is
  // written and the held list is as it was.
  list.each(
    [
      #("a character with no entry", support.realm(), 9999),
      #(
        "an entry of another realm's character",
        support.realm() + 1,
        other_number,
      ),
    ],
    fn(row) {
      let #(what, realm_id, character_id) = row
      let #(done, outs) =
        support.taken_asked(
          state:,
          rules:,
          asked: support.sets_note(realm_id:, character_id:, note: "Hello"),
          own_realm: support.realm(),
        )
      support.refused_with(
        before: state,
        after: done,
        outs:,
        name: "",
        result: friendship_not_found,
        as_well: what,
      )
    },
  )
  // A player holding nothing refuses the same.
  let #(empty, rules) = support.a_player()
  let #(done, outs) =
    support.taken_asked(
      state: empty,
      rules:,
      asked: support.sets_note(
        realm_id: support.realm(),
        character_id: other_number,
        note: "Hello",
      ),
      own_realm: support.realm(),
    )
  support.refused_with(
    before: empty,
    after: done,
    outs:,
    name: "",
    result: friendship_not_found,
    as_well: "an empty list",
  )
}

// ---- 16. the retype ----

/// The retypes the server writes through 0x03B3 or 0x03B4 with a held entry, as `#(held type,
/// asked type)`: a friend or a rival becomes an ignore, and an ignore a friend
/// (`opcode.0x3cb.retype_to_ignore`).
fn retypes() -> List(#(Int, Int)) {
  [#(0, 1), #(3, 1), #(1, 0)]
}

pub fn friendship_rule_set_type_keeps_the_note_test() -> Nil {
  use <- owned_test.run(10_000)
  list.each(retypes(), fn(row) {
    let #(from, to) = row
    let what =
      "the entry of the type "
      <> int.to_string(from)
      <> " asked as "
      <> int.to_string(to)
    let #(state, rules, entry) = holding_one(number: from, note: kept_note)
    let to_row = support.any_row_of(number: to)
    let request = support.identity_request(row: to_row, note: "the sent note")
    let #(held, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.add_by_identity(
          realm_id: support.realm(),
          character_id: other_number,
          number: to,
          note: "the sent note",
        ),
        own_realm: support.realm(),
      )
    assert outs
      == [
        support.the_retype(
          state:,
          rules:,
          request:,
          friendship_id: entry.friendship_id,
        ),
      ]
      as {
        what
        <> ": asks the store to retype the entry in place, and nothing else"
      }
    assert held.asking
      == Some(
        character_ask.Listing(change: friendship.Retype(
          request:,
          friendship_id: entry.friendship_id,
        )),
      )
      as { what <> ": the character holds the retype as the ask in flight" }
    let #(done, outs) =
      support.answered(
        state: held,
        rules:,
        answer: store.FriendshipSaved(friendship_id: entry.friendship_id),
      )
    assert done.friendships
      == [store.HeldFriendship(..entry, friendship_type: to)]
      as {
        what
        <> ": the entry has the new type and keeps its note, not the note sent"
      }
    assert support.changed_in(frames: support.written(outs:))
      == [
        FriendshipTypeChanged(
          friendship_id: entry.friendship_id,
          friendship_type: to,
        ),
      ]
      as { what <> ": opcode.0x3cb: one 0x03CB with the id and the new type" }
    assert driver.written_ids(outs:) == [0x03CB]
      as { what <> ": never a second 0x03B5" }
  })
  // The type the entry holds is its "already" result, and an ignore is not made a rival (the
  // same result as the add by name: 21).
  list.each([#(0, 0, already_friend), #(1, 3, on_ignored)], fn(row) {
    let #(from, to, result) = row
    let #(state, rules, _) = holding_one(number: from, note: kept_note)
    let #(done, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.add_by_identity(
          realm_id: support.realm(),
          character_id: other_number,
          number: to,
          note: "",
        ),
        own_realm: support.realm(),
      )
    support.refused_with(
      before: state,
      after: done,
      outs:,
      name: "",
      result:,
      as_well: "the entry of the type "
        <> int.to_string(from)
        <> " asked as "
        <> int.to_string(to),
    )
  })
  // A friend and rival at once is the client's type 4, which the server does not write: a rival
  // asked of a held friend and a friend asked of a held rival are not retyped, so the store, which
  // holds one entry per pair, answers with the row it holds.
  list.each([#(0, 3), #(3, 0)], fn(row) {
    let #(from, to) = row
    let what =
      "the entry of the type "
      <> int.to_string(from)
      <> " asked as "
      <> int.to_string(to)
    let #(state, rules, _) = holding_one(number: from, note: kept_note)
    let request =
      support.identity_request(row: support.any_row_of(number: to), note: "")
    let #(_, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.add_by_identity(
          realm_id: support.realm(),
          character_id: other_number,
          number: to,
          note: "",
        ),
        own_realm: support.realm(),
      )
    assert outs
      == [support.the_add(state:, rules:, request:, other: other_number)]
      as { what <> ": asks the store to add the row, not to retype the entry" }
  })
}

// ---- 17. the add by identity ----

pub fn friendship_rule_add_by_identity_of_an_offline_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  // The message names the character by realm and id, so no find of a name is asked and no
  // presence is read: the row is written for a character that is offline as well.
  list.each(support.marks(), fn(row) {
    let what = "the type " <> int.to_string(row.number)
    let request = support.identity_request(row:, note: "Hello")
    let #(held, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.add_by_identity(
          realm_id: support.realm(),
          character_id: other_number,
          number: row.number,
          note: "Hello",
        ),
        own_realm: support.realm(),
      )
    assert outs
      == [support.the_add(state:, rules:, request:, other: other_number)]
      as { what <> ": asks the store to add the row, and nothing else" }
    assert held.asking
      == Some(
        character_ask.Listing(change: friendship.Add(
          request:,
          other: store.character_id(number: other_number),
        )),
      )
      as { what <> ": the character holds the add as the ask in flight" }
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
    assert done.friendships == [entry]
      as {
        what <> ": the row the store wrote is listed with its id and the note"
      }
    assert support.added_of(outs:)
      == [support.listed_as(held: entry, realm_id: support.realm())]
      as { what <> ": one 0x03B5 with the entry" }
    assert driver.written_ids(outs:) == [0x03B5]
      as { what <> ": and nothing else is written" }
  })
  // The checks of the message, in the order of the add by name.
  let ignore = support.row_of(number: 1)
  let refused = fn(asked, result, what) {
    let #(done, outs) =
      support.taken_asked(state:, rules:, asked:, own_realm: support.realm())
    support.refused_with(
      before: state,
      after: done,
      outs:,
      name: "",
      result:,
      as_well: what,
    )
  }
  refused(
    support.add_by_identity(
      realm_id: support.realm(),
      character_id: other_number,
      number: ignore.number,
      note: string.repeat("a", 33),
    ),
    invalid_note,
    "a note past the rule",
  )
  // [guess] The client shows no result for another realm's identity: result 1 (RealmNotFound),
  // as for a name of another realm.
  refused(
    support.add_by_identity(
      realm_id: support.realm() + 1,
      character_id: other_number,
      number: ignore.number,
      note: "",
    ),
    unknown_realm,
    "another realm's identity",
  )
  refused(
    support.add_by_identity(
      realm_id: support.realm(),
      character_id: support.own_number(state:),
      number: ignore.number,
      note: "",
    ),
    cannot_invite_self,
    "the player's own identity",
  )
  // The identity is 64 bits, the store's character key 63: an id past it names no character, so
  // the rule answers result 0 and does not ask the store with a number it cannot hold.
  refused(
    support.add_by_identity(
      realm_id: support.realm(),
      character_id: 9_223_372_036_854_775_808,
      number: ignore.number,
      note: "",
    ),
    not_found,
    "an identity past the store's key",
  )
  // A character the store does not hold (the foreign key of the row) is result 0.
  let #(held, _) =
    support.taken_asked(
      state:,
      rules:,
      asked: support.add_by_identity(
        realm_id: support.realm(),
        character_id: other_number,
        number: ignore.number,
        note: "",
      ),
      own_realm: support.realm(),
    )
  let #(done, outs) =
    support.answered(
      state: held,
      rules:,
      answer: store.FriendshipRefused(
        constraint: "character_friendship_other_character_exists",
      ),
    )
  assert support.results_of(outs:) == [#("", not_found)]
    as "a character the store does not hold is result 0"
  assert done.friendships == [] as "and nothing is listed"
  // The types the server does not add by identity are logged as unhandled and keep the connection.
  // The type 0 of a character the player does not list is one of them: the client sends it for
  // `/friend` with a target (0x1405e3030), which needs an invite, and a friend written at once
  // would have none.
  list.each([0, 2, 4, 5, 8, 15], fn(number) {
    let #(done, outs) =
      support.taken_asked(
        state:,
        rules:,
        asked: support.add_by_identity(
          realm_id: support.realm(),
          character_id: other_number,
          number:,
          note: "",
        ),
        own_realm: support.realm(),
      )
    assert driver.written_ids(outs:) == []
      as { "the type " <> int.to_string(number) <> " writes no frame" }
    assert support.asks_of(outs:) == []
      as { "the type " <> int.to_string(number) <> " asks nothing" }
    assert list.any(outs, fn(out) {
      case out {
        Log(level: LogWarning, ..) -> True
        _ -> False
      }
    })
      as { "the type " <> int.to_string(number) <> " is logged as unhandled" }
    assert done.friendships == state.friendships
  })
}

// ---- 18. the counts ----

pub fn friendship_rule_friend_and_ignore_counts_are_separate_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  // [guess] The limit is 100 entries of a type, as for the ignore and rival lists
  // (`GameFormula.friend_list_limit`: the client holds no limit).
  let new_number = 7777
  let add = fn(state, number) {
    support.taken_asked(
      state:,
      rules:,
      asked: support.add_by_identity(
        realm_id: support.realm(),
        character_id: new_number,
        number:,
        note: "",
      ),
      own_realm: support.realm(),
    )
  }
  // A friend is written only for a character the player lists, as an ignore turned into a friend
  // (a friend of a character not listed is logged as unhandled), so the character asked about
  // holds an ignore entry of its own.
  let ignored_entry =
    support.entry(
      id: support.first_id + 500,
      other: new_number,
      number: 1,
      note: "",
    )
  let full_of_friends =
    support.holding(state:, entries: support.entries(count: 100, number: 0))
  let full_of_ignored =
    support.holding(state:, entries: support.entries(count: 100, number: 1))
  let friends_and_ignored = fn(count) {
    support.holding(state:, entries: [
      ignored_entry,
      ..support.entries(count:, number: 0)
    ])
  }
  // 100 friends do not block an ignore.
  let ignore = support.row_of(number: 1)
  let #(_, outs) = add(full_of_friends, 1)
  assert outs
    == [
      support.the_add(
        state: full_of_friends,
        rules:,
        request: support.identity_request(row: ignore, note: ""),
        other: new_number,
      ),
    ]
    as "100 friends do not block an ignore: the row is added"
  // 100 ignores do not block a friend: the ignore of the character becomes a friend.
  let ignores_with_the_character =
    support.holding(state:, entries: [
      ignored_entry,
      ..support.entries(count: 99, number: 1)
    ])
  let #(_, outs) = add(ignores_with_the_character, 0)
  assert outs
    == [
      support.the_retype(
        state: ignores_with_the_character,
        rules:,
        request: support.identity_request(row: support.friend_row(), note: ""),
        friendship_id: ignored_entry.friendship_id,
      ),
    ]
    as "100 ignores do not block a friend: the entry is retyped"
  // Each list is full for its own type: the 101st friend is result 11 and the 101st ignore 13.
  let full_with_the_character = friends_and_ignored(100)
  let #(done, outs) = add(full_with_the_character, 0)
  support.refused_with(
    before: full_with_the_character,
    after: done,
    outs:,
    name: "",
    result: max_friends,
    as_well: "the 101st friend",
  )
  let #(done, outs) = add(full_of_ignored, 1)
  support.refused_with(
    before: full_of_ignored,
    after: done,
    outs:,
    name: "",
    result: max_ignored,
    as_well: "the 101st ignore",
  )
  // 99 of a type are not full.
  let almost = friends_and_ignored(99)
  let #(_, outs) = add(almost, 0)
  assert outs
    == [
      support.the_retype(
        state: almost,
        rules:,
        request: support.identity_request(row: support.friend_row(), note: ""),
        friendship_id: ignored_entry.friendship_id,
      ),
    ]
    as "99 friends are not full"
}

// ---- 19. the removal of a friend entry ----

pub fn friendship_rule_remove_a_friend_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let friend = support.friend_row()
  let #(state, rules, entry) = holding_one(number: 0, note: kept_note)
  let request = support.identity_request(row: friend, note: "")
  let removal =
    support.the_removal(
      state:,
      rules:,
      request:,
      friendship_id: entry.friendship_id,
    )
  let removed = fn(held) {
    let #(done, outs) =
      support.answered(
        state: held,
        rules:,
        answer: store.FriendshipSaved(friendship_id: entry.friendship_id),
      )
    assert done.friendships == [] as "the entry leaves the held list"
    assert support.removed_of(outs:) == [entry.friendship_id]
      as "opcode.0x3c3: one 0x03C3 with the entry's id"
    assert driver.written_ids(outs:) == [0x03C3]
      as "and nothing else is written"
    assert done.asking == None && support.asks_nothing(outs)
      as "the removal ends there"
  }
  // By identity: the held entry names the row, so the removal is asked at once. [guess] The
  // removal is one-sided: the ask is one removal of the player's own row, and no ask or message
  // goes to the other character, whose entry about the player stays.
  let #(held, outs) =
    support.taken_asked(
      state:,
      rules:,
      asked: support.remove_by_identity(
        realm_id: support.realm(),
        character_id: other_number,
        number: 0,
      ),
      own_realm: support.realm(),
    )
  assert outs == [removal]
    as "a removal of a friend by identity asks the store to remove the player's own row, and nothing else"
  assert held.asking
    == Some(
      character_ask.Listing(change: friendship.Remove(
        request:,
        friendship_id: entry.friendship_id,
      )),
    )
    as "the character holds the removal as the ask in flight"
  removed(held)
  // By name: the store finds the name, then the removal is asked.
  let by_name = support.request(name: sent_name, row: friend, note: "")
  let found =
    support.asked_to_find(
      state:,
      rules:,
      asked: support.remove_by_name(name: sent_name, realm_name: "", number: 0),
      request: by_name,
      then: friendship.RemoveAs(request: by_name),
      what: "a removal of a friend by name",
    )
  let #(held, outs) =
    support.answered(
      state: found,
      rules:,
      answer: support.found(number: other_number, name: stored_name),
    )
  assert outs
    == [
      support.the_removal(
        state:,
        rules:,
        request: by_name,
        friendship_id: entry.friendship_id,
      ),
    ]
    as "the character found asks the store to remove the player's own row, and nothing else"
  removed(held)
  // A pair the player holds no friend entry for is result 5 (a marked guess: the client raises no
  // result for a removal), and an entry of another kind is not a friend entry.
  let #(ignored, rules, _) = holding_one(number: 1, note: "")
  list.each(
    [
      #("a character with no entry", state, 9999),
      #("an ignore", ignored, other_number),
    ],
    fn(row) {
      let #(what, held, character_id) = row
      let #(done, outs) =
        support.taken_asked(
          state: held,
          rules:,
          asked: support.remove_by_identity(
            realm_id: support.realm(),
            character_id:,
            number: 0,
          ),
          own_realm: support.realm(),
        )
      support.refused_with(
        before: held,
        after: done,
        outs:,
        name: "",
        result: friendship_not_found,
        as_well: what,
      )
    },
  )
}

// ---- 17. the note by name ----

/// The character's step on the client's 0x03C8 for the character `name` of the realm named
/// `realm_name`.
fn noted_by_name(
  state state: State,
  rules rules: Rules,
  name name: String,
  realm_name realm_name: String,
  note note: String,
) -> #(State, List(Out)) {
  character_rule.step(
    state:,
    rules:,
    now: world_entry_support.now(),
    message: character_message.Forwarded(
      seq: 1,
      intent: intent_character.FriendWindow(
        asked: friend_window_asked.FriendshipSetNoteByName(
          message: FriendshipSetNoteByName(name:, realm_name:, note:),
        ),
      ),
      facts: facts_support.none(),
    ),
  )
}

pub fn a_note_by_name_is_set_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, entry) = holding_one(number: 0, note: "old")
  let request =
    friendship.Request(
      name: sent_name,
      mark: friendship.Friend,
      note: "Hello",
      own_realm: rules.realm_id,
    )
  let find =
    Ask(
      request: store.Friendships(
        request: store.FindCharacterByName(folded_name: character_name.fold(
          name: sent_name,
        )),
      ),
      kind: character_ask.Finding(then: friendship.NoteAs(request:)),
    )
  let by_name = fn(state, rules) {
    noted_by_name(
      state:,
      rules:,
      name: sent_name,
      realm_name: support.realm_name(),
      note: "Hello",
    )
  }

  // The name is found, the entry takes the note and the client is told by its friendship id.
  let #(finding, outs) = by_name(state, rules)
  assert outs
    == [character_rule.ToLink(link_message.Settled(seq: 1, frames: [])), find]
  let #(writing, outs) =
    support.answered(
      state: finding,
      rules:,
      answer: support.found(number: other_number, name: stored_name),
    )
  assert support.asks_of(outs:)
    == [
      support.the_set_note(
        state:,
        rules:,
        note: "Hello",
        friendship_id: entry.friendship_id,
      ),
    ]
  let #(done, outs) =
    support.answered(
      state: writing,
      rules:,
      answer: store.FriendshipSaved(friendship_id: entry.friendship_id),
    )
  assert done.friendships == [store.HeldFriendship(..entry, note: "Hello")]
  assert support.note_changes_in(frames: support.written(outs:))
    == [
      FriendshipNoteChanged(friendship_id: entry.friendship_id, note: "Hello"),
    ]

  // [guess] A character the player does not list is result 5.
  let #(empty, rules) = support.a_player()
  let #(finding, _) = by_name(empty, rules)
  let #(_, outs) =
    support.answered(
      state: finding,
      rules:,
      answer: support.found(number: other_number, name: stored_name),
    )
  assert support.results_of(outs:) == [#(sent_name, friendship_not_found)]
  assert support.asks_of(outs:) == []

  // No character has the name.
  let #(finding, _) = by_name(state, rules)
  let #(_, outs) =
    support.answered(state: finding, rules:, answer: store.CharacterNotFound)
  assert support.results_of(outs:) == [#(sent_name, not_found)]
  assert support.asks_of(outs:) == []

  // A note past the client's rule and another realm are refused before any find.
  list.each(support.notes_past_the_rule(), fn(refused) {
    let #(what, note) = refused
    let #(_, outs) =
      noted_by_name(
        state:,
        rules:,
        name: sent_name,
        realm_name: support.realm_name(),
        note:,
      )
    assert support.results_of(outs:) == [#(sent_name, invalid_note)] as what
    assert support.asks_of(outs:) == [] as what
  })
  let #(_, outs) =
    noted_by_name(
      state:,
      rules:,
      name: sent_name,
      realm_name: "Elsewhere",
      note: "Hello",
    )
  assert support.results_of(outs:) == [#(sent_name, unknown_realm)]
  assert support.asks_of(outs:) == []
}
