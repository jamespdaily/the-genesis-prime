//// The plain mail through the game connection and its unit: the inbox read that ends the world
//// entry, the send, open and delete of the client's frames on the real store, and the bytes of
//// its mail frames the client's own reader would refuse. Expected values come from these places.
//// - `0x1406b33f0.inbox_fields`: the client merges the mails of a 0x05A3 by id
////   and ignores an id it holds. A tell that a mail waits reads the inbox again and tells only
////   what the client lacks, so a mail the entry's read listed is not told a second time.
//// - `opcode.0x5a3`, `opcode.0x5a7`, `opcode.0x5a2`, `opcode.0x919`: the frames the server writes
////   to the client: the inbox, a deleted id, a result and the purse after a send.
//// - `0x14062b0b0`, `opcode.0x122`: an open sets the read flag in the client and raises
////   `MailRead` locally, so the server sends nothing and the next login lists the mail with the
////   read flag set.
//// - `0x14062ad80`, `opcode.0x11e`, `opcode.0x5a7`, `opcode.0x5a2`: a delete is answered with a
////   0x05A7 for each removed id, and an id the store did not remove is result 71.
//// - `GameFormula` row 860 `dataint0` (`FUN_1403e0370`): the cost of a send, taken from the purse.
//// - `client_connection.gleam` `drive`: the connection takes a frame at a time and none while an
////   ask is out; the entry ends in the read of the character's due mail, after the joins of
////   the entry's effects (`step.EffectsThenAsk`), so a mail committed between the join and the
////   read is listed, and one committed after the join is told.
//// - CLAUDE.md, Every change: bytes the client's own reader would refuse end the connection with
////   the place saved first, and a whole frame the server does not know is logged as unhandled.

import connection/game_connection_dev_command_store_support as store_support
import connection/intent_support
import genesis_prime/character/character_name
import genesis_prime/connection/connection as game_connection
import genesis_prime/data/message/mail_delete.{MailDelete}
import genesis_prime/data/message/mail_open.{MailOpen}
import genesis_prime/data/message/mail_send
import genesis_prime/data/message/mail_take_credits.{MailTakeCredits}
import genesis_prime/data/message/mail_take_item.{MailTakeItem}
import genesis_prime/platform/socket/exchange.{AskGame, AskStore}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type ConnectionStep, LogError, OwnEffect, OwnEvent, Woken,
}
import genesis_prime/platform/store/store.{
  CharacterCreated, CharacterLoaded, ForWorld, LoadCharacter, World,
}
import genesis_prime/shared/chat/chat_tell
import genesis_prime/unit/exchange as unit_exchange
import gleam/list
import gleam/option.{None, Some}
import platform/store/account_store_support.{type Stored, Stored}
import support/connection_rule_support as rule_support
import support/game_connection_support as support
import support/mail_store_support
import support/mail_support
import support/unit_driver
import tools/owned_test

/// The result the client names for a mail the store does not hold (`Mail_DoesNotExist`).
const does_not_exist = 71

/// The connection after the real store answered the ask the step ends in, and the step.
fn answered_by_store(
  state state: game_connection.State,
  stored stored: Stored,
  taken taken: ConnectionStep(_),
) -> #(game_connection.State, ConnectionStep(_)) {
  support.answer(
    state:,
    taken:,
    outcome: store_support.stored_answer(stored:, taken:),
  )
}

