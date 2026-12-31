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
//// 0x00AD, then 0x0636 ──▶ Do(EchoControl), Do(ReportTerrain)
//// ```
////
//// - **One command of a family waits at a time** (party, trade, mail, channel membership), as
////   their answers do not say which command they answer; a cancel goes past an offer or a
////   commit. Lines and `!` commands are answered by number or in order.
//// - **A result that ends the trade** (`trades_rule.ends`) answers every trade command.
//// - **`passed` is said only for what the command did:** a send when the bot's credits fall by
////   the gift (0x025E, 0x0919), a channel made when the bot owns it (0x01BC), a party left for
////   the reason Left or Disband (0x042D), a mail answer of the command's own action (0x05A2).
//// - **The server drops the bot's 0x0637** after it places the bot until the 0x0636 is echoed
////   (`unit/movement/in_world_move`), and after a change of world until the terrain is
////   reported (`unit/readiness`, 0x00F2).

import bots/game_client
import bots/sitting_bot/follow.{type Following}
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail as mail_rule
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/chat_channel_result.{type ChatChannelResult}
import genesis_prime/data/message/friendship_invite.{type FriendshipInvite}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_invite_result.{type GroupInviteResult}
import genesis_prime/data/message/group_invited.{type GroupInvited}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import genesis_prime/data/message/group_result
import genesis_prime/data/message/guild_data.{type GuildData}
import genesis_prime/data/message/guild_invite.{type GuildInvite}
import genesis_prime/data/message/mail_entry.{type MailEntry, MailEntry}
import genesis_prime/data/message/mail_item_result.{type MailItemResult}
import genesis_prime/data/message/mail_result.{type MailResult}
import genesis_prime/data/message/movement_command.{type MovementCommand}
import genesis_prime/data/message/relayed_movement.{type RelayedMovement}
import genesis_prime/platform/trades/trades_rule
import genesis_prime/shared/chat/chat_channel
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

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
  /// 0x00AD: the bot entered a world, whose units are new, at this place.
  WorldChanged(world_id: Int, place: #(Float, Float, Float))
  /// 0x0636: the server gave the bot control of its unit, with the value the answer carries.
  ControlGranted(echo_value: Int)
  PartyInvited(invited: GroupInvited)
  PartyInviteAnswered(answer: GroupInviteResult)
  PartyJoined(group_id: Int)
  PartyLeft(reason: GroupRemoveReason)
  PartyRefused(result: GroupActionResult)
  GuildInvited(invite: GuildInvite)
  GuildHeld(guild: GuildData)
  /// The guilds the bot is in at its entry, circles and teams among them.
  GuildsListed(guilds: List(GuildData))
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
  /// 0x01BC: a custom channel joined, with the member's flag word.
  ChannelJoined(channel_id: Int, name: String, flags: Int)
  ChannelJoinRefused(name: String, result: ChatChannelResult)
  ChannelLeft(channel_id: Int)
  /// 0x0111: an item the bot holds, and where (location 1 is the bag).
  ItemHeld(item_guid: Int, item_id: Int, location: Int)
  ItemGone(item_guid: Int)
  /// 0x025E at the entry and 0x0919: the bot holds `total` of the currency of this 0x0919 kind.
  CreditsChanged(kind: Int, total: Int)
  MailsListed(mails: List(MailEntry))
  MailGone(mail_id: Int)
  MailAnswered(answer: MailResult)
  MailItemAnswered(answer: MailItemResult)
  CampStarted
  AtCharacterSelect
  /// The server closed the connection.
  ConnectionEnded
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
  /// The answer to the 0x0636 (0x0635).
  EchoControl(echo_value: Int)
  /// The terrain of the zone is loaded (0x00F2).
  ReportTerrain(world_zone_id: Int)
}

pub type Effect {
  Do(action: Action)
  /// A line for the person who runs the tool.
  Print(line: String)
  /// The bot's run is over.
  Stop
}

/// How long after `--near` the bot walks where it walked, as the sitting bot's follow does.
const follow_delay_ms = 2000

/// How long a command waits for the server's answer, and how long an offer waits for the
/// person to accept the bot's invite.
pub type Waits {
  Waits(answer_ms: Int, accept_ms: Int)
}

/// The waits the tool runs with, its own choices. The server ends a trade invite nobody
/// answered after 30 s (`trades_rule` `invite_ms`), so the wait to accept runs out only when the
/// server says nothing.
pub const default_waits = Waits(answer_ms: 10_000, accept_ms: 40_000)

/// The action numbers of a 0x05A2 for a take of a mail's credits, a payment and a return, which
/// `character/mail/mail` holds private (`take_credits_action`, `pay_action`, `return_action`);
/// a send's is `mail.send_action`.
const take_credits_action = 2

const pay_action = 3

const return_action = 4

/// The bit of the 0x01BC flag word that says the member owns the channel (`channel_rule`
/// `flag_owner`).
const owner_flag = 1

/// The 0x0919 kind of credits, their currency type (1) less 1 (`opcode.0x919`).
pub const credits_kind = 0

/// The bot's trade: the side it is on, which names the results that are its own commit, and
/// whether the person has accepted.
type Trade {
  Trade(side: trades_rule.Party, open: Bool)
}

/// What a command waits for.
type Await {
  InviteAnswer
  LeaveAnswer
  LineAnswer(chat_message_id: Int)
  /// A development command is answered by a line of the System channel.
  DevAnswer(chat_message_id: Int)
  JoinAnswer(name: String)
  /// A join meant to make the channel, which only the owner's flag says it did.
  MakeAnswer(name: String)
  ChannelLeftAnswer(channel_id: Int)
  /// The trade's open, after which the bot offers these.
  TradeOpened(item_guid: Option(Int), credits: Int)
  /// The bot's own stack and credits shown back to it; `None` is shown already or not offered.
  TradeShown(item_guid: Option(Int), credits: Option(Int))
  Committed
  Cancelled
  /// A send of `gift` credits, which the bot's credits falling by that much answers.
  Sent(gift: Int)
  Paid(mail_id: Int)
  Returned(mail_id: Int)
  /// The answers left: one for each item of the mail, and one for its credits while due.
  Taken(mail_id: Int, items: Int, credits_due: Bool)
  CampCounting
  CampOver
}

