//// What the tests of the custom chat channels on the real store share (`character_chat_store_test`,
//// `chat_store_test`): the rows of `"character".character_chat_channel` and
//// `"character".character_chat_member` read and seeded straight from the database, a store on a
//// database of its own with some characters, and the requests of the chat asked of a store. The
//// columns are those of `priv/migrations/0092_chat_channel.sql`.

import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/store.{
  type AccountId, type ChatAnswer, type ChatMembership, ChatMembership,
}
import genesis_prime/platform/store/worker
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/string
import platform/store/account_store_support.{type Store}
import pog
import support/character_support
import support/database_support
import support/table_lock_support
import tools/open_wait

/// A store on a database of its own and the characters of one account on it, ids in the order
/// of `names`.
pub type Cast {
  Cast(
    store: Store,
    database: String,
    account: AccountId,
    characters: List(Int),
  )
}

/// Names that pass the client's rule for a character's name, one for each character of a cast.
const names = [
  "Zed Qu", "Abe Cd", "Cy Dee", "Di Eff", "Ed Gee", "Fy Hix", "Gi Jay",
]

/// A store of `pool_size` connections and `count` characters of one account (at most 7).
pub fn cast(pool_size pool_size: Int, characters count: Int) -> Cast {
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size:)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let characters =
    list.take(names, count)
    |> list.map(fn(name) {
      character_support.insert(
        pool: store.pool,
        account:,
        name:,
        class_id: 1,
        path: 2,
      )
    })
  Cast(store:, database:, account:, characters:)
}

/// The digits 0 to 9 as the letters a name may hold.
const pad_letters = "abcdefghij"

/// The number of the character whose name `insert_pads` made, in a statement that reads the
/// character table as `character`.
pub const pad_number_sql =
  "translate(substring(character.name from 5), 'abcdefghij', '0123456789')::int"

/// The name of the `number`th character `insert_pads` makes: "Pad " and the number's four
/// digits as the letters a to j, since a name holds no digit.
pub fn pad_name(number number: Int) -> String {
  let letters = string.to_graphemes(pad_letters)
  "Pad "
  <> {
    int.to_string(10_000 + number)
    |> string.drop_start(1)
    |> string.to_graphemes
    |> list.map(fn(digit) {
      let assert Ok(value) = int.parse(digit) as "a digit"
      let assert [letter, ..] = list.drop(letters, value) as "its letter"
      letter
    })
    |> string.concat
  }
}

/// Inserts `count` characters of the account, numbered from 1 and named by `pad_name`, with
/// one statement: for a test that needs more than a cast makes.
pub fn insert_pads(
  store store: Store,
  account account: AccountId,
  count count: Int,
) -> Nil {
  let store.AccountId(account) = account
  run(
    store:,
    sql: "insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) select "
      <> int.to_string(account)
      <> ", 'Pad ' || translate(lpad(n::text, 4, '0'), '0123456789', '"
      <> pad_letters
      <> "'), 1, 3, 1, 166, 9, 2, 1387, 1100, 1.5, 2.5, 3.5, 4 from generate_series(1, "
      <> int.to_string(count)
      <> ") as n",
  )
}

/// The cast with its store stopped and a new store started on the same database, as a server
/// restart leaves it.
pub fn restart(cast cast: Cast, pool_size pool_size: Int) -> Cast {
  account_store_support.stop(cast.store)
  let store =
    account_store_support.start_store_in(database: cast.database, pool_size:)
  Cast(..cast, store:)
}

/// The one character of a cast of at least one.
pub fn first(cast cast: Cast) -> Int {
  let assert [character, ..] = cast.characters as "the cast has a character"
  character
}

/// The character at `index` (from 0) of the cast.
pub fn nth(cast cast: Cast, index index: Int) -> Int {
  let assert Ok(character) = list.drop(cast.characters, index) |> list.first
    as "the cast has that many characters"
  character
}

/// A channel row as the tests read it.
pub type Channel {
  Channel(channel_id: Int, name: String, password: Option(String))
}