/// The stored character as the next login loads it.
fn loaded(stored stored: Stored) -> store.Character {
  let assert ForWorld(CharacterLoaded(character:, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  character
}

/// The sender in the world as the store holds it: its own id, its name and the credits its rows
/// hold, with the entry's two asks, the reads of its due mail and of its account's friends,
/// answered by the store.
fn sender_in_the_world(stored stored: Stored) -> game_connection.State {
  unit_driver.hold_the_inbox_ask()
  let character = loaded(stored:)
  let #(state, joining) =
    support.joining_holding_currencies(
      in_character_select: support.in_select(),
      character:,
      saved_health: None,
      saved_experience: None,
      quests: [],
      items: [],
      currencies: store_support.currencies_found(stored:),
      action_sets: support.no_action_sets(),
      reputations: [],
    )
  let #(state, entered) = support.map_joined(state:, taken: joining)
  let #(state, listed) = answered_by_store(state:, stored:, taken: entered)
  assert mail_support.mails_in(frames: support.heard(
      taken: listed,
      cipher: support.keyed(),
    ))
    == []
    as "a sender with no mail is sent no inbox"
  let #(state, _) = answered_by_store(state:, stored:, taken: listed)
  state
}

/// The recipient's play: the character the store holds enters the world, and the store answers
/// the entry's read of its due mail. Gives the connection and the frames the answer wrote.
fn played(stored stored: Stored) -> #(game_connection.State, List(Frame)) {
  unit_driver.hold_the_inbox_ask()
  let #(state, joining) =
    support.joining_saved(
      in_character_select: support.in_select(),
      character: loaded(stored:),
      saved_health: None,
    )
  let #(state, entered) = support.map_joined(state:, taken: joining)
  let assert store.Mail(store.SettleMail(character_id:, ..)) =
    store_support.store_request(request: support.ask_request(entered))
    as "the entry ends in the read of the character's due mail"
  assert character_id == stored.character_id
  let #(state, listed) = answered_by_store(state:, stored:, taken: entered)
  let #(state, friends) = answered_by_store(state:, stored:, taken: listed)
  assert rule_support.asked(friends) == None && !rule_support.stops(friends)
    as "the read of the account's friends is the entry's last ask, and the connection goes on"
  let frames =
    list.append(
      support.heard(taken: listed, cipher: support.keyed()),
      support.heard(taken: friends, cipher: support.keyed()),
    )
  #(state, frames)
}

/// The recipient: a character of another account, named as the tests' sends name it.
fn recipient_of(stored stored: Stored) -> Stored {
  let account =
    account_store_support.insert_account(
      store: stored.store,
      login_name: "login-2",
    )
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store: stored.store,
      account:,
      name: mail_support.recipient,
      slots: 5,
      items: [],
    )
    as "the recipient's character is made"
  Stored(store: stored.store, account:, character_id:)
}

/// The client's send of a plain mail, by the name in lower case as the client sends it.
fn send_bytes(subject subject: String, body body: String) -> BitArray {
  let assert Ok(body) =
    mail_send.encode(mail_support.message(
      recipient: "zed qu",
      realm_name: "",
      subject:,
      body:,
      gift: 0,
      speed: 0,
    ))
    as "the send encodes"
  support.keyed_world_message(message_id: mail_send.message_id, body:)
}

/// The client's open of these mails.
fn open_bytes(mail_ids mail_ids: List(Int)) -> BitArray {
  let assert Ok(body) = mail_open.encode(MailOpen(mail_ids:))
    as "the open encodes"
  support.keyed_world_message(message_id: mail_open.message_id, body:)
}

/// The client's delete of these mails.
fn delete_bytes(mail_ids mail_ids: List(Int)) -> BitArray {
  let assert Ok(body) = mail_delete.encode(MailDelete(mail_ids:))
    as "the delete encodes"
  support.keyed_world_message(message_id: mail_delete.message_id, body:)
}

/// The client's `bytes` carried out as the connection asks, each ask answered by the real store in
/// the order it was asked. Gives the connection after them, the store's requests in that order
/// and the step of the last answer. An ask past `most` stops the test.
fn served(
  state state: game_connection.State,
  stored stored: Stored,
  bytes bytes: BitArray,
  most most: Int,
) -> #(game_connection.State, List(store.Request), ConnectionStep(_)) {
  let #(state, taken) = support.read(state:, bytes:)
  serving(state:, stored:, taken:, most:, asked: [])
}

