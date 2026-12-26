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

import bots/sitting_bot/follow.{type Following}
import genesis_prime/character/item/inventory
import genesis_prime/character/mail/mail as mail_rule
import genesis_prime/data/kind/guild_kind
import genesis_prime/data/message/chat_channel_result.{type ChatChannelResult}
import genesis_prime/data/message/float32
import genesis_prime/data/message/friendship_invite.{type FriendshipInvite}
import genesis_prime/data/message/group_action_result.{type GroupActionResult}
import genesis_prime/data/message/group_invite_result.{type GroupInviteResult}
import genesis_prime/data/message/group_invited.{type GroupInvited}
import genesis_prime/data/message/group_remove_reason.{type GroupRemoveReason}
import genesis_prime/data/message/group_result
import genesis_prime/data/message/guild_data.{type GuildData}
import genesis_prime/data/message/guild_invite.{type GuildInvite}
import genesis_prime/data/message/mail_entry.{type MailEntry}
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

/// The waits the tool runs with: its own choices.
pub const default_waits = Waits(answer_ms: 10_000, accept_ms: 60_000)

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
  ChannelLeftAnswer(channel_id: Int)
  /// The trade's open, after which the bot offers these.
  TradeOpened(item_guid: Option(Int), credits: Int)
  /// The bot's own stack and credits shown back to it; `None` is shown already or not offered.
  TradeShown(item_guid: Option(Int), credits: Option(Int))
  Committed
  Cancelled
  Sent
  Paid(mail_id: Int)
  Returned(mail_id: Int)
  /// The answers left: one for each item of the mail and one for its credits.
  Taken(mail_id: Int, left: Int)
  CampCounting
  CampOver
}

/// A command that has no answer yet, with the word the person used and when it gives up.
type Waiting {
  Waiting(command: String, await: Await, deadline_ms: Int)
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
    /// The WorldZone the bot last reported its terrain for.
    zone: Int,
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
    zone:,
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
/// answered first, by what the bot held before this was heard, and then what was heard is taken.
pub fn heard(
  state: State,
  heard: Heard,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, answered) = answer_waiting(state:, heard:, now_ms:)
  let #(state, effects) = take(state:, heard:, now_ms:)
  #(state, list.append(answered, effects))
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
      State(
        ..state,
        following: follow.moved(
          following: state.following,
          unit_id:,
          server_time:,
          commands:,
          elapsed_ms: now_ms,
        ),
      ),
      [],
    )
    WorldChanged(..) -> #(
      State(
        ..state,
        near_unit: None,
        mailboxes: dict.new(),
        following: follow.new(near: state.near, delay_ms: follow_delay_ms),
      ),
      [],
    )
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
    GuildHeld(guild:) -> #(State(..state, guild: Some(guild.guild_id)), [])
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
    | ControlGranted(..)
    | ConnectionEnded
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
  [Do(accept), Print(kind <> " invite: accepted")]
}