/// A command that has no answer yet, with the word the person used and when it gives up.
type Waiting {
  Waiting(command: String, await: Await, deadline_ms: Int)
}

/// The commands whose answers do not say which command they answer, by what they answer.
type Family {
  PartyCommand
  TradeCommand
  MailCommand
  ChannelCommand
}

/// What a thing heard says to a waiting command.
type Answer {
  /// The end, with what the line says: `passed`, or what the server sent in place of success.
  Done(text: String)
  /// Not the end: the command now waits for this, and does these.
  Still(await: Await, effects: List(Effect))
}

const passed = Done("passed")

/// What the bot holds of the server: who is where, what it is a member of, what it owns and the
/// commands that wait.
pub opaque type State {
  State(
    own: String,
    near: String,
    own_unit: Option(Int),
    near_unit: Option(Int),
    near_character: Option(Int),
    place: #(Float, Float, Float),
    /// The world of the last 0x00AD, none before the login's.
    world: Option(Int),
    /// The WorldZone the bot last reported its terrain for.
    zone: Int,
    /// The World and WorldZone of the last `!go` that named both.
    named: Option(#(Int, Int)),
    /// What the next 0x0636 is answered with beside its echo, after a change of world.
    owed: List(Effect),
    /// The credits the bot holds, as 0x025E and 0x0919 gave them.
    credits: Option(Int),
    waits: Waits,
    following: Following,
    party: Option(Int),
    guild: Option(Int),
    channel: Option(Int),
    trade: Option(Trade),
    items: Dict(Int, #(Int, Int)),
    mails: Dict(Int, MailEntry),
    mailboxes: Dict(Int, #(Float, Float, Float)),
    waiting: List(Waiting),
    lines: Int,
    joins: Int,
  )
}

/// The bot `own` that serves `near` and stands at `place` in the WorldZone `zone`, which has
/// heard nothing.
pub fn new(
  own own: String,
  near near: String,
  place place: #(Float, Float, Float),
  zone zone: Int,
  waits waits: Waits,
) -> State {
  State(
    own:,
    near:,
    own_unit: None,
    near_unit: None,
    near_character: None,
    place:,
    world: None,
    zone:,
    named: None,
    owed: [],
    credits: None,
    waits:,
    following: follow.new(near:, delay_ms: follow_delay_ms),
    party: None,
    guild: None,
    channel: None,
    trade: None,
    items: dict.new(),
    mails: dict.new(),
    mailboxes: dict.new(),
    waiting: [],
    lines: 0,
    joins: 0,
  )
}

/// The bot after what it heard at `now_ms` on its clock, and what it does. A waiting command is
/// answered first, by what the bot held before this was heard; what no command waits for is then
/// said, and what was heard is taken.
pub fn heard(
  state: State,
  heard: Heard,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, answered) = answer_waiting(state:, heard:, now_ms:)
  let unasked = case answered {
    [] -> unasked(state:, heard:)
    _ -> []
  }
  let #(state, effects) = take(state:, heard:, now_ms:)
  #(state, list.flatten([answered, unasked, effects]))
}

/// The lines for what happened to the bot that no command waits for. A character select nobody
/// asked for ends the run, as the bot can do nothing there.
fn unasked(state state: State, heard heard: Heard) -> List(Effect) {
  case heard {
    PartyLeft(reason:) -> [Print("party: left, " <> group_left(reason))]
    TradeResulted(result:, ended:) -> trade_unasked(state:, result:, ended:)
    AtCharacterSelect -> [
      Print("the server put the bot in character select"),
      Stop,
    ]
    _ -> []
  }
}

/// What became of the bot's trade after its commit was taken, or by the person's own doing: the
/// swap, the trade's end without one, or the bot's commit taken back, as a swap the server could
/// not make does (`trades_rule.not_swapped`).
fn trade_unasked(
  state state: State,
  result result: Int,
  ended ended: Bool,
) -> List(Effect) {
  use <- bool.guard(state.trade == None, [])
  let taken_back =
    trades_rule.code(trades_rule.uncommitted_code(own_side(state)))
  case ended {
    True ->
      case result == trades_rule.code(trades_rule.FinishedSuccess) {
        True -> [Print("trade: done, the goods moved")]
        False -> [Print("trade: ended, " <> numbered("trade_result", result))]
      }
    False if result == taken_back -> [
      Print(
        "trade: the bot's commit was taken back, "
        <> numbered("trade_result", result),
      ),
    ]
    False -> []
  }
}

fn take(
  state state: State,
  heard heard: Heard,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case heard {
    Whispered(from:, character_id:, text:) -> {
      use <- bool.guard(!is_near(state:, name: from), #(state, []))
      command(
        state: State(..state, near_character: Some(character_id)),
        text:,
        now_ms:,
      )
    }
    UnitShown(unit_id:, name:) -> #(shown(state:, unit_id:, name:), [])
    UnitRemoved(unit_id:) -> #(removed(state:, unit_id:), [])
    UnitMoved(unit_id:, server_time:, commands:) -> #(
      moved(state:, unit_id:, server_time:, commands:, now_ms:),
      [],
    )
    WorldChanged(world_id:, place:) -> #(entered(state:, world_id:, place:), [])
    ControlGranted(echo_value:) -> granted(state:, echo_value:)
    MailboxShown(unit_id:, place:) -> #(
      State(..state, mailboxes: dict.insert(state.mailboxes, unit_id, place)),
      [],
    )
    PartyInvited(invited:) -> {
      let inviter =
        list.drop(invited.members, invited.inviter_index) |> list.first
      case inviter {
        Ok(member) -> {
          use <- bool.guard(!is_near(state:, name: member.name), #(state, []))
          #(state, accepted(AcceptParty(invited.invite_id), "party"))
        }
        Error(Nil) -> #(state, [])
      }
    }
    GuildInvited(invite:) -> {
      use <- bool.guard(
        !is_near(state:, name: invite.inviter_name),
        #(state, []),
      )
      #(state, accepted(AcceptGuild, "guild"))
    }
    TradeInvited(inviter_unit_id:) -> {
      use <- bool.guard(state.near_unit != Some(inviter_unit_id), #(state, []))
      // 0x018C names no invite, so an accept that crosses the person's withdrawal takes the
      // invite the server holds by then, as the client's would (`character/trade/trade`).
      let trade = Trade(side: trades_rule.Invited, open: False)
      #(State(..state, trade: Some(trade)), accepted(AcceptTrade, "trade"))
    }
    FriendInvited(invites:) -> #(
      state,
      invites
        |> list.filter(fn(invite) {
          is_near(state:, name: invite.character_name)
        })
        |> list.flat_map(fn(invite) {
          accepted(AcceptFriend(invite.invite_id), "friend")
        }),
    )
    PartyJoined(group_id:) -> #(State(..state, party: Some(group_id)), [])
    PartyLeft(..) -> #(State(..state, party: None), [])
    GuildHeld(guild:) -> #(listed(state:, guilds: [guild]), [])
    GuildsListed(guilds:) -> #(listed(state:, guilds:), [])
    GuildGone(guild_id:) -> #(
      State(..state, guild: unless(state.guild, guild_id)),
      [],
    )
    ChannelJoined(channel_id:, ..) -> #(
      State(..state, channel: Some(channel_id)),
      [],
    )
    ChannelLeft(channel_id:) -> #(
      State(..state, channel: unless(state.channel, channel_id)),
      [],
    )
    TradeResulted(result:, ended:) -> #(traded(state:, result:, ended:), [])
    ItemHeld(item_guid:, item_id:, location:) -> #(
      State(
        ..state,
        items: dict.insert(state.items, item_guid, #(item_id, location)),
      ),
      [],
    )
    ItemGone(item_guid:) -> #(
      State(..state, items: dict.delete(state.items, item_guid)),
      [],
    )
    MailsListed(mails:) -> #(
      State(
        ..state,
        mails: list.fold(mails, state.mails, fn(held, mail) {
          dict.insert(held, mail.mail_id, mail)
        }),
      ),
      [],
    )
    MailGone(mail_id:) -> #(
      State(..state, mails: dict.delete(state.mails, mail_id)),
      [],
    )
    CreditsChanged(kind:, total:) if kind == credits_kind -> #(
      State(..state, credits: Some(total)),
      [],
    )
    MailAnswered(answer:) if answer.result == 0 && answer.action == pay_action -> #(
      changed_mail(state:, mail_id: answer.mail_id, change: fn(mail) {
        MailEntry(..mail, cash_on_delivery_amount: 0)
      }),
      [],
    )
    MailAnswered(answer:)
      if answer.result == 0 && answer.action == take_credits_action
    -> #(
      changed_mail(state:, mail_id: answer.mail_id, change: fn(mail) {
        MailEntry(..mail, gift_amount: 0)
      }),
      [],
    )
    MailItemAnswered(answer:) if answer.result == 0 -> #(
      changed_mail(state:, mail_id: answer.mail_id, change: fn(mail) {
        let #(before, from) = list.split(mail.attachments, at: answer.position)
        MailEntry(..mail, attachments: list.append(before, list.drop(from, 1)))
      }),
      [],
    )
    ConnectionEnded -> #(
      State(..state, waiting: []),
      list.map(state.waiting, unanswered),
    )
    Tick -> tick(state:, now_ms:)
    PartyInviteAnswered(..)
    | PartyRefused(..)
    | TradeItemShown(..)
    | TradeMoneyShown(..)
    | LineAccepted(..)
    | LineRefused(..)
    | SystemLine(..)
    | ChannelJoinRefused(..)
    | CreditsChanged(..)
    | MailAnswered(..)
    | MailItemAnswered(..)
    | CampStarted
    | AtCharacterSelect -> #(state, [])
  }
}

