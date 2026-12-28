//// The character rule's friend invites: the sender's side (the client's 0x03B4 of type 0 through
//// the find, the watch and the tell, then the three replies), the invitee's side (the invite in the
//// friends window, the answer, the timer) and what a camp and a map change do to both. Expected
//// values come from these places.
//// - `opcode.0x3b4`, `0x1405e3030`: the client's slash add sends type 0 for `/friend name`; the
////   checks and their order are the ignore's (`friendship_rule_test`). [client]
//// - `opcode.0x3ba`: the invite the invitee's list shows: its id, the sender's identity, name,
////   class, path and level, the note, state 0 for new, and the days until it expires as a float32:
////   0.0 shows 'Expired' (FriendsList.lua:1007-1012), so the days are real and nonzero. [client]
//// - `opcode.0x3bb`: the invite an id names leaves the window. [client]
//// - `opcode.0x3bc`: the client's answer, the id and 0 Mutual, 1 Accept, 2 Decline or 3 Ignore
////   (FriendsList.lua 2091-2109); an id the client does not hold is `client_raised_results`. [client]
//// - `lua.FriendshipLib.FriendshipResult`: the text of each result the sender is given: 0, 2, 3,
////   4, 7, 8, 9, 10, 11, 16, 17, 18, 21 and 29. [client]
//// - The tell, watch and timer shapes follow the whisper's (`character/chat/chat`,
////   `connection/chat`). [repo]
//// - `opcode.0x3bc` response 0 (Mutual) is the Accept button of the invite list; the client's own
////   code writes the friend entries only when the server sends them (0x03B5), so each side's entry
////   is the server's to write and to send. [client]
//// - `opcode.0x3bd`: the client sends the ids of the invites its list has shown, only when it has
////   one and the count is 254 or fewer (sender 0x1405df820); the server takes it with no effect. [client]
//// - Marked guesses (`friendship.gleam` `gaps()`): the wait of five minutes, results 21 and 18 for
////   an ignored or rival invitee, 2 to a sender the invitee ignores (the client cannot see
////   another player's list), 16 at 100 held invites, 9 at 20 pending ones, 4 for an invitee who
////   left. [guess]

import character/world_entry_support
import genesis_prime/character/character
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{Invited, Log}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship
import genesis_prime/character/friendship/friendship_step
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_invite.{FriendshipInvite}
import genesis_prime/data/message/friendship_invite_answer.{
  Accept, Decline, Ignore, Mutual, Other,
}
import genesis_prime/data/message/friendship_invite_removed.{
  FriendshipInviteRemoved,
}
import genesis_prime/data/message/friendship_invites_seen.{FriendshipInvitesSeen}
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/step/step.{
  CharacterNamed, ConnectionId, LogWarning, WatchId,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/friendship/friend_tell
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/character_rule_driver_support as driver
import support/character_tables
import support/friend_invite_support as invites_support
import support/friendship_support as support
import tools/owned_test

/// The spelling of the name the client sends, and the name the store holds for it.
const sent_name = "zed QU"

const stored_name = "Zed Qu"

/// The id of the character an invite names.
const other_number = 1234

/// The character that sends the invites the invitee takes, and its name.
const sender_number = 777

const sender_name = "Zed Sender"

/// The days an invite waits: the wait of 300 000 ms in days, as the client's float shows them.
fn days_bits() -> Int {
  float32.to_bits(int.to_float(300_000) /. 86_400_000.0)
}

fn the_sender() -> friend_tell.Sender {
  invites_support.sender(number: sender_number, name: sender_name)
}

// ---- the sender ----

pub fn friendship_rule_friend_invite_asks_for_the_name_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let row = support.friend_row()
  let request = support.request(name: sent_name, row:, note: "hello")
  let held =
    support.asked_to_find(
      state:,
      rules:,
      asked: friendship.AddByName(message: support.message(
        name: sent_name,
        realm_name: "",
        number: 0,
        note: "hello",
      )),
      request:,
      then: friendship.AddAs(request:),
      what: "an invite",
    )
  assert held.invites == friend_invite.none()
    as "the invites are as they were until the store answers"
  // The checks run in the order the ignore's run: the note, the realm, the name.
  list.each(support.notes_past_the_rule(), fn(note_row) {
    let #(what, note) = note_row
    let #(done, outs) =
      support.taken(
        state:,
        rules:,
        message: support.message(
          name: sent_name,
          realm_name: "",
          number: 0,
          note:,
        ),
        own_realm: support.realm(),
      )
    support.refused_with(
      before: state,
      after: done,
      outs:,
      name: sent_name,
      result: 10,
      as_well: what,
    )
  })
  let #(done, outs) =
    support.taken(
      state:,
      rules:,
      message: support.message(
        name: sent_name,
        realm_name: "Other Realm",
        number: 0,
        note: "",
      ),
      own_realm: support.realm(),
    )
  support.refused_with(
    before: state,
    after: done,
    outs:,
    name: sent_name,
    result: 1,
    as_well: "a foreign realm",
  )
  let long = string.repeat("a", 31)
  let #(done, outs) =
    support.taken(
      state:,
      rules:,
      message: support.message(name: long, realm_name: "", number: 0, note: ""),
      own_realm: support.realm(),
    )
  support.refused_with(
    before: state,
    after: done,
    outs:,
    name: long,
    result: 0,
    as_well: "a name of 31 units",
  )
}