/// Holds the guild among those the bot is listed in; its circles and teams are passed over.
fn listed(state state: State, guilds guilds: List(GuildData)) -> State {
  let held =
    list.filter(guilds, fn(guild) { guild.guild_type == guild_kind.guild })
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
  let lines =
    list.map(late, fn(waiting) { Print(waiting.command <> ": no answer") })
  #(State(..state, waiting:), list.append(moves, lines))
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
      movement_command.Position(at) -> {
        let read = fn(bits) { float32.bits(bits) |> result.try(float32.value) }
        case read(at.x), read(at.y), read(at.z) {
          Ok(x), Ok(y), Ok(z) -> #(x, y, z)
          _, _, _ -> place
        }
      }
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
          #(PayMail(mail.mail_id, mailbox(state)), Paid(mail.mail_id))
        },
        now_ms:,
      )
    "return", [] ->
      held_mail(
        state:,
        word:,
        takes: fn(_) { True },
        sends: fn(mail) { #(ReturnMail(mail.mail_id), Returned(mail.mail_id)) },
        now_ms:,
      )
    "take", [] ->
      held_mail(
        state:,
        word:,
        takes: fn(mail) { goods(mail) > 0 },
        sends: fn(mail) {
          #(
            TakeMail(mail.mail_id, mailbox(state)),
            Taken(mail.mail_id, left: goods(mail)),
          )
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
  #(waiting_for(state:, command:, await:, now_ms:), [Do(action)])
}

fn waiting_for(
  state state: State,
  command command: String,
  await await: Await,
  now_ms now_ms: Int,
) -> State {
  let waiting =
    Waiting(
      command:,
      await:,
      deadline_ms: deadline(waits: state.waits, await:, now_ms:),
    )
  State(..state, waiting: list.append(state.waiting, [waiting]))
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
/// System line when its development commands are on.
fn development(
  state state: State,
  word word: String,
  text text: String,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  // A move by command leaves the walk behind, which would pull the bot back.
  let following = case word {
    "!go" -> follow.new(near: state.near, delay_ms: follow_delay_ms)
    _ -> state.following
  }
  spoken(
    state: State(..state, following:),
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
  case sub, words(rest) {
    "make", [name] | "join", [name] ->
      join(state:, command:, name:, password: "", now_ms:)
    "make", [name, password] | "join", [name, password] ->
      join(state:, command:, name:, password:, now_ms:)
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
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let number = state.joins + 1
  started(
    state: State(..state, joins: number),
    command:,
    action: JoinChannel(name, password, number),
    await: JoinAnswer(name),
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
    Ok(item_guid), Some(Trade(open: True, ..)), _ -> {
      let #(await, effects) = offered(item_guid:, credits:)
      #(waiting_for(state:, command: word, await:, now_ms:), effects)
    }
    Ok(item_guid), Some(Trade(open: False, ..)), _ -> #(
      waiting_for(
        state:,
        command: word,
        await: TradeOpened(item_guid:, credits:),
        now_ms:,
      ),
      [],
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
  case stack(state:, item_id:) {
    Ok(item_guid) ->
      started(
        state:,
        command: "mail",
        action: SendMail(state.near, gift, cod, item_guid, mailbox(state)),
        await: Sent,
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

/// The credits and items a mail holds, counted as the answers a take of it gets.
fn goods(mail: MailEntry) -> Int {
  list.length(mail.attachments)
  + case mail.gift_amount > 0 {
    True -> 1
    False -> 0
  }
}

/// Sends what `sends` makes of the newest mail of the named character that `takes` takes.
fn held_mail(
  state state: State,
  word word: String,
  takes takes: fn(MailEntry) -> Bool,
  sends sends: fn(MailEntry) -> #(Action, Await),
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
    Ok(mail) -> {
      let #(action, await) = sends(mail)
      started(state:, command: word, action:, await:, now_ms:)
    }
    Error(Nil) -> say(state, word, "no such mail from " <> state.near)
  }
}

// ---- the answers ----

/// Ends, or moves on, the first waiting command that what was heard answers.
fn answer_waiting(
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
    LeaveAnswer, PartyLeft(..) -> Ok(passed)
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
    JoinAnswer(wanted), ChannelJoinRefused(name:, result:) ->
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
      case
        result == committed(own_side(state))
        || result == trades_rule.code(trades_rule.FinishedSuccess)
      {
        True -> Ok(passed)
        False -> trade_refused(state, result)
      }
    Cancelled, TradeResulted(result:, ..) ->
      case result == trades_rule.code(trades_rule.PlayerCanceled) {
        True -> Ok(passed)
        False -> trade_refused(state, result)
      }
    Sent, CreditsChanged(..) -> Ok(passed)
    Sent, MailAnswered(answer:) if answer.action == mail_rule.send_action ->
      Ok(Done(numbered("mail_result", answer.result)))
    Paid(mail_id), MailAnswered(answer:) if answer.mail_id == mail_id ->
      case answer.result {
        0 -> Ok(passed)
        result -> Ok(Done(numbered("mail_result", result)))
      }
    Returned(mail_id), MailGone(mail_id: gone) if mail_id == gone -> Ok(passed)
    Returned(mail_id), MailAnswered(answer:)
      if answer.mail_id == mail_id && answer.result != 0
    -> Ok(Done(numbered("mail_result", answer.result)))
    Taken(mail_id, left), MailAnswered(answer:) if answer.mail_id == mail_id ->
      taken(mail_id:, left:, result: answer.result, named: "mail_result")
    Taken(mail_id, left), MailItemAnswered(answer:)
      if answer.mail_id == mail_id
    -> taken(mail_id:, left:, result: answer.result, named: "mail_item_result")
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

/// A trade result that refuses what the bot did. The partner's own commit and its taking back
/// say nothing of it.
fn trade_refused(state: State, result: Int) -> Result(Answer, Nil) {
  let partner = case own_side(state) {
    trades_rule.Inviter -> trades_rule.Invited
    trades_rule.Invited -> trades_rule.Inviter
  }
  use <- bool.guard(
    result == committed(partner)
      || result == trades_rule.code(trades_rule.uncommitted_code(partner)),
    Error(Nil),
  )
  Ok(Done(numbered("trade_result", result)))
}

fn taken(
  mail_id mail_id: Int,
  left left: Int,
  result result: Int,
  named named: String,
) -> Result(Answer, Nil) {
  case result, left {
    0, 1 -> Ok(passed)
    0, _ -> Ok(Still(await: Taken(mail_id, left: left - 1), effects: []))
    _, _ -> Ok(Done(numbered(named, result)))
  }
}
