//// The partner bot (`bots/partner_bot`) on the whole server, beside a scripted person who
//// whispers it commands. The bot runs its own loop in its own process over real sockets; what
//// is asserted is what the person is sent, with the bot's printed lines. Expected values are
//// the tool's design and the messages the server's own two-player tests read.

import bots/bot_frames
import bots/channel_bot
import bots/game_client.{type Game}
import bots/group_bot
import bots/guild_bot
import bots/mail_bot
import bots/partner_bot
import bots/partner_bot/rule
import bots/sitting_bot
import bots/trade_bot
import genesis_prime/data/message/chat_channel_members
import genesis_prime/data/message/group_join
import genesis_prime/data/message/group_left
import genesis_prime/data/message/guild_list
import genesis_prime/data/message/guild_operation
import genesis_prime/data/message/guild_result
import genesis_prime/data/message/guild_result_notice
import genesis_prime/data/message/mail_entry.{type MailEntry}
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/data/message/terrain_loaded.{TerrainLoaded}
import genesis_prime/data/message/trade_invited
import genesis_prime/data/message/trade_item_added
import genesis_prime/data/message/trade_money_changed
import genesis_prime/data/message/trade_result
import genesis_prime/data/message/unit_movement
import genesis_prime/platform/game_settings
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/erlang/process.{type Subject}
import gleam/function
import gleam/list
import gleam/string
import pog
import root/ask_support
import support/character_support
import support/character_tables
import support/driven_time.{type Time}
import support/game_wire_support
import support/login_support
import support/mail_store_support
import support/mail_support
import tools/open_wait
import tools/owned_test

/// The person's and the bot's names.
const person = "Ab Cd"

const bot = "Pal Qu"

/// Item2 20791, rations, which may be given away; Item2 14974, a tonic, which sells for 178.
const rations = 20_791

const tonic = 14_974

/// The world database's spawn 18891 of the guild registrar (Creature2 31736) and within its
/// reach of it.
const registrar = 31_736

const registrar_folder = "test/fixture/world_data_registrar"

const beside_the_registrar = #(4203.257, -814.6255, -2465.274)

/// The world database's spawn 18691, a mailbox of World 51, area 2545, and three metres from it.
const mailbox_folder = "test/fixture/world_data_mail"

const beside_the_mailbox = #(3782.516, -843.8738, -2015.106)

fn execute(pool: pog.Connection, sql: String, character: Int) -> Nil {
  let assert Ok(_) =
    pog.query(sql)
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the row is written"
  Nil
}

/// Makes the person an Exile with credits, saved at the place: the bot is an Exile, and is
/// seated at the person's saved place.
fn exile_at(
  pool pool: pog.Connection,
  character character: Int,
  world_zone_id world_zone_id: Int,
  position position: #(Float, Float, Float),
) -> Nil {
  execute(
    pool,
    "update character set faction_id = 167, race_id = 1 where character_id = $1",
    character,
  )
  mail_store_support.set_credits_in(
    pool:,
    character_id: character,
    amount: 100_000,
  )
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id:,
    position:,
  )
}

/// The person in the world, and the partner bot running beside it.
type Pair {
  Pair(
    game: Game,
    have: BitArray,
    /// What the person was sent on entry.
    seen: List(Frame),
    lines: Subject(String),
    number: Int,
  )
}

/// Seats the bot beside the person, who is in the world, runs `seeded` on its character, starts
/// it and waits until it says it is in.
fn with_partner(
  started started: login_support.Started,
  time time: Time,
  game game: Game,
  have have: BitArray,
  seen seen: List(Frame),
  seeded seeded: fn(Int) -> Nil,
) -> Pair {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(seat) =
    sitting_bot.seat_as(pool:, near: person, character_name: bot)
  seeded(seat.character_id)
  let lines = process.new_subject()
  // The subject a line is sent to is the test's, so the bot's process only sends.
  let _bot =
    process.spawn(fn() {
      partner_bot.play(
        ports: login_support.ports(started),
        seat:,
        near: person,
        waits: rule.Waits(
          answer_ms: ask_support.beyond_the_test_ms,
          accept_ms: ask_support.beyond_the_test_ms,
        ),
        report: process.send(lines, _),
      )
    })
  let pair = Pair(game:, have:, seen:, lines:, number: 0)
  printed(pair, "in the world as Pal Qu, beside Ab Cd")
  // The settle of the bot's entry is a timer of 0 ms on the driven clock.
  driven_time.advance(time, ms: 1)
  pair
}

