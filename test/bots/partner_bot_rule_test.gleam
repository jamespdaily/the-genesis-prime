//// The partner bot's rule (`bots/partner_bot/rule`): what it sends and prints for what it hears.
//// Each case is one rule call after the bot was told what it holds. The commands and their lines
//// are the tool's own design; the invites and results are the schema's messages (group_invited,
//// guild_invite, trade_invited, friendship_invites_received, group_invite_result, trade_result,
//// mail_result, mail_item_result, chat_result), and the trade's result numbers are the server's
//// (`platform/trades/trades_rule.code`).

import bots/game_client
import bots/partner_bot/rule.{
  type Effect, type Heard, type State, AcceptFriend, AcceptGuild, AcceptParty,
  AcceptTrade, AtCharacterSelect, Camp, CampStarted, CancelTrade,
  ChannelJoinRefused, ChannelJoined, ChannelLeft, ConfirmTrade, ConnectionEnded,
  ControlGranted, CreditsChanged, Do, EchoControl, FinishCamp, FriendInvited,
  GuildHeld, GuildInvited, InviteToParty, InviteToTrade, ItemHeld, JoinChannel,
  LeaveChannel, LeaveParty, LineAccepted, LineRefused, MailAnswered, MailGone,
  MailItemAnswered, MailboxShown, MailsListed, Move, OfferCredits, OfferItem,
  PartyInviteAnswered, PartyInvited, PartyJoined, PartyLeft, PayMail, Print,
  ReportTerrain, ReturnMail, SendMail, Speak, Stop, SystemLine, TakeMail, Tick,
  TradeInvited, TradeItemShown, TradeMoneyShown, TradeResulted, UnitMoved,
  UnitShown, Whispered, WorldChanged,
}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/chat_channel_result
import genesis_prime/data/message/friendship_invite.{
  type FriendshipInvite, FriendshipInvite,
}
import genesis_prime/data/message/group_invite_result.{GroupInviteResult}
import genesis_prime/data/message/group_invited.{GroupInvited}
import genesis_prime/data/message/group_remove_reason
import genesis_prime/data/message/group_result.{type GroupResult}
import genesis_prime/data/message/guild_data.{type GuildData, GuildData}
import genesis_prime/data/message/guild_invite.{GuildInvite}
import genesis_prime/data/message/mail_attachment.{MailAttachment}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_item_result.{MailItemResult}
import genesis_prime/data/message/mail_result.{MailResult}
import genesis_prime/data/message/movement_command
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import gleam/list
import gleam/option.{None, Some}
import gleam/string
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

/// The WorldZone the bot is seated in.
const zone = 2545

fn fresh() -> State {
  rule.new(
    own: "Pal Qu",
    near: "Zed Qu",
    place: #(0.0, 0.0, 0.0),
    zone:,
    waits: rule.default_waits,
  )
  |> after([UnitShown(own_unit, "Pal Qu"), UnitShown(zed_unit, "Zed Qu")])
}

