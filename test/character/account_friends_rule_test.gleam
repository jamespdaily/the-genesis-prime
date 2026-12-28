//// The rule tests of the account friends: the client's 0x0397, 0x0398, 0x03A1, 0x03A2 and
//// 0x03AF, the add by name of the type 8, the store's answers and the read of the account's
//// list. A rule test is given the store's case; the store tests check the case.
////
//// The layouts come from `opcode.0x397`, `opcode.0x398`, `opcode.0x39f`, `opcode.0x3a0`,
//// `opcode.0x3a1`, `opcode.0x3a2`, `opcode.0x3a3`, `opcode.0x3af` and `opcode.0x3b0`. The text
//// limits are the client's rules 12, 21 and 22 (`0x1403e0b60.rule_21`, `.rule_22`). Which
//// result answers which case, the week an invite waits and the two limits are the server's own
//// guesses.

import character/world_entry_support
import genesis_prime/character/character.{type State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_name
import genesis_prime/character/character_out.{type Out, Ask, ToLink}
import genesis_prime/character/character_rule
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/message as character_message
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_presence
import genesis_prime/link/message as link_message
import genesis_prime/platform/last_online
import genesis_prime/platform/store/store
import genesis_prime/shared/chat/chat_tell
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import support/account_friends_support as support
import support/character_info_support
import support/character_rule_driver_support as driver
import support/friendship_support
import tools/owned_test

/// The made-up address the invites by email type.
const email = "someone@example.test"

const added = 964

const invite_removed = 928

const friends_received = 931

const invites_received = 927

const friend_removed = 944

/// The character id of the friend the player's character holds.
const friend_id = 77

/// The character id of the rival the player's character holds.
const rival_id = 78

/// A character holding a friend named "Held Friend" and a rival.
fn a_player_with_entries() -> #(State, Rules) {
  let #(state, rules) = support.a_player()
  let state =
    friendship_support.holding(state:, entries: [
      friendship_support.entry(
        id: friendship_support.first_id,
        other: friend_id,
        number: 0,
        note: "",
      ),
      friendship_support.entry(
        id: friendship_support.first_id + 1,
        other: rival_id,
        number: 3,
        note: "",
      ),
    ])
  let card =
    character_info_support.row(
      character_id: friend_id,
      name: "Held Friend",
      faction_id: 166,
      class_id: 1,
      path: 0,
      level: 3,
    )
  let friends = friend_status.carded(state: state.friends, card:)
  #(character.State(..state, friends:), rules)
}

/// The step on an invite by name: the client's 0x03B4 of the type 8.
fn invited_by_name(
  state state: State,
  rules rules: Rules,
  name name: String,
  note note: String,
) -> #(State, List(Out)) {
  friendship_support.taken(
    state:,
    rules:,
    message: friendship_support.message(name:, realm_name: "", number: 8, note:),
    own_realm: friendship_support.realm(),
  )
}

/// The three ways to invite, each with what the client sent, the invitee the store is asked
/// for, the way the ask keeps and the name of the 0x03C4 that answers it.
fn ways(rules rules: Rules) {
  let realm = rules.realm_id
  [
    #(
      "by email",
      fn(state, note) {
        support.asked(state:, rules:, asked: support.by_email(email:, note:))
      },
      store.InviteeByEmail(email:),
      "",
    ),
    #(
      "by name",
      fn(state, note) {
        invited_by_name(state:, rules:, name: "Other Person", note:)
      },
      store.InviteeByName(folded_name: character_name.fold("Other Person")),
      "Other Person",
    ),
    #(
      "of a friend",
      fn(state, note) {
        support.asked(
          state:,
          rules:,
          asked: support.by_friend(
            realm_id: realm,
            character_id: friend_id,
            note:,
          ),
        )
      },
      store.InviteeByCharacter(character_id: store.character_id(
        number: friend_id,
      )),
      "Held Friend",
    ),
  ]
}

/// The case the store judged, and the result each way of inviting reads it as: by name, of a
/// held friend and by email.
fn cases() -> List(#(store.AccountInviteCase, Int, Int, Int)) {
  [
    #(store.JudgedOwnFriendsFull, 11, 11, 11),
    #(store.JudgedNobodyFound, 0, 0, 17),
    #(store.JudgedOwnAccount, 29, 29, 29),
    #(store.JudgedAlreadyFriends, 3, 3, 17),
    #(store.JudgedCharacterBlocks, 26, 26, 17),
    #(store.JudgedRefusesStrangers, 36, 36, 17),
    #(store.JudgedInvitesFull, 16, 16, 17),
    #(store.JudgedInviteWaits, 17, 17, 17),
    #(store.JudgedIgnored, 17, 17, 17),
    #(store.JudgedStored, 17, 17, 17),
  ]
}

