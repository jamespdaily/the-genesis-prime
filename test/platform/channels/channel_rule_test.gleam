//// The custom chat channel rule (genesis_prime/platform/channels/channel_rule): what a client's join
//// (0x1ba), leave (0x1be), list (0x1d2) or change of a member or a password (0x1bd, 0x1cd, 0x1ce,
//// 0x1cf, 0x1d0) for a channel of type 18 is asked of the store, and what each answer of the store
//// is told (0x1bc, 0x1bb, 0x1bf, 0x1b5, 0x1b7, 0x1c0, 0x1d3). The rule is pure: the answer comes
//// in, and the tells come out.
////
//// Expected values come from the client where it states them: a name is 1 to 20 letters or
//// digits with no space (text rule 10, `CheckTextRule 0x1403e1170`, the rule filled at
//// `0x1403e0b60` with flags 0x30, least 1, bound 0x15), a password 0 to 20 (rule 13), the flag
//// word of a member is owner 1, moderator 2, muted 4 (`opcode.0x1b7`, `opcode.0x1c0`), the
//// action of a passed ownership is 1 (`lua.ChatSystemLib.ChatChannelAction`), and the result of
//// a refused join is 2, 12, 13, 18 or 23 (`opcode.0x1bb`). A change names a member by a full
//// name, which text rule 0 allows (5 to 30 characters, letters and one space), and a refused
//// change is 1, 3, 14, 18 or 20 (`lua.ChatSystemLib.ChatChannelResult`). Who may change what is
//// bezgelor's lead. Where the client states nothing a row says so in its name or its comment,
//// and `channel_rule.gaps` lists it.

import genesis_prime/platform/channels/channel_rule.{
  type Pending, type Settled, Action, Ask, Asker, ChangeRefused, Changed,
  ChannelGroup, Flag, Join, JoinFailed, Joined, Kick, Leave, Left, ListMembers,
  Listed, Members, PassOwner, Refuse, SetModerator, SetMute, SetPassword,
  Settled, Tell, ToAsker, ToCharacter, Unhandled,
}
import genesis_prime/platform/store/store.{
  type ChatMember, type ChatRefusal, AlreadyChatMember, ChatChannelDoesNotExist,
  ChatConstraintRefused, ChatJoined, ChatLeft, ChatMember, ChatMembers,
  ChatMembership, ChatNoPermission, ChatRefused, InvalidChatTarget,
  JoinChatChannel, LeaveChatChannel, ListChatMembers, NotChatMember,
  TooManyChatChannels, WrongChatPassword,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import qcheck
import tools/coverage/gaps
import tools/owned_test
import unitest

fn ann() -> channel_rule.Asker {
  Asker(character_id: store.character_id(1), name: "Ann")
}

fn bob_id() -> store.CharacterId {
  store.character_id(2)
}

/// What the rule asks of the store for a request, and what it keeps for the answer.
fn asked(
  request request: channel_rule.Request,
) -> #(store.ChatRequest, Pending) {
  let assert Ask(request: asked, pending:) =
    channel_rule.request(asker: ann(), request:, epoch: 3)
    as "the rule asks the store"
  #(asked, pending)
}

fn join(name name: String, password password: String) -> channel_rule.Request {
  Join(channel_type: 18, name:, password:, number: 0)
}

/// What the rule plans for a join of a custom channel with an empty password.
fn planned(name name: String) -> channel_rule.Planned {
  channel_rule.request(
    asker: ann(),
    request: join(name:, password: ""),
    epoch: 3,
  )
}

fn is_ask(planned planned: channel_rule.Planned) -> Bool {
  case planned {
    Ask(..) -> True
    Refuse(..) | Unhandled(..) -> False
  }
}

/// What the rule tells for an answer to a join of the name as typed.
fn settled_join(
  typed typed: String,
  answer answer: store.ChatAnswer,
) -> Settled {
  let #(_, pending) = asked(request: join(name: typed, password: ""))
  channel_rule.settle(answer:, pending:)
}

fn settled_leave(answer answer: store.ChatAnswer) -> Settled {
  let #(_, pending) = asked(request: Leave(channel_type: 18, channel_id: 77))
  channel_rule.settle(answer:, pending:)
}