/// Whether the name is the named character's, in any case, as names are unique in any case.
fn is_near(state state: State, name name: String) -> Bool {
  string.lowercase(name) == string.lowercase(state.near)
}

/// Accepts an invite of the named character and says so.
fn accepted(accept: Action, kind: String) -> List(Effect) {
  [Do(accept), Print(kind <> " invite: accepting")]
}

/// Holds the guild among those the bot is listed in; its circles and teams are passed over.
fn listed(state state: State, guilds guilds: List(GuildData)) -> State {
  let held =
    list.filter(guilds, fn(guild) {
      guild.guild_type == guild_kind.guild.guild_type
    })
    |> list.last
  case held {
    Ok(guild) -> State(..state, guild: Some(guild.guild_id))
    Error(Nil) -> state
  }
}

fn shown(state state: State, unit_id unit_id: Int, name name: String) -> State {
  let state =
    State(
      ..state,
      following: follow.shown(following: state.following, unit_id:, name:),
    )
  case name == state.own, is_near(state:, name:) {
    True, _ -> State(..state, own_unit: Some(unit_id))
    False, True -> State(..state, near_unit: Some(unit_id))
    False, False -> state
  }
}

fn removed(state state: State, unit_id unit_id: Int) -> State {
  State(
    ..state,
    near_unit: unless(state.near_unit, unit_id),
    mailboxes: dict.delete(state.mailboxes, unit_id),
    following: follow.removed(following: state.following, unit_id:),
  )
}