/// A member row as the tests read it.
pub type Row {
  Row(
    channel_id: Int,
    character_id: Int,
    is_owner: Bool,
    is_moderator: Bool,
    is_muted: Bool,
  )
}

/// Every channel row, by id.
pub fn channels(store store: Store) -> List(Channel) {
  read(
    store:,
    sql: "select channel_id, name, password from \"character\".character_chat_channel order by channel_id",
    decoder: {
      use channel_id <- decode.field(0, decode.int)
      use name <- decode.field(1, decode.string)
      use password <- decode.field(2, decode.optional(decode.string))
      decode.success(Channel(channel_id:, name:, password:))
    },
  )
}

/// Every member row, by channel then character.
pub fn rows(store store: Store) -> List(Row) {
  read(
    store:,
    sql: "select channel_id, character_id, is_owner, is_moderator, is_muted from \"character\".character_chat_member order by channel_id, character_id",
    decoder: {
      use channel_id <- decode.field(0, decode.int)
      use character_id <- decode.field(1, decode.int)
      use is_owner <- decode.field(2, decode.bool)
      use is_moderator <- decode.field(3, decode.bool)
      use is_muted <- decode.field(4, decode.bool)
      decode.success(Row(
        channel_id:,
        character_id:,
        is_owner:,
        is_moderator:,
        is_muted:,
      ))
    },
  )
}

/// The member rows of one channel, by character.
pub fn rows_of(store store: Store, channel channel_id: Int) -> List(Row) {
  list.filter(rows(store:), fn(row) { row.channel_id == channel_id })
}

/// The one row of the character in the channel.
pub fn row_of(
  store store: Store,
  channel channel_id: Int,
  character character_id: Int,
) -> Row {
  let assert [row] =
    list.filter(rows_of(store:, channel: channel_id), fn(row) {
      row.character_id == character_id
    })
    as "the character has one row in the channel"
  row
}

/// Whether the character's row is in the character table.
pub fn character_exists(
  store store: Store,
  character character_id: Int,
) -> Bool {
  let assert [count] =
    read(
      store:,
      sql: "select count(*)::int from \"character\".\"character\" where character_id = "
        <> int.to_string(character_id),
      decoder: decode.at([0], decode.int),
    )
    as "a count is one row"
  count == 1
}

/// The characters that own the channel: one when it is whole.
pub fn owners_of(store store: Store, channel channel_id: Int) -> List(Int) {
  rows_of(store:, channel: channel_id)
  |> list.filter(fn(row) { row.is_owner })
  |> list.map(fn(row) { row.character_id })
}

fn read(
  store store: Store,
  sql sql: String,
  decoder decoder: decode.Decoder(row),
) -> List(row) {
  let assert Ok(returned) =
    pog.query(sql)
    |> pog.returning(decoder)
    |> pog.execute(store.pool)
    as "the rows were read"
  returned.rows
}

/// A statement the test runs straight on the database, as it seeds a state the server reaches by
/// a longer way, or the error the database gave.
pub fn execute(
  store store: Store,
  sql sql: String,
) -> Result(Nil, pog.QueryError) {
  pog.query(sql) |> pog.execute(store.pool) |> result.replace(Nil)
}

/// The same for a statement the test expects the database to take.
pub fn run(store store: Store, sql sql: String) -> Nil {
  let assert Ok(Nil) = execute(store:, sql:) as "the statement was taken"
  Nil
}

/// A channel row inserted with SQL: its id, or the error the table gave.
pub fn insert_channel(
  store store: Store,
  name name: String,
  password password: Option(String),
) -> Result(Int, pog.QueryError) {
  pog.query(
    "insert into \"character\".character_chat_channel (name, password) values ($1, $2) returning channel_id",
  )
  |> pog.parameter(pog.text(name))
  |> pog.parameter(pog.nullable(pog.text, password))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(store.pool)
  |> result.map(fn(returned) {
    let assert [channel_id] = returned.rows as "an insert returns its row's id"
    channel_id
  })
}