/// A refusal row: what it is, the character that sends the invite, the answer of the find and
/// the result the client gets.
fn refusal_rows() -> List(
  #(String, character.State, store.FriendshipsAnswer, Int),
) {
  let #(state, _) = support.a_player()
  let own = support.own_number(state:)
  let entry = fn(number) {
    support.entry(
      id: support.first_id + 1,
      other: other_number,
      number:,
      note: "",
    )
  }
  let pending = fn(count) {
    list.map(invites_support.counting(to: count), fn(index) {
      invites_support.pending_invite(
        watch: invites_support.first_watch + index,
        target: 6000 + index,
        name: "Other " <> int.to_string(index),
      )
    })
  }
  let found = support.found(number: other_number, name: stored_name)
  [
    #("a name no character has", state, store.CharacterNotFound, 0),
    #(
      "the character itself",
      state,
      support.found(number: own, name: stored_name),
      29,
    ),
    #("a held friend", support.holding(state:, entries: [entry(0)]), found, 3),
    #(
      "a held friend and rival at once (type 4)",
      support.holding(state:, entries: [entry(4)]),
      found,
      3,
    ),
    #("a held ignore", support.holding(state:, entries: [entry(1)]), found, 21),
    #("a held rival", support.holding(state:, entries: [entry(3)]), found, 18),
    #(
      "a friend list at its limit",
      support.holding(
        state:,
        entries: support.entries(count: support.list_limit, number: 0),
      ),
      found,
      11,
    ),
    #(
      "an invite to the same character pending",
      invites_support.holding(
        state:,
        invites: invites_support.invites(
          held: [],
          pending: [
            invites_support.pending_invite(
              watch: invites_support.first_watch,
              target: other_number,
              name: sent_name,
            ),
          ],
          next_id: 1,
        ),
      ),
      found,
      16,
    ),
    #(
      "20 invites pending",
      invites_support.holding(
        state:,
        invites: invites_support.invites(
          held: [],
          pending: pending(invites_support.pending_limit),
          next_id: 1,
        ),
      ),
      found,
      9,
    ),
  ]
}

pub fn friendship_rule_friend_invite_refusals_give_the_client_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(_, rules) = support.a_player()
  list.each(refusal_rows(), fn(row) {
    let #(what, state, answer, result) = row
    let request =
      support.request(name: sent_name, row: support.friend_row(), note: "")
    let held =
      support.asked_to_find(
        state:,
        rules:,
        asked: friendship.AddByName(message: support.message(
          name: sent_name,
          realm_name: "",
          number: 0,
          note: "",
        )),
        request:,
        then: friendship.AddAs(request:),
        what:,
      )
    let #(done, outs) = support.answered(state: held, rules:, answer:)
    assert support.results_of(outs:) == [#(sent_name, result)]
      as { what <> ": one 0x03C4 with the result and the name as sent" }
    assert invites_support.written_ids(outs:) == [0x03C4]
      as { what <> ": nothing else is written" }
    assert invites_support.effects_of(outs:) == []
      as { what <> ": no watch and no tell" }
    assert support.asks_nothing(outs) && done.asking == None
      as { what <> ": nothing is asked and the ask in flight ends" }
    assert done.invites == state.invites
      as { what <> ": the invites are as they were" }
  })
}

/// The character after a find that answered the character `other_number` for an invite typed
/// with `note`.
fn found_for_an_invite(
  note note: String,
) -> #(character.State, character_settings.Rules, List(character_out.Out)) {
  let #(state, rules) = support.a_player()
  let request =
    support.request(name: sent_name, row: support.friend_row(), note:)
  let held =
    support.asked_to_find(
      state:,
      rules:,
      asked: friendship.AddByName(message: support.message(
        name: sent_name,
        realm_name: "",
        number: 0,
        note:,
      )),
      request:,
      then: friendship.AddAs(request:),
      what: "an invite",
    )
  let #(done, outs) =
    support.answered(
      state: held,
      rules:,
      answer: support.found(number: other_number, name: stored_name),
    )
  #(done, rules, outs)
}

pub fn friendship_rule_friend_invite_is_told_to_the_other_player_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let #(done, _, outs) = found_for_an_invite(note: "join me")
  let own = support.own_number(state:)
  let watch = invites_support.first_watch
  assert invites_support.watches_of(outs:)
    == [#(watch, CharacterNamed(folded_name: "zed qu"))]
    as "one watch on the invitee's connection, named by the folded name"
  let assert [tell] = invites_support.tells_of(outs:) as "one tell"
  let assert friend_tell.Invite(
    from:,
    watch: told_watch,
    invitee:,
    sender:,
    note:,
  ) = tell
    as "the tell is an invite"
  assert from == rules.connection
    && told_watch == watch
    && invitee == other_number
    && note == "join me"
    as "it names the sender's connection and watch, the invited character and the note"
  assert sender.character_id == own
    && sender.name == state.loaded.name
    && sender.account_id == rules.account_id
    && sender.epoch == state.saves.session_epoch
    && sender.realm_id == support.realm()
    && sender.level == state.loaded.level
    && sender.class_id == state.loaded.class_id.value
    && sender.path_id == state.loaded.path
    as "the sender carries the character's identity, account and login epoch"
  assert invites_support.written_ids(outs:) == []
    as "no frame goes to the sender until the other side answers"
  assert done.invites.pending
    == [
      friend_invite.Pending(
        watch:,
        realm: support.realm(),
        target: other_number,
        name: sent_name,
      ),
    ]
    as "the invite is pending, with the realm the client asked in"
  assert done.asking == None && support.asks_of(outs:) == []
    as "the ask in flight ends and nothing is asked"
}

/// The invites of a sender with one invite pending to the character `other_number`, on its first
/// watch, and the sender itself.
fn sending() -> #(character.State, character_settings.Rules, Int) {
  let #(state, rules) = support.a_player()
  let own = support.own_number(state:)
  let state =
    invites_support.holding(
      state:,
      invites: invites_support.invites(
        held: [],
        pending: [
          invites_support.pending_invite(
            watch: invites_support.first_watch,
            target: other_number,
            name: sent_name,
          ),
        ],
        next_id: 1,
      ),
    )
  #(state, rules, own)
}

pub fn friendship_rule_invite_held_answer_gives_friend_invited_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = sending()
  let #(done, outs) =
    invites_support.told(
      state:,
      rules:,
      tell: friend_tell.Held(
        watch: invites_support.first_watch,
        inviter: own,
        invitee: other_number,
      ),
    )
  assert support.results_of(outs:) == [#(sent_name, 17)]
    as "result 17, the invite is sent, with the name as the client sent it"
  assert invites_support.written_ids(outs:) == [0x03C4]
    && invites_support.effects_of(outs:) == []
    as "nothing else is written, and the watch is kept"
  assert done.invites == state.invites
    as "the invite stays pending until the other side answers"
}