/// A guild of the type, every other field empty (guild type 1 is a guild, `guild_kind.guild`).
fn guild(id: Int, guild_type: Int) -> GuildData {
  let assert Ok(#(blank, _)) =
    guild_data.read(bit_stream.new_reader(<<0:size(16_000)>>))
    as "a guild of zeros reads"
  GuildData(..blank, guild_id: id, guild_type:)
}

/// A mail of a character, written out here because `mail_support.entry` builds the server's whole
/// settings for its realm id, which the rule does not read.
fn mail(id: Int, sender: Int, gift: Int, cod: Int, attached: Int) -> MailEntry {
  MailEntry(
    mail_id: id,
    sender_type: 0,
    text_value: 0,
    subject: "s",
    body: "b",
    subject_text_id: 0,
    body_text_id: 0,
    creature_id: 0,
    gift_currency_type: 1,
    gift_amount: gift,
    cash_on_delivery_amount: cod,
    expiry_days: 0,
    flags: 0x28,
    sender_realm_id: 1,
    sender_character_id: sender,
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

/// The bot in a party, a guild and a channel, with 1000 credits, a stack in its bag, a mailbox
/// beside it and one far off, a mail with a cash on delivery and one with credits and an item from
/// Zed, and a newer one from someone else.
fn holding() -> State {
  after(fresh(), [
    PartyJoined(7),
    GuildHeld(guild(8, 1)),
    ChannelJoined(9, "Alpha", 0),
    CreditsChanged(0, 1000),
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

/// The state after the command was whispered.
fn whispered(state: State, text: String) -> State {
  told(state, text).0
}

/// `holding` in an open trade the bot invited to, its offer of the stack shown back.
fn trading() -> State {
  holding()
  |> whispered("offer 20791 0")
  |> after([TradeResulted(3, False), TradeItemShown(own_unit, stack)])
}

fn item_taken(mail_id: Int) -> Heard {
  MailItemAnswered(MailItemResult(mail_id:, result: 0, position: 0))
}

fn mail_answered(action: Int, mail_id: Int, result: Int) -> Heard {
  MailAnswered(MailResult(action:, mail_id:, result:))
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
  // What the bot holds and waits for decides what is sent.
  let waits = fn(command) { whispered(holding(), command) }
  let priced = after(holding(), [MailsListed([mail(8, zed, 0, 20, 1)])])
  let paid =
    holding()
    |> after([MailsListed([mail(4, zed, 0, 20, 1)])])
    |> whispered("pay")
    |> run(mail_answered(3, 5, 0))
  let emptied =
    holding()
    |> whispered("pay")
    |> run(mail_answered(3, 5, 0))
    |> whispered("take")
    |> after([item_taken(6), mail_answered(2, 6, 0)])
  list.each(
    [
      // One command of a family waits at a time: no answer names its command.
      #(waits("invite"), "leave", not_sent("leave", "invite")),
      #(waits("leave"), "invite", not_sent("invite", "leave")),
      #(waits("offer 20791 0"), "offer 20791 1", not_sent("offer", "offer")),
      #(waits("offer 20791 0"), "confirm", not_sent("confirm", "offer")),
      #(waits("offer 20791 0"), "cancel", [Do(CancelTrade)]),
      #(whispered(trading(), "confirm"), "cancel", [Do(CancelTrade)]),
      #(
        whispered(trading(), "confirm"),
        "offer 0 5",
        not_sent("offer", "confirm"),
      ),
      #(whispered(trading(), "cancel"), "cancel", not_sent("cancel", "cancel")),
      #(
        whispered(trading(), "cancel"),
        "confirm",
        not_sent("confirm", "cancel"),
      ),
      #(waits("mail 1 0"), "pay", not_sent("pay", "mail")),
      #(waits("take"), "mail 1 0", not_sent("mail", "take")),
      #(waits("pay"), "return", not_sent("return", "pay")),
      #(waits("return"), "take", not_sent("take", "return")),
      #(
        waits("channel join Beta"),
        "channel leave",
        not_sent("channel leave", "channel join"),
      ),
      #(
        waits("channel make Beta"),
        "channel join Beta",
        not_sent("channel join", "channel make"),
      ),
      // Another family, lines and `!` commands are free.
      #(waits("invite"), "mail 5 0", [
        Do(SendMail("Zed Qu", 5, 0, None, 30)),
      ]),
      #(waits("say a"), "say b", [Do(Speak(4, 0, "b", 2))]),
      #(waits("!level 2"), "!level 3", [Do(Speak(4, 0, "!level 3", 2))]),
      #(run(waits("invite"), Tick), "leave", not_sent("leave", "invite")),
      #(rule.heard(waits("invite"), Tick, now_ms: 10_000).0, "leave", [
        Do(LeaveParty(7)),
      ]),
      // An open trade takes no empty offer, and a mail waits for it to end.
      #(trading(), "offer 0 0", printed("offer: nothing to offer")),
      #(trading(), "mail 5 0", printed("mail: a trade is open")),
      // A price on delivery is paid before the goods are taken.
      #(priced, "take", printed("take: not paid yet")),
      #(run(whispered(priced, "pay"), mail_answered(3, 8, 0)), "take", [
        Do(TakeMail(8, 30)),
      ]),
      // The bot's copy of a mail follows what it did.
      #(paid, "pay", [Do(PayMail(4, 30))]),
      #(emptied, "take", [Do(TakeMail(5, 30))]),
      // A circle (guild type 2) is never held as the guild.
      #(run(holding(), GuildHeld(guild(20, 2))), "gsay hi", [
        Do(Speak(15, 8, "hi", 1)),
      ]),
      #(run(holding(), GuildHeld(guild(21, 1))), "gsay hi", [
        Do(Speak(15, 21, "hi", 1)),
      ]),
    ],
    fn(row) {
      let #(state, text, effects) = row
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

fn not_sent(command: String, waiting: String) -> List(Effect) {
  printed(command <> ": not sent, " <> waiting <> " has no answer yet")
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
        Print("party invite: accepting"),
      ]),
      #(guild_invite_from("zed qu"), [
        Do(AcceptGuild),
        Print("guild invite: accepting"),
      ]),
      #(TradeInvited(zed_unit), [
        Do(AcceptTrade),
        Print("trade invite: accepting"),
      ]),
      #(FriendInvited([friend("Zed Qu"), friend("Ann Qu")]), [
        Do(AcceptFriend(4)),
        Print("friend invite: accepting"),
      ]),
    ],
    fn(row) {
      let #(heard, effects) = row
      assert rule.heard(fresh(), heard, now_ms: 0).1 == effects
    },
  )
}

