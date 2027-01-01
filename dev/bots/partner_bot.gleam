//// The partner bot: a second character that does the other player's half of a live check when
//// the person it serves whispers to it, against a server that is already running.
////
//// ```
//// gleam run -m bots/partner_bot -- --near "<character name>" [--as "<bot character name>"] [--faction ID] [--ports STS,AUTH,GAME]
//// ```
////
//// The database is the one the server uses, from PGHOST, PGPORT, PGUSER, PGPASSWORD and
//// PGDATABASE. The bot is seated as the sitting bot seats its own (`bots/sitting_bot`
//// `seat_as`: an account and a character from `--as`, "Partner Bot" when not given, at the
//// named character's saved place). `--faction` is the named character's Faction2 id (166, the
//// Dominion, or 167, the Exiles; 167 for a new bot); it reads the client's tables. It walks
//// where the named character walks, 2 s behind, so it stays in reach to trade and at the
//// mailbox. Until that character first moves it stands at the saved place, which can be 60 s
//// old: take a few steps once it is in.
////
//// It runs until it is told to camp, the server puts it in character select, its connection
//// ends (a failure, with the reason) or it is killed. It prints one line for each command:
//// `passed`, what the server sent instead, `not sent` while an earlier command of the same
//// kind has no answer (a party, trade, mail or channel membership one; `cancel` goes past
//// `offer` and `confirm`), or `no answer`. With no command waiting it also prints a party
//// that ends, a trade that ends or is done, and its commit taken back.
////
//// The person whispers it one of these:
//// - `invite`: invites you to a party.
//// - `leave`: leaves the party.
//// - `say <text>`: says it aloud.
//// - `psay <text>`: says it to the party.
//// - `gsay <text>`: says it to the guild.
//// - `osay <text>`: says it to the guild's officers.
//// - `channel make <name> [password]`: makes a custom channel; of a name someone holds it
////   prints `joined, not made`.
//// - `channel join <name> [password]`: joins a custom channel.
//// - `channel say <text>`: speaks in the channel it joined last.
//// - `channel leave`: leaves that channel.
//// - `offer <item id> <credits>`: invites you to trade, if no trade is open, and offers both (0 for none).
//// - `confirm`: commits to the trade; `passed` says the commit was taken, and `trade: done` or
////   the commit taken back says whether the goods moved.
//// - `cancel`: cancels the trade.
//// - `mail <credits> <item id> [cod]`: mails you both (0 for no item); with `cod` the credits
////   are the price on delivery. Not while a trade is open.
//// - `pay`: pays your newest mail with a price on delivery (stand at a mailbox).
//// - `return`: returns your newest mail.
//// - `take`: takes what your newest mail with goods holds (stand at a mailbox); `pay` its
////   price on delivery first.
//// - `camp`: camps, and the run ends.
//// - `!<command> ...`: says a development command as its own (`!item`, `!currency`, `!go`).
////   After a `!go` it walks again at your next move. Give `!go` five numbers (World,
////   WorldZone, x, y, z) to take it to another world: by a WorldLocation2 id it does not
////   learn the zone, reports the one it had and says so.
////
//// Your party, guild, trade and friend invites are accepted with no whisper. Everyone else is
//// ignored.
////
//// ```
//// a frame ─▶ heard_in ─▶ partner_bot/rule.heard ─▶ Do(action) ─▶ the action modules ─▶ server
////                                               └▶ Print(line)
//// ```
////
//// This is the shell: it decodes, sends and prints, and the rule decides.

