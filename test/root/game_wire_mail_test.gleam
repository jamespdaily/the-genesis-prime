//// Mail between bots on the real tree, over real sockets: the cipher, the 0x038C wrapper
//// at kind 11, the connection, the character, the registry's watch and the store, with the
//// login's entry burst for a recipient that was away. Expected values come from these places.
//// - `opcode.0x168`, `opcode.0x122`, `opcode.0x11e`: the client sends a plain mail with the
////   recipient's name and realm name, its subject and body, no money and no item; the open and
////   the delete name the mail ids.
//// - `opcode.0x5a3`, `opcode.0x5a7`: a mail the client's window lists is a 0x05A3 entry with its
////   id, subject, body, flags (0 unread, 0x2 read) and the sender's realm and character id;
////   a recipient that is in the world is told by a 0x05A3 of that one mail with the new-mail
////   flag set, a recipient that was away finds the mail in the 0x05A3 of its entry with the flag
////   clear, and a delete is told by a 0x05A7 with the mail id.
//// - `opcode.0x597`, `opcode.0x599`: the entry holds no name for the sender, the client asks for
////   it with the sender's character id and the realm, and the answer names the sender.
//// - `opcode.0x919`: the send's cost leaves the purse by the 0x0919 with the new total.
//// - The send's cost is the row 860 of GameFormula, `mail_support.cost`.
//// - With goods: `opcode.0x168` names the mailbox's unit and the item's guid, `0x1403e0630`
////   prices one stack sent at once at 1000 credits and a sixteenth of its sell price (Item2
////   14974 sells for 178), `opcode.0x5a3.money_and_attachments` shows the gift and the item,
////   `opcode.0x126` and `opcode.0x127` take them, answered by 0x05A8 and 0x05A2, and 0x0111 and
////   0x0148 add and remove the item. The mailbox is the world database's spawn 18691
////   (`test/fixture/world_data_mail`).

import bots/game_client
import bots/item_bot
import bots/mail_bot
import genesis_prime/data/message/character_info_request
import genesis_prime/data/message/mail_item_result.{MailItemResult}
import genesis_prime/data/message/mail_result.{MailResult}
import genesis_prime/data/message/mail_send.{MailSend}
import genesis_prime/platform/socket/frame.{type Frame}
import gleam/dynamic/decode
import gleam/list
import pog
import support/character_info_support as info_support
import support/character_support
import support/character_tables
import support/driven_time
import support/game_wire_support.{
  new_player_at_level, only_object_unit, plays, read_settled, send_play,
}
import support/login_support
import support/mail_store_support
import support/mail_support
import tools/owned_test

/// The credits the sender holds before it sends.
const credits_before = 1000

/// The first plain mail's subject and body, and the second's.
const subject = "Hello"

const body = "Welcome to Thayd."

/// The flags of an unread mail a player sent in the 0x05A3: it may be returned and runs out, so
/// none is set (`mail_support.sent_entry`).
const unread_flags = 0

/// The sender plays its character, holding credits, and reads the entry's burst.
fn sender_plays(
  started started: login_support.Started,
  game game: game_client.Game,
  character character: Int,
) -> BitArray {
  let pool = pog.named_connection(started.settings.pool.pool_name)
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2)",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(credits_before))
    |> pog.execute(pool)
    as "the sender holds credits"
  plays(game:, character_id: character)
}