pub fn friendship_rule_invite_refused_by_the_other_gives_its_result_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = sending()
  list.each([2, 3, 8, 11, 16, 4, 7], fn(result) {
    let as_well = "result " <> int.to_string(result)
    let #(done, outs) =
      invites_support.told(
        state:,
        rules:,
        tell: friend_tell.Refused(
          watch: invites_support.first_watch,
          inviter: own,
          invitee: other_number,
          result:,
        ),
      )
    assert support.results_of(outs:) == [#(sent_name, result)]
      as { as_well <> ": one 0x03C4 with the result" }
    assert invites_support.written_ids(outs:) == [0x03C4]
      as { as_well <> ": nothing else is written" }
    assert invites_support.unwatched_of(outs:) == [invites_support.first_watch]
      as { as_well <> ": the one watch ends" }
    assert done.invites.pending == []
      as { as_well <> ": the invite is no longer pending" }
    assert done.invites.next_watch == state.invites.next_watch
      as { as_well <> ": the watch numbers go on" }
  })
}

pub fn friendship_rule_invite_watch_ended_gives_player_offline_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = sending()
  let assert Ok(#(done, outs)) =
    character_rule.watch_ended(
      state:,
      rules:,
      watch: WatchId(invites_support.first_watch),
      end: step.Crashed,
    )
    as "the end of an invite's watch is the invite rule's"
  assert support.results_of(outs:) == [#(sent_name, 4)]
    as "an invitee that is not there is result 4"
  assert invites_support.written_ids(outs:) == [0x03C4]
    && invites_support.unwatched_of(outs:) == []
    as "one frame, and no unwatch for a watch that has ended"
  assert done.invites.pending == [] as "the invite is no longer pending"
}

pub fn friendship_rule_invite_accepted_adds_the_senders_entry_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = sending()
  let entry =
    support.entry(
      id: support.first_id + 5,
      other: other_number,
      number: 0,
      note: "join me",
    )
  let accepted =
    friend_tell.Accepted(
      watch: invites_support.first_watch,
      inviter: own,
      invitee: other_number,
      entry:,
    )
  let #(done, outs) = invites_support.told(state:, rules:, tell: accepted)
  assert done.friendships == [entry]
    as "the sender's own entry is held, with the id the store gave"
  assert support.added_of(outs:)
    == [support.listed_as(held: entry, realm_id: support.realm())]
    && invites_support.written_ids(outs:) == [0x03B5]
    as "one 0x03B5 with the entry and the realm the invite was asked in"
  assert invites_support.unwatched_of(outs:) == [invites_support.first_watch]
    && done.invites.pending == []
    as "the watch ends and the invite is no longer pending"
  // The same id held already (the list was sent with it): the entry is not added twice.
  let held = support.holding(state: state, entries: [entry])
  let #(done, outs) = invites_support.told(state: held, rules:, tell: accepted)
  assert done.friendships == [entry] && invites_support.written_ids(outs:) == []
    as "a friendship id the character holds is skipped: no second entry, no frame"
  assert done.invites.pending == [] as "and the invite is no longer pending"
}

pub fn friendship_rule_reply_without_pending_invite_is_dropped_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = sending()
  let entry =
    support.entry(
      id: support.first_id + 5,
      other: other_number,
      number: 0,
      note: "",
    )
  let replies = [
    #("Held", friend_tell.Held(watch: 1, inviter: own, invitee: other_number)),
    #(
      "Refused",
      friend_tell.Refused(
        watch: invites_support.first_watch,
        inviter: own + 1,
        invitee: other_number,
        result: 2,
      ),
    ),
    #(
      "Accepted",
      friend_tell.Accepted(
        watch: invites_support.first_watch,
        inviter: own,
        invitee: other_number + 1,
        entry:,
      ),
    ),
  ]
  list.each(replies, fn(reply) {
    let #(what, tell) = reply
    let #(done, outs) = invites_support.told(state:, rules:, tell:)
    let assert [Log(level: LogWarning, text:)] = outs
      as { what <> ": one warning, no frame and no effect" }
    assert string.contains(text, "invite")
      as { what <> ": the line names the invite" }
    assert done == state as { what <> ": no state changes" }
  })
  // A character that holds no invite at all (it camped): every reply is dropped.
  let #(bare, _) = support.a_player()
  let #(done, outs) =
    invites_support.told(
      state: bare,
      rules:,
      tell: friend_tell.Accepted(
        watch: invites_support.first_watch,
        inviter: own,
        invitee: other_number,
        entry:,
      ),
    )
  assert invites_support.written_ids(outs:) == []
    && done.friendships == []
    && done.invites == friend_invite.none()
    as "no row, no frame and no change without a pending invite"
  let assert Ok(#(done, outs)) =
    character_rule.watch_ended(
      state: bare,
      rules:,
      watch: WatchId(invites_support.first_watch),
      end: step.Crashed,
    )
    as "a watch end in the invite range is the invite rule's, and it goes on"
  assert invites_support.written_ids(outs:) == []
    && done.invites == friend_invite.none()
    as "a watch that ends with no pending invite is dropped with a log, and ends nothing"
  assert list.any(driver.logs(outs:), fn(line) { line.0 == LogWarning })
    as "the drop is logged"
}

pub fn friendship_rule_new_ignore_or_rival_drops_the_pending_invite_to_that_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _, _) = sending()
  let two =
    friend_invite.Invites(
      ..state.invites,
      pending: [
        invites_support.pending_invite(
          watch: invites_support.first_watch + 1,
          target: 9999,
          name: "Not Listed",
        ),
        ..state.invites.pending
      ],
      next_watch: invites_support.first_watch + 2,
    )
  list.each(support.marks(), fn(row) {
    let before = []
    let after = [
      support.entry(
        id: support.first_id + 1,
        other: other_number,
        number: row.number,
        note: "",
      ),
    ]
    let #(invites, effects) =
      friend_invite.entries_changed(invites: two, before:, after:)
    assert effects
      == [
        friend_invite.Shell(
          friend_invite.Unwatch(watch: WatchId(invites_support.first_watch)),
        ),
      ]
      as "one unwatch for the invited character's pending invite, and no frame"
    assert invites.pending
      == [
        invites_support.pending_invite(
          watch: invites_support.first_watch + 1,
          target: 9999,
          name: "Not Listed",
        ),
      ]
      as "the invite to the listed character is dropped, the other stays"
  })
}