fn settled_list(answer answer: store.ChatAnswer) -> Settled {
  let #(_, pending) =
    asked(request: ListMembers(channel_type: 18, channel_id: 77))
  channel_rule.settle(answer:, pending:)
}

/// What the rule tells for an answer to a change.
fn settled_change(
  request request: channel_rule.Request,
  answer answer: store.ChatAnswer,
) -> Settled {
  let #(_, pending) = asked(request:)
  channel_rule.settle(answer:, pending:)
}

/// The four requests that name a member, each for the name.
fn naming(name name: String) -> List(channel_rule.Request) {
  [
    Kick(channel_type: 18, channel_id: 77, name:),
    PassOwner(channel_type: 18, channel_id: 77, name:),
    SetModerator(channel_type: 18, channel_id: 77, name:, on: True),
    SetMute(channel_type: 18, channel_id: 77, name:, on: True),
  ]
}

fn member(
  id id: Int,
  name name: String,
  owner owner: Bool,
  moderator moderator: Bool,
  muted muted: Bool,
) -> ChatMember {
  ChatMember(
    character_id: store.character_id(id),
    name:,
    is_owner: owner,
    is_moderator: moderator,
    is_muted: muted,
  )
}

fn letters(count count: Int) -> String {
  string.repeat("a", times: count)
}

// A. Join and create (before the store)

pub fn a_custom_join_asks_the_store_with_the_name_and_password_test() -> Nil {
  use <- owned_test.run(5000)
  let #(with_password, _) =
    asked(request: Join(
      channel_type: 18,
      name: "Guild",
      password: "pw",
      number: 5,
    ))
  assert with_password
    == JoinChatChannel(
      epoch: 3,
      character_id: store.character_id(1),
      name: "Guild",
      password: Some("pw"),
      number: 5,
    )
    as "a password and the wanted number are carried as they came, under the epoch"
  let #(open, _) = asked(request: join(name: "Guild", password: ""))
  assert open
    == JoinChatChannel(
      epoch: 3,
      character_id: store.character_id(1),
      name: "Guild",
      password: None,
      number: 0,
    )
    as "an empty password is none: the client's default password texts are empty"
}

pub fn a_name_of_one_to_twenty_letters_or_digits_is_asked_and_any_other_is_bad_name_test() -> Nil {
  use <- owned_test.run(5000)
  // The name, whether it is asked, and why. The letters are the client's: A to Z, a to z and the
  // 53 Latin-1 and Latin Extended letters of its list; the digits 0 to 9.
  let rows = [
    #("a", True, "one letter"),
    #("7", True, "one digit"),
    #("a1b2c3d4e5f6g7h8i9j0", True, "twenty letters and digits"),
    #("Élan", True, "a letter of the client's list"),
    #("Œuvre", True, "a Latin Extended letter of the client's list"),
    #("", False, "no character"),
    #(letters(count: 21), False, "twenty-one letters"),
    #("two words", False, "a space"),
    #(" Guild", False, "a space first"),
    #("my_guild", False, "an underscore: rule 10 does not allow it"),
    #("Guild!", False, "a mark"),
    #("a\nb", False, "a line break: rule 10 does not allow it"),
    #("Ãngel", False, "a Latin-1 letter that is not on the client's list"),
    #("Ωmega", False, "a Greek letter"),
    #("٣٣", False, "digits outside ASCII"),
    #("e\u{0301}", False, "a letter and a combining mark"),
    #("a😀", False, "an astral character"),
  ]
  list.each(rows, fn(row) {
    let #(name, expected, reason) = row
    let planned = planned(name:)
    assert is_ask(planned:) == expected as reason
    case expected {
      True -> Nil
      False -> {
        assert planned
          == Refuse(tells: [Tell(ToAsker, JoinFailed(name:, result: 13))])
          as reason
        Nil
      }
    }
  })
}