/// The followed unit's moves wait to be walked; the bot's own say where the server has it.
fn moved(
  state state: State,
  unit_id unit_id: Int,
  server_time server_time: Int,
  commands commands: List(RelayedMovement),
  now_ms now_ms: Int,
) -> State {
  let place = case state.own_unit == Some(unit_id) {
    True -> list.fold(commands, state.place, game_client.last_position)
    False -> state.place
  }
  let following =
    follow.moved(
      following: state.following,
      unit_id:,
      server_time:,
      commands:,
      elapsed_ms: now_ms,
    )
  State(..state, place:, following:)
}

/// The bot after a 0x00AD: the units, mailboxes and walk of the world before are gone, and it
/// stands at `place`. The entry's code reports the login's terrain; every later world owes its
/// report to the next 0x0636, without which the server drops the bot's moves. No message carries
/// the zone, so it is the one a `!go` named for the world, or else the last one reported.
fn entered(
  state state: State,
  world_id world_id: Int,
  place place: #(Float, Float, Float),
) -> State {
  let #(zone, owed) = case state.world, state.named {
    None, _ -> #(state.zone, [])
    Some(_), Some(#(world, zone)) if world == world_id -> #(zone, [
      Do(ReportTerrain(zone)),
    ])
    Some(_), _ -> #(state.zone, [
      Do(ReportTerrain(state.zone)),
      Print(
        "world "
        <> int.to_string(world_id)
        <> ": the zone is not known, so zone "
        <> int.to_string(state.zone)
        <> " is reported; !go with five numbers (world, zone, x, y, z) names the zone",
      ),
    ])
  }
  State(
    ..state,
    world: Some(world_id),
    zone:,
    owed:,
    place:,
    near_unit: None,
    mailboxes: dict.new(),
    following: follow.new(near: state.near, delay_ms: follow_delay_ms),
  )
}

/// The answer to a 0x0636, which gives the bot control after the server has placed it. What
/// waits to be walked was for where it stood before, so it is dropped and the same unit followed.
fn granted(
  state state: State,
  echo_value echo_value: Int,
) -> #(State, List(Effect)) {
  let following = case state.following.unit_id {
    Some(unit_id) ->
      follow.shown(following: state.following, unit_id:, name: state.near)
    None -> state.following
  }
  #(State(..state, owed: [], following:), [
    Do(EchoControl(echo_value)),
    ..state.owed
  ])
}

/// The bot's copy of a mail after an answer of success, which the server follows with no new
/// entry, so the next `pay` or `take` picks what is left.
fn changed_mail(
  state state: State,
  mail_id mail_id: Int,
  change change: fn(MailEntry) -> MailEntry,
) -> State {
  case dict.get(state.mails, mail_id) {
    Ok(mail) ->
      State(..state, mails: dict.insert(state.mails, mail_id, change(mail)))
    Error(Nil) -> state
  }
}

/// What is held, none when it is the one that went.
fn unless(held: Option(Int), gone: Int) -> Option(Int) {
  use <- bool.guard(held == Some(gone), None)
  held
}

fn traded(state state: State, result result: Int, ended ended: Bool) -> State {
  let accepted = trades_rule.code(trades_rule.PlayerAcceptedInvite)
  case ended, result == accepted {
    True, _ -> State(..state, trade: None)
    False, True ->
      State(
        ..state,
        trade: option.map(state.trade, fn(trade) { Trade(..trade, open: True) }),
      )
    False, False -> state
  }
}

/// Sends each replay of the named character's walk whose time has come, and gives up on each
/// command past its wait.
fn tick(state state: State, now_ms now_ms: Int) -> #(State, List(Effect)) {
  let #(state, moves) = walked(state:, now_ms:, moves: [])
  let #(late, waiting) =
    list.partition(state.waiting, fn(waiting) { now_ms >= waiting.deadline_ms })
  #(State(..state, waiting:), list.append(moves, list.map(late, unanswered)))
}

fn unanswered(waiting: Waiting) -> Effect {
  Print(waiting.command <> ": no answer")
}

fn walked(
  state state: State,
  now_ms now_ms: Int,
  moves moves: List(Effect),
) -> #(State, List(Effect)) {
  case follow.take_due(following: state.following, elapsed_ms: now_ms) {
    Ok(#(commands, following)) ->
      walked(
        state: State(
          ..state,
          following:,
          place: stood_after(place: state.place, commands:),
        ),
        now_ms:,
        moves: [Do(Move(commands)), ..moves],
      )
    Error(Nil) -> #(state, list.reverse(moves))
  }
}

/// Where the bot stands after it sends these commands: at its last position command.
fn stood_after(
  place place: #(Float, Float, Float),
  commands commands: List(MovementCommand),
) -> #(Float, Float, Float) {
  list.fold(commands, place, fn(place, command) {
    case command {
      movement_command.Position(at) -> game_client.standing(at)
      _ -> place
    }
  })
}

// ---- the commands ----