pub fn friendship_rule_camp_drops_the_pending_invites_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _, _) = sending()
  let two =
    friend_invite.Invites(
      ..state.invites,
      pending: [
        invites_support.pending_invite(
          watch: invites_support.first_watch + 1,
          target: 9999,
          name: "Not Listed",
        ),
        ..state.invites.pending
      ],
      next_id: 5,
      next_watch: invites_support.first_watch + 2,
    )
  let #(invites, effects) = friend_invite.left(invites: two)
  assert effects
    == [
      friend_invite.Shell(
        friend_invite.Unwatch(watch: WatchId(invites_support.first_watch + 1)),
      ),
      friend_invite.Shell(
        friend_invite.Unwatch(watch: WatchId(invites_support.first_watch)),
      ),
    ]
    as "one unwatch for each pending invite, no frame"
  assert invites.pending == [] && invites.held == [] as "no invite is pending"
  assert invites.next_id == 5 && invites.next_watch == two.next_watch
    as "the numbers go on, so a late reply never matches a new invite"
}

// ---- the invitee ----

/// The character that holds the invites, and the id it is.
fn invitee() -> #(character.State, character_settings.Rules, Int) {
  let #(state, rules) = support.a_player()
  #(state, rules, support.own_number(state:))
}

pub fn friendship_rule_invite_arrives_in_the_invitees_list_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = invitee()
  let tell =
    invites_support.invite_tell(
      sender: the_sender(),
      watch: invites_support.first_watch,
      invitee: own,
      note: "hi",
    )
  let #(done, outs) = invites_support.told(state:, rules:, tell:)
  assert invites_support.shown_of(outs:)
    == [
      FriendshipInvite(
        invite_id: 1,
        realm_id: support.realm(),
        character_id: sender_number,
        state: 0,
        days_until_expiry: days_bits(),
        note: "hi",
        character_name: sender_name,
        class_id: 4,
        path_id: 1,
        level: 12,
      ),
    ]
    as "one 0x03BA with the invite, new, the sender's identity and the note"
  assert days_bits() != 0
    as "the days are a nonzero float32: 0.0 shows 'Expired' (FriendsList.lua:1007-1012)"
  assert invites_support.written_ids(outs:) == [0x03BA]
    as "nothing else is written"
  assert invites_support.timers_started_of(outs:) == [1]
    as "one timer for the invite"
  assert invites_support.tells_of(outs:)
    == [
      friend_tell.Held(
        watch: invites_support.first_watch,
        inviter: sender_number,
        invitee: own,
      ),
    ]
    as "the sender is told the invite is held"
  assert done.invites.held
    == [
      invites_support.held_invite(
        id: 1,
        sender: the_sender(),
        watch: invites_support.first_watch,
        invitee: own,
        note: "hi",
      ),
    ]
    && done.invites.next_id == 2
    as "the invite is held with the next id counting on"
}

pub fn friendship_rule_invite_from_the_same_sender_replaces_the_first_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = invitee()
  let first =
    invites_support.held_invite(
      id: 4,
      sender: the_sender(),
      watch: invites_support.first_watch,
      invitee: own,
      note: "old",
    )
  let state =
    invites_support.holding(
      state:,
      invites: invites_support.invites(held: [first], pending: [], next_id: 5),
    )
  let #(done, outs) =
    invites_support.told(
      state:,
      rules:,
      tell: invites_support.invite_tell(
        sender: the_sender(),
        watch: invites_support.first_watch + 7,
        invitee: own,
        note: "new",
      ),
    )
  assert invites_support.written_ids(outs:) == [0x03BB, 0x03BA]
    && invites_support.removed_invites_of(outs:) == [4]
    as "0x03BB for the old id comes first, then the new 0x03BA"
  assert list.map(invites_support.shown_of(outs:), fn(shown) {
      #(shown.invite_id, shown.note)
    })
    == [#(5, "new")]
    as "the new invite has the next id and its note"
  assert invites_support.timers_cancelled_of(outs:) == [4]
    && invites_support.timers_started_of(outs:) == [5]
    as "the old timer is cancelled and the new one started"
  assert list.map(done.invites.held, fn(held) { held.id }) == [5]
    as "one invite of this sender is held"
}

pub fn friendship_rule_invite_to_an_ignoring_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = invitee()
  let state =
    support.holding(state:, entries: [
      support.entry(
        id: support.first_id + 1,
        other: sender_number,
        number: 1,
        note: "",
      ),
    ])
  let watch = invites_support.first_watch + 3
  let #(done, outs) =
    invites_support.told(
      state:,
      rules:,
      tell: invites_support.invite_tell(
        sender: the_sender(),
        watch:,
        invitee: own,
        note: "hi",
      ),
    )
  assert invites_support.effects_of(outs:)
    == [
      friend_invite.Tell(
        to: ConnectionId(8),
        tell: friend_tell.Refused(
          watch:,
          inviter: sender_number,
          invitee: own,
          result: 4,
        ),
      ),
    ]
    as "the sender is told result 4, player offline, a marked guess: the sender must not learn that the player is online"
  assert invites_support.written_ids(outs:) == []
    && done.invites == state.invites
    as "nothing is shown at the invitee and nothing is held"
}