/// The lines printed for the command and then each thing heard.
fn lines(state: State, command: String, heard: List(Heard)) -> List(String) {
  let #(state, _) = told(state, command)
  list.fold(heard, #(state, []), fn(run, heard) {
    let #(state, effects) = rule.heard(run.0, heard, now_ms: 0)
    let said =
      list.filter_map(effects, fn(effect) {
        case effect {
          Print(line) -> Ok(line)
          Do(_) | Stop -> Error(Nil)
        }
      })
    #(state, list.append(run.1, said))
  }).1
}

fn invite_answer(result: GroupResult) -> Heard {
  PartyInviteAnswered(GroupInviteResult(word_id: 0, name: "Zed Qu", result:))
}

// Each command ends with one line: passed, what the server sent instead, or no answer after its wait
pub fn a_command_prints_passed_or_what_the_server_sent_instead_test() -> Nil {
  use <- owned_test.run(5000)
  // The server's numbers: 3 the invite is accepted, 11 the trade is done, 6 and 9 the partner's
  // commit and take-back, 8 this invited side's commit, 2 cancelled, 5 the player is missing
  // (`trades_rule.code`). A 0x05A2's action is 1 for a send, 2 for a take of credits, 3 for a
  // payment and 4 for a return (`character/mail/mail`).
  list.each(
    [
      #("invite", [invite_answer(group_result.Sent)], ["invite: passed"]),
      #("invite", [invite_answer(group_result.Grouped)], [
        "invite: group_invite_result 6",
      ]),
      // GroupLib.RemoveReason: 3 Left, 4 Disband, 1 Kicked (`lua.GroupLib.RemoveReason`).
      #("leave", [PartyLeft(group_remove_reason.Left)], ["leave: passed"]),
      #("leave", [PartyLeft(group_remove_reason.Disband)], ["leave: passed"]),
      #("leave", [PartyLeft(group_remove_reason.Kicked)], [
        "leave: group_left 1",
      ]),
      #("say hi", [LineAccepted(1)], ["say: passed"]),
      #("psay hi", [LineRefused(1, chat_channel_result.NotInGroup)], [
        "psay: chat_result 8",
      ]),
      #("channel join Beta", [ChannelJoined(12, "beta", 0)], [
        "channel join: passed",
      ]),
      #(
        "channel join Beta",
        [ChannelJoinRefused("Beta", chat_channel_result.BadPassword)],
        ["channel join: chat_channel_join_failed 2"],
      ),
      // Flag 1 is the owner's (`channel_rule` `flag_owner`), 2 a moderator's.
      #("channel make Beta", [ChannelJoined(12, "beta", 1)], [
        "channel make: passed",
      ]),
      #("channel make Beta", [ChannelJoined(12, "beta", 3)], [
        "channel make: passed",
      ]),
      #("channel make Beta", [ChannelJoined(12, "beta", 0)], [
        "channel make: joined, not made",
      ]),
      #("channel make Beta", [ChannelJoined(12, "beta", 2)], [
        "channel make: joined, not made",
      ]),
      #("channel leave", [ChannelLeft(9)], ["channel leave: passed"]),
      #(
        "offer 20791 0",
        [TradeResulted(3, False), TradeItemShown(own_unit, stack)],
        ["offer: passed"],
      ),
      #("offer 20791 0", [TradeResulted(5, True)], ["offer: trade_result 5"]),
      // A send passes when the bot's own credits, kind 0, fall by at least the gift.
      #("mail 50 20791", [CreditsChanged(0, 949)], ["mail: passed"]),
      #("mail 50 20791", [CreditsChanged(0, 950)], ["mail: passed"]),
      #("mail 50 20791", [CreditsChanged(0, 951)], []),
      #("mail 50 20791", [CreditsChanged(1, 0)], []),
      #("mail 50 20791", [CreditsChanged(0, 1200)], []),
      #("mail 50 20791", [CreditsChanged(0, 1200), CreditsChanged(0, 1150)], [
        "mail: passed",
      ]),
      #("mail 20 20791 cod", [CreditsChanged(0, 1000)], []),
      #("mail 20 20791 cod", [CreditsChanged(0, 999)], ["mail: passed"]),
      // A send the server refuses, beside the credits of something else.
      #("mail 9999 0", [CreditsChanged(0, 1050), mail_answered(1, 0, 67)], [
        "mail: mail_result 67",
      ]),
      #("mail 50 20791", [mail_answered(1, 0, 158)], ["mail: mail_result 158"]),
      #("pay", [mail_answered(2, 5, 0)], []),
      #("pay", [mail_answered(2, 5, 0), mail_answered(3, 5, 0)], [
        "pay: passed",
      ]),
      #("return", [MailGone(6)], ["return: passed"]),
      #("return", [mail_answered(3, 6, 5)], []),
      #("return", [mail_answered(4, 6, 119)], ["return: mail_result 119"]),
      #("take", [item_taken(6), mail_answered(2, 6, 0)], ["take: passed"]),
      #("take", [mail_answered(2, 6, 0), item_taken(6)], ["take: passed"]),
      // A payment's answer says nothing to a take of the same mail, and no item is credits.
      #("take", [mail_answered(3, 6, 0)], []),
      #("take", [mail_answered(3, 6, 0), item_taken(6)], []),
      #("take", [item_taken(6), item_taken(6)], []),
      #(
        "take",
        [MailItemAnswered(MailItemResult(mail_id: 6, result: 66, position: 0))],
        ["take: mail_item_result 66"],
      ),
      #("take", [mail_answered(2, 6, 62)], ["take: mail_result 62"]),
      #("!level 99", [LineAccepted(1), SystemLine("No such level.")], [
        "!level: No such level.",
      ]),
    ],
    fn(row) {
      let #(command, heard, said) = row
      assert lines(holding(), command, heard) == said
        as { command <> " " <> string.inspect(heard) }
    },
  )
  // A result that ends the trade answers every trade command at once, and is printed when none
  // waits. What no command waits for is said too.
  let cancelled = holding() |> whispered("offer 20791 0") |> whispered("cancel")
  list.each(
    [
      #(cancelled, TradeResulted(2, True), [
        Print("offer: trade_result 2"),
        Print("cancel: passed"),
      ]),
      // The next offer is sent and takes the invite's acceptance.
      #(
        cancelled
          |> run(TradeResulted(2, True))
          |> whispered("offer 20791 0"),
        TradeResulted(3, False),
        [Do(OfferItem(stack))],
      ),
      #(cancelled, TradeResulted(3, False), [Do(OfferItem(stack))]),
      #(
        trading() |> whispered("confirm") |> whispered("cancel"),
        TradeResulted(11, True),
        [Print("confirm: passed"), Print("cancel: trade_result 11")],
      ),
      #(
        whispered(trading(), "confirm"),
        TradeResulted(1, True),
        printed("confirm: trade_result 1"),
      ),
      #(
        whispered(trading(), "cancel"),
        TradeResulted(1, True),
        printed("cancel: trade_result 1"),
      ),
      // Only the invite's acceptance, 3, opens a trade: it says nothing to a commit.
      #(whispered(trading(), "confirm"), TradeResulted(3, False), []),
      #(
        trading(),
        TradeResulted(11, True),
        printed("trade: done, the goods moved"),
      ),
      #(
        trading(),
        TradeResulted(13, True),
        printed("trade: ended, trade_result 13"),
      ),
      // A swap the server could not make takes both commits back, 7 the inviter's and 9 the
      // other's, and the trade stays open (`trades_rule.not_swapped`).
      #(
        trading() |> whispered("confirm") |> run(TradeResulted(6, False)),
        TradeResulted(7, False),
        printed("trade: the bot's commit was taken back, trade_result 7"),
      ),
      #(
        trading() |> whispered("confirm") |> run(TradeResulted(6, False)),
        TradeResulted(9, False),
        [],
      ),
      #(holding(), TradeResulted(5, True), []),
      #(
        holding(),
        PartyLeft(group_remove_reason.Kicked),
        printed("party: left, group_left 1"),
      ),
      #(holding(), AtCharacterSelect, [
        Print("the server put the bot in character select"),
        Stop,
      ]),
      #(
        holding() |> whispered("invite") |> whispered("say a"),
        ConnectionEnded,
        [Print("invite: no answer"), Print("say: no answer")],
      ),
    ],
    fn(row) {
      let #(state, heard, effects) = row
      assert rule.heard(state, heard, now_ms: 0).1 == effects
        as string.inspect(heard)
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
  // An offer waits 40 s for the person to accept the invite, past the 30 s after which the
  // server ends it (`trades_rule` `invite_ms`).
  let #(state, _) = told(holding(), "offer 20791 1")
  let #(state, effects) = rule.heard(state, Tick, now_ms: 39_999)
  assert effects == []
  assert rule.heard(state, Tick, now_ms: 40_000).1
    == printed("offer: no answer")
}