pub fn a_password_of_at_most_twenty_characters_is_asked_and_a_longer_one_is_invalid_password_text_test() -> Nil {
  use <- owned_test.run(5000)
  let planned = fn(password) {
    channel_rule.request(
      asker: ann(),
      request: join(name: "Guild", password:),
      epoch: 3,
    )
  }
  assert is_ask(planned: planned("")) as "no password"
  assert is_ask(planned: planned(letters(count: 20))) as "twenty characters"
  assert planned(letters(count: 21))
    == Refuse(tells: [Tell(ToAsker, JoinFailed(name: "Guild", result: 18))])
    as "twenty-one characters: no ask, invalid password text, whether or not the channel exists"
  // Text rule 13 counts UTF-16 units and refuses the units `CheckTextRule` refuses
  // (`0x1403e1170`, `0x1403e0ae0`): spaces are allowed, a line break and a tab are not.
  let invalid =
    Refuse(tells: [Tell(ToAsker, JoinFailed(name: "Guild", result: 18))])
  assert is_ask(planned: planned(string.repeat("😀", times: 10)))
    as "ten astral characters are twenty units"
  assert planned(string.repeat("😀", times: 11)) == invalid
    as "eleven astral characters are twenty-two units"
  assert planned("a\nb") == invalid as "a line break"
  assert planned("a\tb") == invalid as "a tab"
  assert is_ask(planned: planned("   ")) as "spaces only: spaces are allowed"

  // The same rule for a new password (0x1d0): what is asked, and what is refused with 18.
  let set = fn(password) {
    channel_rule.request(
      asker: ann(),
      request: SetPassword(channel_type: 18, channel_id: 77, password:),
      epoch: 3,
    )
  }
  let refused = Refuse(tells: [Tell(ToAsker, ChangeRefused(77, 18))])
  assert is_ask(planned: set("")) as "0 units: the password is removed"
  assert is_ask(planned: set(letters(count: 20))) as "20 units"
  assert set(letters(count: 21)) == refused as "21 units"
  assert set("a\nb") == refused as "a line break"
}

pub fn what_the_rule_asks_the_table_always_accepts_test() -> Nil {
  use <- owned_test.run(60_000)
  // The table's checks (`character_chat_channel_name_fits`, `_password_fits`) count code points
  // and allow 1 to 32 and 0 to 32 (migration 0092), wider than the rule's 20: a text of letters
  // and digits, spaces, underscores, astral characters and combining marks, up to 40 code points.
  let piece =
    qcheck.from_generators(qcheck.constant("a"), [
      qcheck.constant("Z"),
      qcheck.constant("7"),
      qcheck.constant("É"),
      qcheck.constant(" "),
      qcheck.constant("_"),
      qcheck.constant("😀"),
      qcheck.constant("\u{0301}"),
    ])
  let text =
    qcheck.map(
      qcheck.generic_list(piece, qcheck.bounded_int(from: 0, to: 40)),
      string.concat,
    )
  // The check below holds for a join the rule asks about; a rule that asks nothing passes it, so
  // a plain valid join is first required to be asked.
  assert is_ask(planned(name: "Ann"))
    as "a plain join of a custom channel is asked"
  use #(name, password) <- qcheck.given(qcheck.tuple2(text, text))
  case
    channel_rule.request(
      asker: ann(),
      request: join(name:, password:),
      epoch: 3,
    )
  {
    Ask(
      request: JoinChatChannel(name: asked_name, password: asked_password, ..),
      ..,
    ) -> {
      let name_points = list.length(string.to_utf_codepoints(asked_name))
      assert name_points >= 1 && name_points <= 32
        as "the name has 1 to 32 code points"
      let password_points =
        list.length(
          string.to_utf_codepoints(option.unwrap(asked_password, or: "")),
        )
      assert password_points <= 32 as "the password has 0 to 32 code points"
    }
    _ -> Nil
  }
}

pub fn a_request_for_a_type_other_than_custom_is_unhandled_and_asks_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  // The `/join Trade` case sends type 11; the client may send a leave for any row with flag 0x80.
  list.each([11, 9, 0, 1000], fn(channel_type) {
    let requests = [
      Join(channel_type:, name: "Guild", password: "", number: 0),
      Leave(channel_type:, channel_id: 77),
      ListMembers(channel_type:, channel_id: 77),
      Kick(channel_type:, channel_id: 77, name: "Bob Kee"),
      PassOwner(channel_type:, channel_id: 77, name: "Bob Kee"),
      SetModerator(channel_type:, channel_id: 77, name: "Bob Kee", on: True),
      SetMute(channel_type:, channel_id: 77, name: "Bob Kee", on: True),
      SetPassword(channel_type:, channel_id: 77, password: "pw"),
    ]
    list.each(requests, fn(request) {
      assert channel_rule.request(asker: ann(), request:, epoch: 3)
        == Unhandled(channel_type:)
        as { "type " <> int.to_string(channel_type) <> " is unhandled" }
    })
  })
}