/// The command a whisper of the named character holds: a word and its arguments.
fn command(
  state state: State,
  text text: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let text = string.trim(text)
  let #(word, rest) = first_word(text)
  let word = string.lowercase(word)
  let start = fn(state, action, await) {
    started(state:, command: word, action:, await:, now_ms:)
  }
  let line = fn(channel, id) {
    spoken(state:, word:, channel:, id:, text: rest, await: LineAnswer, now_ms:)
  }
  let in_trade = fn(action, await) {
    case state.trade {
      Some(_) -> start(state, action, await)
      None -> say(state, word, "no trade is open")
    }
  }
  case word, words(rest) {
    "invite", [] -> start(state, InviteToParty(state.near), InviteAnswer)
    "leave", [] ->
      case state.party {
        Some(group_id) -> start(state, LeaveParty(group_id), LeaveAnswer)
        None -> say(state, word, "not in a party")
      }
    "say", [_, ..] -> line(chat_channel.Say, 0)
    "psay", [_, ..] -> line(chat_channel.Party, 0)
    // With no guild the server refuses the line.
    "gsay", [_, ..] -> line(chat_channel.Guild, option.unwrap(state.guild, 0))
    "osay", [_, ..] ->
      line(chat_channel.GuildOfficer, option.unwrap(state.guild, 0))
    "say", [] | "psay", [] | "gsay", [] | "osay", [] ->
      usage(state, word, word <> " <text>")
    "channel", _ -> channel_command(state:, rest:, now_ms:)
    "offer", arguments ->
      case list.map(arguments, whole) {
        [Ok(item_id), Ok(credits)] -> offer(state:, item_id:, credits:, now_ms:)
        _ -> usage(state, word, "offer <item> <credits>")
      }
    "confirm", [] -> in_trade(ConfirmTrade, Committed)
    "cancel", [] -> in_trade(CancelTrade, Cancelled)
    "mail", arguments ->
      case list.map(arguments, whole), list.last(arguments) {
        [Ok(credits), Ok(item_id)], _ ->
          mail(state:, gift: credits, cod: 0, item_id:, now_ms:)
        [Ok(credits), Ok(item_id), _], Ok("cod") ->
          mail(state:, gift: 0, cod: credits, item_id:, now_ms:)
        _, _ -> usage(state, word, "mail <credits> <item> [cod]")
      }
    "pay", [] ->
      held_mail(
        state:,
        word:,
        takes: fn(mail) { mail.cash_on_delivery_amount > 0 },
        sends: fn(mail) {
          Ok(#(PayMail(mail.mail_id, mailbox(state)), Paid(mail.mail_id)))
        },
        now_ms:,
      )
    "return", [] ->
      held_mail(
        state:,
        word:,
        takes: fn(_) { True },
        sends: fn(mail) {
          Ok(#(ReturnMail(mail.mail_id), Returned(mail.mail_id)))
        },
        now_ms:,
      )
    "take", [] ->
      held_mail(
        state:,
        word:,
        takes: fn(mail) { mail.attachments != [] || mail.gift_amount > 0 },
        sends: fn(mail) {
          use <- bool.guard(
            mail.cash_on_delivery_amount > 0,
            Error("not paid yet"),
          )
          Ok(#(
            TakeMail(mail.mail_id, mailbox(state)),
            Taken(
              mail.mail_id,
              items: list.length(mail.attachments),
              credits_due: mail.gift_amount > 0,
            ),
          ))
        },
        now_ms:,
      )
    "camp", [] -> start(state, Camp, CampCounting)
    "!" <> _, _ -> development(state:, word:, text:, now_ms:)
    _, _ -> say(state, word, "unknown command")
  }
}

fn first_word(text: String) -> #(String, String) {
  case string.split_once(text, " ") {
    Ok(#(word, rest)) -> #(word, string.trim(rest))
    Error(Nil) -> #(text, "")
  }
}

fn words(text: String) -> List(String) {
  string.split(text, " ") |> list.filter(fn(word) { word != "" })
}

/// A whole number of 0 or more.
fn whole(text: String) -> Result(Int, Nil) {
  case int.parse(text) {
    Ok(number) if number >= 0 -> Ok(number)
    Ok(_) | Error(Nil) -> Error(Nil)
  }
}

fn say(state: State, word: String, what: String) -> #(State, List(Effect)) {
  #(state, [Print(word <> ": " <> what)])
}

fn usage(state: State, word: String, form: String) -> #(State, List(Effect)) {
  say(state, word, "usage: " <> form)
}

/// Sends the command's message and waits for its answer.
fn started(
  state state: State,
  command command: String,
  action action: Action,
  await await: Await,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  awaited(state:, command:, await:, effects: [Do(action)], now_ms:)
}

/// Sends what the command sends and waits for its answer, or says why it is not sent: one
/// command of a family waits at a time, so no command takes another's answer.
fn awaited(
  state state: State,
  command command: String,
  await await: Await,
  effects effects: List(Effect),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case list.find(state.waiting, blocks(_, await:)) {
    Ok(earlier) ->
      say(
        state,
        command,
        "not sent, " <> earlier.command <> " has no answer yet",
      )
    Error(Nil) -> {
      let deadline_ms = deadline(waits: state.waits, await:, now_ms:)
      let waiting = Waiting(command:, await:, deadline_ms:)
      #(State(..state, waiting: list.append(state.waiting, [waiting])), effects)
    }
  }
}

/// Whether the waiting command holds back one that would wait for `await`. A cancel goes past
/// an offer or a commit: the end of the trade answers them all.
fn blocks(waiting: Waiting, await await: Await) -> Bool {
  case await, waiting.await {
    Cancelled, TradeOpened(..)
    | Cancelled, TradeShown(..)
    | Cancelled, Committed
    -> False
    _, _ -> {
      let family_of = family(await)
      option.is_some(family_of) && family_of == family(waiting.await)
    }
  }
}

/// The family of the commands that wait for this; none for one whose answer names it, or that
/// is answered in order.
fn family(await: Await) -> Option(Family) {
  case await {
    InviteAnswer | LeaveAnswer -> Some(PartyCommand)
    TradeOpened(..) | TradeShown(..) | Committed | Cancelled ->
      Some(TradeCommand)
    Sent(..) | Paid(..) | Returned(..) | Taken(..) -> Some(MailCommand)
    JoinAnswer(..) | MakeAnswer(..) | ChannelLeftAnswer(..) ->
      Some(ChannelCommand)
    LineAnswer(..) | DevAnswer(..) | CampCounting | CampOver -> None
  }
}

fn deadline(waits waits: Waits, await await: Await, now_ms now_ms: Int) -> Int {
  case await {
    TradeOpened(..) -> now_ms + waits.accept_ms
    _ -> now_ms + waits.answer_ms
  }
}