pub fn friendship_rule_invite_to_a_character_with_100_invites_gives_16_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = invitee()
  let held =
    list.map(
      invites_support.counting(to: invites_support.held_limit),
      fn(index) {
        invites_support.held_invite(
          id: index,
          sender: invites_support.sender(
            number: 2000 + index,
            name: "Sender " <> int.to_string(index),
          ),
          watch: invites_support.first_watch,
          invitee: own,
          note: "",
        )
      },
    )
  let state =
    invites_support.holding(
      state:,
      invites: invites_support.invites(
        held:,
        pending: [],
        next_id: invites_support.held_limit + 1,
      ),
    )
  let #(done, outs) =
    invites_support.told(
      state:,
      rules:,
      tell: invites_support.invite_tell(
        sender: the_sender(),
        watch: invites_support.first_watch,
        invitee: own,
        note: "hi",
      ),
    )
  let assert [
    friend_invite.Tell(
      to: ConnectionId(8),
      tell: friend_tell.Refused(result: 16, ..),
    ),
  ] = invites_support.effects_of(outs:)
    as "the 101st invite is refused with 16, a marked guess"
  assert invites_support.written_ids(outs:) == []
    && done.invites == state.invites
    as "no frame and no invite is held"
}

pub fn friendship_rule_invite_from_a_held_sender_replaces_it_at_100_invites_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = invitee()
  let held =
    list.map(
      invites_support.counting(to: invites_support.held_limit),
      fn(index) {
        invites_support.held_invite(
          id: index,
          sender: case index {
            1 -> the_sender()
            _ ->
              invites_support.sender(
                number: 2000 + index,
                name: "Sender " <> int.to_string(index),
              )
          },
          watch: invites_support.first_watch,
          invitee: own,
          note: "",
        )
      },
    )
  let state =
    invites_support.holding(
      state:,
      invites: invites_support.invites(
        held:,
        pending: [],
        next_id: invites_support.held_limit + 1,
      ),
    )
  let #(done, outs) =
    invites_support.told(
      state:,
      rules:,
      tell: invites_support.invite_tell(
        sender: the_sender(),
        watch: invites_support.first_watch + 7,
        invitee: own,
        note: "again",
      ),
    )
  assert invites_support.removed_invites_of(outs:) == [1]
    && list.map(invites_support.shown_of(outs:), fn(shown) { shown.note })
    == ["again"]
    as "a sender whose invite the player holds replaces it, though the player holds 100 invites"
  assert list.length(done.invites.held) == invites_support.held_limit
    as "the replace leaves the player at 100 invites"
}

pub fn friendship_rule_invite_id_at_its_bound_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = invitee()
  let state =
    invites_support.holding(
      state:,
      invites: invites_support.invites(
        held: [],
        pending: [],
        next_id: friend_invite.id_bound,
      ),
    )
  let #(done, outs) =
    invites_support.told(
      state:,
      rules:,
      tell: invites_support.invite_tell(
        sender: the_sender(),
        watch: invites_support.first_watch,
        invitee: own,
        note: "hi",
      ),
    )
  let assert [
    friend_invite.Tell(
      to: ConnectionId(8),
      tell: friend_tell.Refused(result: 9, ..),
    ),
  ] = invites_support.effects_of(outs:)
    as "an id at the bound is refused with 9 and starts no timer"
  assert invites_support.written_ids(outs:) == []
    && done.invites == state.invites
    as "no frame and no invite is held"
}

pub fn friendship_rule_invite_with_no_player_in_the_world_gives_offline_test() -> Nil {
  use <- owned_test.run(10_000)
  let tell =
    invites_support.invite_tell(
      sender: the_sender(),
      watch: invites_support.first_watch + 2,
      invitee: other_number,
      note: "hi",
    )
  assert friendship_step.friend_without_player(tell:)
    == [
      Invited(effect: friend_invite.Tell(
        to: ConnectionId(8),
        tell: friend_tell.Refused(
          watch: invites_support.first_watch + 2,
          inviter: sender_number,
          invitee: other_number,
          result: 4,
        ),
      )),
    ]
    as "an invite for a connection with no player is answered 4, whisper-fashion"
  assert friendship_step.friend_without_player(tell: friend_tell.Held(
      watch: 1,
      inviter: sender_number,
      invitee: other_number,
    ))
    == []
    as "a reply with no player is dropped"
}

/// The invitee holding the invite 3 from the sender, with its timer.
fn holding_one() -> #(character.State, character_settings.Rules, Int) {
  let #(state, rules, own) = invitee()
  let state =
    invites_support.holding(
      state:,
      invites: invites_support.invites(
        held: [
          invites_support.held_invite(
            id: 3,
            sender: the_sender(),
            watch: invites_support.first_watch + 6,
            invitee: own,
            note: "hi",
          ),
        ],
        pending: [],
        next_id: 4,
      ),
    )
  #(state, rules, own)
}

pub fn friendship_rule_decline_tells_the_sender_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = holding_one()
  let #(done, outs) =
    invites_support.answered(
      state:,
      rules:,
      id: 3,
      answer: Decline,
      own_realm: support.realm(),
    )
  assert invites_support.removed_invites_of(outs:) == [3]
    && invites_support.written_ids(outs:) == [0x03BB]
    as "0x03BB for the invite"
  assert invites_support.timers_cancelled_of(outs:) == [3]
    as "its timer is cancelled"
  assert invites_support.tells_of(outs:)
    == [
      friend_tell.Refused(
        watch: invites_support.first_watch + 6,
        inviter: sender_number,
        invitee: own,
        result: 2,
      ),
    ]
    as "the sender is told result 2"
  assert done.invites.held == [] && done.asking == None as "the invite is gone"
}

pub fn friendship_rule_invite_timeout_tells_the_sender_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = holding_one()
  let #(done, outs) = invites_support.timer_fired(state:, rules:, id: 3)
  assert invites_support.removed_invites_of(outs:) == [3]
    && invites_support.written_ids(outs:) == [0x03BB]
    as "0x03BB for the invite"
  assert invites_support.tells_of(outs:)
    == [
      friend_tell.Refused(
        watch: invites_support.first_watch + 6,
        inviter: sender_number,
        invitee: own,
        result: 8,
      ),
    ]
    as "the sender is told result 8, the wait a marked guess"
  assert done.invites.held == [] as "the invite is gone"
}