// Whole server: plain mail: no layer below holds the sockets, the registry's watch that tells the recipient in the world, and the store's rows kept across the recipient's login together
pub fn whole_server_mail_bots_send_read_delete_test() -> Nil {
  use <- owned_test.run(60_000)
  let time = driven_time.new()
  let started = login_support.start(time:)
  let #(sender, sender_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 1,
    )
  let #(online, online_id) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 1,
    )
  let #(away, away_id) =
    new_player_at_level(
      started:,
      number: 3,
      character_name: "Yan Ro",
      class_id: 4,
      level: 1,
    )
  let online_have = plays(game: online, character_id: online_id)
  let have = sender_plays(started:, game: sender, character: sender_id)
  // The sender writes to the character in the world and to the one that is away.
  let #(to_online, have) =
    mail_bot.send(
      game: sender,
      have:,
      recipient: "zed qu",
      realm_name: "",
      subject:,
      body:,
    )
  let #(to_away, _) =
    mail_bot.send(
      game: sender,
      have:,
      recipient: "yan ro",
      realm_name: "",
      subject:,
      body:,
    )
  assert to_online.results == [] && to_away.results == []
    as "opcode.0x168: a send that is stored is answered by no 0x05A2"
  assert mail_support.credit_totals_in(frames: to_online.frames)
    == [credits_before - mail_support.cost()]
    && mail_support.credit_totals_in(frames: to_away.frames)
    == [credits_before - 2 * mail_support.cost()]
    as "opcode.0x919: each send takes the cost from the purse"
  // The recipient in the world is told by one 0x05A3 with the new-mail flag set.
  let #(told, online_have) =
    mail_bot.read_answer(game: online, have: online_have)
  let assert [notice] = told.inboxes
    as "opcode.0x5a3: the recipient in the world is told by one 0x05A3"
  let assert [arrived] = notice.mails
    as "opcode.0x5a3: the notice holds the one mail"
  assert notice.new_mail == 1
    && arrived.subject == subject
    && arrived.body == body
    && arrived.flags == unread_flags
    && arrived.sender_character_id == sender_id
    as "opcode.0x5a3: the notice is the mail as sent, unread, with the sender's character id"
  // The client asks for the sender's name with the id the entry gives.
  game_client.send_world(
    game: online,
    message_id: character_info_request.message_id,
    body: info_support.body_of(request: info_support.request(
      kind: 1,
      realm: arrived.sender_realm_id,
      character_id: arrived.sender_character_id,
    )),
  )
  let #(named, online_have) =
    game_client.read_until(game: online, have: online_have, found: fn(frames) {
      info_support.answers_in(frames:) != []
    })
  assert list.map(info_support.answers_in(frames: named), fn(answer) {
      answer.name
    })
    == ["Ab Cd"]
    as "opcode.0x599: the sender's id gives the sender's name"
  let #(opened, online_have) =
    mail_bot.open(game: online, have: online_have, mail_ids: [arrived.mail_id])
  assert opened.inboxes == [] && opened.deleted == [] && opened.results == []
    as "opcode.0x122: an open is answered by nothing"
  let #(deleted, _) =
    mail_bot.delete(game: online, have: online_have, mail_ids: [arrived.mail_id])
  assert deleted.deleted == [arrived.mail_id] && deleted.results == []
    as "opcode.0x5a7: the delete is told by one 0x05A7 with the mail id"
  // The recipient that was away finds its mail in the entry of its login, flag clear.
  let have = plays(game: away, character_id: away_id)
  let #(entry, have) = mail_bot.read_answer(game: away, have:)
  let assert [listing] = entry.inboxes
    as "opcode.0x5a3: the login lists the stored mail by one 0x05A3"
  let assert [kept] = listing.mails
    as "opcode.0x5a3: the list holds the one mail"
  assert listing.new_mail == 0
    && kept.subject == subject
    && kept.body == body
    && kept.flags == unread_flags
    && kept.sender_character_id == sender_id
    as "opcode.0x5a3: the list is the mail as sent, unread, with the flag clear"
  let #(opened, have) =
    mail_bot.open(game: away, have:, mail_ids: [kept.mail_id])
  assert opened.inboxes == [] && opened.deleted == [] && opened.results == []
    as "opcode.0x122: an open is answered by nothing"
  let #(deleted, _) =
    mail_bot.delete(game: away, have:, mail_ids: [kept.mail_id])
  assert deleted.deleted == [kept.mail_id] && deleted.results == []
    as "opcode.0x5a7: the delete is told by one 0x05A7 with the mail id"
  game_client.close(game: sender)
  game_client.close(game: online)
  game_client.close(game: away)
  login_support.stop(started)
}

/// The world database's spawn 18691, a mailbox of World 51, area 2545.
const mailbox_folder = "test/fixture/world_data_mail"

/// Three metres from that mailbox.
const beside_the_mailbox = #(3782.516, -843.8738, -2015.106)

/// Item2 14974, which sells for 178 credits.
const tonic = 14_974

/// An Exile at the mailbox: the mailbox is of an Exile faction, hostile to the support's
/// Dominion character, and the client's mailbox test leaves a hostile one out.
fn beside(pool pool: pog.Connection, character character: Int) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update character set faction_id = 167, race_id = 1 where character_id = $1",
    )
    |> pog.parameter(pog.int(character))
    |> pog.execute(pool)
    as "the character is an Exile"
  character_support.move_to(
    pool:,
    character_id: character,
    world_id: 51,
    world_zone_id: 2545,
    position: beside_the_mailbox,
  )
}