import argv
import bots/bot_frames
import bots/channel_bot
import bots/friend_bot
import bots/game_client.{type Game}
import bots/group_bot
import bots/guild_bot
import bots/login_client.{type Ports}
import bots/mail_bot
import bots/partner_bot/rule.{type Heard}
import bots/sitting_bot
import bots/sitting_bot/ability
import bots/sitting_bot/seat_rule
import bots/trade_bot
import genesis_prime/data/message/camp_countdown
import genesis_prime/data/message/camp_finished.{CampFinished}
import genesis_prime/data/message/camp_request.{CampRequest}
import genesis_prime/data/message/chat_channel_join_failed
import genesis_prime/data/message/chat_channel_joined
import genesis_prime/data/message/chat_channel_left
import genesis_prime/data/message/chat_line
import genesis_prime/data/message/chat_line_accepted
import genesis_prime/data/message/chat_result
import genesis_prime/data/message/client_control_granted
import genesis_prime/data/message/currency_changed
import genesis_prime/data/message/enter_world
import genesis_prime/data/message/friendship_invites_received
import genesis_prime/data/message/group_invite_result
import genesis_prime/data/message/group_invited
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/group_operation_result
import genesis_prime/data/message/guild_invite
import genesis_prime/data/message/guild_joined
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_removed
import genesis_prime/data/message/item_added
import genesis_prime/data/message/item_removed
import genesis_prime/data/message/leave_world
import genesis_prime/data/message/mail_deleted
import genesis_prime/data/message/mail_inbox
import genesis_prime/data/message/mail_item_result
import genesis_prime/data/message/mail_result
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/player_character_state
import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_item_added
import genesis_prime/data/message/trade_money_changed
import genesis_prime/data/message/trade_result
import genesis_prime/data/message/unit_destroyed
import genesis_prime/data/message/unit_movement
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/runtime
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/creature/static_object
import gleam/bool
import gleam/io
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import mug
import tools/dev_database

/// The bot's character's name when `--as` gives none.
const default_bot_name = "Partner Bot"

/// How long one look at the socket waits before the bot looks at its clock again, in
/// milliseconds.
const look_ms = 50

/// What the tool is run with.
type Options {
  Options(near: String, bot_name: String, faction: Option(Int), ports: Ports)
}

/// Why the tool did not run.
type Failure {
  BadArguments
  NotSeated(failure: sitting_bot.SeatFailure)
  TablesNotLoaded(failure: ability.LoadFailure)
  FactionRefused(refusal: seat_rule.Refusal)
  NotWritten(failure: dev_database.Failure)
  ConnectionEnded(error: mug.Error)
}

/// The options the arguments make: `--near`, which is needed, and optionally `--as`,
/// `--faction` and `--ports`.
fn parse_arguments(arguments: List(String)) -> Result(Options, Nil) {
  parse(
    arguments:,
    options: Options(
      near: "",
      bot_name: default_bot_name,
      faction: None,
      ports: sitting_bot.local_ports(),
    ),
  )
}

fn parse(
  arguments arguments: List(String),
  options options: Options,
) -> Result(Options, Nil) {
  case arguments {
    [] ->
      case options.near {
        "" -> Error(Nil)
        _ -> Ok(options)
      }
    ["--near", name, ..rest] if name != "" ->
      parse(arguments: rest, options: Options(..options, near: name))
    ["--as", name, ..rest] if name != "" ->
      parse(arguments: rest, options: Options(..options, bot_name: name))
    ["--faction", text, ..rest] -> {
      use faction <- result.try(seat_rule.read_whole(text))
      parse(
        arguments: rest,
        options: Options(..options, faction: Some(faction)),
      )
    }
    ["--ports", text, ..rest] -> {
      use ports <- result.try(login_client.read_ports(text))
      parse(arguments: rest, options: Options(..options, ports:))
    }
    _ -> Error(Nil)
  }
}

pub fn main() -> Nil {
  dev_database.finish(result: run(), describe:)
}

fn run() -> Result(String, Failure) {
  use options <- result.try(
    parse_arguments(argv.load().arguments)
    |> result.replace_error(BadArguments),
  )
  use pool <- result.try(
    dev_database.connect()
    |> result.map_error(fn(failure) {
      NotSeated(sitting_bot.Database(failure:))
    }),
  )
  // The faction is checked against the client's tables before anything is written.
  use Nil <- result.try(case options.faction {
    None -> Ok(Nil)
    Some(faction_id) -> {
      use tables <- result.try(
        ability.load_tables() |> result.map_error(TablesNotLoaded),
      )
      seat_rule.check_faction(tables:, faction_id:)
      |> result.map_error(FactionRefused)
    }
  })
  use seat <- result.try(
    sitting_bot.seat_as(
      pool:,
      near: options.near,
      character_name: options.bot_name,
    )
    |> result.map_error(NotSeated),
  )
  use Nil <- result.try(
    sitting_bot.change_faction_and_level(
      pool:,
      seat:,
      faction_id: options.faction,
      level: None,
    )
    |> result.map_error(NotWritten),
  )
  use Nil <- result.try(
    play(
      ports: options.ports,
      seat:,
      near: options.near,
      waits: rule.default_waits,
      report: io.println,
    )
    |> result.map_error(ConnectionEnded),
  )
  Ok("partner bot left")
}