/// A line on a chat channel, under the next chat message id, as the client counts from 1,
/// which waits for what `await` makes of that id.
fn spoken(
  state state: State,
  word word: String,
  channel channel: chat_channel.ChannelType,
  id id: Int,
  text text: String,
  await await: fn(Int) -> Await,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let number = state.lines + 1
  started(
    state: State(..state, lines: number),
    command: word,
    action: Speak(chat_channel.id(channel), id, text, number),
    await: await(number),
    now_ms:,
  )
}

/// A development command is said on Say as it was whispered, which the server answers with a
/// System line when its development commands are on. A `!go` of five numbers names the zone of
/// the world it goes to, which `entered` reports when the server takes the bot there.
fn development(
  state state: State,
  word word: String,
  text text: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let named = case word, words(text) {
    "!go", [_, world, zone, _, _, _] ->
      case whole(world), whole(zone) {
        Ok(world), Ok(zone) -> Some(#(world, zone))
        _, _ -> state.named
      }
    _, _ -> state.named
  }
  spoken(
    state: State(..state, named:),
    word:,
    channel: chat_channel.Say,
    id: 0,
    text:,
    await: DevAnswer,
    now_ms:,
  )
}

fn channel_command(
  state state: State,
  rest rest: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(sub, rest) = first_word(rest)
  let sub = string.lowercase(sub)
  let command = "channel " <> sub
  let meant = case sub {
    "make" -> MakeAnswer
    _ -> JoinAnswer
  }
  case sub, words(rest) {
    "make", [name] | "join", [name] ->
      join(state:, command:, name:, password: "", meant:, now_ms:)
    "make", [name, password] | "join", [name, password] ->
      join(state:, command:, name:, password:, meant:, now_ms:)
    "make", _ | "join", _ ->
      usage(state, command, command <> " <name> [password]")
    "say", [_, ..] ->
      case state.channel {
        Some(id) ->
          spoken(
            state:,
            word: command,
            channel: chat_channel.Custom,
            id:,
            text: rest,
            await: LineAnswer,
            now_ms:,
          )
        None -> say(state, command, "not in a channel")
      }
    "say", [] -> usage(state, command, command <> " <text>")
    "leave", [] ->
      case state.channel {
        Some(id) ->
          started(
            state:,
            command:,
            action: LeaveChannel(id),
            await: ChannelLeftAnswer(id),
            now_ms:,
          )
        None -> say(state, command, "not in a channel")
      }
    _, _ -> usage(state, "channel", "channel make|join|say|leave")
  }
}

/// A join, which makes the channel when there is none, under the next command number.
fn join(
  state state: State,
  command command: String,
  name name: String,
  password password: String,
  meant meant: fn(String) -> Await,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let number = state.joins + 1
  started(
    state: State(..state, joins: number),
    command:,
    action: JoinChannel(name, password, number),
    await: meant(name),
    now_ms:,
  )
}

/// The lowest-numbered stack of the item in the bag, none for item 0.
fn stack(state state: State, item_id item_id: Int) -> Result(Option(Int), Nil) {
  use <- bool.guard(item_id == 0, Ok(None))
  dict.filter(state.items, fn(_, held) { held == #(item_id, inventory.in_bags) })
  |> dict.keys
  |> list.sort(int.compare)
  |> list.first
  |> result.map(Some)
}

fn no_item(state: State, word: String, item_id: Int) -> #(State, List(Effect)) {
  say(state, word, "no item " <> int.to_string(item_id) <> " in the bag")
}

/// Offers in the trade the bot holds, or invites the named character first.
fn offer(
  state state: State,
  item_id item_id: Int,
  credits credits: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let word = "offer"
  case stack(state:, item_id:), state.trade, state.near_unit {
    Error(Nil), _, _ -> no_item(state, word, item_id)
    Ok(item_guid), Some(Trade(open: True, ..)), _ ->
      case offered(item_guid:, credits:) {
        #(_, []) -> say(state, word, "nothing to offer")
        #(await, effects) ->
          awaited(state:, command: word, await:, effects:, now_ms:)
      }
    Ok(item_guid), Some(Trade(open: False, ..)), _ ->
      awaited(
        state:,
        command: word,
        await: TradeOpened(item_guid:, credits:),
        effects: [],
        now_ms:,
      )
    Ok(item_guid), None, Some(unit_id) ->
      started(
        state: State(
          ..state,
          trade: Some(Trade(side: trades_rule.Inviter, open: False)),
        ),
        command: word,
        action: InviteToTrade(unit_id),
        await: TradeOpened(item_guid:, credits:),
        now_ms:,
      )
    Ok(_), None, None -> say(state, word, state.near <> " is not in sight")
  }
}

/// What an offer sends into the open trade, and what it then waits to be shown.
fn offered(
  item_guid item_guid: Option(Int),
  credits credits: Int,
) -> #(Await, List(Effect)) {
  let money = case credits {
    0 -> None
    _ -> Some(credits)
  }
  let effects =
    option.values([
      option.map(item_guid, fn(guid) { Do(OfferItem(guid)) }),
      option.map(money, fn(amount) { Do(OfferCredits(amount)) }),
    ])
  #(TradeShown(item_guid:, credits: money), effects)
}

fn mail(
  state state: State,
  gift gift: Int,
  cod cod: Int,
  item_id item_id: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  // A swap that ends lowers the credits too, which would read as the send's payment.
  use <- bool.guard(
    option.is_some(state.trade),
    say(state, "mail", "a trade is open"),
  )
  case stack(state:, item_id:) {
    Ok(item_guid) ->
      started(
        state:,
        command: "mail",
        action: SendMail(state.near, gift, cod, item_guid, mailbox(state)),
        await: Sent(gift),
        now_ms:,
      )
    Error(Nil) -> no_item(state, "mail", item_id)
  }
}

/// The mailbox the bot stands nearest, 0 (none) when it sees none: the server refuses what
/// needs one.
fn mailbox(state: State) -> Int {
  dict.to_list(state.mailboxes)
  |> list.sort(fn(a, b) {
    float.compare(
      squared_distance(state.place, a.1),
      squared_distance(state.place, b.1),
    )
  })
  |> list.first
  |> result.map(fn(nearest) { nearest.0 })
  |> result.unwrap(0)
}

fn squared_distance(
  a: #(Float, Float, Float),
  b: #(Float, Float, Float),
) -> Float {
  let across = a.0 -. b.0
  let up = a.1 -. b.1
  let along = a.2 -. b.2
  across *. across +. up *. up +. along *. along
}

/// Sends what `sends` makes of the newest mail of the named character that `takes` takes.
fn held_mail(
  state state: State,
  word word: String,
  takes takes: fn(MailEntry) -> Bool,
  sends sends: fn(MailEntry) -> Result(#(Action, Await), String),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let newest =
    dict.values(state.mails)
    |> list.filter(fn(mail) {
      Some(mail.sender_character_id) == state.near_character && takes(mail)
    })
    |> list.sort(fn(a, b) { int.compare(b.mail_id, a.mail_id) })
    |> list.first
  case newest {
    Ok(mail) ->
      case sends(mail) {
        Ok(#(action, await)) ->
          started(state:, command: word, action:, await:, now_ms:)
        Error(why) -> say(state, word, why)
      }
    Error(Nil) -> say(state, word, "no such mail from " <> state.near)
  }
}

// ---- the answers ----

/// Ends, or moves on, the waiting commands that what was heard answers: all the trade's when it
/// ends the trade, and else the first.
fn answer_waiting(
  state state: State,
  heard heard: Heard,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case heard {
    TradeResulted(result:, ended: True) -> trade_over(state:, result:)
    _ -> answer_first(state:, heard:, now_ms:)
  }
}

/// A result that ends the trade answers every trade command that waits, as none of them gets
/// another answer.
fn trade_over(
  state state: State,
  result result: Int,
) -> #(State, List(Effect)) {
  let #(of_trade, waiting) =
    list.partition(state.waiting, fn(waiting) {
      family(waiting.await) == Some(TradeCommand)
    })
  let lines =
    list.map(of_trade, fn(waiting) {
      let meant = case waiting.await {
        Cancelled -> Some(trades_rule.PlayerCanceled)
        Committed -> Some(trades_rule.FinishedSuccess)
        _ -> None
      }
      let text = case option.map(meant, trades_rule.code) == Some(result) {
        True -> "passed"
        False -> numbered("trade_result", result)
      }
      Print(waiting.command <> ": " <> text)
    })
  #(State(..state, waiting:), lines)
}

fn answer_first(
  state state: State,
  heard heard: Heard,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(before, from) =
    list.split_while(state.waiting, fn(waiting) {
      result.is_error(answer(state:, await: waiting.await, heard:))
    })
  case from {
    [] -> #(state, [])
    [waiting, ..after] ->
      case answer(state:, await: waiting.await, heard:) {
        Error(Nil) -> #(state, [])
        Ok(Still(await:, effects:)) -> {
          // A new thing waited for gets its own wait.
          let deadline_ms = case await == waiting.await {
            True -> waiting.deadline_ms
            False -> deadline(waits: state.waits, await:, now_ms:)
          }
          let next = Waiting(..waiting, await:, deadline_ms:)
          #(
            State(..state, waiting: list.flatten([before, [next], after])),
            effects,
          )
        }
        Ok(Done(text:)) ->
          ended(
            State(..state, waiting: list.append(before, after)),
            waiting,
            text,
          )
      }
  }
}

fn ended(
  state: State,
  waiting: Waiting,
  text: String,
) -> #(State, List(Effect)) {
  let line = Print(waiting.command <> ": " <> text)
  case waiting.await {
    CampOver -> #(state, [line, Stop])
    _ -> #(state, [line])
  }
}

