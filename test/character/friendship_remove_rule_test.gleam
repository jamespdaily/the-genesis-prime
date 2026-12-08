//// The character rule's removal of an ignore or rival entry, the client's 0x03C1 (by identity)
//// and 0x03C2 (by name): the held entry the request matches, the find of the name, the store's
//// removal, and what each answer leaves in the held list and sends (0x03C3 an entry removed,
//// 0x03C4 a refusal). Expected values come from these places.
//// - `opcode.0x3c1`, `opcode.0x3c2`, `opcode.0x3c1.senders`, `opcode.0x3c2.senders`: the client
////   sends the realm and id, or the name and realm name, and a type of 0 to 15
////   (`lua.FriendshipLib.CharacterFriendshipType`); the server removes the types 1 (ignore) and 3
////   (rival) and logs every other as unhandled.
//// - `opcode.0x3c3`, `FriendsList.lua:604-613`: a removal that succeeds is told by one 0x03C3
////   with the entry's friendship id, which the client removes from its lists and prints its own
////   line for; the rule matches the held entry by the request's identity to get the id.
//// - `lua.FriendshipLib.FriendshipResult`, `FriendsList.lua:147-148`: the numbers and texts of
////   the results; 22 is "Player not a Rival" and 23 is "Player not Ignored". The client raises
////   neither itself, so the server's choice of them for a pair not held is a marked guess.
//// - `FriendshipLib.AddByName.name_bound`: a name over 30 units cannot be a character's;
////   `opcode.0x3c4.unknown_realm_result`: a realm that is not this one is result 1, a marked
////   guess.
//// - `opcode.0x3c4.empty_name`: the client prints the result's text and ignores the name, so a
////   0x03C4 carries the request's name as sent, and an empty one for a removal by identity.
//// - The store's removal (`friendship_store_remove_test`, `friendship_store_remove_stale_epoch_test`):
////   `Saved` when the row is deleted, `Missing` when the character holds none, `NotHeld` when the
////   login's epoch is stale. A removal never gets result 0 for a refusal of the store.
//// The choices the client cannot settle are named in each test: the results 22 and 23, the order
//// of the checks, and the policy for a held entry of a type this step does not remove.

import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_rule.{type Out, type Rules, Ends, Log}
import genesis_prime/character/friendship/friendship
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

/// The results the rule sends, from `lua.FriendshipLib.FriendshipResult`.
const not_found = 0

const unknown_realm = 1

const not_rival = 22

const not_ignored = 23

/// A character no entry names.
const nobody = 9999

/// How the client names the entry to remove: by realm and id (0x03C1) or by name (0x03C2).
type Via {
  ByIdentity(realm_id: Int)
  ByName
}

/// The two ways, the identity in this server's realm.
fn vias() -> List(Via) {
  [ByIdentity(realm_id: support.realm()), ByName]
}

fn via_text(via via: Via) -> String {
  case via {
    ByIdentity(realm_id:) -> "by identity of realm " <> int.to_string(realm_id)
    ByName -> "by name"
  }
}

/// The name a 0x03C4 for a removal carries: empty for an identity, as sent for a name.
fn name_of(via via: Via) -> String {
  case via {
    ByIdentity(..) -> ""
    ByName -> sent_name
  }
}

/// The request the rule holds for a removal of the kind of `row`.
fn request_of(via via: Via, row row: support.Row) -> friendship.Request {
  support.request(name: name_of(via:), row:, note: "")
}

/// The result for a pair not held, a marked guess: "Player not a Rival" for a rival,
/// "Player not Ignored" for an ignore.
fn not_held_result(row row: support.Row) -> Int {
  case row.mark {
    friendship.Ignore -> not_ignored
    friendship.Rival -> not_rival
  }
}

/// The entries the character holds: an ignore, a rival, a friend, a friend and rival, and an
/// account friend, each about a character of its own.
fn held_entries() -> List(store.HeldFriendship) {
  [
    support.entry(id: support.first_id + 1, other: 2001, number: 1, note: "a"),
    support.entry(id: support.first_id + 2, other: 2002, number: 3, note: "b"),
    support.entry(id: support.first_id + 3, other: 2003, number: 0, note: ""),
    support.entry(id: support.first_id + 4, other: 2004, number: 4, note: ""),
    support.entry(id: support.first_id + 5, other: 2005, number: 8, note: ""),
  ]
}

