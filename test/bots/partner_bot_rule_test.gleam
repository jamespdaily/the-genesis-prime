//// The partner bot's rule (`bots/partner_bot/rule`): what it sends and prints for what it hears.
//// Each case is one rule call after the bot was told what it holds. The commands and their lines
//// are the tool's own design; the invites and results are the schema's messages (group_invited,
//// guild_invite, trade_invited, friendship_invites_received, group_invite_result, trade_result,
//// mail_result, mail_item_result, chat_result), and the trade's result numbers are the server's
//// (`platform/trades/trades_rule.code`).

import bots/partner_bot/rule.{
  type Effect, type Heard, type State, AcceptFriend, AcceptGuild, AcceptParty,
  AcceptTrade, AtCharacterSelect, Camp, CampStarted, CancelTrade,
  ChannelJoinRefused, ChannelJoined, ChannelLeft, ConfirmTrade, CreditsChanged,
  Do, FinishCamp, FriendInvited, GuildHeld, GuildInvited, InviteToParty,
  InviteToTrade, ItemHeld, JoinChannel, LeaveChannel, LeaveParty, LineAccepted,
  LineRefused, MailAnswered, MailGone, MailItemAnswered, MailboxShown,
  MailsListed, OfferCredits, OfferItem, PartyInviteAnswered, PartyInvited,
  PartyJoined, PartyLeft, PayMail, Print, ReturnMail, SendMail, Speak, Stop,
  SystemLine, TakeMail, Tick, TradeInvited, TradeItemShown, TradeMoneyShown,
  TradeResulted, UnitShown, Whispered,
}
import genesis_prime/data/message/chat_channel_result
import genesis_prime/data/message/friendship_invite.{
  type FriendshipInvite, FriendshipInvite,
}
import genesis_prime/data/message/group_invite_result.{GroupInviteResult}
import genesis_prime/data/message/group_invited.{GroupInvited}
import genesis_prime/data/message/group_result.{type GroupResult}
import genesis_prime/data/message/guild_invite.{GuildInvite}
import genesis_prime/data/message/mail_attachment.{MailAttachment}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_item_result.{MailItemResult}
import genesis_prime/data/message/mail_result.{MailResult}
import gleam/list
import gleam/option.{None, Some}
import support/mail_support
import tools/group_details
import tools/owned_test

/// The named character's id, as its whispers carry it.
const zed = 42

const own_unit = 10

const zed_unit = 20

const stack = 100

fn run(state: State, heard: Heard) -> State {
  rule.heard(state, heard, now_ms: 0).0
}

fn after(state: State, heard: List(Heard)) -> State {
  list.fold(heard, state, run)
}