/// Waits for the bot to print `line`, passing the lines before it.
fn printed(pair: Pair, line: String) -> Nil {
  case open_wait.received(pair.lines, "the bot to print " <> line) {
    found if found == line -> Nil
    _ -> printed(pair, line)
  }
}

/// The person whispers the bot.
fn tell(pair: Pair, text: String) -> Pair {
  let number = pair.number + 1
  game_client.whisper(
    game: pair.game,
    target: bot,
    text:,
    chat_message_id: number,
  )
  Pair(..pair, number:)
}

/// Reads the person's messages one at a time until `found` gives a value for one. The ones after
/// it stay for the next wait: two of them can arrive in one read of the socket.
fn read_for(pair: Pair, found: fn(Frame) -> Result(a, Nil)) -> #(a, Pair) {
  let #(frame, have) = game_client.next(game: pair.game, have: pair.have)
  let pair = Pair(..pair, have:)
  case found(frame) {
    Ok(value) -> #(value, pair)
    Error(Nil) -> read_for(pair, found)
  }
}

/// Reads until a message of this number that `wanted` takes.
fn message(
  pair: Pair,
  message_id: Int,
  decode: fn(BitArray) -> Result(a, e),
  wanted: fn(a) -> Bool,
) -> #(a, Pair) {
  read_for(pair, fn(frame) {
    bot_frames.decoded([frame], message_id, decode) |> list.find(wanted)
  })
}

/// Reads until the line `text` that another player said reaches the person.
fn hears(pair: Pair, channel_type: Int, text: String) -> Pair {
  let #(line, pair) =
    read_for(pair, fn(frame) {
      case game_client.heard_line(frame:) {
        Ok(line) if line.text == text && line.channel_type == channel_type ->
          Ok(line)
        _ -> Error(Nil)
      }
    })
  assert line.sender == bot
  pair
}

fn finish(started: login_support.Started, pair: Pair) -> Nil {
  let pair = tell(pair, "camp")
  printed(pair, "camp: passed")
  game_client.close(game: pair.game)
  login_support.stop(started)
}