/// The held entry of this type.
fn entry_of_type(number number: Int) -> store.HeldFriendship {
  let assert Ok(entry) =
    list.find(held_entries(), fn(entry) { entry.friendship_type == number })
    as "the character holds an entry of the type"
  entry
}

/// A medic of level 3 holding the entries, and the rules it runs under.
fn a_holder() -> #(State, Rules) {
  let #(state, rules) = support.a_player()
  #(support.holding(state:, entries: held_entries()), rules)
}

/// The rule's step on the removal of the entry of `row`'s kind about the character `other`,
/// asked `via`, up to where the held entry is matched: the step on the bytes for an identity,
/// the step on the answer of the find for a name, which a name's removal asks first, in an empty
/// realm.
fn matched(
  state state: State,
  rules rules: Rules,
  via via: Via,
  row row: support.Row,
  other other: Int,
) -> #(State, List(Out)) {
  case via {
    ByIdentity(realm_id:) ->
      support.taken_asked(
        state:,
        rules:,
        asked: support.remove_by_identity(
          realm_id:,
          character_id: other,
          number: row.number,
        ),
        own_realm: support.realm(),
      )
    ByName -> {
      let held = finding(state:, rules:, row:, name: sent_name, realm_name: "")
      support.answered(
        state: held,
        rules:,
        answer: support.found(number: other, name: stored_name),
      )
    }
  }
}

/// The character after the rule took the removal by name and asked the store to find the name,
/// which the step must do and nothing else.
fn finding(
  state state: State,
  rules rules: Rules,
  row row: support.Row,
  name name: String,
  realm_name realm_name: String,
) -> State {
  let #(held, outs) =
    support.taken_asked(
      state:,
      rules:,
      asked: support.remove_by_name(name:, realm_name:, number: row.number),
      own_realm: support.realm(),
    )
  let request = support.request(name:, row:, note: "")
  assert outs == [support.the_removal_find(request:)]
    as "a removal that passes the checks asks the store to find the name, and nothing else"
  assert held.asking
    == Some(character_ask.Finding(then: friendship.RemoveAs(request:)))
    as "the character holds the find as the ask in flight"
  assert held.friendships == state.friendships
    as "nothing is removed before the store answers"
  held
}

/// The character after the rule matched the held `entry` for a removal of `row`'s kind `via`
/// and asked the store to remove it, which the step must do and nothing else.
fn removing(
  state state: State,
  rules rules: Rules,
  via via: Via,
  row row: support.Row,
  entry entry: store.HeldFriendship,
) -> State {
  let #(held, outs) =
    matched(state:, rules:, via:, row:, other: entry.other_character_id)
  let request = request_of(via:, row:)
  assert outs
    == [
      support.the_removal(
        state:,
        rules:,
        request:,
        friendship_id: entry.friendship_id,
      ),
    ]
    as "a held entry of the kind asks the store to remove it, and nothing else: no frame yet"
  assert held.asking
    == Some(
      character_ask.Listing(change: friendship.Remove(
        request:,
        friendship_id: entry.friendship_id,
      )),
    )
    as "the character holds the removal as the ask in flight"
  assert held.friendships == state.friendships
    as "the entry stays listed until the store answers"
  held
}

/// A removal the rule refuses as a pair not held: the result of the kind carrying the name as
/// the removal names it, no ask, no change to the held list, and the ask in flight ended.
fn refused_as_not_held(
  before before: State,
  after after: State,
  outs outs: List(Out),
  via via: Via,
  row row: support.Row,
  as_well as_well: String,
) -> Nil {
  assert support.results_of(outs:) == [#(name_of(via:), not_held_result(row:))]
    as {
      as_well
      <> ": one 0x03C4 of 22 (rival) or 23 (ignore), a marked guess, with the name as the removal sent it"
    }
  assert driver.written_ids(outs:) == [0x03C4]
    as { as_well <> ": and nothing else is written: no 0x03C3" }
  assert support.asks_of(outs:) == []
    as { as_well <> ": nothing is asked of the store" }
  assert after.asking == None as { as_well <> ": the ask in flight is ended" }
  assert after.friendships == before.friendships
    as { as_well <> ": the held list is as it was" }
}

/// The held list without the entry.
fn without(
  entries entries: List(store.HeldFriendship),
  entry entry: store.HeldFriendship,
) -> List(store.HeldFriendship) {
  list.filter(entries, fn(held) { held != entry })
}

// ---- 1 and 2. the asks ----

pub fn friendship_remove_rule_identity_of_a_held_entry_asks_the_removal_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  // `removing` holds the whole outs to one ask, the removal of the matched entry's id by the
  // character, the account and the epoch, with no find and no frame.
  list.each(support.marks(), fn(row) {
    let entry = entry_of_type(number: row.number)
    let _asking =
      removing(
        state:,
        rules:,
        via: ByIdentity(realm_id: support.realm()),
        row:,
        entry:,
      )
  })
}