fn describe(failure: Failure) -> String {
  case failure {
    BadArguments ->
      "usage: gleam run -m bots/partner_bot -- --near \"<character name>\" [--as \"<bot character name>\"] [--faction ID] [--ports STS,AUTH,GAME]"
    NotSeated(failure:) -> sitting_bot.describe_seat_failure(failure)
    TablesNotLoaded(failure:) -> ability.describe_load_failure(failure)
    FactionRefused(refusal:) -> seat_rule.describe(refusal:)
    NotWritten(failure:) ->
      dev_database.describe(
        failure:,
        change: "give the partner bot its faction",
      )
    ConnectionEnded(error:) ->
      "the connection ended: " <> mug.describe_error(error)
  }
}

// ---- the run ----

/// The bot in the world: its connection, what it has read and not used, what it holds and when
/// its run began.
type Run {
  Run(
    game: Game,
    have: BitArray,
    state: rule.State,
    started_ms: Int,
    stopped: Bool,
    report: fn(String) -> Nil,
  )
}

/// Logs in as the seated bot's account, plays its character into the world and serves the
/// character `near` until it is told to camp or the server puts it in character select. A
/// connection that ends first is a failure, after each waiting command is said to have no answer.
pub fn play(
  ports ports: Ports,
  seat seat: sitting_bot.Seat,
  near near: String,
  waits waits: rule.Waits,
  report report: fn(String) -> Nil,
) -> Result(Nil, mug.Error) {
  let #(game, auth, burst, have) = sitting_bot.enter_seat(ports:, seat:)
  let name = seat.account.character_name
  let run =
    Run(
      game:,
      have:,
      state: rule.new(
        own: name,
        near:,
        place: #(seat.place.x, seat.place.y, seat.place.z),
        zone: seat.place.world_zone_id,
        waits:,
      ),
      started_ms: runtime.now().monotonic_ms,
      stopped: False,
      report:,
    )
  let run = list.fold(burst, run, taken)
  report("in the world as " <> name <> ", beside " <> near)
  let served = serve(run)
  game_client.close(game:)
  let _closed = mug.shutdown(auth)
  served
}