// Whole server: the bot's own process and the person's connection meet in the groups, guilds and channels services, which no layer below holds together with the tool's loop
pub fn a_partner_joins_a_persons_party_guild_and_channel_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: registrar_folder,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: person,
      class_id: 4,
      level: 12,
    )
  exile_at(
    pool:,
    character:,
    world_zone_id: 2546,
    position: beside_the_registrar,
  )
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  driven_time.advance(time, ms: 1)
  let #(listed, have) =
    game_wire_support.await_settled(
      time:,
      game:,
      have:,
      what: "the guild list",
      found: fn(frames) {
        list.any(frames, fn(frame) { frame.message_id == guild_list.message_id })
      },
    )
  let seen = list.append(entry, listed)
  let pair =
    with_partner(started:, time:, game:, have:, seen:, seeded: fn(_) { Nil })

  // The channels service answers a player whose terrain is loaded.
  report_terrain(pair.game, 2546)

  // The party: the person invites, the bot accepts, and speaks in it.
  group_bot.invite(game: pair.game, name: bot, realm_name: "")
  printed(pair, "party invite: accepting")
  let #(joined, pair) =
    message(pair, group_join.message_id, group_join.decode, fn(_) { True })
  assert list.length(joined.group.members) == 2
  let pair = tell(pair, "psay in the party")
  let pair = hears(pair, 7, "in the party")
  printed(pair, "psay: passed")

  // The guild: the person founds one at the registrar and invites the bot.
  let assert Ok(unit) =
    list.find(game_client.creatures_created_in(frames: pair.seen), fn(unit) {
      unit.creature_id == registrar
    })
    as "the registrar is in sight"
  game_client.click(game: pair.game, unit_id: unit.unit_id, kind: 70)
  guild_bot.found(game: pair.game, unit_id: unit.unit_id, name: "Iron Oak")
  let #(created, pair) =
    message(
      pair,
      guild_result_notice.message_id,
      guild_result_notice.decode,
      fn(notice) { notice.result == guild_result.YouCreated },
    )
  driven_time.advance(time, ms: 1)
  guild_bot.operate(
    game: pair.game,
    realm_id: created.realm_id,
    guild_id: created.guild_id,
    operation: guild_operation.Invite,
    name: bot,
  )
  printed(pair, "guild invite: accepting")
  let #(accepted, pair) =
    message(
      pair,
      guild_result_notice.message_id,
      guild_result_notice.decode,
      fn(notice) { notice.result == guild_result.InviteAccepted },
    )
  assert accepted.name == bot
  driven_time.advance(time, ms: 1)
  let pair = tell(pair, "gsay in the guild")
  let pair = hears(pair, 15, "in the guild")
  printed(pair, "gsay: passed")

  // The channel: the person makes it, the bot joins and speaks, and leaves.
  channel_bot.join(
    game: pair.game,
    name: "Alpha",
    password: "pw",
    command_number: 1,
  )
  let #(channel, pair) =
    read_for(pair, fn(frame) {
      list.first(channel_bot.joined_in(frames: [frame]))
    })
  let pair = tell(pair, "channel join Alpha pw")
  printed(pair, "channel join: passed")
  let pair = tell(pair, "channel say in the channel")
  let pair = hears(pair, 18, "in the channel")
  printed(pair, "channel say: passed")
  channel_bot.list_members(game: pair.game, channel_id: channel.channel_id)
  let #(members, pair) =
    message(
      pair,
      chat_channel_members.message_id,
      chat_channel_members.decode,
      fn(_) { True },
    )
  assert list.contains(members.names, bot)
  let pair = tell(pair, "channel leave")
  printed(pair, "channel leave: passed")
  // A channel the bot makes has it as owner, which the server's flag word says.
  let pair = tell(pair, "channel make Beta")
  printed(pair, "channel make: passed")

  // The bot leaves the party, and camps out of the world.
  let pair = tell(pair, "leave")
  printed(pair, "leave: passed")
  let #(_, pair) =
    message(pair, group_left.message_id, group_left.decode, fn(_) { True })
  finish(started, pair)
}