pub fn friendship_remove_rule_by_name_finds_the_name_then_asks_the_removal_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  list.each(support.marks(), fn(row) {
    list.each(["", support.realm_name()], fn(realm_name) {
      let as_well =
        "a removal of the kind "
        <> int.to_string(row.number)
        <> " in the realm \""
        <> realm_name
        <> "\""
      let entry = entry_of_type(number: row.number)
      // The first ask is the find of the folded name (`finding` holds it to that).
      let finding = finding(state:, rules:, row:, name: sent_name, realm_name:)
      // The removal ask follows the character found, and no third ask is made.
      let #(removing, outs) =
        support.answered(
          state: finding,
          rules:,
          answer: support.found(
            number: entry.other_character_id,
            name: stored_name,
          ),
        )
      let request = request_of(via: ByName, row:)
      assert outs
        == [
          support.the_removal(
            state:,
            rules:,
            request:,
            friendship_id: entry.friendship_id,
          ),
        ]
        as {
          as_well
          <> ": the character found asks the removal of its entry, and nothing else"
        }
      assert removing.asking
        == Some(
          character_ask.Listing(change: friendship.Remove(
            request:,
            friendship_id: entry.friendship_id,
          )),
        )
        as { as_well <> ": the removal is the ask in flight" }
    })
  })
}

// ---- 3. a saved removal ----

pub fn friendship_remove_rule_a_saved_removal_drops_the_entry_and_sends_0x3c3_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  list.each(vias(), fn(via) {
    list.each(support.marks(), fn(row) {
      let as_well =
        "the kind " <> int.to_string(row.number) <> " " <> via_text(via:)
      let entry = entry_of_type(number: row.number)
      let held = removing(state:, rules:, via:, row:, entry:)
      let #(done, outs) =
        support.answered(
          state: held,
          rules:,
          answer: store.FriendshipSaved(friendship_id: entry.friendship_id),
        )
      assert done.friendships == without(entries: held_entries(), entry:)
        as { as_well <> ": the held list loses exactly that entry" }
      assert support.removed_of(outs:) == [entry.friendship_id]
        as { as_well <> ": one 0x03C3 carries its friendship id" }
      assert driver.written_ids(outs:) == [0x03C3]
        as { as_well <> ": and no 0x03C4, 0x03CB or 0x03B5" }
      assert done.asking == None && support.asks_nothing(outs)
        as { as_well <> ": the request ends there" }
    })
  })
}

// ---- 4 and 5. a pair not held ----

pub fn friendship_remove_rule_a_pair_not_held_gives_22_or_23_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  list.each(support.marks(), fn(row) {
    // The entry of the same kind, which only the realm of the request keeps from matching.
    let same_kind = entry_of_type(number: row.number)
    let cases = [
      #(
        "an identity with no entry",
        ByIdentity(realm_id: support.realm()),
        nobody,
      ),
      #(
        "an identity of another realm",
        ByIdentity(realm_id: support.realm() + 1),
        same_kind.other_character_id,
      ),
      #(
        "an identity of the character itself",
        ByIdentity(realm_id: support.realm()),
        support.own_number(state:),
      ),
      #("a name found with no entry", ByName, nobody),
      #(
        "the character itself, found by name",
        ByName,
        support.own_number(state:),
      ),
    ]
    list.each(cases, fn(each) {
      let #(what, via, other) = each
      let as_well = what <> ", kind " <> int.to_string(row.number)
      let #(done, outs) = matched(state:, rules:, via:, row:, other:)
      refused_as_not_held(
        before: state,
        after: done,
        outs:,
        via:,
        row:,
        as_well:,
      )
    })
  })
}