fn assert_no_email(outs outs: List(Out)) -> Nil {
  list.each(support.lines(outs:), fn(line) {
    assert !string.contains(line, email) as "no line holds the typed email"
  })
  list.each(support.asks(outs:), fn(ask) {
    // The one kind that could: an invite's write, whose name is empty for one by email.
    case ask.1 {
      character_ask.WritingAccountFriends(sent: account_friends.Inviting(
        name:,
        ..,
      )) -> {
        assert name != email as "no ask kind holds the typed email"
      }
      _ -> Nil
    }
  })
}

/// The request of a client message is settled before anything is asked.
fn assert_settled(outs outs: List(Out)) -> Nil {
  let assert [ToLink(link_message.Settled(seq: 1, frames: [])), ..] = outs
    as "the client's request is settled first"
  Nil
}

/// The one write the outs ask.
fn write_of(outs outs: List(Out)) -> store.AccountFriendsRequest {
  let assert [request] = support.requests(outs:) as "one write is asked"
  request
}

pub fn an_account_invite_is_judged_and_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = a_player_with_entries()
  // Each way asks the store once, and each case the store judged is answered by one 0x03C4.
  list.each(ways(rules:), fn(way) {
    let #(how, invite, invitee, name) = way
    let #(asked_state, outs) = invite(state, "hi")
    assert write_of(outs:)
      == store.InviteAccountFriend(
        actor: support.actor(state:, rules:),
        invitee:,
        note: "hi",
        friend_limit: 100,
        invite_limit: 10,
        wait_seconds: 604_800,
      )
      as { how <> ": the store is asked" }
    assert support.frames(outs:) == [] as { how <> ": no frame yet" }
    case how {
      "by name" -> Nil
      _ -> assert_settled(outs:)
    }
    assert_no_email(outs:)

    list.each(cases(), fn(row) {
      let #(judged, by_name, by_friend, by_email) = row
      let expected = case how {
        "by name" -> by_name
        "of a friend" -> by_friend
        _ -> by_email
      }
      let #(_, outs) =
        support.answered(
          state: asked_state,
          rules:,
          answer: store.AccountInviteJudged(judged:, other_names: []),
        )
      // A held friend is another player's character, so no block of requests to it is judged;
      // the rule still answers the case it is given.
      assert support.results(outs:) == [#(name, expected)]
        as { how <> ": " <> string.inspect(judged) }
      assert support.ids(outs:) == [added] as "one 0x03C4 alone"
      assert_no_email(outs:)
    })

    // A write that gets no answer ends the connection, and its line holds no address.
    let #(_, lost) =
      support.outcome(
        state: asked_state,
        rules:,
        outcome: character_ask.NoAnswerInTime,
      )
    assert support.lines(outs: lost) != [] as "the lost write is logged"
    assert_no_email(outs: lost)
  })

  // The email: rule 21 takes 5 to 250 units with no space and no line break.
  list.each(
    [
      #("4 units", "a@bc", False),
      #("5 units", "a@b.c", True),
      #("250 units", string.repeat("a", 250), True),
      #("251 units", string.repeat("a", 251), False),
      #("a space", "some one@example.test", False),
      #("a line break", "someone@example.test\n", False),
    ],
    fn(row) {
      let #(which, typed, taken) = row
      let #(_, outs) =
        support.asked(
          state:,
          rules:,
          asked: support.by_email(email: typed, note: ""),
        )
      assert_settled(outs:)
      case taken {
        True -> {
          assert list.length(support.requests(outs:)) == 1 as which
          assert support.frames(outs:) == [] as which
        }
        False -> {
          assert support.requests(outs:) == [] as which
          assert support.results(outs:) == [#("", 34)] as which
        }
      }
      assert list.all(support.lines(outs:), fn(line) {
        !string.contains(line, typed)
      })
        as "no line holds the typed email"
    },
  )

  // The note of an invite by email and of a friend: rule 22 takes 128 units, no line break.
  list.each(ways(rules:), fn(way) {
    let #(how, invite, _, name) = way
    let limit = case how {
      "by name" -> 32
      _ -> 128
    }
    list.each(
      [
        #(string.repeat("n", limit), True),
        #(string.repeat("n", limit + 1), False),
        #("two\nlines", False),
      ],
      fn(row) {
        let #(note, taken) = row
        let #(_, outs) = invite(state, note)
        let which = how <> ", a note of " <> int.to_string(string.length(note))
        case taken {
          True -> {
            assert list.length(support.requests(outs:)) == 1 as which
          }
          False -> {
            assert support.requests(outs:) == [] as which
            assert support.results(outs:) == [#(name, 10)] as which
          }
        }
      },
    )
  })

  // A friend named by identity must be a held friend of the character, on this realm.
  list.each(
    [
      #("not held", rules.realm_id, 5555, 5),
      #("held as a rival", rules.realm_id, rival_id, 5),
      #("another realm", rules.realm_id + 1, friend_id, 1),
    ],
    fn(row) {
      let #(which, realm_id, character_id, number) = row
      let #(_, outs) =
        support.asked(
          state:,
          rules:,
          asked: support.by_friend(realm_id:, character_id:, note: ""),
        )
      assert_settled(outs:)
      assert support.requests(outs:) == [] as which
      assert list.map(support.results(outs:), fn(result) { result.1 })
        == [number]
        as which
    },
  )
}

/// The ids of the friendships the step's 0x03A3 holds.
fn listed_friendships(outs outs: List(Out)) -> List(Int) {
  list.map(support.friends_in(outs:), fn(sent) { sent.friendship_id })
}

fn listed_invites(outs outs: List(Out)) -> List(Int) {
  list.map(support.invites_in(outs:), fn(sent) { sent.invite_id })
}

/// The read after a tell answered with these friends and invites.
fn read_again(
  state state: State,
  rules rules: Rules,
  friends friends: List(store.AccountFriend),
  invites invites: List(store.AccountInvite),
) -> #(State, List(Out)) {
  let #(state, _) = support.told(state:, rules:)
  support.answered(
    state:,
    rules:,
    answer: store.AccountFriendsListed(friends:, invites:),
  )
}

pub fn the_account_list_sends_only_what_changed_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let friends = list.map(one_to(100), fn(number) { support.friend(number:) })
  let invites = list.map(one_to(10), fn(number) { support.invite(number:) })

  // The entry's first read sends the whole of both lists.
  let #(_, nothing) = support.holding(state:, rules:, friends: [], invites: [])
  assert support.frames(outs: nothing) == [] as "an empty list is not sent"
  let #(_, one) =
    support.holding(state:, rules:, friends: list.take(friends, 1), invites: [])
  assert support.ids(outs: one) == [friends_received]
  assert listed_friendships(outs: one) == [support.first_friendship + 1]
  let #(_, all) = support.holding(state:, rules:, friends:, invites:)
  assert support.ids(outs: all) == [friends_received, invites_received]
  assert listed_friendships(outs: all)
    == list.map(friends, fn(friend) { friend.friendship_id })
  assert listed_invites(outs: all)
    == list.map(invites, fn(invite) { invite.invite_id })
  let assert [sent, ..] = support.friends_in(outs: all)
  assert sent.account_id == 1001
  assert sent.display_name == "Friend i"
  assert sent.public_note == "note"
  assert sent.private_note == ""
  let assert [asking, ..] = support.invites_in(outs: all)
  assert asking.inviter_name == "Asker"
  assert asking.note == "hello"
  assert asking.days_until_expiry == float32.to_bits(value: 7.0)
  assert asking.seen == 0

  let first = support.friend(number: 1)
  let second = support.friend(number: 2)
  let #(held, _) =
    support.holding(state:, rules:, friends: [first], invites: [])

  // Nothing changed: nothing is sent, whatever the note or the name now reads.
  let renamed =
    store.AccountFriend(..first, name: "Renamed", public_note: "new")
  let #(_, outs) =
    read_again(state: held, rules:, friends: [renamed], invites: [])
  assert support.frames(outs:) == [] as "a held friend is not sent again"

  // One new.
  let #(_, outs) =
    read_again(state: held, rules:, friends: [first, second], invites: [])
  assert support.ids(outs:) == [friends_received]
  assert listed_friendships(outs:) == [second.friendship_id]

  // One gone.
  let #(_, outs) = read_again(state: held, rules:, friends: [], invites: [])
  assert support.ids(outs:) == [friend_removed]
  assert support.friends_gone(outs:) == [first.friendship_id]

  // Both, the gone one first.
  let #(_, outs) =
    read_again(state: held, rules:, friends: [second], invites: [])
  assert support.ids(outs:) == [friend_removed, friends_received]

  // The same friend with a new friendship: the difference is by friendship, not by account.
  let again =
    store.AccountFriend(..first, friendship_id: support.first_friendship + 500)
  let #(_, outs) =
    read_again(state: held, rules:, friends: [again], invites: [])
  assert support.ids(outs:) == [friend_removed, friends_received]
  assert support.friends_gone(outs:) == [first.friendship_id]
  assert listed_friendships(outs:) == [again.friendship_id]

  // Every removal goes before every list.
  let asking = support.invite(number: 1)
  let other = support.invite(number: 2)
  let #(both, _) =
    support.holding(state:, rules:, friends: [first], invites: [asking])
  let #(_, outs) =
    read_again(state: both, rules:, friends: [second], invites: [other])
  assert support.ids(outs:)
    == [friend_removed, invite_removed, friends_received, invites_received]
  assert support.invites_gone(outs:)
    == [#(support.own_account(rules:), asking.invite_id)]

  // A seen invite shows its mark, and a mark that is new alone sends nothing.
  let looked = store.AccountInvite(..asking, seen: True)
  let #(_, outs) =
    support.holding(state:, rules:, friends: [], invites: [looked])
  let assert [sent] = support.invites_in(outs:)
  assert sent.seen == 1
  let #(_, outs) =
    read_again(state: both, rules:, friends: [first], invites: [looked])
  assert support.frames(outs:) == []

  // A map change keeps what the client holds: its read sends one gone and one new.
  let #(state_after, _) = support.entered(state: held, rules:)
  let #(_, outs) =
    support.answered(
      state: state_after,
      rules:,
      answer: store.AccountFriendsListed(friends: [second], invites: []),
    )
  assert support.ids(outs:) == [friend_removed, friends_received]
  assert listed_friendships(outs:) == [second.friendship_id]

  // The next play after a camp starts from nothing held and gets the whole list.
  let #(fresh, rules) = support.a_player()
  let #(_, outs) =
    support.holding(state: fresh, rules:, friends: [first, second], invites: [])
  assert listed_friendships(outs:)
    == [first.friendship_id, second.friendship_id]
}

fn one_to(last: Int) -> List(Int) {
  case last {
    0 -> []
    _ -> list.append(one_to(last - 1), [last])
  }
}

/// The last out is the read of the player's own list.
fn assert_reads_last(outs outs: List(Out), rules rules: Rules) -> Nil {
  let assert Ok(Ask(request:, ..)) = list.last(outs)
    as "the step ends in an ask"
  assert request
    == store.AccountFriends(request: store.LoadAccountFriends(
      account_id: rules.account_id,
    ))
    as "the account's list is read again"
  Nil
}

pub fn an_account_invite_is_answered_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let asking = support.invite(number: 1)
  let #(held, _) =
    support.holding(state:, rules:, friends: [], invites: [asking])
  let actor = support.actor(state: held, rules:)
  let own = support.own_account(rules:)
  let gone = [#(own, asking.invite_id)]

  // An accept.
  let #(accepting, outs) =
    support.asked(
      state: held,
      rules:,
      asked: support.answer_invite(invite_id: asking.invite_id, accept: 1),
    )
  assert_settled(outs:)
  assert write_of(outs:)
    == store.AcceptAccountInvite(
      actor:,
      invite_id: asking.invite_id,
      inviter: asking.account_id,
      friend_limit: 100,
    )
  let #(accepted, outs) =
    support.answered(
      state: accepting,
      rules:,
      answer: store.AccountInviteAccepted(other_names: ["Asker Person"]),
    )
  assert support.ids(outs:) == [invite_removed]
  assert support.invites_gone(outs:) == gone
  assert support.told_names(outs:) == [character_name.fold("Asker Person")]
  assert_reads_last(outs:, rules:)
  let friend =
    store.AccountFriend(
      ..support.friend(number: 1),
      account_id: asking.account_id,
    )
  let #(_, outs) =
    support.answered(
      state: accepted,
      rules:,
      answer: store.AccountFriendsListed(friends: [friend], invites: []),
    )
  assert support.ids(outs:) == [friends_received]
    as "the friend is listed, and the invite is gone already"

  // A decline tells nobody.
  let #(declining, outs) =
    support.asked(
      state: held,
      rules:,
      asked: support.answer_invite(invite_id: asking.invite_id, accept: 0),
    )
  assert write_of(outs:)
    == store.DeclineAccountInvite(
      actor:,
      invite_id: asking.invite_id,
      inviter: asking.account_id,
    )
  let #(_, outs) =
    support.answered(
      state: declining,
      rules:,
      answer: store.AccountInviteDeclined,
    )
  assert support.ids(outs:) == [invite_removed]
  assert support.invites_gone(outs:) == gone
  assert support.told_names(outs:) == []
  assert_reads_last(outs:, rules:)

  // A full list on either side keeps the invite.
  list.each(
    [
      #(store.AccountInviteOwnFull, 11),
      #(store.AccountInviteInviterFull, 14),
    ],
    fn(row) {
      let #(answer, number) = row
      let #(refused, outs) = support.answered(state: accepting, rules:, answer:)
      assert support.results(outs:) == [#("", number)]
      assert support.ids(outs:) == [added] as "the invite is not taken away"
      assert support.told_names(outs:) == []
      let #(_, outs) =
        read_again(state: refused, rules:, friends: [], invites: [asking])
      assert support.frames(outs:) == [] as "the invite is still held"
    },
  )

  // An invite that ran out, or that is no more, is taken away.
  list.each(
    [#(store.AccountInviteRanOut, 8), #(store.AccountInviteMissing, 7)],
    fn(row) {
      let #(answer, number) = row
      let #(refused, outs) = support.answered(state: accepting, rules:, answer:)
      assert support.results(outs:) == [#("", number)]
      assert support.invites_gone(outs:) == gone
      assert support.told_names(outs:) == []
      let #(_, outs) =
        read_again(state: refused, rules:, friends: [], invites: [])
      assert support.frames(outs:) == [] as "the invite is held no more"
    },
  )

  // An invite the client was not told is answered without asking the store.
  list.each([0, 1], fn(accept) {
    let #(_, outs) =
      support.asked(
        state: held,
        rules:,
        asked: support.answer_invite(
          invite_id: support.first_invite + 99,
          accept:,
        ),
      )
    assert_settled(outs:)
    assert support.requests(outs:) == []
    assert support.results(outs:) == [#("", 7)]
  })
}

pub fn a_seen_invite_is_marked_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let asking = support.invite(number: 1)
  let #(held, _) =
    support.holding(state:, rules:, friends: [], invites: [asking])

  let #(marking, outs) =
    support.asked(
      state: held,
      rules:,
      asked: support.seen(invite_id: asking.invite_id),
    )
  assert_settled(outs:)
  assert write_of(outs:)
    == store.SeeAccountInvite(
      actor: support.actor(state: held, rules:),
      invite_id: asking.invite_id,
      inviter: asking.account_id,
    )
  assert support.frames(outs:) == []
  let #(marked, outs) =
    support.answered(state: marking, rules:, answer: store.AccountInviteSeen)
  assert support.frames(outs:) == []
  assert support.requests(outs:) == []

  // Seen again: nothing is written.
  let #(_, outs) =
    support.asked(
      state: marked,
      rules:,
      asked: support.seen(invite_id: asking.invite_id),
    )
  assert support.requests(outs:) == []
  assert support.frames(outs:) == []

  // An invite the client was not told: one line, no answer.
  let #(_, outs) =
    support.asked(
      state: held,
      rules:,
      asked: support.seen(invite_id: support.first_invite + 99),
    )
  assert_settled(outs:)
  assert support.requests(outs:) == []
  assert support.frames(outs:) == []
  assert list.length(support.lines(outs:)) == 1
}

pub fn a_removed_account_friend_leaves_both_lists_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let friend = support.friend(number: 1)
  let #(held, _) =
    support.holding(state:, rules:, friends: [friend], invites: [])

  let #(removing, outs) =
    support.asked(
      state: held,
      rules:,
      asked: support.remove(friendship_id: friend.friendship_id),
    )
  assert_settled(outs:)
  assert write_of(outs:)
    == store.RemoveAccountFriend(
      actor: support.actor(state: held, rules:),
      friendship_id: friend.friendship_id,
      friend: friend.account_id,
    )
  let #(removed, outs) =
    support.answered(
      state: removing,
      rules:,
      answer: store.AccountFriendRemoved(other_names: ["Other Person"]),
    )
  assert support.friends_gone(outs:) == [friend.friendship_id]
  assert support.ids(outs:) == [friend_removed]
  assert support.told_names(outs:) == [character_name.fold("Other Person")]
  assert_reads_last(outs:, rules:)
  let #(_, outs) =
    support.answered(
      state: removed,
      rules:,
      answer: store.AccountFriendsListed(friends: [], invites: []),
    )
  assert support.frames(outs:) == [] as "the friend is taken away once"

  // No row: the other side removed first. The player's list is put right, nobody is told.
  let #(_, outs) =
    support.answered(
      state: removing,
      rules:,
      answer: store.AccountFriendMissing,
    )
  assert support.friends_gone(outs:) == [friend.friendship_id]
  assert support.told_names(outs:) == []
  assert_reads_last(outs:, rules:)

  // A friend the client was not told.
  let #(_, outs) =
    support.asked(
      state: held,
      rules:,
      asked: support.remove(friendship_id: support.first_friendship + 99),
    )
  assert_settled(outs:)
  assert support.requests(outs:) == []
  assert support.results(outs:) == [#("", 5)]
}

/// Whether no frame and no line of the outs holds one of the names.
fn assert_names_kept(outs outs: List(Out), names names: List(String)) -> Nil {
  list.each(names, fn(name) {
    assert list.all(support.lines(outs:), fn(line) {
      !string.contains(line, name)
      && !string.contains(line, character_name.fold(name))
    })
      as "no line holds a name of the other account"
    assert list.all(support.results(outs:), fn(result) { result.0 != name })
      as "no frame holds a name of the other account"
  })
}

pub fn a_write_tells_every_character_of_the_other_account_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let friend = support.friend(number: 1)
  let asking = support.invite(number: 1)
  let #(held, _) =
    support.holding(state:, rules:, friends: [friend], invites: [asking])
  let #(accepting, _) =
    support.asked(
      state: held,
      rules:,
      asked: support.answer_invite(invite_id: asking.invite_id, accept: 1),
    )
  let #(removing, _) =
    support.asked(
      state: held,
      rules:,
      asked: support.remove(friendship_id: friend.friendship_id),
    )
  let #(inviting, _) =
    support.asked(
      state: held,
      rules:,
      asked: support.by_email(email:, note: ""),
    )

  list.each([0, 1, 14], fn(count) {
    let names =
      list.map(one_to(count), fn(number) {
        "Other " <> string.repeat("z", number)
      })
    let folded = list.map(names, fn(name) { character_name.fold(name) })
    list.each(
      [
        #("accepted", accepting, store.AccountInviteAccepted(names)),
        #("removed", removing, store.AccountFriendRemoved(names)),
        #(
          "invited",
          inviting,
          store.AccountInviteJudged(
            judged: store.JudgedStored,
            other_names: names,
          ),
        ),
      ],
      fn(row) {
        let #(which, state, answer) = row
        let #(_, outs) = support.answered(state:, rules:, answer:)
        assert support.told_names(outs:) == folded as which
        assert_names_kept(outs:, names:)
        // The player's own list is read in the same step, after the tells.
        case which {
          "invited" -> {
            assert support.requests(outs:) == []
          }
          _ -> assert_reads_last(outs:, rules:)
        }
      },
    )
  })

  // A silent 17, a refusal and a decline tell nobody.
  let names = ["Other Person"]
  list.each(
    [
      store.JudgedIgnored,
      store.JudgedInviteWaits,
      store.JudgedRefusesStrangers,
      store.JudgedCharacterBlocks,
      store.JudgedInvitesFull,
    ],
    fn(judged) {
      let #(_, outs) =
        support.answered(
          state: inviting,
          rules:,
          answer: store.AccountInviteJudged(judged:, other_names: names),
        )
      assert support.results(outs:) != []
      assert support.told_names(outs:) == [] as string.inspect(judged)
      assert_names_kept(outs:, names:)
    },
  )
  let #(declining, _) =
    support.asked(
      state: held,
      rules:,
      asked: support.answer_invite(invite_id: asking.invite_id, accept: 0),
    )
  let #(_, outs) =
    support.answered(
      state: declining,
      rules:,
      answer: store.AccountInviteDeclined,
    )
  assert support.invites_gone(outs:) != []
  assert support.told_names(outs:) == []

  // A write of a login that has moved on changed nothing: one line, and nothing else.
  let #(_, outs) =
    support.answered(
      state: removing,
      rules:,
      answer: store.AccountFriendsNotHeld,
    )
  assert list.length(driver.warnings(outs:)) == 1
  assert support.frames(outs:) == []
  assert support.told_names(outs:) == []
  assert support.requests(outs:) == []
}

pub fn a_tell_makes_the_account_read_its_list_again_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let load = store.LoadAccountFriends(account_id: rules.account_id)
  let friend = support.friend(number: 1)

  // Before the entry's read a tell does nothing: that read shows everything.
  let #(_, outs) = support.told(state:, rules:)
  assert support.requests(outs:) == []

  // The read follows the entry's own mail listing.
  let #(reading, outs) = support.entered(state:, rules:)
  assert support.requests(outs:) == [load]
  let #(held, _) =
    support.answered(
      state: reading,
      rules:,
      answer: store.AccountFriendsListed(friends: [], invites: []),
    )

  // After it, each tell reads again, and a second read of the same list sends nothing.
  let #(again, outs) = support.told(state: held, rules:)
  assert support.requests(outs:) == [load]
  let #(held, outs) =
    support.answered(
      state: again,
      rules:,
      answer: store.AccountFriendsListed(friends: [friend], invites: []),
    )
  assert support.ids(outs:) == [friends_received]
  let #(again, outs) = support.told(state: held, rules:)
  assert support.requests(outs:) == [load]
  let #(_, outs) =
    support.answered(
      state: again,
      rules:,
      answer: store.AccountFriendsListed(friends: [friend], invites: []),
    )
  assert support.frames(outs:) == []

  // A listing of mail that came later is not followed by the read.
  let #(listing, outs) =
    character_rule.step(
      state: held,
      rules:,
      now: world_entry_support.now(),
      message: character_message.Told(tell: chat_tell.MailWaiting),
    )
  assert support.requests(outs:) == []
  let #(_, outs) =
    support.outcome(
      state: listing,
      rules:,
      outcome: character_ask.Answered(
        answer: store.ForMail(
          answer: store.DueMail(
            mails: [],
            gone: [],
            next_in_ms: None,
            destroyed: [],
          ),
        ),
      ),
    )
  assert support.requests(outs:) == []

  // A read with no answer is a warning and play goes on, at entry and later; the next tell
  // asks again.
  let #(unread, _) = support.entered(state:, rules:)
  let #(later, _) = support.told(state: held, rules:)
  list.each([#("at entry", unread), #("later", later)], fn(row) {
    let #(which, waiting) = row
    let #(after, outs) =
      support.outcome(
        state: waiting,
        rules:,
        outcome: character_ask.NoAnswerInTime,
      )
    assert list.length(driver.warnings(outs:)) == 1 as which
    assert list.length(support.lines(outs:)) == 1 as which
    assert support.frames(outs:) == [] as which
    let #(_, outs) = support.told(state: after, rules:)
    assert support.requests(outs:) == [load] as which
  })
}

pub fn account_friends_are_offline_with_their_last_play_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(state, rules) = support.a_player()
  let now = support.now_ms()
  let day = 86_400_000
  let friends =
    list.map(
      [
        #(1, Some(now - 2 * day)),
        #(2, Some(now)),
        #(3, Some(now + day)),
        #(4, None),
      ],
      fn(row) {
        let #(number, last_played_unix_ms) = row
        store.AccountFriend(..support.friend(number:), last_played_unix_ms:)
      },
    )
  let #(_, outs) = support.holding(state:, rules:, friends:, invites: [])
  let sent = support.friends_in(outs:)
  let just_now =
    float32.to_bits(value: last_online.offline_days(
      last_saved_ms: now,
      now_ms: now,
    ))
  assert list.map(sent, fn(each) { each.days_since_online })
    == [float32.to_bits(value: -2.0), just_now, just_now, just_now]
  list.each(sent, fn(each) {
    let assert Ok(bits) = float32.bits(number: each.days_since_online)
    let assert Ok(days) = float32.value(bits:)
    assert days <. 0.0 as "an age of 0 would show the friend online"
    assert each.presence == friendship_presence.Invisible
    assert each.characters == []
  })
}