/// A position of a 0x0638, on the x axis.
fn at(x: Float) -> RelayedMovement {
  let assert movement_command.Position(position) =
    game_client.position_command(x:, y: 0.0, z: 0.0)
    as "the command is a position"
  relayed_movement.Position(position)
}

// The server drops the bot's moves until it echoes a 0x0636, and after a change of world until it reports the terrain (0x00F2), whose zone only a `!go` with five numbers tells
pub fn a_map_change_is_answered_with_the_echo_and_the_zones_terrain_test() -> Nil {
  use <- owned_test.run(5000)
  // The login's own 0x00AD, whose terrain the entry's code has reported.
  let in_world =
    fresh() |> after([WorldChanged(51, #(0.0, 0.0, 0.0)), ControlGranted(1)])
  let went = fn(state, text, world_id) {
    state
    |> whispered(text)
    |> run(WorldChanged(world_id, #(0.0, 0.0, 0.0)))
  }
  let named = went(in_world, "!go 870 1227 -7700 -941 -659", 870)
  let unnamed = fn(world, zone) {
    Print(
      "world "
      <> world
      <> ": the zone is not known, so zone "
      <> zone
      <> " is reported; !go with five numbers (world, zone, x, y, z) names the zone",
    )
  }
  list.each(
    [
      #("the login", fresh() |> run(WorldChanged(51, #(0.0, 0.0, 0.0))), [
        Do(EchoControl(2)),
      ]),
      #("another world by five numbers", named, [
        Do(EchoControl(2)),
        Do(ReportTerrain(1227)),
      ]),
      #(
        "another world by a WorldLocation2 id",
        went(in_world, "!go 8300", 870),
        [
          Do(EchoControl(2)),
          Do(ReportTerrain(zone)),
          unnamed("870", "2545"),
        ],
      ),
      #(
        "moved by the server to a world no `!go` named",
        named
          |> run(ControlGranted(9))
          |> run(WorldChanged(22, #(0.0, 0.0, 0.0))),
        [Do(EchoControl(2)), Do(ReportTerrain(1227)), unnamed("22", "1227")],
      ),
      #("a move inside the world", whispered(in_world, "!go 51 2545 1 2 3"), [
        Do(EchoControl(2)),
      ]),
      #("the grant after the report", run(named, ControlGranted(9)), [
        Do(EchoControl(2)),
      ]),
    ],
    fn(row) {
      let #(reason, state, effects) = row
      assert rule.heard(state, ControlGranted(2), now_ms: 0).1 == effects
        as reason
    },
  )
}