fn serving(
  state state: game_connection.State,
  stored stored: Stored,
  taken taken: ConnectionStep(_),
  most most: Int,
  asked asked: List(store.Request),
) -> #(game_connection.State, List(store.Request), ConnectionStep(_)) {
  case rule_support.asked(taken) {
    None -> {
      assert !rule_support.stops(taken) as "the connection goes on"
      #(state, list.reverse(asked), taken)
    }
    Some(_) -> {
      assert list.length(asked) < most
        as "the connection asked the store more often than the test allows"
      assert support.heard(taken:, cipher: support.keyed()) == []
        as "nothing is written to the client before the last answer"
      let asked = [
        store_support.store_request(request: support.ask_request(taken)),
        ..asked
      ]
      let #(state, next) = answered_by_store(state:, stored:, taken:)
      serving(state:, stored:, taken: next, most:, asked:)
    }
  }
}

/// The frames the step wrote, as the client reads them.
fn heard(taken taken: ConnectionStep(_)) -> List(Frame) {
  support.heard(taken:, cipher: support.keyed())
}

/// The tells that a mail waits among the step's effects.
fn waiting_tells(taken taken: ConnectionStep(_)) -> Int {
  list.count(rule_support.effects_of(taken), fn(effect) {
    case effect {
      OwnEffect(step.TellWatched(
        request: AskGame(unit_exchange.TellChat(chat_tell.MailWaiting)),
        ..,
      )) -> True
      _ -> False
    }
  })
}

pub fn mail_rule_inbox_ask_follows_the_join_test() -> Nil {
  use <- owned_test.run(60_000)
  unit_driver.hold_the_inbox_ask()
  let #(_, taken) = support.entered()
  assert list.contains(
    rule_support.effects_of(taken),
    OwnEffect(step.JoinGroup(step.CharacterNamed("ab cd"))),
  )
    as "the entry joins the character's name group"
  let assert AskStore(store.Mail(store.SettleMail(character_id:, ..))) =
    support.ask_request(taken)
    as "the step ends in the read of the due mail, which the shell asks after the step's effects, so after the join"
  assert character_id == support.world_character().character_id
  assert support.heard(taken:, cipher: support.keyed())
    |> mail_support.inboxes_in
    == []
    as "nothing of the inbox is written before the store answers"
}

pub fn game_connection_mail_login_between_write_and_tell_test() -> Nil {
  use <- owned_test.run(60_000)
  let sender = account_store_support.stored_holding(worn: [], items: [])
  let recipient = recipient_of(stored: sender)
  let state = sender_in_the_world(stored: sender)
  // The send commits, and its answer holds the tell the sender's connection makes.
  let #(_, asked, sent) =
    served(
      state:,
      stored: sender,
      bytes: send_bytes(subject: "Hello", body: "A line"),
      most: 2,
    )
  let assert [store.Friendships(store.FindCharacterByName(..)), store.Mail(_)] =
    asked
    as "a find of the name, then the one write"
  assert waiting_tells(taken: sent) == 1
    as "the saved send tells the recipient's name that a mail waits"
  // The recipient plays after the commit and before the tell reaches the connection.
  let #(state, listed) = played(stored: recipient)
  let assert [inbox] = mail_support.inboxes_in(frames: listed)
    as "the play's read lists the mail in one 0x05A3"
  assert inbox.new_mail == 0 as "the read's frame holds no new-mail flag"
  let assert [_] = inbox.mails
  // The tell arrives: the inbox is read again, and the client holds every row of it.
  let #(state, noticed) =
    support.feed(
      state:,
      event: OwnEvent(Woken(unit_exchange.SentByChat(chat_tell.MailWaiting))),
    )
  let #(_, again) = answered_by_store(state:, stored: recipient, taken: noticed)
  assert heard(taken: again) == []
    as "a mail the client holds is not told again"
  assert rule_support.asked(again) == None && !rule_support.stops(again)
  account_store_support.stop(sender.store)
}

