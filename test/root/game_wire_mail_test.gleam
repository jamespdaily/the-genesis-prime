//// Plain mail between bots on the real tree, over real sockets: the cipher, the 0x038C wrapper
//// at kind 11, the connection, the character, the registry's watch and the store, with the
//// login's entry burst for a recipient that was away. Expected values come from these places.
//// - `opcode.0x168`, `opcode.0x122`, `opcode.0x11e`: the client sends a plain mail with the
////   recipient's name and realm name, its subject and body, no money and no item; the open and
////   the delete name the mail ids.
//// - `opcode.0x5a3`, `opcode.0x5a7`: a mail the client's window lists is a 0x05A3 entry with its
////   id, subject, body, flags (0x28 unread, 0x2A read) and the sender's realm and character id;
////   a recipient that is in the world is told by a 0x05A3 of that one mail with the new-mail
////   flag set, a recipient that was away finds the mail in the 0x05A3 of its entry with the flag
////   clear, and a delete is told by a 0x05A7 with the mail id.
//// - `opcode.0x597`, `opcode.0x599`: the entry holds no name for the sender, the client asks for
////   it with the sender's character id and the realm, and the answer names the sender.
//// - `opcode.0x919`: the send's cost leaves the purse by the 0x0919 with the new total.
//// - The send's cost is the row 860 of GameFormula, `mail_support.cost`.

import bots/game_client
import bots/mail_bot
import genesis_prime/data/message/character_info_request
import gleam/list
import support/character_info_support as info_support
import support/driven_time
import support/game_wire_support.{new_player_at_level, send_play}
import support/login_support
import support/mail_support
import tools/owned_test

import pog

/// The credits the sender holds before it sends.
const credits_before = 1000

/// The first plain mail's subject and body, and the second's.
const subject = "Hello"

const body = "Welcome to Thayd."

/// The flags of an unread plain mail in the 0x05A3 (`mail_support.entry`).
const unread_flags = 0x28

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
  plays(game:, character:)
}

/// The character plays: the bytes read beyond the entry's burst.
fn plays(game game: game_client.Game, character character: Int) -> BitArray {
  send_play(game:, character_id: character)
  let #(_burst, have) = game_client.read_entry_kept(game:, have: <<>>)
  have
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
  let online_have = plays(game: online, character: online_id)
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
  let have = plays(game: away, character: away_id)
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