// B. Join and create (after the store)

pub fn the_maker_of_a_channel_is_told_joined_as_owner_test() -> Nil {
  use <- owned_test.run(5000)
  let made =
    ChatJoined(ChatMembership(
      character_id: store.character_id(1),
      channel_id: 77,
      name: "Guild",
      is_owner: True,
      is_moderator: False,
      is_muted: False,
      number: 4,
    ))
  assert settled_join(typed: "Guild", answer: made)
    == Settled(tells: [Tell(ToAsker, Joined(77, "Guild", 1, 4))], error: None)
    as "one tell to the asker, flag word 1, and nothing to the group"
}

pub fn a_joiner_of_an_existing_channel_is_told_the_stored_spelling_and_flag_word_zero_test() -> Nil {
  use <- owned_test.run(5000)
  let joined =
    ChatJoined(ChatMembership(
      character_id: store.character_id(1),
      channel_id: 77,
      name: "Guild",
      is_owner: False,
      is_moderator: False,
      is_muted: False,
      number: 4,
    ))
  assert settled_join(typed: "gUILD", answer: joined)
    == Settled(tells: [Tell(ToAsker, Joined(77, "Guild", 0, 4))], error: None)
    as "the stored spelling, not the typed one, and flag word 0"
}

pub fn the_flag_word_is_the_three_flags_as_the_client_reads_them_test() -> Nil {
  use <- owned_test.run(5000)
  // (owner, moderator, muted) and the word. Muted is 4 by a marked guess: the client stops a send
  // for 4 and for 8 alike, so the word never has bit 8.
  let rows = [
    #(#(True, False, False), 1),
    #(#(False, True, False), 2),
    #(#(False, False, True), 4),
    #(#(False, True, True), 6),
    #(#(True, False, True), 5),
    #(#(False, False, False), 0),
  ]
  list.each(rows, fn(row) {
    let #(#(owner, moderator, muted), word) = row
    assert channel_rule.flag_word(owner:, moderator:, muted:) == word
      as {
        "owner "
        <> string.inspect(owner)
        <> ", moderator "
        <> string.inspect(moderator)
        <> ", muted "
        <> string.inspect(muted)
      }
  })
}

pub fn a_join_the_store_refuses_is_told_the_clients_number_with_the_typed_name_test() -> Nil {
  use <- owned_test.run(5000)
  // The refusal may have no channel row, so the tell has no channel id and the name as typed.
  let rows = [
    #(WrongChatPassword, 2),
    #(AlreadyChatMember, 12),
    #(TooManyChatChannels, 23),
  ]
  list.each(rows, fn(row) {
    let #(refusal, result) = row
    assert settled_join(typed: "gUILD", answer: ChatRefused(refusal))
      == Settled(
        tells: [Tell(ToAsker, JoinFailed(name: "gUILD", result:))],
        error: None,
      )
      as { "result " <> int.to_string(result) }
  })
}

pub fn a_constraint_the_table_refuses_is_told_as_bad_name_or_invalid_password_text_test() -> Nil {
  use <- owned_test.run(5000)
  let settled = fn(constraint) {
    settled_join(typed: "Guild", answer: ChatConstraintRefused(constraint))
  }
  assert settled("character_chat_channel_name_fits")
    == Settled(
      tells: [Tell(ToAsker, JoinFailed(name: "Guild", result: 13))],
      error: None,
    )
    as "a name the table refuses is a bad name"
  assert settled("character_chat_channel_password_fits")
    == Settled(
      tells: [Tell(ToAsker, JoinFailed(name: "Guild", result: 18))],
      error: None,
    )
    as "a password the table refuses is an invalid password text"
  let gone = settled("character_chat_member_character_exists")
  assert gone.tells == [] as "a character that is gone is told nothing"
  let assert Some(error) = gone.error as "and the shell logs an error"
  assert string.contains(error, "character_chat_member_character_exists")
    as { "that names the constraint: " <> error }
}