fn fresh() -> State {
  rule.new(own: "Pal Qu", near: "Zed Qu", place: #(0.0, 0.0, 0.0))
  |> after([UnitShown(own_unit, "Pal Qu"), UnitShown(zed_unit, "Zed Qu")])
}

fn mail(id: Int, sender: Int, gift: Int, cod: Int, attached: Int) -> MailEntry {
  MailEntry(
    ..mail_support.entry(
      mail_id: id,
      sender:,
      subject: "s",
      body: "b",
      read: False,
    ),
    gift_amount: gift,
    cash_on_delivery_amount: cod,
    attachments: list.repeat(
      MailAttachment(
        item_id: 14_974,
        stack_count: 1,
        field_3: 0,
        random_stat_word: 0,
        rune_slots: 0,
        rune_value: 0,
        category_id: 0,
        multipliers: <<>>,
        list_b: <<>>,
      ),
      attached,
    ),
  )
}

/// The bot in a party, a guild and a channel, with a stack in its bag, a mailbox beside it and
/// one far off, a mail with a cash on delivery and one with credits and an item from Zed, and a
/// newer one from someone else.
fn holding() -> State {
  after(fresh(), [
    PartyJoined(7),
    GuildHeld(8),
    ChannelJoined(9, "Alpha"),
    ItemHeld(item_guid: stack, item_id: 20_791, location: 1),
    MailboxShown(31, #(50.0, 0.0, 0.0)),
    MailboxShown(30, #(1.0, 0.0, 0.0)),
    MailsListed([
      mail(5, zed, 0, 20, 1),
      mail(6, zed, 50, 0, 1),
      mail(7, 99, 50, 20, 1),
    ]),
  ])
}

fn told(state: State, text: String) -> #(State, List(Effect)) {
  rule.heard(state, Whispered("Zed Qu", zed, text), now_ms: 0)
}

fn printed(line: String) -> List(Effect) {
  [Print(line)]
}

// Each command makes the one message it stands for, a command with bad arguments or an unknown word prints why, and nothing else is sent
pub fn a_whisper_from_the_named_player_is_a_command_test() -> Nil {
  use <- owned_test.run(5000)
  let state = holding()
  list.each(
    [
      #("invite", [Do(InviteToParty("Zed Qu"))]),
      #("leave", [Do(LeaveParty(7))]),
      #("say hello  there", [Do(Speak(4, 0, "hello  there", 1))]),
      #("psay hi", [Do(Speak(7, 0, "hi", 1))]),
      #("gsay hi", [Do(Speak(15, 8, "hi", 1))]),
      #("osay hi", [Do(Speak(16, 8, "hi", 1))]),
      #("channel make Beta secret", [Do(JoinChannel("Beta", "secret", 1))]),
      #("channel join Beta", [Do(JoinChannel("Beta", "", 1))]),
      #("channel say hi", [Do(Speak(18, 9, "hi", 1))]),
      #("channel leave", [Do(LeaveChannel(9))]),
      #("offer 20791 100", [Do(InviteToTrade(zed_unit))]),
      #("confirm", printed("confirm: no trade is open")),
      #("cancel", printed("cancel: no trade is open")),
      #("mail 50 20791", [Do(SendMail("Zed Qu", 50, 0, Some(stack), 30))]),
      #("mail 20 20791 cod", [Do(SendMail("Zed Qu", 0, 20, Some(stack), 30))]),
      #("mail 5 0", [Do(SendMail("Zed Qu", 5, 0, None, 30))]),
      #("pay", [Do(PayMail(5, 30))]),
      #("return", [Do(ReturnMail(6))]),
      #("take", [Do(TakeMail(6, 30))]),
      #("camp", [Do(Camp)]),
      #("!item 20791", [Do(Speak(4, 0, "!item 20791", 1))]),
      #("offer", printed("offer: usage: offer <item> <credits>")),
      #("offer x 1", printed("offer: usage: offer <item> <credits>")),
      #("offer 20791 -1", printed("offer: usage: offer <item> <credits>")),
      #("offer 999 0", printed("offer: no item 999 in the bag")),
      #("mail 1", printed("mail: usage: mail <credits> <item> [cod]")),
      #("mail 1 0 free", printed("mail: usage: mail <credits> <item> [cod]")),
      #("mail 0 999", printed("mail: no item 999 in the bag")),
      #("say", printed("say: usage: say <text>")),
      #("channel", printed("channel: usage: channel make|join|say|leave")),
      #("channel dance", printed("channel: usage: channel make|join|say|leave")),
      #(
        "channel join",
        printed("channel join: usage: channel join <name> [password]"),
      ),
      #("dance", printed("dance: unknown command")),
    ],
    fn(row) {
      let #(text, effects) = row
      assert told(state, text).1 == effects as text
    },
  )
  // With nothing held, a command that needs it says so.
  list.each(
    [
      #("leave", "leave: not in a party"),
      #("channel say hi", "channel say: not in a channel"),
      #("channel leave", "channel leave: not in a channel"),
      #("pay", "pay: no such mail from Zed Qu"),
      #("return", "return: no such mail from Zed Qu"),
      #("take", "take: no such mail from Zed Qu"),
    ],
    fn(row) {
      let #(text, line) = row
      assert told(fresh(), text).1 == printed(line) as text
    },
  )
}

fn friend(name: String) -> FriendshipInvite {
  FriendshipInvite(
    invite_id: 4,
    realm_id: 1,
    character_id: 2,
    state: 0,
    days_until_expiry: 7,
    note: "",
    character_name: name,
    class_id: 1,
    path_id: 1,
    level: 1,
  )
}

fn party_invite(name: String) -> Heard {
  PartyInvited(
    GroupInvited(invite_id: 3, leader_index: 0, inviter_index: 1, members: [
      group_details.details(realm_id: 1, name: "Pal Qu", faction_id: 167),
      group_details.details(realm_id: 1, name:, faction_id: 167),
    ]),
  )
}

fn guild_invite_from(name: String) -> Heard {
  GuildInvited(GuildInvite(
    guild_name: "Iron Oak",
    inviter_name: name,
    flags: 0,
    guild_type: 1,
    field_5: 0,
  ))
}

// Anyone but the named character changes nothing: the same whisper or invite that the named character's makes the bot act on sends no message and prints no line
pub fn a_whisper_or_invite_from_anyone_else_does_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(Whispered("Zed Qu", zed, "invite"), Whispered("Ann Qu", 43, "invite")),
      #(party_invite("Zed Qu"), party_invite("Ann Qu")),
      #(guild_invite_from("Zed Qu"), guild_invite_from("Ann Qu")),
      #(TradeInvited(zed_unit), TradeInvited(99)),
      #(FriendInvited([friend("Zed Qu")]), FriendInvited([friend("Ann Qu")])),
    ],
    fn(row) {
      let #(named, other) = row
      assert rule.heard(holding(), named, now_ms: 0).1 != []
      assert rule.heard(holding(), other, now_ms: 0).1 == []
    },
  )
}