pub fn friendship_remove_rule_an_entry_of_the_other_kind_is_not_removed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  // Ignore asked on a held rival is 23, rival asked on a held ignore is 22: the result names the
  // kind asked, a marked guess.
  list.each(vias(), fn(via) {
    list.each(support.marks(), fn(row) {
      let as_well =
        "the kind "
        <> int.to_string(row.number)
        <> " asked on a held entry of the other kind "
        <> via_text(via:)
      let entry = entry_of_type(number: support.other_row(row:).number)
      let #(done, outs) =
        matched(state:, rules:, via:, row:, other: entry.other_character_id)
      refused_as_not_held(
        before: state,
        after: done,
        outs:,
        via:,
        row:,
        as_well:,
      )
    })
  })
}

// ---- 6. an unknown name ----

pub fn friendship_remove_rule_unknown_name_gives_0_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  list.each(support.marks(), fn(row) {
    let as_well = "the kind " <> int.to_string(row.number)
    let held = finding(state:, rules:, row:, name: sent_name, realm_name: "")
    let #(done, outs) =
      support.answered(state: held, rules:, answer: store.CharacterNotFound)
    assert support.results_of(outs:) == [#(sent_name, not_found)]
      as { as_well <> ": one 0x03C4 of result 0 with the name as sent" }
    assert driver.written_ids(outs:) == [0x03C4]
      as { as_well <> ": and nothing else is written" }
    assert done.asking == None
      && support.asks_nothing(outs)
      && done.friendships == state.friendships
      as { as_well <> ": no write is asked and the held list is as it was" }
  })
}

// ---- 7. the realm and the name ----

pub fn friendship_remove_rule_realm_and_name_are_checked_before_the_find_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  let cases = [
    #("another realm's name", sent_name, "Other Realm", Some(unknown_realm)),
    #("this realm's name", sent_name, support.realm_name(), None),
    #("an empty realm name", sent_name, "", None),
    #("a name of 31 units", string.repeat("a", 31), "", Some(not_found)),
    #("a name of 30 units", string.repeat("a", 30), "", None),
    #(
      "another realm with a name of 31 units",
      string.repeat("a", 31),
      "Other Realm",
      Some(unknown_realm),
    ),
  ]
  list.each(support.marks(), fn(row) {
    list.each(cases, fn(each) {
      let #(what, name, realm_name, refused) = each
      let as_well = what <> ", kind " <> int.to_string(row.number)
      let #(done, outs) =
        support.taken_asked(
          state:,
          rules:,
          asked: support.remove_by_name(name:, realm_name:, number: row.number),
          own_realm: support.realm(),
        )
      case refused {
        Some(result) -> {
          assert support.results_of(outs:) == [#(name, result)]
            as {
              as_well <> ": one 0x03C4 with the result and the name as sent"
            }
          assert driver.written_ids(outs:) == [0x03C4]
            as { as_well <> ": and nothing else is written" }
          assert done.asking == None && support.asks_nothing(outs)
            as { as_well <> ": nothing is asked" }
        }
        None -> {
          assert outs
            == [
              support.the_removal_find(request: support.request(
                name:,
                row:,
                note: "",
              )),
            ]
            as {
              as_well
              <> ": the checks pass, so the store is asked to find the name"
            }
        }
      }
      assert done.friendships == state.friendships
        as { as_well <> ": the held list is as it was" }
    })
  })
}

// ---- 8 and 9. the types the server does not remove ----