pub fn a_refusal_the_store_cannot_give_for_a_request_is_logged_and_not_told_test() -> Nil {
  use <- owned_test.run(5000)
  let every = [
    ChatChannelDoesNotExist,
    WrongChatPassword,
    ChatNoPermission,
    AlreadyChatMember,
    NotChatMember,
    InvalidChatTarget,
    TooManyChatChannels,
  ]
  // The refusals the statements of the request never answer: a join gives 23, 12 and 2 only
  // (`join_or_create_chat_channel.sql`), a leave 14 and 1 only (`leave_chat_channel.sql`), a list
  // none.
  let join_cannot = [
    ChatChannelDoesNotExist,
    ChatNoPermission,
    NotChatMember,
    InvalidChatTarget,
  ]
  let leave_cannot = [
    WrongChatPassword,
    ChatNoPermission,
    AlreadyChatMember,
    InvalidChatTarget,
    TooManyChatChannels,
  ]
  let logged_not_told = fn(
    settled: Settled,
    request: String,
    refusal: ChatRefusal,
  ) {
    assert settled.tells == []
      as {
        request
        <> " answered "
        <> string.inspect(refusal)
        <> ": nothing is told"
      }
    let assert Some(error) = settled.error
      as {
        request
        <> " answered "
        <> string.inspect(refusal)
        <> ": an error is logged"
      }
    assert string.contains(error, "ChatRefused")
      as { "the logged error names the answer: " <> error }
  }
  list.each(join_cannot, fn(refusal) {
    logged_not_told(
      settled_join(typed: "Guild", answer: ChatRefused(refusal)),
      "a join",
      refusal,
    )
  })
  list.each(leave_cannot, fn(refusal) {
    logged_not_told(
      settled_leave(answer: ChatRefused(refusal)),
      "a leave",
      refusal,
    )
  })
  list.each(every, fn(refusal) {
    logged_not_told(
      settled_list(answer: ChatRefused(refusal)),
      "a list",
      refusal,
    )
  })
}

// C. Leave and owner leave (after the store)

pub fn a_member_who_leaves_is_told_left_and_nobody_else_is_told_test() -> Nil {
  use <- owned_test.run(5000)
  let #(asked, _) = asked(request: Leave(channel_type: 18, channel_id: 77))
  assert asked
    == LeaveChatChannel(
      epoch: 3,
      character_id: store.character_id(1),
      channel_id: 77,
    )
    as "a leave asks the store"
  assert settled_leave(answer: ChatLeft(new_owner: None))
    == Settled(
      tells: [Tell(ToAsker, Left(channel_id: 77, reason: 0))],
      error: None,
    )
    as "the leaver alone is told, with reason 0 (neither kicked nor banned)"
}

pub fn an_owner_who_leaves_tells_the_group_pass_owner_and_the_new_owner_its_flags_test() -> Nil {
  use <- owned_test.run(5000)
  let bob =
    member(id: 2, name: "Bob", owner: True, moderator: False, muted: False)
  assert settled_leave(answer: ChatLeft(new_owner: Some(bob)))
    == Settled(
      tells: [
        Tell(ToAsker, Left(channel_id: 77, reason: 0)),
        Tell(
          ChannelGroup(channel_type: 18, channel_id: 77),
          Action(channel_id: 77, actor: "Ann", acted_on: "Bob", action: 1),
        ),
        Tell(ToCharacter(bob_id()), Flag(channel_id: 77, flags: 1)),
      ],
      error: None,
    )
    as "the leaver, then the group (action 1, PassOwner), then the new owner's flag word"
}

pub fn the_new_owners_flag_word_drops_moderator_and_keeps_muted_test() -> Nil {
  use <- owned_test.run(5000)
  // The new owner arrives as the store's row after its trigger ran (`is_owner = true,
  // is_moderator = false`, muted as it was), so the word is the row's three flags. A row with
  // both owner and moderator is one the table's check forbids, so none is listed.
  let rows = [
    #(
      member(id: 2, name: "Bob", owner: True, moderator: False, muted: False),
      1,
    ),
    #(member(id: 2, name: "Bob", owner: True, moderator: False, muted: True), 5),
  ]
  list.each(rows, fn(row) {
    let #(new_owner, word) = row
    let settled = settled_leave(answer: ChatLeft(new_owner: Some(new_owner)))
    assert list.last(settled.tells)
      == Ok(Tell(ToCharacter(bob_id()), Flag(channel_id: 77, flags: word)))
      as { "the new owner's word is " <> int.to_string(word) }
  })
}