pub fn game_connection_mail_send_open_delete_relog_test() -> Nil {
  use <- owned_test.run(60_000)
  let sender = account_store_support.stored_holding(worn: [], items: [])
  let recipient = recipient_of(stored: sender)
  let sender_number = store.character_id_number(id: sender.character_id)
  let recipient_number = store.character_id_number(id: recipient.character_id)
  let credits =
    mail_store_support.credits_of(
      store: sender.store,
      character_id: sender_number,
    )
  // A row not due for an hour: the recipient's logins do not list it.
  let _later =
    mail_store_support.insert(
      store: sender.store,
      recipient: recipient_number,
      sender: sender_number,
      subject: "Later",
      body: "Not due",
      due_in_seconds: 3600,
    )
  // The send: the find, then the write, and the client told of the purse alone.
  let #(_, asked, sent) =
    served(
      state: sender_in_the_world(stored: sender),
      stored: sender,
      bytes: send_bytes(subject: "Hello", body: "A line"),
      most: 2,
    )
  let assert [store.Friendships(store.FindCharacterByName(..)), store.Mail(_)] =
    asked
    as "a find of the name, then the one write"
  let frames = heard(taken: sent)
  assert mail_support.credit_totals_in(frames:)
    == [credits - mail_support.cost()]
    as "the purse the client is told is the credits less the cost of a send"
  assert mail_support.results_in(frames:) == []
    as "a send that is saved sends no result"
  assert mail_store_support.credits_of(
      store: sender.store,
      character_id: sender_number,
    )
    == credits - mail_support.cost()
    as "the store took the cost with the write"
  let assert [_later_row, mail_row] =
    mail_store_support.rows(store: sender.store)
    as "the send wrote one row, beside the seeded one"
  assert mail_row
    == mail_store_support.Row(
      mail_id: mail_row.mail_id,
      recipient_id: recipient_number,
      sender_id: Some(sender_number),
      subject: "Hello",
      body: "A line",
      read: False,
      due: True,
    )
    as "the row is the client's texts for the recipient, from the sender, due and unread"
  let mail_id = mail_row.mail_id
  // The recipient's first login lists the one due mail, unread.
  let #(state, listed) = played(stored: recipient)
  assert mail_support.month_checked(mails: mail_support.mails_in(frames: listed))
    == [
      mail_support.sent_entry(
        mail_id:,
        sender: sender_number,
        subject: "Hello",
        body: "A line",
        read: False,
      ),
    ]
    as "the inbox lists the due mail and not the one due in an hour"
  // The open: nothing is written to the client, and the row is read.
  let #(state, _, opened) =
    served(
      state:,
      stored: recipient,
      bytes: open_bytes(mail_ids: [mail_id]),
      most: 1,
    )
  assert heard(taken: opened) == [] as "an open is answered with nothing"
  assert mail_store_support.read_at(store: sender.store, mail_id:) != ""
    as "the open set read_at"
  // The next login lists it read.
  let #(_, listed) = played(stored: recipient)
  assert mail_support.month_checked(mails: mail_support.mails_in(frames: listed))
    == [
      mail_support.sent_entry(
        mail_id:,
        sender: sender_number,
        subject: "Hello",
        body: "A line",
        read: True,
      ),
    ]
    as "the next login lists the mail with the read flag"
  // The delete: one 0x05A7 for the id, and a second delete of it is result 71.
  let #(state, _, deleted) =
    served(
      state:,
      stored: recipient,
      bytes: delete_bytes(mail_ids: [mail_id]),
      most: 1,
    )
  assert mail_support.deleted_in(frames: heard(taken: deleted)) == [mail_id]
    as "the delete is told by one 0x05A7 with the id"
  let #(_, _, again) =
    served(
      state:,
      stored: recipient,
      bytes: delete_bytes(mail_ids: [mail_id]),
      most: 1,
    )
  assert mail_support.deleted_in(frames: heard(taken: again)) == []
    && mail_support.results_in(frames: heard(taken: again))
    == [#(mail_support.delete_action, mail_id, does_not_exist)]
    as "a second delete of the same id is told result 71 and no 0x05A7"
  assert list.map(mail_store_support.rows(store: sender.store), fn(row) {
      row.subject
    })
    == ["Later"]
    as "the store keeps only the row not due"
  // A further login shows none.
  let #(_, listed) = played(stored: recipient)
  assert mail_support.inboxes_in(frames: listed) == []
    as "a login with no due mail is sent no 0x05A3"
  account_store_support.stop(sender.store)
}

pub fn game_connection_mail_bad_bytes_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(send) =
    mail_send.encode(mail_support.plain(subject: "Hi", body: "Body", speed: 0))
    as "the send encodes"
  let assert Ok(open) = mail_open.encode(MailOpen(mail_ids: [1, 2]))
    as "the open encodes"
  let assert Ok(delete) = mail_delete.encode(MailDelete(mail_ids: [1, 2]))
    as "the delete encodes"
  let assert Ok(take_item) =
    mail_take_item.encode(MailTakeItem(
      mail_id: 1,
      position: 0,
      mailbox_unit_id: 0,
    ))
    as "the take of an item encodes"
  let assert Ok(take_credits) =
    mail_take_credits.encode(MailTakeCredits(mail_id: 1, mailbox_unit_id: 0))
    as "the take of the credits encodes"
  let rows = [
    #(
      "a take of an item without its last byte",
      mail_take_item.message_id,
      intent_support.cut_short(take_item),
    ),
    #(
      "a take of the credits without its last byte",
      mail_take_credits.message_id,
      intent_support.cut_short(take_credits),
    ),
    #("a send with an empty body", mail_send.message_id, <<>>),
    #("an open with an empty body", mail_open.message_id, <<>>),
    #("a delete with an empty body", mail_delete.message_id, <<>>),
    #(
      "a send without its last byte",
      mail_send.message_id,
      intent_support.cut_short(send),
    ),
    #(
      "an open of two ids with one",
      mail_open.message_id,
      intent_support.cut_short(open),
    ),
    #(
      "a delete of two ids with one",
      mail_delete.message_id,
      intent_support.cut_short(delete),
    ),
  ]
  list.each(rows, fn(row) {
    let #(what, message_id, body) = row
    let #(state, taken) =
      support.read(
        state: support.in_world(),
        bytes: support.keyed_world_message(message_id:, body:),
      )
    assert support.ask_request(taken)
      == support.save_asked(sequence: 1, place: support.entry_place())
      as {
        what
        <> ": a body the client's reader refuses ends the connection, the player's place saved first"
      }
    assert rule_support.writes(taken) == [] && !rule_support.stops(taken)
    assert list.length(rule_support.logs_of(step: taken, level: LogError)) == 1
      as "and one error line says what the client did"
    let #(_, ended) =
      support.answer(state:, taken:, outcome: support.place_saved())
    assert rule_support.effects_of(ended) == [step.Stop]
      as { what <> ": nothing is written to a client that is no client" }
  })
  // The control: the same frames whole are taken.
  let #(_, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(
        message_id: mail_send.message_id,
        body: send,
      ),
    )
  assert store_support.store_request(request: support.ask_request(taken))
    == store.Friendships(
      store.FindCharacterByName(folded_name: character_name.fold(
        name: mail_support.recipient,
      )),
    )
    as "the whole send is taken: the refusal above is the length, not the frame"
  let #(_, taken) =
    support.read(
      state: support.in_world(),
      bytes: support.keyed_world_message(
        message_id: mail_open.message_id,
        body: open,
      ),
    )
  assert rule_support.asked(taken) != None && !rule_support.stops(taken)
    as "the whole open is taken"
}