pub fn friendship_remove_rule_types_the_server_does_not_remove_are_logged_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  let unhandled =
    list.filter(
      int.range(from: 0, to: 16, with: [], run: fn(numbers, number) {
        [number, ..numbers]
      }),
      fn(number) { number != 1 && number != 3 },
    )
  assert list.length(unhandled) == 14
    as "the 4-bit type holds 16 values and the server removes two"
  // The type gate runs first: a realm that is not this one and a name of 31 units are still only
  // logged.
  let asks = fn(number) {
    [
      #(
        "by identity of this realm",
        support.remove_by_identity(
          realm_id: support.realm(),
          character_id: entry_of_type(number: 1).other_character_id,
          number:,
        ),
      ),
      #(
        "by identity of another realm",
        support.remove_by_identity(
          realm_id: support.realm() + 1,
          character_id: nobody,
          number:,
        ),
      ),
      #(
        "by a plain name",
        support.remove_by_name(name: sent_name, realm_name: "", number:),
      ),
      #(
        "by a name of another realm",
        support.remove_by_name(
          name: sent_name,
          realm_name: "Other Realm",
          number:,
        ),
      ),
      #(
        "by a name of 31 units",
        support.remove_by_name(
          name: string.repeat("a", 31),
          realm_name: "",
          number:,
        ),
      ),
    ]
  }
  list.each(unhandled, fn(number) {
    list.each(asks(number), fn(each) {
      let #(what, asked) = each
      let as_well = "type " <> int.to_string(number) <> " " <> what
      let #(done, outs) =
        support.taken_asked(state:, rules:, asked:, own_realm: support.realm())
      let assert [Log(level: LogWarning, text:)] = outs
        as { as_well <> ": one warning, nothing asked or written" }
      assert string.contains(text, "unhandled")
        as { as_well <> ": the line says the type is unhandled" }
      assert done.asking == None && done.friendships == state.friendships
        as { as_well <> ": the connection goes on, nothing changes" }
    })
  })
}

pub fn friendship_remove_rule_a_held_friend_or_account_entry_is_logged_not_removed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  // The entries of the types 0, 4 and 8 are the friend step's and the account step's: a removal of
  // an ignore or rival that meets one logs it and leaves it listed, a policy of this server.
  list.each([0, 4, 8], fn(held_type) {
    let entry = entry_of_type(number: held_type)
    list.each(vias(), fn(via) {
      list.each(support.marks(), fn(row) {
        let as_well =
          "the kind "
          <> int.to_string(row.number)
          <> " asked on a held entry of the type "
          <> int.to_string(held_type)
          <> " "
          <> via_text(via:)
        let #(done, outs) =
          matched(state:, rules:, via:, row:, other: entry.other_character_id)
        let assert [Log(level: LogWarning, text:)] = outs
          as { as_well <> ": one warning, no frame and no write ask" }
        assert string.contains(text, "unhandled")
          && string.contains(text, "type " <> int.to_string(held_type))
          as { as_well <> ": the line says the held type is unhandled" }
        assert done.asking == None && done.friendships == state.friendships
          as { as_well <> ": the entry stays listed and the request ends" }
      })
    })
  })
}

// ---- 10 to 12. the answers to the removal ----

pub fn friendship_remove_rule_a_row_the_store_lost_is_dropped_and_sent_0x3c3_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  // `Missing`: the store holds no row of the id (a deleted character's cascaded row), so the entry
  // leaves the held list and the client's window as a saved removal does.
  list.each(vias(), fn(via) {
    list.each(support.marks(), fn(row) {
      let as_well =
        "the kind " <> int.to_string(row.number) <> " " <> via_text(via:)
      let entry = entry_of_type(number: row.number)
      let held = removing(state:, rules:, via:, row:, entry:)
      let #(done, outs) =
        support.answered(state: held, rules:, answer: store.FriendshipMissing)
      assert done.friendships == without(entries: held_entries(), entry:)
        as { as_well <> ": the held list loses the entry" }
      assert support.removed_of(outs:) == [entry.friendship_id]
        as { as_well <> ": one 0x03C3 carries its id" }
      assert driver.written_ids(outs:) == [0x03C3]
        as { as_well <> ": and no 0x03C4" }
      assert done.asking == None && support.asks_nothing(outs)
        as { as_well <> ": the request ends there" }
    })
  })
}

pub fn friendship_remove_rule_a_stale_epoch_removes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  list.each(vias(), fn(via) {
    list.each(support.marks(), fn(row) {
      let as_well =
        "the kind " <> int.to_string(row.number) <> " " <> via_text(via:)
      let entry = entry_of_type(number: row.number)
      let held = removing(state:, rules:, via:, row:, entry:)
      let #(done, outs) =
        support.answered(state: held, rules:, answer: store.FriendshipNotHeld)
      let assert [Log(level: LogWarning, text:)] = outs
        as { as_well <> ": one warning, no frame, nothing asked" }
      assert string.contains(text, "removal")
        as {
          as_well <> ": the line says it is the removal that changed nothing"
        }
      assert done.friendships == held_entries() && done.asking == None
        as { as_well <> ": the held list is as it was and the request ends" }
    })
  })
}

