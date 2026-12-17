//// What the tests of the plain mail on the real store share (`mail_store_test`,
//// `game_connection_mail_test`): the rows of `"character".character_mail` and the credits of a
//// character read and seeded straight from the database, and the requests of the mail asked of
//// a store. The columns are those of `priv/migrations/0091_character_mail.sql`.

import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type MailAnswer, type SessionEpoch,
}
import gleam/dynamic/decode
import gleam/int
import gleam/option.{type Option}
import platform/store/account_store_support.{type Store}
import pog

/// A row of the mail table as the tests read it: whom it is for, who sent it, the texts, whether
/// it was read and whether it is due now.
pub type Row {
  Row(
    mail_id: Int,
    recipient_id: Int,
    sender_id: Option(Int),
    subject: String,
    body: String,
    read: Bool,
    due: Bool,
  )
}

/// Every row of the table, by id.
pub fn rows(store store: Store) -> List(Row) {
  let assert Ok(returned) =
    pog.query(
      "select mail_id, recipient_id, sender_id, subject, body, read_at is not null, deliver_at <= now() from \"character\".character_mail order by mail_id",
    )
    |> pog.returning({
      use mail_id <- decode.field(0, decode.int)
      use recipient_id <- decode.field(1, decode.int)
      use sender_id <- decode.field(2, decode.optional(decode.int))
      use subject <- decode.field(3, decode.string)
      use body <- decode.field(4, decode.string)
      use read <- decode.field(5, decode.bool)
      use due <- decode.field(6, decode.bool)
      decode.success(Row(
        mail_id:,
        recipient_id:,
        sender_id:,
        subject:,
        body:,
        read:,
        due:,
      ))
    })
    |> pog.execute(store.pool)
    as "the mail rows were read"
  returned.rows
}

/// A row seeded as a test seeds a state the server reaches by a longer way: a mail from
/// `sender` to `recipient`, due `due_in_seconds` from now (negative for the past), and its id.
pub fn insert(
  store store: Store,
  recipient recipient: Int,
  sender sender: Int,
  subject subject: String,
  body body: String,
  due_in_seconds due_in_seconds: Int,
) -> Int {
  let assert Ok(returned) =
    pog.query(
      "insert into \"character\".character_mail (recipient_id, sender_id, subject, body, sent_at, deliver_at) values ($1, $2, $3, $4, now() - interval '1 day', now() + $5::bigint * interval '1 second') returning mail_id",
    )
    |> pog.parameter(pog.int(recipient))
    |> pog.parameter(pog.int(sender))
    |> pog.parameter(pog.text(subject))
    |> pog.parameter(pog.text(body))
    |> pog.parameter(pog.int(due_in_seconds))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the mail row was inserted"
  let assert [mail_id] = returned.rows as "one row was made"
  mail_id
}

/// The text of the moment the row was read, or an empty text when it was not.
pub fn read_at(store store: Store, mail_id mail_id: Int) -> String {
  let assert Ok(returned) =
    pog.query(
      "select coalesce(read_at::text, '') from \"character\".character_mail where mail_id = $1",
    )
    |> pog.parameter(pog.int(mail_id))
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(store.pool)
    as "read_at was read"
  let assert [text] = returned.rows as "the row exists"
  text
}

/// The row's read moment set to a day long past, as a test seeds an earlier open.
pub fn set_read_long_ago(store store: Store, mail_id mail_id: Int) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update \"character\".character_mail set read_at = timestamptz '2020-01-01 00:00:00+00', sent_at = timestamptz '2019-12-31 00:00:00+00' where mail_id = $1",
    )
    |> pog.parameter(pog.int(mail_id))
    |> pog.execute(store.pool)
    as "read_at was set"
  Nil
}

/// The credits the character holds, read from `character_currency` (0 with no row).
pub fn credits_of(store store: Store, character_id character_id: Int) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select coalesce((select amount from character_currency where character_id = $1 and currency_type_id = 1), 0)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the credits were read"
  let assert [amount] = returned.rows as "one value was read"
  amount
}

/// The credits of the character set to `amount`.
pub fn set_credits(
  store store: Store,
  character_id character_id: Int,
  amount amount: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(amount))
    |> pog.execute(store.pool)
    as "the credits were set"
  Nil
}

/// The store's answer to a send from `sender` under `epoch` to `recipient`.
pub fn send(
  store store: Store,
  account account: AccountId,
  sender sender: Int,
  epoch epoch: SessionEpoch,
  recipient recipient: Int,
  credits_held credits_held: Int,
  cost cost: Int,
  subject subject: String,
  body body: String,
) -> MailAnswer {
  ask(
    store:,
    request: send_request(
      account:,
      sender:,
      epoch:,
      recipient:,
      credits_held:,
      cost:,
      subject:,
      body:,
    ),
  )
}

/// The request of a send from `sender` under `epoch` to `recipient`, due at once.
pub fn send_request(
  account account: AccountId,
  sender sender: Int,
  epoch epoch: SessionEpoch,
  recipient recipient: Int,
  credits_held credits_held: Int,
  cost cost: Int,
  subject subject: String,
  body body: String,
) -> store.MailRequest {
  store.SendMail(
    account_id: account,
    character_id: store.character_id(sender),
    session_epoch: epoch,
    recipient_id: store.character_id(recipient),
    credits_held:,
    cost:,
    subject:,
    body:,
    deliver_after_seconds: 0,
  )
}

/// The store's answer to the mail request.
pub fn ask(
  store store: Store,
  request request: store.MailRequest,
) -> MailAnswer {
  let assert store.ForMail(answer) =
    account_store_support.ask(store:, request: store.Mail(request:))
    as "a mail request is answered with the answer of the mail"
  answer
}

/// The store's answer to the open of the mails by the character.
pub fn open(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
  epoch epoch: SessionEpoch,
  mail_ids mail_ids: List(Int),
) -> MailAnswer {
  ask(
    store:,
    request: store.MarkMailRead(
      account_id: account,
      character_id:,
      session_epoch: epoch,
      mail_ids:,
    ),
  )
}

/// The store's answer to the delete of the mails by the character.
pub fn delete(
  store store: Store,
  account account: AccountId,
  character_id character_id: CharacterId,
  epoch epoch: SessionEpoch,
  mail_ids mail_ids: List(Int),
) -> MailAnswer {
  ask(
    store:,
    request: store.DeleteMail(
      account_id: account,
      character_id:,
      session_epoch: epoch,
      mail_ids:,
    ),
  )
}

/// The key of the advisory lock the gate of `gate_inserts` waits for.
pub const gate_key = 2326

/// Makes every insert into the mail table wait, before its row is written, for the advisory lock
/// `gate_key` in shared mode, so a test that holds it in exclusive mode (`table_lock_support`)
/// holds every send of the store between its character lock and its foreign-key check. The
/// statements that wait show in `load_wait_lock.waiting`. The database is the test's own.
pub fn gate_inserts(store store: Store) -> Nil {
  let run = fn(statement) {
    let assert Ok(_) = pog.query(statement) |> pog.execute(store.pool)
      as "the gate was made"
    Nil
  }
  run(
    "create function mail_gate() returns trigger language plpgsql as $$ begin perform pg_advisory_xact_lock_shared("
    <> int.to_string(gate_key)
    <> "); return new; end $$",
  )
  run(
    "create trigger mail_gate before insert on \"character\".character_mail for each row execute function mail_gate()",
  )
}