/// What the thing heard says to a command that waits for `await`; `Error(Nil)` when it says
/// nothing to it.
fn answer(
  state state: State,
  await await: Await,
  heard heard: Heard,
) -> Result(Answer, Nil) {
  case await, heard {
    InviteAnswer, PartyInviteAnswered(answer:) ->
      case is_near(state:, name: answer.name), answer.result {
        True, group_result.Sent -> Ok(passed)
        True, result ->
          Ok(
            Done(numbered("group_invite_result", group_result.to_value(result))),
          )
        False, _ -> Error(Nil)
      }
    LeaveAnswer, PartyLeft(reason:) ->
      case reason {
        group_remove_reason.Left | group_remove_reason.Disband -> Ok(passed)
        _ -> Ok(Done(group_left(reason)))
      }
    LeaveAnswer, PartyRefused(result: group_action_result.LeaveSuccess) ->
      Error(Nil)
    LeaveAnswer, PartyRefused(result:) ->
      Ok(
        Done(numbered(
          "group_operation_result",
          group_action_result.to_value(result),
        )),
      )
    LineAnswer(number), LineAccepted(chat_message_id:)
      if number == chat_message_id
    -> Ok(passed)
    LineAnswer(number), LineRefused(chat_message_id:, result:)
    | DevAnswer(number), LineRefused(chat_message_id:, result:)
      if number == chat_message_id
    -> Ok(Done(numbered("chat_result", chat_channel_result.to_value(result))))
    DevAnswer(..), SystemLine(text:) -> Ok(Done(text))
    JoinAnswer(wanted), ChannelJoined(name:, ..) ->
      same_channel(wanted, name, passed)
    MakeAnswer(wanted), ChannelJoined(name:, flags:, ..) -> {
      let made = case int.bitwise_and(flags, owner_flag) {
        0 -> Done("joined, not made")
        _ -> passed
      }
      same_channel(wanted, name, made)
    }
    JoinAnswer(wanted), ChannelJoinRefused(name:, result:)
    | MakeAnswer(wanted), ChannelJoinRefused(name:, result:)
    ->
      same_channel(
        wanted,
        name,
        Done(numbered(
          "chat_channel_join_failed",
          chat_channel_result.to_value(result),
        )),
      )
    ChannelLeftAnswer(wanted), ChannelLeft(channel_id:)
      if wanted == channel_id
    -> Ok(passed)
    TradeOpened(item_guid:, credits:), TradeResulted(result:, ..) -> {
      use <- bool.guard(
        result != trades_rule.code(trades_rule.PlayerAcceptedInvite),
        Ok(Done(numbered("trade_result", result))),
      )
      case offered(item_guid:, credits:) {
        #(_, []) -> Ok(passed)
        #(await, effects) -> Ok(Still(await:, effects:))
      }
    }
    TradeShown(item_guid: Some(wanted), credits:),
      TradeItemShown(owner_unit_id:, item_guid:)
      if wanted == item_guid
    -> own_shown(state:, owner_unit_id:, item_guid: None, credits:)
    TradeShown(item_guid:, credits: Some(wanted)),
      TradeMoneyShown(owner_unit_id:, amount:)
      if wanted == amount
    -> own_shown(state:, owner_unit_id:, item_guid:, credits: None)
    TradeShown(..), TradeResulted(result:, ..) -> trade_refused(state, result)
    Committed, TradeResulted(result:, ..) ->
      case result == committed(own_side(state)) {
        True -> Ok(passed)
        False -> trade_refused(state, result)
      }
    Sent(gift), CreditsChanged(kind:, total:) if kind == credits_kind ->
      case state.credits {
        Some(held) if total < held && held - total >= gift -> Ok(passed)
        Some(_) | None -> Error(Nil)
      }
    Sent(..), MailAnswered(answer:) if answer.action == mail_rule.send_action ->
      Ok(Done(numbered("mail_result", answer.result)))
    Paid(mail_id), MailAnswered(answer:)
      if answer.action == pay_action && answer.mail_id == mail_id
    ->
      case answer.result {
        0 -> Ok(passed)
        result -> Ok(Done(numbered("mail_result", result)))
      }
    Returned(mail_id), MailGone(mail_id: gone) if mail_id == gone -> Ok(passed)
    Returned(mail_id), MailAnswered(answer:)
      if answer.action == return_action
      && answer.mail_id == mail_id
      && answer.result != 0
    -> Ok(Done(numbered("mail_result", answer.result)))
    Taken(mail_id, items, _), MailAnswered(answer:)
      if answer.action == take_credits_action && answer.mail_id == mail_id
    ->
      case answer.result {
        0 -> Ok(taken(mail_id:, items:, credits_due: False))
        result -> Ok(Done(numbered("mail_result", result)))
      }
    Taken(mail_id, items, credits_due), MailItemAnswered(answer:)
      if answer.mail_id == mail_id
    ->
      case answer.result {
        0 -> Ok(taken(mail_id:, items: items - 1, credits_due:))
        result -> Ok(Done(numbered("mail_item_result", result)))
      }
    CampCounting, CampStarted ->
      Ok(Still(await: CampOver, effects: [Do(FinishCamp)]))
    CampOver, AtCharacterSelect -> Ok(passed)
    _, _ -> Error(Nil)
  }
}

