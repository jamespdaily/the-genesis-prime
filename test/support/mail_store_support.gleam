//// What the tests of the mail on the real store share (`mail_store_test`,
//// `mail_goods_store_test`, `game_connection_mail_test`): the rows of
//// `"character".character_mail`, the items of the bags and of the mail and the credits of a
//// character, read and seeded straight from the database, and the requests of the mail asked of
//// a store. The columns are those of `priv/migrations/0091_character_mail.sql` and
//// `0108_mail_goods.sql`.

import genesis_prime/data/table/id.{Item2Id}
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type HeldItem, type MailAnswer,
  type SessionEpoch,
}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option}
import platform/store/account_store_support.{type Store}
import pog
import support/item_builder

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
  credits_in(pool: store.pool, character_id:)
}

/// `credits_of` on the pool of a whole server.
pub fn credits_in(
  pool pool: pog.Connection,
  character_id character_id: Int,
) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select coalesce((select amount from character_currency where character_id = $1 and currency_type_id = 1), 0)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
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
  set_credits_in(pool: store.pool, character_id:, amount:)
}

/// `set_credits` on the pool of a whole server.
pub fn set_credits_in(
  pool pool: pog.Connection,
  character_id character_id: Int,
  amount amount: Int,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "insert into character_currency (character_id, currency_type_id, amount) values ($1, 1, $2) on conflict (character_id, currency_type_id) do update set amount = excluded.amount",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(amount))
    |> pog.execute(pool)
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
    gift_credits: 0,
    items: [],
    subject:,
    body:,
    deliver_after_seconds: 0,
    expire_after_days: 30,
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

/// A stack of `stack_count` of the Item2 row `item2_id` put in the bag slot `bag_index` of the
/// character, as the character then holds it.
pub fn give_item(
  store store: Store,
  character_id character_id: Int,
  item2_id item2_id: Int,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
) -> HeldItem {
  give_item_in(
    pool: store.pool,
    character_id:,
    item2_id:,
    bag_index:,
    stack_count:,
  )
}

/// `give_item` on the pool of a whole server.
pub fn give_item_in(
  pool pool: pog.Connection,
  character_id character_id: Int,
  item2_id item2_id: Int,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
) -> HeldItem {
  let assert Ok(returned) =
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, $3, $4, 0) returning item_guid",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(item2_id))
    |> pog.parameter(pog.int(bag_index))
    |> pog.parameter(pog.int(stack_count))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(pool)
    as "the item was stored"
  let assert [item_guid] = returned.rows as "one item was made"
  item_builder.made(
    item_guid:,
    item2_id: Item2Id(item2_id),
    stack: store.NewStack(
      location: 1,
      bag_index:,
      stack_count:,
      words: store.plain_words,
    ),
  )
}

/// The guid and the bag index of each item in the character's bags, by guid.
pub fn bags_of(
  store store: Store,
  character_id character_id: Int,
) -> List(#(Int, Int)) {
  pairs(
    store:,
    query: "select item_guid, bag_index::int from character_item where character_id = $1 and location = 1 order by item_guid",
    parameters: [pog.int(character_id)],
  )
}

/// The mail and the guid of each item that is in a mail, by guid.
pub fn mailed_items(store store: Store) -> List(#(Int, Int)) {
  pairs(
    store:,
    query: "select mail_id, item_guid from \"character\".mail_item order by item_guid",
    parameters: [],
  )
}

/// The id of each mail that holds credits and the credits it holds, by id.
pub fn gifts(store store: Store) -> List(#(Int, Int)) {
  pairs(
    store:,
    query: "select mail_id, gift_credits from \"character\".character_mail where gift_credits > 0 order by mail_id",
    parameters: [],
  )
}

fn pairs(
  store store: Store,
  query query: String,
  parameters parameters: List(pog.Value),
) -> List(#(Int, Int)) {
  let asked =
    list.fold(parameters, pog.query(query), fn(asked, parameter) {
      pog.parameter(asked, parameter)
    })
  let assert Ok(returned) =
    asked
    |> pog.returning({
      use first <- decode.field(0, decode.int)
      use second <- decode.field(1, decode.int)
      decode.success(#(first, second))
    })
    |> pog.execute(store.pool)
    as "the rows were read"
  returned.rows
}

/// The store's answer to a send from `sender` under `epoch` to `recipient` that carries `gift`
/// credits and `items`, due at once.
pub fn send_goods(
  store store: Store,
  account account: AccountId,
  sender sender: Int,
  epoch epoch: SessionEpoch,
  recipient recipient: Int,
  credits_held credits_held: Int,
  cost cost: Int,
  gift gift: Int,
  items items: List(HeldItem),
) -> MailAnswer {
  ask(
    store:,
    request: send_goods_request(
      account:,
      sender:,
      epoch:,
      recipient:,
      credits_held:,
      cost:,
      gift:,
      items:,
    ),
  )
}

/// The request of the send of `send_goods`.
pub fn send_goods_request(
  account account: AccountId,
  sender sender: Int,
  epoch epoch: SessionEpoch,
  recipient recipient: Int,
  credits_held credits_held: Int,
  cost cost: Int,
  gift gift: Int,
  items items: List(HeldItem),
) -> store.MailRequest {
  store.SendMail(
    account_id: account,
    character_id: store.character_id(sender),
    session_epoch: epoch,
    recipient_id: store.character_id(recipient),
    credits_held:,
    cost:,
    gift_credits: gift,
    items:,
    subject: "Goods",
    body: "For you",
    deliver_after_seconds: 0,
    expire_after_days: 30,
  )
}

/// The store's answer to the listing of the character's mail.
pub fn settle(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
) -> List(store.StoredMail) {
  let assert store.DueMail(mails) =
    ask(
      store:,
      request: store.SettleMail(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: epoch,
      ),
    )
    as "the character's due mail was listed"
  mails
}

/// The request of the take of the item `item_guid` of the mail into the bag slot `bag_index`.
pub fn take_item_request(
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  mail_id mail_id: Int,
  item_guid item_guid: Int,
  bag_index bag_index: Int,
) -> store.MailRequest {
  store.TakeMailItem(
    account_id: account,
    character_id: store.character_id(character_id),
    session_epoch: epoch,
    mail_id:,
    item_guid:,
    bag_index:,
  )
}

/// The request of the take of the credits of the mail that holds `gift`, by a character that
/// holds `credits_held`.
pub fn take_credits_request(
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: SessionEpoch,
  mail_id mail_id: Int,
  gift gift: Int,
  credits_held credits_held: Int,
) -> store.MailRequest {
  store.TakeMailCredits(
    account_id: account,
    character_id: store.character_id(character_id),
    session_epoch: epoch,
    mail_id:,
    gift_credits: gift,
    credits_held:,
  )
}