pub fn friendship_rule_invite_timer_with_no_invite_is_ignored_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one()
  let #(done, outs) = invites_support.timer_fired(state:, rules:, id: 99)
  assert outs == [] && done == state
    as "a firing for an id the character does not hold does nothing"
  let #(gone, _) = invites_support.timer_fired(state:, rules:, id: 3)
  assert gone.invites.held == []
    as "the first firing closed the invite, so the second finds none"
  let #(done, outs) = invites_support.timer_fired(state: gone, rules:, id: 3)
  assert outs == [] && done == gone
    as "a second firing, after the invite is gone, does nothing"
}

pub fn friendship_rule_answer_without_invite_is_ignored_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one()
  let #(done, outs) =
    invites_support.answered(
      state:,
      rules:,
      id: 99,
      answer: Decline,
      own_realm: support.realm(),
    )
  let assert [Log(level: LogWarning, text:)] = outs
    as "a log, no frame, no tell and no write"
  assert string.contains(text, "99") as "the line names the id the client sent"
  assert done == state as "no state changes"
}

pub fn friendship_rule_answers_one_way_and_ignore_are_logged_unhandled_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one()
  list.each(
    [
      #("Accept", Accept),
      #("Ignore", Ignore),
      #("7", Other(7)),
    ],
    fn(row) {
      let #(what, answer) = row
      let #(done, outs) =
        invites_support.answered(
          state:,
          rules:,
          id: 3,
          answer:,
          own_realm: support.realm(),
        )
      let assert [Log(level: LogWarning, text:)] = outs
        as { what <> ": one warning, no frame and no tell" }
      assert string.contains(text, "unhandled")
        as { what <> ": the line says the answer is unhandled" }
      assert done == state as { what <> ": the invite is kept" }
    },
  )
}

pub fn friendship_rule_new_friend_drops_the_held_invite_from_that_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _, own) = holding_one()
  let other_sender = invites_support.sender(number: 888, name: "Other Sender")
  let two =
    friend_invite.Invites(..state.invites, held: [
      invites_support.held_invite(
        id: 2,
        sender: other_sender,
        watch: invites_support.first_watch + 1,
        invitee: own,
        note: "",
      ),
      ..state.invites.held
    ])
  list.each([#(0, 3), #(1, 2), #(3, 2)], fn(row) {
    let #(number, result) = row
    let #(invites, effects) =
      friend_invite.entries_changed(invites: two, before: [], after: [
        support.entry(
          id: support.first_id + 1,
          other: sender_number,
          number:,
          note: "",
        ),
      ])
    assert effects
      == [
        friend_invite.Send(frame: invite_removed_frame(id: 3)),
        friend_invite.Shell(friend_invite.CancelsTimer(invite: 3)),
        friend_invite.Shell(friend_invite.Tell(
          to: ConnectionId(8),
          tell: friend_tell.Refused(
            watch: invites_support.first_watch + 6,
            inviter: sender_number,
            invitee: own,
            result:,
          ),
        )),
      ]
      as {
        "an entry of type "
        <> int.to_string(number)
        <> " closes the held invite: 0x03BB, its timer, and the result "
        <> int.to_string(result)
        <> " to its sender"
      }
    assert list.map(invites.held, fn(held) { held.id }) == [2]
      as "the other sender's invite stays"
  })
  // An entry already held is not new: nothing closes.
  let entry =
    support.entry(
      id: support.first_id + 1,
      other: sender_number,
      number: 0,
      note: "",
    )
  let #(invites, effects) =
    friend_invite.entries_changed(invites: two, before: [entry], after: [entry])
  assert effects == [] && invites == two
    as "an entry the list held before closes nothing"
}

pub fn friendship_rule_retyped_entry_closes_the_held_invite_from_that_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _, own) = holding_one()
  // The entry keeps its id and changes its type: a rival made an ignore.
  let #(invites, effects) =
    friend_invite.entries_changed(
      invites: state.invites,
      before: [
        support.entry(
          id: support.first_id + 1,
          other: sender_number,
          number: 3,
          note: "",
        ),
      ],
      after: [
        support.entry(
          id: support.first_id + 1,
          other: sender_number,
          number: 1,
          note: "",
        ),
      ],
    )
  assert effects
    == [
      friend_invite.Send(frame: invite_removed_frame(id: 3)),
      friend_invite.Shell(friend_invite.CancelsTimer(invite: 3)),
      friend_invite.Shell(friend_invite.Tell(
        to: ConnectionId(8),
        tell: friend_tell.Refused(
          watch: invites_support.first_watch + 6,
          inviter: sender_number,
          invitee: own,
          result: 2,
        ),
      )),
    ]
    as "an entry retyped to an ignore closes the held invite: 0x03BB, its timer, and the result 2 to its sender"
  assert invites.held == [] as "the invite is no longer held"
}

/// The 0x03BB the client reads for the invite `id`.
fn invite_removed_frame(id id: Int) -> Frame {
  Frame(
    message_id: friendship_invite_removed.message_id,
    body: bit_stream.must(
      FriendshipInviteRemoved(invite_id: id),
      friendship_invite_removed.encode,
    ),
  )
}

pub fn friendship_rule_camp_closes_the_held_invites_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, _, own) = holding_one()
  let other_sender = invites_support.sender(number: 888, name: "Other Sender")
  let two =
    friend_invite.Invites(..state.invites, held: [
      invites_support.held_invite(
        id: 2,
        sender: other_sender,
        watch: invites_support.first_watch + 1,
        invitee: own,
        note: "",
      ),
      ..state.invites.held
    ])
  let #(invites, effects) = friend_invite.left(invites: two)
  assert effects
    == [
      friend_invite.Send(frame: invite_removed_frame(id: 2)),
      friend_invite.Shell(friend_invite.CancelsTimer(invite: 2)),
      friend_invite.Shell(friend_invite.Tell(
        to: ConnectionId(8),
        tell: friend_tell.Refused(
          watch: invites_support.first_watch + 1,
          inviter: 888,
          invitee: own,
          result: 4,
        ),
      )),
      friend_invite.Send(frame: invite_removed_frame(id: 3)),
      friend_invite.Shell(friend_invite.CancelsTimer(invite: 3)),
      friend_invite.Shell(friend_invite.Tell(
        to: ConnectionId(8),
        tell: friend_tell.Refused(
          watch: invites_support.first_watch + 6,
          inviter: sender_number,
          invitee: own,
          result: 4,
        ),
      )),
    ]
    as "0x03BB for each held invite, each timer cancelled, result 4 to each sender"
  assert invites.held == [] && invites.next_id == two.next_id
    as "no invite is held and the next id is kept"
}