fn same_channel(
  wanted: String,
  name: String,
  answer: Answer,
) -> Result(Answer, Nil) {
  use <- bool.guard(
    string.lowercase(wanted) != string.lowercase(name),
    Error(Nil),
  )
  Ok(answer)
}

/// The bot's own offer shown back; what the partner offers says nothing to the command.
fn own_shown(
  state state: State,
  owner_unit_id owner_unit_id: Int,
  item_guid item_guid: Option(Int),
  credits credits: Option(Int),
) -> Result(Answer, Nil) {
  use <- bool.guard(state.own_unit != Some(owner_unit_id), Error(Nil))
  case item_guid, credits {
    None, None -> Ok(passed)
    _, _ -> Ok(Still(await: TradeShown(item_guid:, credits:), effects: []))
  }
}

/// A result the server sent, by its message and its number.
fn numbered(message: String, result: Int) -> String {
  message <> " " <> int.to_string(result)
}

/// The bot's side of its trade; with none, the inviter's.
fn own_side(state: State) -> trades_rule.Party {
  case state.trade {
    Some(trade) -> trade.side
    None -> trades_rule.Inviter
  }
}

/// The result that says this side committed.
fn committed(side: trades_rule.Party) -> Int {
  case side {
    trades_rule.Inviter -> trades_rule.code(trades_rule.InitiatorCommitted)
    trades_rule.Invited -> trades_rule.code(trades_rule.TargetCommitted)
  }
}

/// A trade result that does not end the trade and refuses what the bot did. The partner's own
/// commit and its taking back say nothing of it, and the invite's acceptance answers only an
/// offer that waits for it.
fn trade_refused(state: State, result: Int) -> Result(Answer, Nil) {
  let partner = case own_side(state) {
    trades_rule.Inviter -> trades_rule.Invited
    trades_rule.Invited -> trades_rule.Inviter
  }
  use <- bool.guard(
    result == committed(partner)
      || result == trades_rule.code(trades_rule.uncommitted_code(partner))
      || result == trades_rule.code(trades_rule.PlayerAcceptedInvite),
    Error(Nil),
  )
  Ok(Done(numbered("trade_result", result)))
}

/// What a take waits for after one more answer of success.
fn taken(
  mail_id mail_id: Int,
  items items: Int,
  credits_due credits_due: Bool,
) -> Answer {
  use <- bool.guard(items <= 0 && !credits_due, passed)
  Still(await: Taken(mail_id:, items:, credits_due:), effects: [])
}

/// Why the server says the bot left its party, by the 0x042D's reason.
fn group_left(reason: GroupRemoveReason) -> String {
  numbered("group_left", group_remove_reason.to_value(reason))
}