/// A member row inserted with SQL, with the flags given, the number above the character's
/// highest and the rest by the table's defaults.
pub fn insert_member(
  store store: Store,
  channel channel_id: Int,
  character character_id: Int,
  owner is_owner: Bool,
  moderator is_moderator: Bool,
) -> Result(Nil, pog.QueryError) {
  pog.query(
    "insert into \"character\".character_chat_member (channel_id, character_id, is_owner, is_moderator, slot) values ($1, $2, $3, $4, (select coalesce(max(slot), 0) + 1 from \"character\".character_chat_member where character_id = $2))",
  )
  |> pog.parameter(pog.int(channel_id))
  |> pog.parameter(pog.int(character_id))
  |> pog.parameter(pog.bool(is_owner))
  |> pog.parameter(pog.bool(is_moderator))
  |> pog.execute(store.pool)
  |> result.replace(Nil)
}

/// The moment the character joined the channel, set to `at` (a timestamp text), as a test seeds
/// an earlier join.
pub fn set_joined_at(
  store store: Store,
  channel channel_id: Int,
  character character_id: Int,
  at at: String,
) -> Nil {
  let assert Ok(_) =
    pog.query(
      "update \"character\".character_chat_member set joined_at = $3::text::timestamptz where channel_id = $1 and character_id = $2",
    )
    |> pog.parameter(pog.int(channel_id))
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.text(at))
    |> pog.execute(store.pool)
    as "joined_at was set"
  Nil
}

/// The store's answer to the chat request.
pub fn ask(
  store store: Store,
  request request: store.ChatRequest,
) -> ChatAnswer {
  let assert store.ForChat(answer) =
    account_store_support.ask(store:, request: store.Chat(request:))
    as "a chat request is answered with the answer of the chat"
  answer
}

/// The store's answer to a chat request asked with the deadline `within_ms` from now.
pub fn ask_within(
  store store: Store,
  request request: store.ChatRequest,
  within_ms within_ms: Int,
) -> store.Answer {
  account_store_support.ask_within(
    store:,
    request: store.Chat(request:),
    within_ms:,
  )
}

/// What a request asked with `start` came to: its answer, or the end of its worker before one.
pub type Outcome {
  Answered(store.Answer)
  WorkerEnded
}

/// A request started with `start`: what it will come to, and its worker, which a test may kill.
pub type Started {
  Started(outcome: process.Selector(Outcome), worker: process.Pid)
}

/// Starts the request on a worker of the store and returns at once; `outcome` waits for what
/// it came to.
pub fn start(store store: Store, request request: store.Request) -> Started {
  start_within(
    store:,
    request:,
    within_ms: account_store_support.ask_deadline_ms,
  )
}

/// `start` with the asker's deadline `within_ms` from now.
pub fn start_within(
  store store: Store,
  request request: store.Request,
  within_ms within_ms: Int,
) -> Started {
  let replies = process.new_subject()
  let assert Ok(ToWorker(pid)) =
    worker.ask(
      store.name,
      request,
      account_store_support.ends_in(within_ms:),
      fn(answer) { process.send(replies, answer) },
    )
    as "the store started a worker"
  Started(
    worker: pid,
    outcome: process.new_selector()
      |> process.select_map(replies, Answered)
      |> process.select_specific_monitor(process.monitor(pid), fn(_down) {
        WorkerEnded
      }),
  )
}

/// `start` of a chat request.
pub fn start_chat(
  store store: Store,
  request request: store.ChatRequest,
) -> Started {
  start(store:, request: store.Chat(request:))
}

/// What a request started with `start` came to, waiting for it.
pub fn outcome(started started: Started) -> Outcome {
  open_wait.selected(
    selector: started.outcome,
    what: "a request's answer or the end of its worker",
  )
}

/// The key of the advisory lock the gates of `gate_member_updates` and `gate_member_inserts` wait
/// for.
pub const gate_key = 2377

fn create_gate_function(store store: Store) -> Nil {
  run(
    store:,
    sql: "create or replace function chat_gate() returns trigger language plpgsql as $$ begin perform pg_advisory_xact_lock_shared("
      <> int.to_string(gate_key)
      <> "); return new; end $$",
  )
}