pub fn an_owner_who_leaves_an_emptied_channel_tells_only_the_leaver_test() -> Nil {
  use <- owned_test.run(5000)
  assert settled_leave(answer: ChatLeft(new_owner: None)).tells
    == [Tell(ToAsker, Left(channel_id: 77, reason: 0))]
    as "the channel was deleted, so no one remains to tell"
}

pub fn a_leave_the_store_refuses_tells_the_asker_it_left_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([ChatChannelDoesNotExist, NotChatMember], fn(refusal) {
    assert settled_leave(answer: ChatRefused(refusal))
      == Settled(
        tells: [Tell(ToAsker, Left(channel_id: 77, reason: 0))],
        error: None,
      )
      as { "a leave answered " <> string.inspect(refusal) }
  })
}

// G. The changes of a channel and of its members

pub fn a_change_is_asked_with_the_epoch_and_the_typed_name_test() -> Nil {
  use <- owned_test.run(5000)
  let ann_id = store.character_id(1)
  let name = "bOB kEE"
  let #(kick, pass, moderator, mute) = #(
    Kick(channel_type: 18, channel_id: 77, name:),
    PassOwner(channel_type: 18, channel_id: 77, name:),
    fn(on) { SetModerator(channel_type: 18, channel_id: 77, name:, on:) },
    fn(on) { SetMute(channel_type: 18, channel_id: 77, name:, on:) },
  )
  let password = fn(password) {
    SetPassword(channel_type: 18, channel_id: 77, password:)
  }
  [
    #("kick", kick, store.KickChatMember(3, ann_id, 77, name)),
    #("pass", pass, store.PassChatOwner(3, ann_id, 77, name)),
    #(
      "moderator on",
      moderator(True),
      store.SetChatModerator(3, ann_id, 77, name, True),
    ),
    #(
      "moderator off",
      moderator(False),
      store.SetChatModerator(3, ann_id, 77, name, False),
    ),
    #("mute", mute(True), store.SetChatMute(3, ann_id, 77, name, True)),
    #("unmute", mute(False), store.SetChatMute(3, ann_id, 77, name, False)),
    #(
      "password",
      password("pw"),
      store.SetChatPassword(3, ann_id, 77, Some("pw")),
    ),
    #("no password", password(""), store.SetChatPassword(3, ann_id, 77, None)),
  ]
  |> list.each(fn(row) {
    let #(case_name, request, expected) = row
    assert #(case_name, asked(request:).0) == #(case_name, expected)
  })
  // AddPassword is 8 and RemovePassword 9 (`lua.ChatSystemLib.ChatChannelAction`).
  [#("pw", 8), #("", 9)]
  |> list.each(fn(row) {
    let #(text, action) = row
    let assert [Tell(ChannelGroup(..), Action(action: told, ..)), ..] =
      settled_change(request: password(text), answer: store.ChatDone).tells
      as "the channel is told"
    assert told == action as { "a password of '" <> text <> "'" }
  })
}

pub fn a_name_the_client_would_not_send_is_refused_and_asks_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let refused = Refuse(tells: [Tell(ToAsker, ChangeRefused(77, 20))])
  // The name, whether it is asked, and why: text rule 0 (`CheckTextRule 0x1403e1170`).
  [
    #("Ab Cd", True, "5 characters"),
    #("Abcdefghijklmn Opqrstuvwxyzabc", True, "30 characters"),
    #("", False, "no character: what /chmutechannel sends"),
    #("A Cd", False, "4 characters"),
    #("Abcdefghijklmn Opqrstuvwxyzabcd", False, "31 characters"),
    #("Annabel", False, "no space"),
    #("Ann  Bee", False, "two spaces"),
    #("Ann B3e", False, "a digit"),
    #("Ann\u{0007}Bee", False, "a control character"),
  ]
  |> list.each(fn(row) {
    let #(name, expected, reason) = row
    list.each(naming(name:), fn(request) {
      let planned =
        channel_rule.request(asker: ann(), request:, epoch: 3)
      case expected {
        True -> {
          assert is_ask(planned:) as reason
          Nil
        }
        False -> {
          assert planned == refused as reason
          Nil
        }
      }
    })
  })
}