fn serve(run: Run) -> Result(Nil, mug.Error) {
  use <- bool.guard(run.stopped, Ok(Nil))
  case game_client.poll(game: run.game, have: run.have, wait_ms: look_ms) {
    Ok(#(frames, have)) ->
      list.fold(frames, Run(..run, have:), taken)
      |> hear(rule.Tick)
      |> serve
    Error(error) -> {
      let _ended = hear(run, rule.ConnectionEnded)
      Error(error)
    }
  }
}

fn taken(run: Run, frame: Frame) -> Run {
  list.fold(heard_in(frame), run, hear)
}

/// The run after the rule heard this, its effects carried out in order.
fn hear(run: Run, heard: Heard) -> Run {
  let now_ms = runtime.now().monotonic_ms - run.started_ms
  let #(state, effects) = rule.heard(run.state, heard, now_ms:)
  list.fold(effects, Run(..run, state:), fn(run, effect) {
    case effect {
      rule.Do(action) -> {
        send(game: run.game, action:, now_ms:)
        run
      }
      rule.Print(line) -> {
        run.report(line)
        run
      }
      rule.Stop -> Run(..run, stopped: True)
    }
  })
}

fn send(
  game game: Game,
  action action: rule.Action,
  now_ms now_ms: Int,
) -> Nil {
  case action {
    rule.InviteToParty(name:) -> group_bot.invite(game:, name:, realm_name: "")
    rule.AcceptParty(invite_id:) -> group_bot.accept(game:, invite_id:)
    rule.LeaveParty(group_id:) -> group_bot.leave(game:, group_id:, disband: 0)
    rule.AcceptGuild -> guild_bot.accept(game:)
    rule.AcceptFriend(invite_id:) -> friend_bot.send_accept(game:, invite_id:)
    rule.InviteToTrade(unit_id:) ->
      trade_bot.invite(game:, partner_unit_id: unit_id)
    rule.AcceptTrade -> trade_bot.accept(game:)
    rule.OfferItem(item_guid:) -> trade_bot.add_item(game:, item_guid:)
    rule.OfferCredits(amount:) -> trade_bot.set_money(game:, amount:)
    rule.ConfirmTrade -> trade_bot.commit(game:)
    rule.CancelTrade -> trade_bot.cancel(game:)
    rule.Speak(channel_type:, channel_id:, text:, chat_message_id:) ->
      game_client.send_line(
        game:,
        channel_type:,
        channel_id:,
        text:,
        chat_message_id:,
      )
    rule.JoinChannel(name:, password:, command_number:) ->
      channel_bot.join(game:, name:, password:, command_number:)
    rule.LeaveChannel(channel_id:) -> channel_bot.leave(game:, channel_id:)
    rule.SendMail(recipient:, gift:, cod:, item_guid:, mailbox_unit_id:) ->
      mail_bot.post(
        game:,
        message: MailSend(
          recipient_name: recipient,
          recipient_realm_name: "",
          subject: "Partner",
          body: "From the partner bot.",
          gift_amount: gift,
          cash_on_delivery_amount: cod,
          delivery_speed: 0,
          mailbox_unit_id:,
          item_ids: mail_bot.item_ids(guids: option.values([item_guid])),
        ),
      )
    rule.PayMail(mail_id:, mailbox_unit_id:) ->
      mail_bot.post_pay(game:, mail_id:, mailbox_unit_id:)
    rule.ReturnMail(mail_id:) -> mail_bot.post_return(game:, mail_id:)
    rule.TakeMail(mail_id:, mailbox_unit_id:) ->
      mail_bot.post_take_all(game:, mail_ids: [mail_id], mailbox_unit_id:)
    rule.Camp ->
      game_client.send_encoded(
        game:,
        message_id: camp_request.message_id,
        encoded: camp_request.encode(CampRequest(start: 1)),
      )
    rule.FinishCamp ->
      game_client.send_encoded(
        game:,
        message_id: camp_finished.message_id,
        encoded: camp_finished.encode(CampFinished),
      )
    rule.Move(commands:) ->
      sitting_bot.send_replay(game:, commands:, clock_ms: now_ms)
    rule.EchoControl(echo_value:) ->
      game_client.echo_control(game:, echo_value:)
    rule.ReportTerrain(world_zone_id:) ->
      sitting_bot.report_terrain(game:, world_zone_id:)
  }
}

// ---- what is heard ----

/// What a message of the server tells the rule; a message it does not follow tells it nothing.
fn heard_in(frame: Frame) -> List(Heard) {
  let read = fn(decode: fn(BitArray) -> Result(a, e), heard: fn(a) -> Heard) {
    bot_frames.decoded([frame], frame.message_id, decode) |> list.map(heard)
  }
  case frame.message_id {
    id if id == chat_line.message_id -> line_heard(frame)
    id if id == unit_movement.message_id ->
      read(unit_movement.decode, fn(m) {
        rule.UnitMoved(m.unit_id, m.server_time, m.commands)
      })
    id if id == unit_destroyed.message_id ->
      read(unit_destroyed.decode, fn(m) { rule.UnitRemoved(m.unit_id) })
    id if id == enter_world.message_id ->
      read(enter_world.decode, fn(m) {
        rule.WorldChanged(m.world_id, #(
          game_client.finite(m.position_x),
          game_client.finite(m.position_y),
          game_client.finite(m.position_z),
        ))
      })
    id if id == client_control_granted.message_id ->
      read(client_control_granted.decode, fn(m) {
        rule.ControlGranted(m.echo_value)
      })
    id if id == group_invited.message_id ->
      read(group_invited.decode, rule.PartyInvited)
    id if id == group_invite_result.message_id ->
      read(group_invite_result.decode, rule.PartyInviteAnswered)
    id if id == group_join.message_id ->
      read(group_join.decode, fn(m) { rule.PartyJoined(m.group.group_id) })
    id if id == group_left.message_id ->
      read(group_left.decode, fn(m) { rule.PartyLeft(m.reason) })
    id if id == group_operation_result.message_id ->
      read(group_operation_result.decode, fn(m) { rule.PartyRefused(m.result) })
    id if id == guild_invite.message_id ->
      read(guild_invite.decode, rule.GuildInvited)
    id if id == guild_joined.message_id ->
      read(guild_joined.decode, fn(m) { rule.GuildHeld(m.guild) })
    id if id == guild_list.message_id ->
      read(guild_list.decode, fn(m) { rule.GuildsListed(m.guilds) })
    id if id == guild_removed.message_id ->
      read(guild_removed.decode, fn(m) { rule.GuildGone(m.guild_id) })
    id if id == friendship_invites_received.message_id ->
      read(friendship_invites_received.decode, fn(m) {
        rule.FriendInvited(m.invites)
      })
    id if id == trade_invited.message_id ->
      read(trade_invited.decode, fn(m) { rule.TradeInvited(m.inviter_unit_id) })
    id if id == trade_result.message_id ->
      read(trade_result.decode, fn(m) {
        rule.TradeResulted(m.result, m.ended == 1)
      })
    id if id == trade_item_added.message_id ->
      read(trade_item_added.decode, fn(m) {
        rule.TradeItemShown(m.owner_unit_id, m.item_guid)
      })
    id if id == trade_money_changed.message_id ->
      read(trade_money_changed.decode, fn(m) {
        rule.TradeMoneyShown(m.unit_id, m.amount)
      })
    id if id == chat_line_accepted.message_id ->
      read(chat_line_accepted.decode, fn(m) {
        rule.LineAccepted(m.chat_message_id)
      })
    id if id == chat_result.message_id ->
      read(chat_result.decode, fn(m) {
        rule.LineRefused(m.chat_message_id, m.result)
      })
    id if id == chat_channel_joined.message_id ->
      list.map(channel_bot.joined_in(frames: [frame]), fn(joined) {
        rule.ChannelJoined(joined.channel_id, joined.name, joined.flags)
      })
    id if id == chat_channel_join_failed.message_id ->
      read(chat_channel_join_failed.decode, fn(m) {
        rule.ChannelJoinRefused(m.name, m.result)
      })
    id if id == chat_channel_left.message_id ->
      read(chat_channel_left.decode, fn(m) { rule.ChannelLeft(m.channel_id) })
    id if id == item_added.message_id ->
      read(item_added.decode, fn(m) {
        let item = m.held_item.item
        rule.ItemHeld(item.item_guid, item.item_id, item.location)
      })
    id if id == item_removed.message_id ->
      read(item_removed.decode, fn(m) { rule.ItemGone(m.item_guid) })
    id if id == currency_changed.message_id ->
      read(currency_changed.decode, fn(m) {
        rule.CreditsChanged(m.kind, m.total)
      })
    id if id == player_character_state.message_id -> credits_heard(frame)
    id if id == mail_inbox.message_id ->
      read(mail_inbox.decode, fn(m) { rule.MailsListed(m.mails) })
    id if id == mail_deleted.message_id ->
      read(mail_deleted.decode, fn(m) { rule.MailGone(m.mail_id) })
    id if id == mail_result.message_id ->
      read(mail_result.decode, rule.MailAnswered)
    id if id == mail_item_result.message_id ->
      read(mail_item_result.decode, rule.MailItemAnswered)
    id if id == camp_countdown.message_id -> [rule.CampStarted]
    id if id == leave_world.message_id -> [rule.AtCharacterSelect]
    0x0262 -> unit_heard(frame)
    _ -> []
  }
}