pub fn friendship_rule_invites_survive_a_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(_, played, entered) =
    world_entry_support.entry_with_friendships(
      tables: character_tables.shared(),
      character: world_entry_support.character(class: 4, faction: 166, level: 1),
      friendships: world_entry_support.held_friendships(),
      realm_id: 1,
    )
  let own = store.character_id_number(id: played.character_id)
  let held =
    invites_support.held_invite(
      id: 6,
      sender: the_sender(),
      watch: invites_support.first_watch + 4,
      invitee: own,
      note: "hi",
    )
  let invites =
    invites_support.invites(
      held: [held],
      pending: [
        invites_support.pending_invite(
          watch: invites_support.first_watch,
          target: other_number,
          name: sent_name,
        ),
      ],
      next_id: 7,
    )
  let played = invites_support.holding(state: played, invites:)
  let #(rejoined, _, _) =
    world_entry_support.rejoined(character: played, entered:)
  assert rejoined.invites == invites
    as "a map change keeps the held and pending invites and the numbers they count"
  let #(again, _) =
    invites_support.told(
      state: rejoined,
      rules: world_entry_support.character_rules(
        character: rejoined,
        tables: character_tables.shared(),
      ),
      tell: invites_support.invite_tell(
        sender: invites_support.sender(number: 999, name: "Next Sender"),
        watch: invites_support.first_watch + 9,
        invitee: own,
        note: "",
      ),
    )
  assert list.map(again.invites.held, fn(held) { held.id }) == [6, 7]
    as "the next invite after the change gets the next id, never a reused one"
}

// ---- the accept ----

/// The held invite 3 of `holding_one`.
fn the_held(state state: character.State) -> friend_invite.Held {
  let assert [held] = state.invites.held as "the character holds the invite 3"
  held
}

/// The invitee after its client sent the accept of the invite 3 (response 0), and the outs.
fn accepting(
  state state: character.State,
  rules rules: character_settings.Rules,
) -> #(character.State, List(character_out.Out)) {
  invites_support.answered(
    state:,
    rules:,
    id: 3,
    answer: Mutual,
    own_realm: support.realm(),
  )
}

/// The sender's friendship id and the invitee's, as an accept stores them.
const sender_entry_id = 281_474_976_710_701

const invitee_entry_id = 281_474_976_710_702

pub fn friendship_rule_accept_writes_both_sides_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = holding_one()
  let held = the_held(state:)
  let #(done, outs) = accepting(state:, rules:)
  assert support.asks_of(outs:)
    == [invites_support.accept_ask(state:, rules:, held:)]
    as "one ask: both sides' rows in one request, each fenced by its own account and epoch, with the limit"
  assert invites_support.written_ids(outs:) == []
    as "the client is told nothing until the store has answered"
  assert invites_support.timers_cancelled_of(outs:) == [3]
    as "the invite's timer is cancelled"
  assert invites_support.tells_of(outs:) == []
    as "the sender is told nothing until the store has answered"
  assert done.invites.held == [] && done.friendships == state.friendships
    as "the invite is closed and no friend is listed before the answer"
  assert done.asking == Some(character_ask.Accepting(invite: held))
    as "the character waits for the store's answer"
  // The mailbox holds the second 0x03BC and the timer the invite's accept made late behind the
  // ask: each is read after the answer, and finds no invite.
  let #(after, _) =
    support.answered(
      state: done,
      rules:,
      answer: invites_support.accepted_rows(
        own:,
        sender: sender_number,
        accepter_id: sender_entry_id,
        inviter_id: invitee_entry_id,
      ),
    )
  let #(again, outs) = accepting(state: after, rules:)
  let assert [Log(level: LogWarning, text:)] = outs
    as "a second accept of the invite is one warning: no ask, no frame, no tell"
  assert string.contains(text, "3") && again == after
    as "the line names the id and nothing changes"
  let #(timed, outs) = invites_support.timer_fired(state: after, rules:, id: 3)
  assert outs == [] && timed == after
    as "the timer queued behind the accept finds no invite and does nothing"
}

pub fn friendship_rule_accept_answer_sends_0x3b5_0x3bb_and_tells_the_sender_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = holding_one()
  let #(asked, _) = accepting(state:, rules:)
  let rows =
    invites_support.accepted_rows(
      own:,
      sender: sender_number,
      accepter_id: sender_entry_id,
      inviter_id: invitee_entry_id,
    )
  let sender_row =
    support.entry(
      id: sender_entry_id,
      other: sender_number,
      number: 0,
      note: "",
    )
  let invitee_row =
    support.entry(id: invitee_entry_id, other: own, number: 0, note: "")
  let #(done, outs) = support.answered(state: asked, rules:, answer: rows)
  assert invites_support.written_ids(outs:) == [0x03B5, 0x03BB]
    as "the new friend first, then the invite leaves the window"
  assert support.added_of(outs:)
    == [support.listed_as(held: sender_row, realm_id: support.realm())]
    as "the 0x03B5 carries the sender as a friend of type 0"
  assert invites_support.removed_invites_of(outs:) == [3]
    as "the 0x03BB names the invite"
  assert invites_support.tells_of(outs:)
    == [
      friend_tell.Accepted(
        watch: invites_support.first_watch + 6,
        inviter: sender_number,
        invitee: own,
        entry: invitee_row,
      ),
    ]
    as "the sender is told the accept with the sender's own row, which it lists"
  assert done.friendships == [sender_row] && done.asking == None
    as "the invitee lists the sender and waits for no one"
  // A side the store already held is listed already: the client is sent no 0x03B5 for it.
  let listed = support.holding(state: asked, entries: [sender_row])
  let #(again, outs) = support.answered(state: listed, rules:, answer: rows)
  assert invites_support.written_ids(outs:) == [0x03BB]
    as "a row the invitee already holds is not sent again"
  assert again.friendships == [sender_row] as "and is not listed twice"
  assert invites_support.tells_of(outs:)
    == [
      friend_tell.Accepted(
        watch: invites_support.first_watch + 6,
        inviter: sender_number,
        invitee: own,
        entry: invitee_row,
      ),
    ]
    as "the sender is told all the same"
}