/// Makes every update of the member row of the character wait, before the row is written, for
/// the advisory lock `gate_key` in shared mode, so a test that holds it in exclusive mode
/// (`hold_gate`) holds a request that changes that row after the statement that decided on it
/// has read its snapshot. The statements that wait show in `load_wait_lock.waiting`. The
/// database is the test's own.
pub fn gate_member_updates(
  store store: Store,
  character character_id: Int,
) -> Nil {
  create_gate_function(store:)
  run(
    store:,
    sql: "create trigger chat_gate_update before update on \"character\".character_chat_member for each row when (old.character_id = "
      <> int.to_string(character_id)
      <> ") execute function chat_gate()",
  )
}

/// Makes every insert of a member row wait for the advisory lock `gate_key` in shared mode, as
/// `gate_member_updates` does for an update, so a join waits after it has taken its locks and
/// decided and before its row is written.
pub fn gate_member_inserts(store store: Store) -> Nil {
  create_gate_function(store:)
  run(
    store:,
    sql: "create trigger chat_gate_insert before insert on \"character\".character_chat_member for each row execute function chat_gate()",
  )
}

/// Holds the advisory lock `gate_key` in exclusive mode, in a transaction of another connection
/// of the store's pool, until `table_lock_support.release_lock`.
pub fn hold_gate(store store: Store) -> table_lock_support.Lock {
  table_lock_support.hold_open(pool: store.pool, work: fn(connection) {
    let assert Ok(_) =
      pog.query(
        "select count(*) from (select pg_advisory_xact_lock("
        <> int.to_string(gate_key)
        <> ")) as taken",
      )
      |> pog.execute(connection)
      as "the gate was taken"
    Nil
  })
}

/// How many sessions of the store's database are idle inside an open transaction now.
pub fn open_transactions(store store: Store) -> Int {
  let assert Ok(returned) =
    pog.query(
      "select count(*)::int from pg_stat_activity where state like 'idle in transaction%' and datname = current_database()",
    )
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the open transactions were counted"
  let assert [count] = returned.rows as "the count is one row"
  count
}

/// The row of the member of the channel locked for update in a transaction of another connection
/// of the store's pool, until `table_lock_support.release_lock`: a statement of the store that
/// changes that row waits.
pub fn hold_member_row(
  store store: Store,
  channel channel_id: Int,
  character character_id: Int,
) -> table_lock_support.Lock {
  table_lock_support.hold_open(pool: store.pool, work: fn(connection) {
    let assert Ok(_) =
      pog.query(
        "select 1 from \"character\".character_chat_member where channel_id = $1 and character_id = $2 for update",
      )
      |> pog.parameter(pog.int(channel_id))
      |> pog.parameter(pog.int(character_id))
      |> pog.execute(connection)
      as "the member's row was locked"
    Nil
  })
}

/// The join of the character to the channel by name, with the password given or none.
pub fn join(
  store store: Store,
  character character_id: Int,
  name name: String,
  password password: Option(String),
) -> ChatAnswer {
  ask(
    store:,
    request: store.JoinChatChannel(
      epoch: 0,
      character_id: store.character_id(character_id),
      name:,
      password:,
      number: 0,
    ),
  )
}

/// A join the store takes: the membership it answers.
pub fn joined(
  store store: Store,
  character character_id: Int,
  name name: String,
) -> ChatMembership {
  let assert store.ChatJoined(membership:) =
    join(store:, character: character_id, name:, password: option.None)
    as "the join is taken"
  membership
}

/// The membership a join answers: the character in the channel with the flags, under the
/// number `number`.
pub fn membership(
  character character_id: Int,
  channel channel_id: Int,
  name name: String,
  owner is_owner: Bool,
  number number: Int,
) -> ChatMembership {
  ChatMembership(
    character_id: store.character_id(character_id),
    channel_id:,
    name:,
    is_owner:,
    is_moderator: False,
    is_muted: False,
    number:,
  )
}