pub fn friendship_remove_rule_a_refused_removal_logs_an_error_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  // The constraint the add reads as the other character gone gives no result 0 here: a removal
  // has no refusal for the client, so every constraint is an error line.
  let constraints = [
    "character_friendship_other_character_exists",
    "another_constraint",
    "a_third_constraint",
  ]
  list.each(constraints, fn(constraint) {
    list.each(vias(), fn(via) {
      let row = support.row_of(number: 1)
      let as_well = constraint <> " " <> via_text(via:)
      let entry = entry_of_type(number: row.number)
      let held = removing(state:, rules:, via:, row:, entry:)
      let #(done, outs) =
        support.answered(
          state: held,
          rules:,
          answer: store.FriendshipRefused(constraint:),
        )
      let assert [Log(level: LogError, text:)] = outs
        as { as_well <> ": one error line, no frame" }
      assert string.contains(text, constraint)
        as { as_well <> ": the line names the constraint" }
      assert done.friendships == held_entries() && done.asking == None
        as { as_well <> ": the held list is as it was and the request ends" }
    })
  })
}

// ---- 13 and 14. answers the kind cannot see, no third ask ----

pub fn friendship_remove_rule_answers_the_kind_cannot_see_end_the_connection_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  let row = support.row_of(number: 1)
  // A find answered by a write's answer.
  let finding = finding(state:, rules:, row:, name: sent_name, realm_name: "")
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
      as "a write's answer to a removal's find ends the connection with an error"
    assert text != "" as "the end says why"
  })
  // A removal's write answered by a find's, or by an add's.
  let for_a_write = [
    #("a found character", support.found(number: 2001, name: stored_name)),
    #("a character not found", store.CharacterNotFound),
    #(
      "an add already stored",
      store.FriendshipAlreadyStored(
        friendship_id: support.first_id + 1,
        friendship_type: 1,
        note: "a",
      ),
    ),
  ]
  list.each(vias(), fn(via) {
    list.each(support.marks(), fn(row) {
      let entry = entry_of_type(number: row.number)
      let held = removing(state:, rules:, via:, row:, entry:)
      list.each(for_a_write, fn(write) {
        let #(what, answer) = write
        let as_well =
          "the kind "
          <> int.to_string(row.number)
          <> " "
          <> via_text(via:)
          <> ", "
          <> what
        let #(_, outs) = support.answered(state: held, rules:, answer:)
        let assert [Ends(level: LogError, text:)] = outs
          as {
            as_well
            <> ": a find's or an add's answer to a removal ends the connection with an error"
          }
        assert text != "" as { as_well <> ": the end says why" }
      })
    })
  })
}

pub fn friendship_remove_rule_no_answer_to_a_removal_is_followed_by_a_third_ask_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_holder()
  let answers = [
    support.found(number: 2001, name: stored_name),
    store.CharacterNotFound,
    store.FriendshipSaved(friendship_id: support.first_id + 1),
    store.FriendshipAlreadyStored(
      friendship_id: support.first_id + 1,
      friendship_type: 1,
      note: "stored",
    ),
    store.FriendshipAlreadyStored(
      friendship_id: support.first_id + 2,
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
  // A name's removal asks twice, the find and the removal: `connection.longest_wait_ms` counts no
  // more.
  list.each(vias(), fn(via) {
    list.each(support.marks(), fn(row) {
      let entry = entry_of_type(number: row.number)
      let held = removing(state:, rules:, via:, row:, entry:)
      list.each(answers, fn(answer) {
        let #(_, outs) = support.answered(state: held, rules:, answer:)
        assert support.asks_nothing(outs)
          as {
            "the kind "
            <> int.to_string(row.number)
            <> " "
            <> via_text(via:)
            <> ": no answer to the removal is followed by a third ask: "
            <> string.inspect(answer)
          }
      })
    })
  })
}