// The named character's party, guild, trade and friend invites are each accepted
pub fn an_invite_from_the_named_player_is_accepted_test() -> Nil {
  use <- owned_test.run(5000)
  list.each(
    [
      #(party_invite("Zed Qu"), [
        Do(AcceptParty(3)),
        Print("party invite: accepted"),
      ]),
      #(guild_invite_from("zed qu"), [
        Do(AcceptGuild),
        Print("guild invite: accepted"),
      ]),
      #(TradeInvited(zed_unit), [
        Do(AcceptTrade),
        Print("trade invite: accepted"),
      ]),
      #(FriendInvited([friend("Zed Qu"), friend("Ann Qu")]), [
        Do(AcceptFriend(4)),
        Print("friend invite: accepted"),
      ]),
    ],
    fn(row) {
      let #(heard, effects) = row
      assert rule.heard(fresh(), heard, now_ms: 0).1 == effects
    },
  )
}

/// What the rule does after the command and then each thing heard, the last heard's effects.
fn answered(command: String, heard: List(Heard)) -> List(Effect) {
  let #(state, _) = told(holding(), command)
  list.fold(heard, #(state, []), fn(run, heard) {
    rule.heard(run.0, heard, now_ms: 0)
  }).1
}

fn invite_answer(result: GroupResult) -> Heard {
  PartyInviteAnswered(GroupInviteResult(word_id: 0, name: "Zed Qu", result:))
}