pub fn friendship_rule_accept_refused_side_gives_request_not_found_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = holding_one()
  let #(asked, _) = accepting(state:, rules:)
  // A side is not held (its login has moved on or the character is gone) or holds an ignore or a rival of the
  // pair: the invite no longer stands, which the client names as result 7 (a marked guess, as
  // the client has no result for it). The invitee's own side at the limit is the next test's.
  list.each(
    [
      #("the sender's side is not held", store.Inviter, store.SideNotHeld),
      #(
        "the sender's side holds the pair as another type",
        store.Inviter,
        store.PairHeld,
      ),
      #(
        "the invitee's side holds the pair as another type",
        store.Accepter,
        store.PairHeld,
      ),
      #("the sender's list is full", store.Inviter, store.ListFull),
      #("the invitee's side is not held", store.Accepter, store.SideNotHeld),
    ],
    fn(row) {
      let #(what, role, refusal) = row
      let #(done, outs) =
        support.answered(
          state: asked,
          rules:,
          answer: store.FriendshipAcceptRefused(role:, refusal:),
        )
      assert invites_support.written_ids(outs:) == [0x03C4, 0x03BB]
        as { what <> ": result 7, then the invite leaves the window" }
      assert support.results_of(outs:)
        == [#(sender_name, invites_support.request_not_found)]
        as { what <> ": the result is 7 and names the sender" }
      assert invites_support.removed_invites_of(outs:) == [3]
        as { what <> ": the 0x03BB names the invite" }
      assert invites_support.tells_of(outs:)
        == [
          friend_tell.Refused(
            watch: invites_support.first_watch + 6,
            inviter: sender_number,
            invitee: own,
            result: invites_support.request_not_found,
          ),
        ]
        as { what <> ": the sender is told the same result" }
      assert done.friendships == [] && done.asking == None
        as { what <> ": nothing is listed" }
    },
  )
}

pub fn friendship_rule_accept_when_the_list_is_full_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, own) = holding_one()
  let full = support.entries(count: support.list_limit, number: 0)
  // The invitee's held friends are at the limit and the sender is none of them: no ask.
  let #(done, outs) =
    accepting(state: support.holding(state:, entries: full), rules:)
  assert support.asks_of(outs:) == [] as "the store is not asked"
  assert invites_support.written_ids(outs:) == [0x03C4, 0x03BB]
    as "result 11, then the invite leaves the window"
  assert support.results_of(outs:)
    == [#(sender_name, invites_support.friend_list_full)]
    as "the result is 11 and names the sender"
  assert invites_support.timers_cancelled_of(outs:) == [3]
    as "the invite's timer is cancelled"
  assert invites_support.tells_of(outs:)
    == [
      friend_tell.Refused(
        watch: invites_support.first_watch + 6,
        inviter: sender_number,
        invitee: own,
        result: invites_support.friend_list_full,
      ),
    ]
    as "the sender is told result 11"
  assert done.invites.held == []
    && done.friendships == full
    && done.asking == None
    as "the invite is closed and the list is as it was"
  // The store's own answer for the invitee's side at the limit is the same refusal.
  let #(asked, _) = accepting(state:, rules:)
  let #(_, outs) =
    support.answered(
      state: asked,
      rules:,
      answer: store.FriendshipAcceptRefused(
        role: store.Accepter,
        refusal: store.ListFull,
      ),
    )
  assert support.results_of(outs:)
    == [#(sender_name, invites_support.friend_list_full)]
    as "the store's refusal of the invitee's full side is result 11 too"
  // A sender already held as a friend is no new entry: the limit does not stop it.
  let #(_, outs) =
    accepting(
      state: support.holding(state:, entries: [
        support.entry(
          id: sender_entry_id,
          other: sender_number,
          number: 0,
          note: "",
        ),
        ..list.drop(full, 1)
      ]),
      rules:,
    )
  assert list.length(support.asks_of(outs:)) == 1
    as "a full list that already holds the sender is asked, since the pair adds no entry"
}

/// The state, after the rule took the client's 0x03BD for the invite ids `ids`, and the outs.
fn seeing(
  state state: character.State,
  rules rules: character_settings.Rules,
  ids ids: List(Int),
) -> #(character.State, List(character_out.Out)) {
  support.taken_asked(
    state:,
    rules:,
    asked: friendship.SeesInvites(message: FriendshipInvitesSeen(
      invite_ids: ids,
    )),
    own_realm: support.realm(),
  )
}

pub fn friendship_rule_invites_seen_is_taken_with_no_effect_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one()
  list.each([1, 2, 100, 254], fn(count) {
    let #(done, outs) =
      seeing(state:, rules:, ids: invites_support.counting(to: count))
    assert outs == [] && done == state
      as {
        int.to_string(count) <> " ids: no frame, no ask, no log and no change"
      }
  })
}

pub fn friendship_rule_invites_seen_count_0_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one()
  let #(done, outs) =
    seeing(state:, rules:, ids: invites_support.counting(to: 0))
  let assert [Log(level: LogWarning, text:)] = outs
    as "0 ids: one warning and nothing else"
  assert string.contains(text, "0 ids")
    as "the line names the count the client's sender never sends (it sends nothing for an empty queue)"
  assert done == state as "no change"
}

pub fn friendship_rule_invites_seen_count_above_254_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules, _) = holding_one()
  let #(done, outs) =
    seeing(state:, rules:, ids: invites_support.counting(to: 255))
  let assert [Log(level: LogWarning, text:)] = outs
    as "255 ids: one warning and nothing else"
  assert string.contains(text, "255")
    as "the line names the count the client's sender cannot send"
  assert done == state as "no change"
}