// Whole server: the trade service's swap, the store's mail and the two connections, with the tool's loop offering, confirming and taking, which no layer below holds together
pub fn a_partner_trades_and_mails_with_a_person_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_on(
      folder: mailbox_folder,
      tables: character_tables.shared(),
      time:,
      tutorial: False,
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: person,
      class_id: 4,
      level: 10,
    )
  exile_at(pool:, character:, world_zone_id: 2545, position: beside_the_mailbox)
  let _stack =
    mail_store_support.give_item_in(
      pool:,
      character_id: character,
      item2_id: tonic,
      bag_index: 5,
      stack_count: 20,
    )
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(settled, have) = game_wire_support.read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  let box = game_wire_support.only_object_unit(frames: seen)
  let pair =
    with_partner(started:, time:, game:, have:, seen:, seeded: fn(partner) {
      mail_store_support.set_credits_in(
        pool:,
        character_id: partner,
        amount: 5000,
      )
      let _rations =
        mail_store_support.give_item_in(
          pool:,
          character_id: partner,
          item2_id: rations,
          bag_index: 10,
          stack_count: 3,
        )
      Nil
    })

  // The trade: the bot invites and offers, the person accepts and both commit.
  let pair = tell(pair, "offer 20791 100")
  let #(_, pair) =
    message(pair, trade_invited.message_id, trade_invited.decode, fn(_) { True })
  trade_bot.accept(game: pair.game)
  let #(added, pair) =
    message(pair, trade_item_added.message_id, trade_item_added.decode, fn(_) {
      True
    })
  assert added.item_id == rations
  let #(money, pair) =
    message(
      pair,
      trade_money_changed.message_id,
      trade_money_changed.decode,
      fn(_) { True },
    )
  assert money.amount == 100
  printed(pair, "offer: passed")
  // Past the time in which a commit is not taken after the partner's change.
  driven_time.advance(time, ms: 1000)
  trade_bot.commit(game: pair.game)
  let pair = tell(pair, "confirm")
  let #(_, pair) =
    message(pair, trade_result.message_id, trade_result.decode, fn(told) {
      told.result == 11
    })
  printed(pair, "confirm: passed")

  // The bot mails credits for delivery and an item; the person is told of it.
  driven_time.advance(time, ms: 1000)
  let pair = tell(pair, "mail 40 0")
  printed(pair, "mail: passed")
  let #(gift, pair) = mail_to_person(pair, fn(mail) { mail.gift_amount == 40 })
  assert gift.attachments == []

  // The person mails the bot an item for credits on delivery: the bot pays and takes it.
  let tonics = tonic_guids(pair.seen)
  let assert [guid] = tonics
  let #(_, have) =
    mail_bot.send_message(
      game: pair.game,
      have: pair.have,
      message: MailSend(
        ..mail_support.goods(gift: 0, guids: [guid], mailbox: box),
        recipient_name: bot,
        cash_on_delivery_amount: 200,
      ),
    )
  let pair = Pair(..pair, have:)
  driven_time.advance(time, ms: 1000)
  let pair = tell(pair, "pay")
  printed(pair, "pay: passed")
  let #(payment, pair) =
    mail_to_person(pair, fn(mail) { mail.gift_amount == 200 })
  assert payment.subject_text_id == 175_766
  let pair = tell(pair, "take")
  printed(pair, "take: passed")

  // The person mails the bot credits, which it returns.
  let #(_, have) =
    mail_bot.send_message(
      game: pair.game,
      have: pair.have,
      message: MailSend(
        ..mail_support.goods(gift: 25, guids: [], mailbox: box),
        recipient_name: bot,
      ),
    )
  let pair = Pair(..pair, have:)
  driven_time.advance(time, ms: 1000)
  let pair = tell(pair, "return")
  printed(pair, "return: passed")
  let #(returned, pair) =
    mail_to_person(pair, fn(mail) { mail.gift_amount == 25 })
  assert returned.cash_on_delivery_amount == 0
  finish(started, pair)
}