pub fn each_change_tells_the_members_and_the_changed_player_in_order_test() -> Nil {
  use <- owned_test.run(5000)
  // Ann (character 1) asks, and types each name in another case than the stored one.
  let ann_id = store.character_id(1)
  let cy_id = store.character_id(3)
  let bob = fn(owner, moderator, muted) {
    member(id: 2, name: "Bob Kee", owner:, moderator:, muted:)
  }
  let cy =
    member(id: 3, name: "Cy Dee", owner: True, moderator: False, muted: False)
  let typed = "bOB kEE"
  let kick = Kick(channel_type: 18, channel_id: 77, name: typed)
  let pass = PassOwner(channel_type: 18, channel_id: 77, name: typed)
  let moderator = fn(on) {
    SetModerator(channel_type: 18, channel_id: 77, name: typed, on:)
  }
  let mute = fn(on) {
    SetMute(channel_type: 18, channel_id: 77, name: typed, on:)
  }
  let password = fn(password) {
    SetPassword(channel_type: 18, channel_id: 77, password:)
  }
  let line = fn(actor, acted_on, action) {
    Tell(
      ChannelGroup(channel_type: 18, channel_id: 77),
      Action(channel_id: 77, actor:, acted_on:, action:),
    )
  }
  let flags = fn(character, flags) {
    Tell(ToCharacter(character), Flag(channel_id: 77, flags:))
  }
  let kicked = Tell(ToCharacter(bob_id()), Left(channel_id: 77, reason: 1))
  let done = Tell(ToAsker, Changed)
  [
    #(
      "kick",
      kick,
      store.ChatKicked(target: bob(False, False, False), new_owner: None),
      [line("Ann", "Bob Kee", 6), kicked, done],
    ),
    #(
      "kick of the owner",
      kick,
      store.ChatKicked(target: bob(True, False, False), new_owner: Some(cy)),
      [
        line("Ann", "Bob Kee", 6),
        line("Bob Kee", "Cy Dee", 1),
        kicked,
        flags(cy_id, 1),
        done,
      ],
    ),
    #(
      "pass",
      pass,
      store.ChatPassed(target: bob(True, False, False), asker_muted: False),
      [line("Ann", "Bob Kee", 1), flags(bob_id(), 1), flags(ann_id, 0), done],
    ),
    #(
      "pass by a muted owner",
      pass,
      store.ChatPassed(target: bob(True, False, True), asker_muted: True),
      [line("Ann", "Bob Kee", 1), flags(bob_id(), 5), flags(ann_id, 4), done],
    ),
    #(
      "moderator on",
      moderator(True),
      store.ChatMemberChanged(target: bob(False, True, False)),
      [line("Ann", "Bob Kee", 2), flags(bob_id(), 2), done],
    ),
    #(
      "moderator off",
      moderator(False),
      store.ChatMemberChanged(target: bob(False, False, False)),
      [line("Ann", "Bob Kee", 3), flags(bob_id(), 0), done],
    ),
    #(
      "mute",
      mute(True),
      store.ChatMemberChanged(target: bob(False, False, True)),
      [line("Ann", "Bob Kee", 4), flags(bob_id(), 4), done],
    ),
    #(
      "unmute",
      mute(False),
      store.ChatMemberChanged(target: bob(False, False, False)),
      [line("Ann", "Bob Kee", 5), flags(bob_id(), 0), done],
    ),
    #("password added", password("pw"), store.ChatDone, [
      line("Ann", "", 8),
      done,
    ]),
    #("password removed", password(""), store.ChatDone, [
      line("Ann", "", 9),
      done,
    ]),
  ]
  |> list.each(fn(row) {
    let #(case_name, request, answer, tells) = row
    assert #(case_name, settled_change(request:, answer:))
      == #(case_name, Settled(tells:, error: None))
  })
}

pub fn each_refused_change_tells_only_the_asker_test() -> Nil {
  use <- owned_test.run(5000)
  let password = SetPassword(channel_type: 18, channel_id: 77, password: "pw")
  let only = fn(result) {
    Settled(tells: [Tell(ToAsker, ChangeRefused(77, result))], error: None)
  }
  let refusals = [
    #(ChatChannelDoesNotExist, 1),
    #(ChatNoPermission, 3),
    #(NotChatMember, 14),
  ]
  list.each(refusals, fn(row) {
    let #(refusal, result) = row
    list.each([password, ..naming(name: "Bob Kee")], fn(request) {
      assert settled_change(request:, answer: ChatRefused(refusal))
        == only(result)
        as { "result " <> int.to_string(result) }
    })
  })
  list.each(naming(name: "Bob Kee"), fn(request) {
    assert settled_change(request:, answer: ChatRefused(InvalidChatTarget))
      == only(20)
      as "the asker names itself"
  })
  assert settled_change(
      request: password,
      answer: ChatConstraintRefused("character_chat_channel_password_fits"),
    )
    == only(18)
    as "a password the table refuses"
}