// Each command ends with one line: passed, what the server sent instead, or no answer after its wait
pub fn a_command_prints_passed_or_what_the_server_sent_instead_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's numbers: 3 the invite is accepted, 11 the trade is done, 6 and 9 the partner's
  // commit and take-back, 8 this invited side's commit, 2 cancelled, 5 the player is missing.
  list.each(
    [
      #("invite", [invite_answer(group_result.Sent)], "invite: passed"),
      #(
        "invite",
        [invite_answer(group_result.Grouped)],
        "invite: group_invite_result 6",
      ),
      #("leave", [PartyLeft(7)], "leave: passed"),
      #("say hi", [LineAccepted(1)], "say: passed"),
      #(
        "psay hi",
        [LineRefused(1, chat_channel_result.NotInGroup)],
        "psay: chat_result 8",
      ),
      #(
        "channel join Beta",
        [ChannelJoined(12, "beta")],
        "channel join: passed",
      ),
      #(
        "channel join Beta",
        [ChannelJoinRefused("Beta", chat_channel_result.BadPassword)],
        "channel join: chat_channel_join_failed 2",
      ),
      #("channel leave", [ChannelLeft(9)], "channel leave: passed"),
      #(
        "offer 20791 0",
        [TradeResulted(3, False), TradeItemShown(own_unit, stack)],
        "offer: passed",
      ),
      #("offer 20791 0", [TradeResulted(5, True)], "offer: trade_result 5"),
      #("mail 50 20791", [CreditsChanged], "mail: passed"),
      #(
        "mail 50 20791",
        [MailAnswered(MailResult(action: 1, mail_id: 0, result: 158))],
        "mail: mail_result 158",
      ),
      #(
        "pay",
        [MailAnswered(MailResult(action: 3, mail_id: 5, result: 0))],
        "pay: passed",
      ),
      #("return", [MailGone(6)], "return: passed"),
      #(
        "return",
        [MailAnswered(MailResult(action: 4, mail_id: 6, result: 119))],
        "return: mail_result 119",
      ),
      #(
        "take",
        [
          MailItemAnswered(MailItemResult(mail_id: 6, result: 0, position: 0)),
          MailAnswered(MailResult(action: 2, mail_id: 6, result: 0)),
        ],
        "take: passed",
      ),
      #(
        "take",
        [MailItemAnswered(MailItemResult(mail_id: 6, result: 66, position: 0))],
        "take: mail_item_result 66",
      ),
      #(
        "!level 99",
        [LineAccepted(1), SystemLine("No such level.")],
        "!level: No such level.",
      ),
    ],
    fn(row) {
      let #(command, heard, line) = row
      assert answered(command, heard) == printed(line) as line
    },
  )
  // An offer invites first; once the trade is open it offers the stack and the credits, and
  // passes when both are shown as the bot's own.
  let #(state, _) = told(holding(), "offer 20791 100")
  let #(state, effects) = rule.heard(state, TradeResulted(3, False), now_ms: 0)
  assert effects == [Do(OfferItem(stack)), Do(OfferCredits(100))]
  let #(state, effects) =
    rule.heard(state, TradeItemShown(own_unit, stack), now_ms: 0)
  assert effects == []
  let #(state, effects) =
    rule.heard(state, TradeMoneyShown(own_unit, 100), now_ms: 0)
  assert effects == printed("offer: passed")
  // The bot invited, so its own commit is 6; the partner's 8 says nothing of it.
  let #(state, effects) = told(state, "confirm")
  assert effects == [Do(ConfirmTrade)]
  let #(state, effects) = rule.heard(state, TradeResulted(8, False), now_ms: 0)
  assert effects == []
  let #(state, effects) = rule.heard(state, TradeResulted(6, False), now_ms: 0)
  assert effects == printed("confirm: passed")
  let #(state, effects) = told(state, "cancel")
  assert effects == [Do(CancelTrade)]
  assert rule.heard(state, TradeResulted(2, True), now_ms: 0).1
    == printed("cancel: passed")
  // A camp is finished when the server counts it, and ends the run.
  let #(state, _) = told(holding(), "camp")
  let #(state, effects) = rule.heard(state, CampStarted, now_ms: 0)
  assert effects == [Do(FinishCamp)]
  assert rule.heard(state, AtCharacterSelect, now_ms: 0).1
    == [Print("camp: passed"), Stop]
  // No answer: after the wait the line says so, once.
  let #(state, _) = told(holding(), "invite")
  let #(state, effects) = rule.heard(state, Tick, now_ms: 9999)
  assert effects == []
  let #(state, effects) = rule.heard(state, Tick, now_ms: 10_000)
  assert effects == printed("invite: no answer")
  assert rule.heard(state, Tick, now_ms: 20_000).1 == []
  // An offer waits a minute for the person to accept the invite.
  let #(state, _) = told(holding(), "offer 20791 1")
  let #(state, effects) = rule.heard(state, Tick, now_ms: 59_999)
  assert effects == []
  assert rule.heard(state, Tick, now_ms: 60_000).1
    == printed("offer: no answer")
}