/// A whisper of another player, or a line of the System channel; every other line tells nothing.
fn line_heard(frame: Frame) -> List(Heard) {
  use line <- list.flat_map(bot_frames.decoded(
    [frame],
    chat_line.message_id,
    chat_line.decode,
  ))
  let text = game_client.from_units(line.text)
  case chat_channel.from_id(line.channel_type), line.from_self {
    chat_channel.Whisper, 0 -> [
      rule.Whispered(line.sender_name, line.sender_character_id, text),
    ]
    // Row 2 of ChatChannel is System (`chat.system_line`).
    chat_channel.Other(2), _ -> [rule.SystemLine(text)]
    _, _ -> []
  }
}

/// The credits a 0x025E gives: the first of its amounts of 64 bits (`opcode.0x25e`), which its
/// decoder always reads whole.
fn credits_heard(frame: Frame) -> List(Heard) {
  use state <- list.filter_map(bot_frames.decoded(
    [frame],
    player_character_state.message_id,
    player_character_state.decode,
  ))
  case state.currencies {
    <<credits:unsigned-little-size(64), _:bytes>> ->
      Ok(rule.CreditsChanged(rule.credits_kind, credits))
    _ -> Error(Nil)
  }
}

/// A player's unit or a mailbox shown; every other unit tells nothing.
fn unit_heard(frame: Frame) -> List(Heard) {
  case game_client.created_unit(body: frame.body) {
    Ok(game_client.PlayerCreated(unit:)) -> [
      rule.UnitShown(unit.unit_id, unit.name),
    ]
    Ok(game_client.ObjectCreated(
      unit_id:,
      unit_type: static_object.Mailbox,
      tail:,
      ..,
    )) -> [rule.MailboxShown(unit_id, game_client.placed_by_tail(tail:))]
    _ -> []
  }
}