// D. List

pub fn a_list_request_asks_the_store_for_the_members_test() -> Nil {
  use <- owned_test.run(5000)
  let #(asked, _) =
    asked(request: ListMembers(channel_type: 18, channel_id: 77))
  assert asked == ListChatMembers(channel_id: 77, asker: store.character_id(1))
}

pub fn the_member_list_carries_names_flag_words_and_a_zero_trailing_bit_test() -> Nil {
  use <- owned_test.run(5000)
  let members = [
    member(id: 1, name: "Ann", owner: True, moderator: False, muted: False),
    member(id: 2, name: "Bob", owner: False, moderator: True, muted: False),
    member(id: 3, name: "Cy", owner: False, moderator: False, muted: True),
    member(id: 4, name: "Di", owner: False, moderator: True, muted: True),
  ]
  let assert [
    Tell(ToAsker, Members(channel_id:, members: listed, trailing_bit:)),
  ] = settled_list(answer: ChatMembers(members)).tells
    as "one tell to the asker"
  assert channel_id == 77
  assert list.length(listed) == 4 as "the count"
  assert list.sort(listed, fn(a, b) { string.compare(a.name, b.name) })
    == [Listed("Ann", 1), Listed("Bob", 2), Listed("Cy", 4), Listed("Di", 6)]
    as "each name with its flag word"
  assert trailing_bit == 0 as "the trailing bit is the client's safe value"
}

pub fn the_message_order_is_the_reverse_of_the_join_order_test() -> Nil {
  use <- owned_test.run(5000)
  // The store lists in join order; the client adds each at the front, so the message goes last
  // joined first and the client shows the first joined first.
  let members = [
    member(id: 1, name: "Ann", owner: True, moderator: False, muted: False),
    member(id: 2, name: "Bob", owner: False, moderator: False, muted: False),
    member(id: 3, name: "Cy", owner: False, moderator: False, muted: False),
  ]
  let assert [Tell(ToAsker, Members(members: listed, ..))] =
    settled_list(answer: ChatMembers(members)).tells
    as "one tell to the asker"
  assert list.map(listed, fn(entry) { entry.name }) == ["Cy", "Bob", "Ann"]
}

pub fn a_list_for_a_non_member_or_a_missing_channel_is_refused_as_left_test() -> Nil {
  use <- owned_test.run(5000)
  let not_the_asker = [
    member(id: 2, name: "Bob", owner: True, moderator: False, muted: False),
  ]
  let left =
    Settled(
      tells: [Tell(ToAsker, Left(channel_id: 77, reason: 0))],
      error: None,
    )
  assert settled_list(answer: ChatMembers(not_the_asker)) == left
    as "an asker who is not a member is told it left, and no names"
  assert settled_list(answer: ChatMembers([])) == left
    as "a channel with no members is the same"
}

// E. The store's leave answer is tested in `chat_store_test`.

// F. Coverage

pub fn the_channel_rules_gaps_are_in_the_coverage_gap_list_test() -> Nil {
  use <- owned_test.run(5000)
  use <- unitest.tags(["registry", "coverage", "gaps"])
  let texts = list.map(channel_rule.gaps(), fn(entry) { entry.missing })
  // A phrase each gap's sentence holds.
  let phrases = [
    "Strict word",
    "other than 18",
    "refused leave or list",
    "reverse",
    "name as typed",
    "muted",
  ]
  list.each(phrases, fn(phrase) {
    assert list.count(texts, string.contains(_, phrase)) == 1
      as { "one gap names " <> phrase }
  })
  assert gaps.breaches(entries: channel_rule.gaps()) == []
    as "each gap is whole and holds no change-log word"
  list.each(channel_rule.gaps(), fn(entry) {
    assert list.contains(gaps.registry(), entry)
      as { "the coverage list holds: " <> entry.missing }
  })
}