// Whole server: the server drops the bot's moves after it places the bot until the bot echoes the 0x0636, and after a change of world until it reports the terrain, which the unit, the connection and the tool's loop hold between them
pub fn a_partner_walks_with_the_person_after_each_map_change_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started =
    game_wire_support.world_over_content_with(
      folder: mailbox_folder,
      content: character_tables.content_tables(),
      tables: character_tables.shared(),
      time:,
      tutorial: False,
      numbers: function.identity,
      game: fn(game) { game_settings.GameSettings(..game, dev_commands: True) },
    )
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let #(game, character) =
    game_wire_support.new_player_at_level(
      started:,
      number: 1,
      character_name: person,
      class_id: 4,
      level: 10,
    )
  exile_at(pool:, character:, world_zone_id: 2545, position: beside_the_mailbox)
  game_wire_support.send_play(game:, character_id: character)
  let #(entry, have) = game_client.read_entry_kept(game:, have: <<>>)
  let #(settled, have) = game_wire_support.read_settled(time:, game:, have:)
  let seen = list.append(entry, settled)
  report_terrain(game, 2545)
  let pair =
    with_partner(started:, time:, game:, have:, seen:, seeded: fn(_) { Nil })
  let #(unit_id, pair) = bot_shown(pair)

  // The person walks, and is sent the bot's moves to the same place.
  let pair = walks(pair, unit_id, #(3790.0, -844.0, -2015.0), 1000)

  // The bot is placed elsewhere in the world, and walks again. World 51, area 2545.
  let pair = tell(pair, "!go 51 2545 3810 -844 -2015")
  let pair = sees_at(pair, unit_id, #(3810.0, -844.0, -2015.0))
  printed(pair, "!go: moved to world 51, zone 2545, (3810.0, -844.0, -2015.0)")
  let pair = walks(pair, unit_id, #(3795.0, -844.0, -2015.0), 2000)

  // Both go to another world: WorldZone 1227 of World 870 (WorldLocation2 8300).
  let there = "!go 870 1227 -7700 -941 -659"
  game_client.say(game: pair.game, text: there, chat_message_id: 100)
  let #(_, have) =
    game_wire_support.read_settled(time:, game: pair.game, have: pair.have)
  report_terrain(pair.game, 1227)
  let pair = tell(Pair(..pair, have:), there)
  printed(pair, "!go: moved to world 870, zone 1227, (-7700.0, -941.0, -659.0)")
  driven_time.advance(time, ms: 1)
  let #(unit_id, pair) = bot_shown(pair)
  let pair = walks(pair, unit_id, #(-7695.0, -941.0, -659.0), 3000)
  finish(started, pair)
}

/// The person's client reports the terrain of the zone loaded.
fn report_terrain(game: Game, world_zone_id: Int) -> Nil {
  game_client.send_encoded(
    game:,
    message_id: terrain_loaded.message_id,
    encoded: terrain_loaded.encode(TerrainLoaded(world_zone_id:)),
  )
}

/// Reads until the person is shown the bot's unit, and gives its id.
fn bot_shown(pair: Pair) -> #(Int, Pair) {
  read_for(pair, fn(frame) {
    case frame.message_id {
      0x0262 ->
        case game_client.created_unit(body: frame.body) {
          Ok(game_client.PlayerCreated(unit:)) if unit.name == bot ->
            Ok(unit.unit_id)
          _ -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// Reads until the person is sent a 0x0638 that puts the unit at the place.
fn sees_at(pair: Pair, unit_id: Int, place: #(Float, Float, Float)) -> Pair {
  use <- open_wait.named("the bot's move to " <> string.inspect(place))
  let #(_, pair) =
    message(pair, unit_movement.message_id, unit_movement.decode, fn(moved) {
      moved.unit_id == unit_id
      && list.fold(moved.commands, #(0.0, 0.0, 0.0), game_client.last_position)
      == place
    })
  pair
}

/// The person walks to the place at its client's time `clock`, and is sent the bot's move there.
fn walks(
  pair: Pair,
  unit_id: Int,
  place: #(Float, Float, Float),
  clock: Int,
) -> Pair {
  game_client.move_to(
    game: pair.game,
    clock:,
    x: place.0,
    y: place.1,
    z: place.2,
  )
  sees_at(pair, unit_id, place)
}

/// Reads until the person's inbox is told of a mail `wanted` takes.
fn mail_to_person(
  pair: Pair,
  wanted: fn(MailEntry) -> Bool,
) -> #(MailEntry, Pair) {
  read_for(pair, fn(frame) {
    mail_support.mails_in(frames: [frame]) |> list.find(wanted)
  })
}

fn tonic_guids(frames: List(Frame)) -> List(Int) {
  game_client.items_in(frames:)
  |> list.filter_map(fn(item) {
    case item.item_id == tonic {
      True -> Ok(item.item_guid)
      False -> Error(Nil)
    }
  })
}