// A move the server makes drops only the replays that wait: the same unit is followed, and a `!go` that is refused changes nothing
pub fn after_a_move_the_bot_walks_again_at_the_persons_next_move_test() -> Nil {
  use <- owned_test.run(5000)
  let walking = run(fresh(), UnitMoved(zed_unit, 100, [at(5.0)]))
  let replayed = fn(x) {
    [Do(Move([game_client.position_command(x:, y: 0.0, z: 0.0)]))]
  }
  list.each(
    [
      #("a `!go` said", whispered(walking, "!go 99999 1 0 0 0"), replayed(5.0)),
      #("the move confirmed", run(walking, ControlGranted(7)), []),
      #(
        "the next move after it",
        after(walking, [ControlGranted(7), UnitMoved(zed_unit, 200, [at(6.0)])]),
        replayed(6.0),
      ),
    ],
    fn(row) {
      let #(reason, state, effects) = row
      assert rule.heard(state, Tick, now_ms: 2000).1 == effects as reason
    },
  )
}

// The nearest mailbox is the one nearest where the server has the bot: its own unit's moves and its entry to a world say where
pub fn the_bot_stands_where_the_server_last_placed_it_test() -> Nil {
  use <- owned_test.run(5000)
  let boxes = [
    MailboxShown(31, #(50.0, 0.0, 0.0)),
    MailboxShown(30, #(1.0, 0.0, 0.0)),
  ]
  list.each(
    [
      #("another unit's move", [UnitMoved(zed_unit, 1, [at(49.0)])], 30),
      #("its own unit's move", [UnitMoved(own_unit, 1, [at(49.0)])], 31),
      #(
        "a change of world",
        [
          WorldChanged(51, #(0.0, 0.0, 0.0)),
          WorldChanged(870, #(49.0, 0.0, 0.0)),
          ..boxes
        ],
        31,
      ),
    ],
    fn(row) {
      let #(reason, heard, box) = row
      assert told(after(holding(), heard), "mail 5 0").1
        == [Do(SendMail("Zed Qu", 5, 0, None, box))]
        as reason
    },
  )
}