pub fn leave(
  store store: Store,
  character character_id: Int,
  channel channel_id: Int,
) -> ChatAnswer {
  ask(
    store:,
    request: store.LeaveChatChannel(
      epoch: 0,
      character_id: store.character_id(character_id),
      channel_id:,
    ),
  )
}

/// The name of the character, by which a change names its target.
pub fn name_of(store store: Store, character character_id: Int) -> String {
  let assert Ok(returned) =
    pog.query("select name from character where character_id = $1")
    |> pog.parameter(pog.int(character_id))
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(store.pool)
    as "the character's name was read"
  let assert [name] = returned.rows as "the character is there"
  name
}

/// The store's answer to a change, a stored one of any kind as `ChatDone`: what a change
/// answers about its member is tested by itself.
fn change(
  store store: Store,
  request request: store.ChatRequest,
) -> ChatAnswer {
  case ask(store:, request:) {
    store.ChatKicked(..)
    | store.ChatPassed(..)
    | store.ChatMemberChanged(..) -> store.ChatDone
    answer -> answer
  }
}

pub fn kick(
  store store: Store,
  asker asker: Int,
  channel channel_id: Int,
  target target: Int,
) -> ChatAnswer {
  change(
    store:,
    request: store.KickChatMember(
      epoch: 0,
      character_id: store.character_id(asker),
      channel_id:,
      target: name_of(store:, character: target),
    ),
  )
}

pub fn pass_owner(
  store store: Store,
  asker asker: Int,
  channel channel_id: Int,
  target target: Int,
) -> ChatAnswer {
  change(
    store:,
    request: store.PassChatOwner(
      epoch: 0,
      character_id: store.character_id(asker),
      channel_id:,
      target: name_of(store:, character: target),
    ),
  )
}

pub fn set_moderator(
  store store: Store,
  asker asker: Int,
  channel channel_id: Int,
  target target: Int,
  moderator moderator: Bool,
) -> ChatAnswer {
  change(
    store:,
    request: store.SetChatModerator(
      epoch: 0,
      character_id: store.character_id(asker),
      channel_id:,
      target: name_of(store:, character: target),
      moderator:,
    ),
  )
}

pub fn set_mute(
  store store: Store,
  asker asker: Int,
  channel channel_id: Int,
  target target: Int,
  muted muted: Bool,
) -> ChatAnswer {
  change(
    store:,
    request: store.SetChatMute(
      epoch: 0,
      character_id: store.character_id(asker),
      channel_id:,
      target: name_of(store:, character: target),
      muted:,
    ),
  )
}

pub fn set_password(
  store store: Store,
  asker asker: Int,
  channel channel_id: Int,
  password password: Option(String),
) -> ChatAnswer {
  change(
    store:,
    request: store.SetChatPassword(
      epoch: 0,
      character_id: store.character_id(asker),
      channel_id:,
      password:,
    ),
  )
}

/// The memberships the store loads for the characters.
pub fn load(
  store store: Store,
  characters characters: List(Int),
) -> ChatAnswer {
  ask(
    store:,
    request: store.LoadChatMemberships(character_ids: list.map(
      characters,
      store.character_id,
    )),
  )
}

/// The members the store lists for the channel to the character `asker`.
pub fn list_members(
  store store: Store,
  channel channel_id: Int,
  asker asker: Int,
) -> ChatAnswer {
  ask(
    store:,
    request: store.ListChatMembers(
      channel_id:,
      asker: store.character_id(asker),
    ),
  )
}

/// A channel made by the first of `members` joining it by name and the others after: the
/// channel's id. The first is its owner and the rest are plain members.
pub fn channel_of(
  store store: Store,
  name name: String,
  members members: List(Int),
) -> Int {
  let assert [owner, ..rest] = members as "a channel has a first member"
  let made = joined(store:, character: owner, name:)
  list.each(rest, fn(character_id) {
    let _member = joined(store:, character: character_id, name:)
    Nil
  })
  made.channel_id
}
