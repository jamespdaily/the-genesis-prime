//// The partner bot's rule (`bots/partner_bot`): what it hears and the time in, its new state
//// and the effects out. It takes commands only from whispers of the named character, and
//// accepts only that character's party, guild, trade and friend invites; anything from anyone
//// else changes nothing it does.
////
//// ```
//// a whisper of --near ──▶ command ──▶ Do(action), and it waits for the answer
//// the server's answer ──▶ Print("<command>: passed" or what the server sent)
//// Tick past a wait    ──▶ Print("<command>: no answer")
//// an invite of --near ──▶ Do(accept), Print
//// --near's moves      ──▶ Do(Move) 2 s later (`bots/sitting_bot/follow`)
//// ```

import genesis_prime/data/message/chat_channel_result.{type ChatChannelResult}
import genesis_prime/data/message/friendship_invite.{type FriendshipInvite}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_invite_result.{type GroupInviteResult}
import genesis_prime/data/message/group_invited.{type GroupInvited}
import genesis_prime/data/message/guild_invite.{type GuildInvite}
import genesis_prime/data/message/mail_entry.{type MailEntry}
import genesis_prime/data/message/mail_item_result.{type MailItemResult}
import genesis_prime/data/message/mail_result.{type MailResult}
import genesis_prime/data/message/movement_command.{type MovementCommand}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import gleam/option.{type Option}

/// What the bot heard of the server, or the clock.
pub type Heard {
  /// A whisper another player sent the bot.
  Whispered(from: String, character_id: Int, text: String)
  /// A player's unit shown (0x0262).
  UnitShown(unit_id: Int, name: String)
  /// A mailbox shown (0x0262), where it stands.
  MailboxShown(unit_id: Int, place: #(Float, Float, Float))
  UnitMoved(unit_id: Int, server_time: Int, commands: List(RelayedMovement))
  UnitRemoved(unit_id: Int)
  /// 0x00AD: the bot entered a world, whose units are new.
  WorldChanged
  PartyInvited(invited: GroupInvited)
  PartyInviteAnswered(answer: GroupInviteResult)
  PartyJoined(group_id: Int)
  PartyLeft(group_id: Int)
  PartyRefused(result: GroupActionResult)
  GuildInvited(invite: GuildInvite)
  GuildHeld(guild_id: Int)
  GuildGone(guild_id: Int)
  FriendInvited(invites: List(FriendshipInvite))
  TradeInvited(inviter_unit_id: Int)
  TradeResulted(result: Int, ended: Bool)
  TradeItemShown(owner_unit_id: Int, item_guid: Int)
  TradeMoneyShown(owner_unit_id: Int, amount: Int)
  LineAccepted(chat_message_id: Int)
  LineRefused(chat_message_id: Int, result: ChatChannelResult)
  /// A line of the System channel, which answers a development command.
  SystemLine(text: String)
  ChannelJoined(channel_id: Int, name: String)
  ChannelJoinRefused(name: String, result: ChatChannelResult)
  ChannelLeft(channel_id: Int)
  /// 0x0111: an item the bot holds, and where (location 1 is the bag).
  ItemHeld(item_guid: Int, item_id: Int, location: Int)
  ItemGone(item_guid: Int)
  CreditsChanged
  MailsListed(mails: List(MailEntry))
  MailGone(mail_id: Int)
  MailAnswered(answer: MailResult)
  MailItemAnswered(answer: MailItemResult)
  CampStarted
  AtCharacterSelect
  /// The time passed, with nothing heard.
  Tick
}

/// A message the bot sends.
pub type Action {
  InviteToParty(name: String)
  AcceptParty(invite_id: Int)
  LeaveParty(group_id: Int)
  AcceptGuild
  AcceptFriend(invite_id: Int)
  InviteToTrade(unit_id: Int)
  AcceptTrade
  OfferItem(item_guid: Int)
  OfferCredits(amount: Int)
  ConfirmTrade
  CancelTrade
  Speak(channel_type: Int, channel_id: Int, text: String, chat_message_id: Int)
  JoinChannel(name: String, password: String, command_number: Int)
  LeaveChannel(channel_id: Int)
  /// A mail with `gift` credits, or for `cod` credits on delivery, and at most one item.
  SendMail(
    recipient: String,
    gift: Int,
    cod: Int,
    item_guid: Option(Int),
    mailbox_unit_id: Int,
  )
  PayMail(mail_id: Int, mailbox_unit_id: Int)
  ReturnMail(mail_id: Int)
  TakeMail(mail_id: Int, mailbox_unit_id: Int)
  Camp
  FinishCamp
  /// The named character's movement, replayed.
  Move(commands: List(MovementCommand))
}

pub type Effect {
  Do(action: Action)
  /// A line for the person who runs the tool.
  Print(line: String)
  /// The bot's run is over.
  Stop
}

/// What the bot holds. Stub: nothing yet.
pub opaque type State {
  State(own: String, near: String)
}

/// The bot `own` that serves `near` and stands at `place`, which has heard nothing.
pub fn new(
  own own: String,
  near near: String,
  place _place: #(Float, Float, Float),
) -> State {
  State(own:, near:)
}

/// The bot after what it heard at `now_ms` on its clock, and what it does.
pub fn heard(
  state: State,
  _heard: Heard,
  now_ms _now_ms: Int,
) -> #(State, List(Effect)) {
  #(state, [])
}