/// How many stacks of the tonic the character's rows hold.
fn tonics_stored(pool pool: pog.Connection, character character: Int) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select count(*) from character_item where character_id = $1 and item2_id = $2",
    )
    |> pog.parameter(pog.int(character))
    |> pog.parameter(pog.int(tonic))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the rows were counted"
  let assert [stacks] = returned.rows
  stacks
}

/// The guid and the stack of each 0x0111 among the frames that adds the tonic.
fn tonics(frames frames: List(Frame)) -> List(#(Int, Int)) {
  item_bot.answer_in(frames:).added
  |> list.filter_map(fn(added) {
    case added.item.item_id == tonic {
      True -> Ok(#(added.item.item_guid, added.item.stack_count))
      False -> Error(Nil)
    }
  })
}

// Whole server: goods by mail: no layer below holds the socket, the content load's mailbox as the unit shows it, the store's two transactions and the relog together
pub fn an_item_and_money_mailed_at_a_mailbox_are_taken_and_kept_over_a_relog_test() -> Nil {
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
  let #(sender, sender_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 10,
    )
  let #(receiver, receiver_id) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  beside(pool:, character: sender_id)
  beside(pool:, character: receiver_id)
  mail_store_support.set_credits_in(
    pool:,
    character_id: sender_id,
    amount: 5000,
  )
  let _stack =
    mail_store_support.give_item_in(
      pool:,
      character_id: sender_id,
      item2_id: tonic,
      bag_index: 5,
      stack_count: 20,
    )
  send_play(game: sender, character_id: sender_id)
  let #(entry, have) = game_client.read_entry_kept(game: sender, have: <<>>)
  let #(settled, have) = read_settled(time:, game: sender, have:)
  let seen = list.append(entry, settled)
  let assert [#(guid, 20)] = tonics(frames: entry)
  // One stack, at once, with 100 credits: 1000 + 178 / 16 and the gift leave the purse.
  let #(sent, _) =
    mail_bot.send_message(
      game: sender,
      have:,
      message: MailSend(
        ..mail_support.goods(
          gift: 100,
          guids: [guid],
          mailbox: only_object_unit(frames: seen),
        ),
        recipient_name: "zed qu",
      ),
    )
  assert sent.results == [] as "the send is stored"
  assert mail_support.credit_totals_in(frames: sent.frames) == [3889]
  assert list.map(item_bot.answer_in(frames: sent.frames).removed, fn(gone) {
      gone.item_guid
    })
    == [guid]
    as "0x0148 takes the stack from the sender"
  // The receiver was away: its entry lists the mail with the gift and the stack.
  send_play(game: receiver, character_id: receiver_id)
  let #(entry, have) = game_client.read_entry_kept(game: receiver, have: <<>>)
  let #(settled, have) = read_settled(time:, game: receiver, have:)
  let seen = list.append(entry, settled)
  let assert [mail] = mail_support.mails_in(frames: seen)
    as "0x05A3 lists the one mail"
  assert mail.gift_amount == 100
  assert list.map(mail.attachments, fn(held) {
      #(held.item_id, held.stack_count)
    })
    == [#(tonic, 20)]
  let box = only_object_unit(frames: seen)
  let #(taken, have) =
    mail_bot.take_item(
      game: receiver,
      have:,
      mail_id: mail.mail_id,
      position: 0,
      mailbox_unit_id: box,
    )
  assert taken.item_results
    == [MailItemResult(mail_id: mail.mail_id, result: 0, position: 0)]
  assert tonics(frames: taken.frames) == [#(guid, 20)]
    as "0x0111 adds the stack under its guid"
  let #(paid, have) =
    mail_bot.take_credits(
      game: receiver,
      have:,
      mail_id: mail.mail_id,
      mailbox_unit_id: box,
    )
  assert paid.results
    == [MailResult(action: 2, mail_id: mail.mail_id, result: 0)]
  assert mail_support.credit_totals_in(frames: paid.frames) == [100]
  // The next login finds both in the character, and the mail empty.
  let #(entry, have) =
    game_client.camp_and_play(game: receiver, have:, character_id: receiver_id)
  let #(settled, _) = read_settled(time:, game: receiver, have:)
  assert tonics(frames: entry) == [#(guid, 20)]
  let assert [kept] = mail_support.mails_in(frames: list.append(entry, settled))
  assert kept.gift_amount == 0 && kept.attachments == []
  assert mail_store_support.credits_in(pool:, character_id: receiver_id) == 100
  assert tonics_stored(pool:, character: sender_id) == 0
  game_client.close(game: sender)
  game_client.close(game: receiver)
  login_support.stop(started)
}

// Whole server: cash on delivery: no layer below holds the socket, the payment's write, the registry's watch that tells the seller in the world and the seller's next read together
pub fn a_cod_mail_is_paid_and_the_seller_takes_the_money_test() -> Nil {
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
  let #(sender, sender_id) =
    new_player_at_level(
      started:,
      number: 1,
      character_name: "Ab Cd",
      class_id: 4,
      level: 10,
    )
  let #(receiver, receiver_id) =
    new_player_at_level(
      started:,
      number: 2,
      character_name: "Zed Qu",
      class_id: 4,
      level: 10,
    )
  beside(pool:, character: sender_id)
  beside(pool:, character: receiver_id)
  mail_store_support.set_credits_in(
    pool:,
    character_id: sender_id,
    amount: 5000,
  )
  mail_store_support.set_credits_in(
    pool:,
    character_id: receiver_id,
    amount: 1000,
  )
  let _stack =
    mail_store_support.give_item_in(
      pool:,
      character_id: sender_id,
      item2_id: tonic,
      bag_index: 5,
      stack_count: 20,
    )
  send_play(game: sender, character_id: sender_id)
  let #(entry, sender_have) =
    game_client.read_entry_kept(game: sender, have: <<>>)
  let #(settled, sender_have) =
    read_settled(time:, game: sender, have: sender_have)
  let seen = list.append(entry, settled)
  let sender_box = only_object_unit(frames: seen)
  let assert [#(guid, 20)] = tonics(frames: entry)
  // One stack, at once, for 200 credits on delivery: 1000 + 178 / 16 leave the purse.
  let #(sent, sender_have) =
    mail_bot.send_message(
      game: sender,
      have: sender_have,
      message: MailSend(
        ..mail_support.goods(gift: 0, guids: [guid], mailbox: sender_box),
        recipient_name: "zed qu",
        cash_on_delivery_amount: 200,
      ),
    )
  assert sent.results == [] as "the send is stored"
  assert mail_support.credit_totals_in(frames: sent.frames) == [3989]
  send_play(game: receiver, character_id: receiver_id)
  let #(entry, have) = game_client.read_entry_kept(game: receiver, have: <<>>)
  let #(settled, have) = read_settled(time:, game: receiver, have:)
  let seen = list.append(entry, settled)
  let assert [mail] = mail_support.mails_in(frames: seen)
  assert mail.cash_on_delivery_amount == 200
  let box = only_object_unit(frames: seen)
  let #(paid, have) =
    mail_bot.pay(
      game: receiver,
      have:,
      mail_id: mail.mail_id,
      mailbox_unit_id: box,
    )
  assert paid.results
    == [MailResult(action: 3, mail_id: mail.mail_id, result: 0)]
  assert mail_support.credit_totals_in(frames: paid.frames) == [800]
  let #(taken, _) =
    mail_bot.take_item(
      game: receiver,
      have:,
      mail_id: mail.mail_id,
      position: 0,
      mailbox_unit_id: box,
    )
  assert tonics(frames: taken.frames) == [#(guid, 20)]
  // The seller, in the world, is told of the payment's mail and takes its money.
  let #(told, sender_have) =
    mail_bot.read_answer(game: sender, have: sender_have)
  let assert [notice] = told.inboxes as "the seller is told"
  let assert [payment] = notice.mails
  assert notice.new_mail == 1
    && payment.gift_amount == 200
    && payment.subject_text_id == 175_766
    && payment.body_text_id == 175_768
    && payment.sender_character_id == receiver_id
  let #(money, _) =
    mail_bot.take_credits(
      game: sender,
      have: sender_have,
      mail_id: payment.mail_id,
      mailbox_unit_id: sender_box,
    )
  assert money.results
    == [MailResult(action: 2, mail_id: payment.mail_id, result: 0)]
  assert mail_support.credit_totals_in(frames: money.frames) == [4189]
  game_client.close(game: sender)
  game_client.close(game: receiver)
  login_support.stop(started)
}
