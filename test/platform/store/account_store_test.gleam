//// The account store: one worker per ask, on pog's pool, against a migrated
//// database of the test's own (`test/support/database_support.gleam`). Expected values
//// come from these places.
//// - The rows the tests insert, and the table's columns in
////   `priv/migrations/0001_account_and_character.sql`,
////   `priv/migrations/0002_character_list_columns.sql` and
////   `priv/migrations/0003_character_look.sql`.
//// - The create: a new character has the values of its CharacterCreation row
////   at the level the create gave (3, the level of a Veteran row's xp 1710 by
////   GetLevelForExperience 0x140029820), with its path, look and bones as the client sent them
////   (opcode.0x25b); a name is unique ignoring case and an account holds at
////   most its slots (lua.CharacterSelection.OnLoadFromCharacter), each held by
////   Postgres, so a create that is refused stores nothing.
//// - The client's character list: class icons for the classes 1 to 20 and path
////   icons for the paths 0 to 3 (lua.CharacterSelection.OnLoadFromCharacter.list).
//// - The GUID's wire bytes: `genesis_prime/platform/login/guid` (the first three groups
////   of the text are little-endian integers, the last two groups raw bytes;
////   opcode.0x592).
//// - The store's contract in the doc comments of `genesis_prime/platform/store/store` and
////   `genesis_prime/platform/store/worker`, and the shell's in `genesis_prime/connection/
////   shell`, as approved on the login processes card.
//// Every wait is for an event, with a deadline a passing test never reaches,
//// except the asks that are about a deadline passing.

import character/ability/limited_action_set_support
import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character_name
import genesis_prime/character/quest/communicator_call
import genesis_prime/character/quest/quest_log
import genesis_prime/character/reputation_standing
import genesis_prime/data/message/residence_privacy_level
import genesis_prime/data/table/id.{
  CharacterCustomizationLabelId, ClassId, Item2Id, RaceId,
}
import genesis_prime/data/world/start_place.{Facing}
import genesis_prime/platform/login/guid
import genesis_prime/platform/migration
import genesis_prime/platform/service/service.{ToWorker}
import genesis_prime/platform/store/sql
import genesis_prime/platform/store/store.{
  type AccountId, type ActionSlotRow, type ActiveQuest, type QuestRow, Abandoned,
  Accepted, Account, AccountFound, AccountId, Achieved, ActionSetRefused,
  ActionSlotRow, ActiveQuest, ActiveRow, Botched, Character, CharacterCreated,
  CharacterDeleted, CharacterLoaded, CharacterRenamed, CompletedRow,
  CreateForNoSuchAccount, DeleteCharacter, DeleteItem, Deleted,
  ExperienceRefused, FindAccount, ForItems, ForLogin, ForMove, ForSelect,
  ForWorld, HealthRefused, HeldItem, Ignored, ItemMade, ItemMove, ItemPlace,
  Items, ItemsNotSaved, ItemsSaved, KnownRow, ListCharacters, Listed,
  LoadCharacter, Login, LookEntry, Mentioned, MergeItems, Move, MoveItems,
  NameBreaksRule, NameStands, NameTaken, NeedsRename, NewCharacter, NewItem,
  NewNameBreaksRule, NewNameTaken, NoFreeSlot, NoSuchAccount, NoSuchCharacter,
  NotRenamable, NotTheAccounts, NothingSaved, PlaceRefused, PlaceSaved,
  QuestLogRefused, RenameCharacter, Renamed, SavePlace, SaveRefused, Select,
  SpendItem, SplitItem, Unavailable, UsedSpawn, World,
}
import genesis_prime/platform/store/worker
import genesis_prime/shared/player/top_zone
import gleam/bool
import gleam/dict
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gleam/string
import load/load_wait_lock
import platform/store/account_store_support.{type Store, Store}
import platform/store/relay
import pog
import root/ask_support
import support/asking_rule
import support/character_support
import support/character_tables
import support/database_support
import support/driven_time
import support/event_wait
import support/login_support
import support/number_support
import support/place_support
import support/table_lock_support
import tools/add_character/sql as add_character_sql
import tools/open_wait
import tools/owned_test
import unitest

pub fn a_stored_login_name_gives_its_account_id_salt_verifier_and_game_account_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let id =
    login_support.insert_account(
      pool: store.pool,
      login_name: "login-1",
      salt: <<1, 2, 3>>,
      verifier: <<4, 5, 6, 7>>,
      game_account_id: a_game_account_id(),
    )
  // The GUID's wire bytes: 01234567 and the two 16-bit groups little-endian,
  // then the last 8 bytes as written.
  let assert Ok(game_account_id) =
    guid.from_wire(<<
      0x67, 0x45, 0x23, 0x01, 0xAB, 0x89, 0xEF, 0xCD, 0x01, 0x23, 0x45, 0x67,
      0x89, 0xAB, 0xCD, 0xEF,
    >>)
    as "sixteen bytes are a GUID"
  assert account_store_support.ask(
      store:,
      request: Login(FindAccount("login-1")),
    )
    == ForLogin(
      AccountFound(Account(
        account_id: AccountId(id),
        login_name: "login-1",
        srp_salt: <<1, 2, 3>>,
        srp_verifier: <<4, 5, 6, 7>>,
        game_account_id:,
      )),
    )
    as "the row the test inserted, as the STS login needs it"
  account_store_support.stop(store)
}

pub fn an_unknown_login_name_gives_no_such_account_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let _id =
    login_support.insert_account(
      pool: store.pool,
      login_name: "login-1",
      salt: <<1>>,
      verifier: <<2>>,
      game_account_id: a_game_account_id(),
    )
  assert account_store_support.ask(
      store:,
      request: Login(FindAccount("login-2")),
    )
    == ForLogin(NoSuchAccount)
    as "no row has that login name"
  account_store_support.stop(store)
}

// Whole server: a pool with no connection to the database answers Unavailable to a real connection's ask, and the connection then answers a ping
pub fn with_no_database_connection_the_answer_is_unavailable_and_the_asking_connection_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = database_support.settings()
  let assert Ok(away) =
    relay.refusing(to: relay.Target(
      host: settings.tcp_host,
      port: settings.port,
    ))
    as "a port with nothing listening"
  // The queue's targets are short so the pool gives up on a request quickly.
  let config =
    database_support.config(
      for: settings,
      database: "postgres",
      pool_name: process.new_name("account_pool"),
      pool_size: 1,
    )
    |> pog.host(away.host)
    |> pog.port(away.port)
    |> pog.queue_target(50)
    |> pog.queue_interval(100)
  let store = account_store_support.start_store_on(config)
  let server = start_asker(store, ask_support.unreported)
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.store_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let outcome = ask_support.read_record(client)
  assert outcome.code == asking_rule.code_unavailable
    as "the pool has no connection to the database"
  ask_support.command(client, asking_rule.ping_command, 9, wait_ms: 0)
  assert ask_support.read_pong(client) == <<0x70, 9>>
    as "the connection goes on"
  ask_support.stop(server)
  account_store_support.stop(store)
}

// Whole server: a query waiting on a table lock at a real connection's ask deadline has its worker ended with shutdown, and the ask gets no answer in time
pub fn a_query_still_running_at_the_askers_deadline_has_its_worker_ended_and_the_asker_gets_no_answer_in_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 3)
  let workers = process.new_subject()
  // The connection's directory reports the worker and waits for the test to
  // have its monitor on it, so the worker's end is seen as `shutdown` however
  // slow the machine is: the asker ends the worker only after the report.
  let server =
    start_asker(store, fn(sent) {
      case sent {
        ToWorker(pid:) -> {
          let monitored = process.new_subject()
          process.send(workers, #(pid, monitored))
          let Nil =
            open_wait.received(
              from: monitored,
              what: "the test to monitor the worker",
            )
          Nil
        }
        service.ToService(..) | service.NoReplyInTime -> Nil
      }
    })
  let client = ask_support.connect(server)
  // A transaction in another connection locks the table, so the query waits.
  let lock = table_lock_support.lock_table(pool: store.pool, table: "account")
  ask_support.command(client, asking_rule.store_command, 1, wait_ms: 300)
  let #(worker_pid, monitored) =
    open_wait.received(from: workers, what: "the worker the ask started")
  let worker_ended = process.monitor(worker_pid)
  process.send(monitored, Nil)
  let _asked = ask_support.read_record(client)
  let outcome = ask_support.read_record(client)
  assert outcome.code == asking_rule.code_no_answer_in_time
    as "the query was still waiting for the lock at the deadline"
  assert ask_support.ended(
      watched: worker_ended,
      what: "the query's worker to end at the stop",
    )
    == ask_support.shutdown()
    as "the asker ended the worker with exit shutdown, the lock still held"
  table_lock_support.release_lock(lock)
  ask_support.stop(server)
  account_store_support.stop(store)
}

/// The pool is stopped the moment the lock is released, as a test's end does;
/// the locking transaction's commit must already be done, or it reads a closed
/// socket (`query_timeout`) and its crash ends the test.
pub fn a_lock_released_and_the_pool_stopped_at_once_does_not_crash_the_test_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(list.repeat(Nil, 20), fn(_) {
    let store = account_store_support.start_store(pool_size: 2)
    table_lock_support.release_lock(table_lock_support.lock_table(
      pool: store.pool,
      table: "account",
    ))
    account_store_support.stop(store)
  })
}

// Whole server: a store worker that crashes on a failed query ends a real connection's ask before its answer, and the store answers the next ask
pub fn a_worker_that_crashes_gives_ended_before_answer_and_the_store_goes_on_serving_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let server = start_asker(store, ask_support.unreported)
  let client = ask_support.connect(server)
  // With the table gone the query fails in the database, which is a bug in
  // the schema or the query and not an outside failure: the worker crashes.
  execute(store.pool, "alter table account rename to account_away")
  ask_support.command(
    client,
    asking_rule.store_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let crashed = ask_support.read_record(client)
  assert crashed.code == asking_rule.code_ended_before_answer
    as "the worker crashed on the failed query"
  execute(store.pool, "alter table account_away rename to account")
  ask_support.command(
    client,
    asking_rule.store_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let next = ask_support.read_record(client)
  assert next.code == asking_rule.code_no_such_account
    as "the store answers the next ask"
  ask_support.stop(server)
  account_store_support.stop(store)
}

// Whole server: an ask of a real connection to a store name no process holds gives NotRunning, and the connection goes on
pub fn with_the_stores_supervisor_not_running_an_ask_to_the_store_gives_not_running_and_the_connection_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  // No process is started under this name.
  let absent = process.new_name("store")
  let server =
    ask_support.start_on(
      time: driven_time.new(),
      rule: asking_rule.rule(),
      directory: ask_support.directory(
        gate: process.new_name("gate"),
        store: Some(absent),
        sent: ask_support.unreported,
      ),
      with: fn(builder) { builder },
    )
  let client = ask_support.connect(server)
  ask_support.command(
    client,
    asking_rule.store_command,
    1,
    wait_ms: ask_support.patient,
  )
  let _asked = ask_support.read_record(client)
  let outcome = ask_support.read_record(client)
  assert outcome.code == asking_rule.code_not_running
    as "no process holds the store's name"
  ask_support.command(client, asking_rule.ping_command, 9, wait_ms: 0)
  assert ask_support.read_pong(client) == <<0x70, 9>>
    as "the connection goes on"
  ask_support.stop(server)
}

pub fn with_the_database_pool_not_running_an_ask_to_the_store_gives_unavailable_test() -> Nil {
  use <- owned_test.run(60_000)
  // The store runs on a pool name no process holds.
  let pool = pog.named_connection(process.new_name("absent_pool"))
  let name = process.new_name("store")
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(worker.supervised(name:, pool:))
    |> supervisor.start
    as "the store started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let store = Store(tree: started.pid, pool:, name:)
  assert account_store_support.ask(
      store:,
      request: Login(FindAccount("login-1")),
    )
    == Unavailable
    as "the pool is not running, so the query cannot reach the database"
  account_store_support.stop(store)
}

pub fn the_list_gives_the_accounts_characters_in_creation_order_and_no_other_accounts_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  // Created in this order; their names sort the other way.
  let first =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let second =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Abe Qu",
      class_id: 12,
      path: 0,
    )
  let _theirs =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Cal Qu",
      class_id: 1,
      path: 1,
    )
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(account)),
    )
    == ForSelect(
      Listed(
        [
          store.ListedCharacter(
            worn: character_support.novice_worn(class_id: 4),
            character: Character(
              character_id: store.character_id(first),
              name: "Zed Qu",
              gender: 1,
              race_id: RaceId(3),
              class_id: ClassId(4),
              faction_id: 166,
              level: 9,
              path: 2,
              place: Some(place_support.at(
                world_id: 1387,
                world_zone_id: 1100,
                x: 1.5,
                y: 2.5,
                z: 3.5,
              )),
              look: [],
              bones: [],
              naming: NameStands,
              shown_title_id: 0,
              input_key_set: 3,
            ),
          ),
          store.ListedCharacter(
            worn: [],
            character: Character(
              character_id: store.character_id(second),
              name: "Abe Qu",
              gender: 1,
              race_id: RaceId(3),
              class_id: ClassId(12),
              faction_id: 166,
              level: 9,
              path: 0,
              place: Some(place_support.at(
                world_id: 1387,
                world_zone_id: 1100,
                x: 1.5,
                y: 2.5,
                z: 3.5,
              )),
              look: [],
              bones: [],
              naming: NameStands,
              shown_title_id: 0,
              input_key_set: 3,
            ),
          ),
        ],
        [],
      ),
    )
    as "the account's two rows as inserted, in the order of their ids, the first holding the Novice set its class is made with, and not the other account's row"
  account_store_support.stop(store)
}

pub fn the_character_list_answers_each_characters_items_worn_at_location_0_in_bag_order_test() -> Nil {
  use <- owned_test.run(10_000)
  // One connection, told to read a table in its heap order: the index on
  // (character_id, location, bag_index) would give bag order by itself, so only
  // the query's own `order by` does here.
  let store = account_store_support.start_store(pool_size: 1)
  let assert Ok(_) =
    pog.query("set enable_indexscan = off")
    |> pog.execute(store.pool)
    as "the index scan is switched off"
  let assert Ok(_) =
    pog.query("set enable_bitmapscan = off")
    |> pog.execute(store.pool)
    as "the bitmap scan is switched off"
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  // `insert` stores the Novice set of the class at location 0: class 4 holds one, class 12 none.
  let first =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let second =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Abe Qu",
      class_id: 12,
      path: 0,
    )
  let _theirs =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Cal Qu",
      class_id: 4,
      path: 1,
    )
  // An item in the bag (location 1) and one in the bank (location 2).
  let assert Ok(_) =
    put_item(
      store:,
      character_id: store.character_id(first),
      item2_id: 81_346,
      location: 1,
      bag_index: 0,
      stack_count: 1,
    )
    as "a bag item is stored"
  let assert Ok(_) =
    put_item(
      store:,
      character_id: store.character_id(first),
      item2_id: 8534,
      location: 2,
      bag_index: 0,
      stack_count: 1,
    )
    as "a bank item is stored"
  // The second character holds no set: two items at location 0 are stored out of bag order.
  let assert Ok(_) =
    put_item(
      store:,
      character_id: store.character_id(second),
      item2_id: 8534,
      location: 0,
      bag_index: 5,
      stack_count: 1,
    )
    as "the item of the later bag index is stored first"
  let assert Ok(_) =
    put_item(
      store:,
      character_id: store.character_id(second),
      item2_id: 81_346,
      location: 0,
      bag_index: 0,
      stack_count: 1,
    )
    as "the item of the earlier bag index is stored second"
  let assert ForSelect(Listed(characters, _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "one ask answers the list"
  assert list.map(characters, fn(listed) { listed.worn })
    == [
      character_support.novice_worn(class_id: 4),
      [Item2Id(81_346), Item2Id(8534)],
    ]
    as "opcode.0x262.worn_visuals: only location 0 is worn, so the set of the first character is listed in bag order and not its bag or bank item; the second's two items stored out of bag order are listed in bag order; the other account's set is not listed"
  account_store_support.stop(store)
}

pub fn an_account_with_no_characters_or_no_account_gives_an_empty_list_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(account)),
    )
    == ForSelect(Listed([], []))
    as "no row has that account's id"
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(AccountId(account_id_nobody_has))),
    )
    == ForSelect(Listed([], []))
    as "the contract of store.Characters: none when no such account exists"
  account_store_support.stop(store)
}

pub fn with_the_database_pool_not_running_a_list_of_characters_gives_unavailable_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pog.named_connection(process.new_name("absent_pool"))
  let name = process.new_name("store")
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(worker.supervised(name:, pool:))
    |> supervisor.start
    as "the store started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let store = Store(tree: started.pid, pool:, name:)
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(AccountId(1))),
    )
    == Unavailable
    as "the pool is not running, so the query cannot reach the database"
  assert account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(AccountId(1), store.character_id(1))),
    )
    == Unavailable
    as "a delete the database cannot be reached for is unavailable, not a character that is none"
  assert account_store_support.ask(
      store:,
      request: Select(RenameCharacter(
        AccountId(1),
        store.character_id(1),
        "Ab Cd",
      )),
    )
    == Unavailable
    as "and so is a rename"
  account_store_support.stop(store)
}

pub fn the_table_refuses_a_class_outside_1_to_20_and_a_path_outside_0_to_3_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let refused = fn(name, class_id, path) {
    refusal_of(store:, account:, name:, class_id:, path:)
  }
  assert refused("Eve Qu", 0, 0) == "character_class_shown_by_the_client"
    as "the client shows ClassIcon_<class> for the classes 1 to 20, so class 0 has no icon"
  assert refused("Eve Qu", 21, 0) == "character_class_shown_by_the_client"
    as "and class 21 has none"
  assert refused("Eve Qu", 1, 4) == "character_path_shown_by_the_client"
    as "the client shows PathIcon_<path + 1> up to 4, so path 4 has no icon"
  assert refused("Eve Qu", 1, -1) == "character_path_shown_by_the_client"
  // The edges the client does show are taken, each with a name of its own: a
  // name is unique ignoring case (migrations 0003 and 0005).
  assert refused("Eve Qu", 1, 0) == "accepted"
  assert refused("Eva Qu", 20, 3) == "accepted"
  account_store_support.stop(store)
}

/// What the table said of a character row with the name, class and path:
/// "accepted", the name of the constraint that refused it, or a note that the
/// failure was no constraint.
fn refusal_of(
  store store: Store,
  account account: AccountId,
  name name: String,
  class_id class_id: Int,
  path path: Int,
) -> String {
  case
    character_support.try_insert(
      pool: store.pool,
      account:,
      name:,
      class_id:,
      path:,
    )
  {
    Ok(_) -> "accepted"
    Error(character_support.Refused(constraint:)) -> constraint
    Error(character_support.NotAConstraint) -> "a failure that is no constraint"
  }
}

pub fn the_table_refuses_a_name_that_breaks_text_rule_0_by_character_name_follows_rule_0_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let refused = fn(name) {
    refusal_of(store:, account:, name:, class_id: 1, path: 0)
  }
  // vector.0x1403e1170.names: the emulator ran CheckTextRule 0x1403e1170 on each
  // text, which is letters and exactly one space, not first or last, 5 to 30
  // characters in all.
  list.each(
    [
      #("Ab C", "4 characters"),
      #("Abcd", "4 characters and no space"),
      #("Abc", "too short and no space"),
      #("Abcde", "5 characters and no space"),
      #("Ab  Cd", "two spaces"),
      #("Ab Cd Ef", "two spaces"),
      #(" Abc Def", "a space first"),
      #("Abc Def ", "a space last"),
      #("Ab1 Cd", "a digit"),
      #("Ab-Cd Ef", "a hyphen"),
      #("Ab_Cd Ef", "an underscore"),
      #("Ab'c Def", "an apostrophe"),
      #("Ab.c Def", "a full stop"),
      #("Abcå Def", "a letter the client does not list (å is not in its list)"),
      #("AbЖ Cd", "a Cyrillic letter"),
      #("Ab\nCd", "a line break"),
      #("Ab Cd\n", "a line break at the end"),
      #("", "no text"),
      #(
        string.repeat("A", 15) <> " " <> string.repeat("B", 15),
        "31 characters",
      ),
      #(
        string.repeat("é", 16) <> " " <> string.repeat("é", 15),
        "32 characters, 63 bytes: the table counts characters",
      ),
    ],
    fn(refused_name) {
      let #(name, why) = refused_name
      assert refused(name) == "character_name_follows_rule_0"
        as { "vector.0x1403e1170.names refuses " <> why }
    },
  )
  // A name at the edges and with each letter the client lists is taken, each
  // with a name of its own (a name is unique ignoring case).
  assert refused("Ab Cd") == "accepted" as "5 characters, the fewest"
  assert refused(string.repeat("A", 14) <> " " <> string.repeat("B", 15))
    == "accepted"
    as "30 characters, the most"
  assert refused(string.repeat("É", 15) <> " " <> string.repeat("é", 14))
    == "accepted"
    as "0x1403e1170: the bound counts characters, and 30 of these are 59 bytes"
  let letters =
    list.append(
      string.to_graphemes(
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz",
      ),
      string.to_graphemes(character_name.listed_letters),
    )
  assert list.length(letters) == 52 + 53
    as "A to Z, a to z and the client's 53 listed letters (IsTextRuleLetter 0x1403e09d0)"
  list.each(letters, fn(letter) {
    // The letter is first on one side of the space and last on the other, so
    // the pattern takes it on each side. A capital and its small letter fold to
    // one name, so each pair's two names differ in a letter beside it.
    let case_mark = case string.lowercase(letter) == letter {
      True -> "l"
      False -> "u"
    }
    assert refused(case_mark <> letter <> "x " <> "zw" <> letter) == "accepted"
      as { "a letter the client lists is accepted: " <> letter }
  })
  // Every other character of Latin-1 and Latin Extended-A and -B is refused: the
  // client's list is these 53 letters and no more.
  list.each(number_support.counting(from: 1, count: 0x24F), fn(number) {
    use <- bool.guard(number < 0x80, Nil)
    let assert Ok(codepoint) = string.utf_codepoint(number)
    let character = string.from_utf_codepoints([codepoint])
    use <- bool.guard(list.contains(letters, character), Nil)
    assert refused("Ab" <> character <> " Cd")
      == "character_name_follows_rule_0"
      as { "a character the client does not list is refused: " <> character }
  })
  account_store_support.stop(store)
}

pub fn follows_rule_0_agrees_with_the_tables_check_on_every_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  // The table refuses a name by `character_name_follows_rule_0`; any other answer (taken, or a
  // name already there) means the check passed it.
  let table_follows = fn(name) {
    refusal_of(store:, account:, name:, class_id: 1, path: 0)
    != "character_name_follows_rule_0"
  }
  let edges = [
    "",
    "Abcd",
    "Abc",
    "Abcde",
    "Ab C",
    "Ab Cd",
    "Ab  Cd",
    "Ab Cd Ef",
    " Abc Def",
    "Abc Def ",
    "Ab1 Cd",
    "Ab-Cd Ef",
    "Ab_Cd Ef",
    "Ab'c Def",
    "Ab\nCd",
    "Ab Cd\n",
    "Ab\tCd",
    "AbЖ Cd",
    "Abcå Def",
    "Abç Def",
    string.repeat("A", 14) <> " " <> string.repeat("B", 15),
    string.repeat("A", 15) <> " " <> string.repeat("B", 15),
    string.repeat("é", 15) <> " " <> string.repeat("É", 14),
    string.repeat("é", 16) <> " " <> string.repeat("é", 15),
  ]
  list.each(edges, fn(name) {
    assert character_name.follows_rule_0(name:) == table_follows(name)
      as {
        "the Gleam rule and the table's check agree on " <> string.inspect(name)
      }
  })
  // Each letter either side of the space, the listed ones and every other character of the
  // code points up to 0x24F beyond ASCII.
  list.each(number_support.counting(from: 1, count: 0x24F), fn(number) {
    let assert Ok(codepoint) = string.utf_codepoint(number)
    let character = string.from_utf_codepoints([codepoint])
    list.each(
      ["Ab" <> character <> " Cd", "Ab Cd" <> character, character <> "b Cd"],
      fn(name) {
        assert character_name.follows_rule_0(name:) == table_follows(name)
          as {
            "the Gleam rule and the table's check agree on "
            <> string.inspect(name)
          }
      },
    )
  })
  account_store_support.stop(store)
}

pub fn a_character_the_developer_tool_adds_is_listed_with_the_values_it_was_given_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  // Sex 1, race 1, class 1 and faction 167, as CharacterCreation rows 21, 338,
  // 402, 466 and 539 give them; the tool's other columns are its defaults.
  let assert Ok(returned) =
    add_character_sql.insert_character(
      store.pool,
      "login-1",
      "Dev Qu",
      1,
      1,
      1,
      167,
    )
    as "the tool's query ran"
  let assert [add_character_sql.InsertCharacterRow(character_id:)] =
    returned.rows
    as "the account of that login name got one row"
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(account)),
    )
    == ForSelect(
      Listed(
        character_support.unequipped([
          Character(
            character_id: store.character_id(character_id),
            name: "Dev Qu",
            gender: 1,
            race_id: RaceId(1),
            class_id: ClassId(1),
            faction_id: 167,
            level: 1,
            path: 0,
            place: None,
            look: [],
            bones: [],
            naming: NameStands,
            shown_title_id: 0,
            input_key_set: 3,
          ),
        ]),
        [],
      ),
    )
    as "the tool's doc comment: level 1, path 0, no world, zone or position"
  let assert Ok(none) =
    add_character_sql.insert_character(
      store.pool,
      "nobody",
      "Dev Qu",
      1,
      1,
      1,
      167,
    )
    as "the query ran"
  assert none.rows == [] as "no account of that name gives no row"
  account_store_support.stop(store)
}

// ---- delete and rename ----

/// The names of the account's characters, in the order they were created.
fn names_listed(store: Store, account: AccountId) -> List(String) {
  let assert ForSelect(Listed(characters, _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "a list is answered with a list"
  list.map(characters, fn(listed) { listed.character.name })
}

fn deleted(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> store.DeleteAnswer {
  let assert ForSelect(Deleted(answer)) =
    account_store_support.ask(
      store:,
      request: Select(DeleteCharacter(account, store.character_id(character_id))),
    )
    as "a delete is answered with a delete's answer"
  answer
}

fn renamed(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  name name: String,
) -> store.RenameAnswer {
  let assert ForSelect(Renamed(answer)) =
    account_store_support.ask(
      store:,
      request: Select(RenameCharacter(
        account,
        store.character_id(character_id),
        name,
      )),
    )
    as "a rename is answered with a rename's answer"
  answer
}

pub fn a_delete_removes_the_accounts_character_and_the_list_omits_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let zed =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let _abe =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Abe Qu",
      class_id: 4,
      path: 2,
    )
  assert deleted(store:, account: account, character_id: zed)
    == CharacterDeleted
    as "lua.CharacterSelection.OnCharacterDeleteResult: the character is removed and the result is 0"
  assert names_listed(store, account) == ["Abe Qu"]
    as "the next list omits it and keeps the account's other character"
  assert deleted(store:, account: account, character_id: zed) == NoSuchCharacter
    as "a character deleted is gone, so a repeated delete finds none"
  account_store_support.stop(store)
}

pub fn a_delete_of_another_accounts_character_or_of_none_is_no_such_character_and_deletes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let theirs =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Cal Qu",
      class_id: 1,
      path: 1,
    )
  assert deleted(store:, account: account, character_id: theirs)
    == NoSuchCharacter
    as "CLAUDE.md: a modified client could send any id, so the statement is scoped by the account's id"
  assert deleted(store:, account: account, character_id: account_id_nobody_has)
    == NoSuchCharacter
  assert names_listed(store, other) == ["Cal Qu"]
    as "the other account's character is untouched"
  account_store_support.stop(store)
}

pub fn a_rename_of_a_marked_character_stores_the_name_clears_the_mark_and_answers_the_stored_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let zed =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  assert naming_of(store, account) == [NameStands]
    as "a character the table inserts needs no rename"
  character_support.mark_for_rename(pool: store.pool, name: "Zed Qu")
  assert naming_of(store, account) == [NeedsRename]
    as "opcode.0x117 carries the rename bit the client offers a rename by (lua.CharacterSelection.OnSelectCharacter)"
  assert renamed(store:, account: account, character_id: zed, name: "Ab Cd")
    == CharacterRenamed("Ab Cd")
    as "opcode.0x14b: result 18 gives the id and the name the character now has"
  assert names_listed(store, account) == ["Ab Cd"]
  assert naming_of(store, account) == [NameStands]
    as "opcode.0x14b: the character loses its needs-a-rename mark with the rename"
  assert renamed(store:, account: account, character_id: zed, name: "Ef Gh")
    == NotRenamable
    as "the mark is cleared, so a second rename is none the client offers"
  assert names_listed(store, account) == ["Ab Cd"]
  account_store_support.stop(store)
}

/// How each of the account's characters stands for a rename, in the order they
/// were created.
fn naming_of(store: Store, account: AccountId) -> List(store.Naming) {
  let assert ForSelect(Listed(characters, _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "a list is answered with a list"
  list.map(characters, fn(listed) { listed.character.naming })
}

pub fn a_rename_to_a_name_taken_in_any_case_is_new_name_taken_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let zed =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let _abe =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Abe Qu",
      class_id: 4,
      path: 2,
    )
  character_support.mark_for_rename(pool: store.pool, name: "Zed Qu")
  assert renamed(store:, account: account, character_id: zed, name: "aBE qU")
    == NewNameTaken
    as "lua.CharacterSelection.OnCharacterRenameResult: 16; a name is unique ignoring case, across accounts, held by the unique index on the lower-cased name (migrations 0003 and 0005)"
  assert names_listed(store, account) == ["Zed Qu"]
  assert naming_of(store, account) == [NeedsRename]
    as "the refused rename left the mark, so the player can pick another name"
  assert renamed(store:, account: account, character_id: zed, name: "Ab Cd")
    == CharacterRenamed("Ab Cd")
    as "and another name is taken"
  account_store_support.stop(store)
}

pub fn a_rename_of_an_unmarked_or_another_accounts_character_or_of_none_is_not_renamable_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let mine =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  let theirs =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Abe Qu",
      class_id: 4,
      path: 2,
    )
  character_support.mark_for_rename(pool: store.pool, name: "Abe Qu")
  assert renamed(store:, account: account, character_id: mine, name: "Ab Cd")
    == NotRenamable
    as "lua.CharacterSelection.OnSelectCharacter: the client offers a rename only for a marked character"
  assert renamed(store:, account: account, character_id: theirs, name: "Ab Cd")
    == NotRenamable
    as "a modified client could send any id: the update is scoped by the account's id, whatever the mark"
  assert renamed(
      store:,
      account: account,
      character_id: account_id_nobody_has,
      name: "Ab Cd",
    )
    == NotRenamable
  assert names_listed(store, account) == ["Zed Qu"]
  assert names_listed(store, other) == ["Abe Qu"]
  assert naming_of(store, other) == [NeedsRename]
    as "the other account's character keeps its mark"
  account_store_support.stop(store)
}

// ---- create ----

fn create(
  store store: Store,
  account account: AccountId,
  name name: String,
  slots slots: Int,
) -> store.CreateAnswer {
  account_store_support.create_holding(
    store:,
    account:,
    name:,
    slots:,
    items: [],
  )
}

pub fn a_create_stores_the_character_at_the_level_it_was_given_with_the_values_it_was_given_and_the_list_returns_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    create(store:, account: account, name: "Ab Cd", slots: 2)
    as "the first create of an account with 2 slots is stored"
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(account)),
    )
    == ForSelect(
      Listed(
        character_support.unequipped([
          Character(
            character_id:,
            name: "Ab Cd",
            gender: 1,
            race_id: RaceId(1),
            class_id: ClassId(1),
            faction_id: 167,
            level: 3,
            path: 2,
            place: Some(place_support.at(
              world_id: 3460,
              world_zone_id: 6009,
              x: 29.128599166870117,
              y: -853.87158203125,
              z: -560.18798828125,
            )),
            look: [
              LookEntry(label: CharacterCustomizationLabelId(2), value: 1),
              LookEntry(
                label: CharacterCustomizationLabelId(22),
                value: 4_000_000_000,
              ),
            ],
            bones: [0xBF800000, 0x3F800000, 0],
            naming: NameStands,
            shown_title_id: 0,
            input_key_set: 3,
          ),
        ]),
        [],
      ),
    )
    as "the create's result: race, sex, class and faction from the creation row, the level the create gave (3, not 1), the start place the create gave (World 3460, zone 6009 and the position of WorldLocation2 row 51596, as 32-bit floats), the look and the bones as the client sent them (32-bit values come back as they went in)"
  account_store_support.stop(store)
}

pub fn a_stored_character_with_world_0_loads_as_no_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let AccountId(id) = account
  let assert Ok(pog.Returned(rows: [character_id], ..)) =
    pog.query(
      "insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) values ($1, 'Ab Cd', 1, 1, 1, 167, 1, 0, 0, 0, 0, 0, 0, 1) returning character_id",
    )
    |> pog.parameter(pog.int(id))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the table allows world 0 with no zone and no position"
  let character =
    Character(
      character_id: store.character_id(character_id),
      name: "Ab Cd",
      gender: 1,
      race_id: RaceId(1),
      class_id: ClassId(1),
      faction_id: 167,
      level: 1,
      path: 0,
      place: None,
      look: [],
      bones: [],
      naming: NameStands,
      shown_title_id: 0,
      input_key_set: 3,
    )
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(account)),
    )
    == ForSelect(Listed(character_support.unequipped([character]), []))
    as "world 0 is no World row, which 0xAD needs (opcode.0xad), so the list reads no place"
  assert account_store_support.with_saved_time_near_now(
      answer: account_store_support.ask(
        store:,
        request: World(LoadCharacter(
          account,
          store.character_id(character_id),
          0,
        )),
      ),
      limit: 600,
    )
    == ForWorld(CharacterLoaded(
      character,
      character_support.epoch(1),
      None,
      None,
      [],
      [],
      [],
      [],
      limited_action_set.rows(saved: limited_action_set.none()),
      [],
      [],
      reward_tracks: [],
      bind_point_id: 0,
      account_currencies: [],
      // Cooking, which a load gives a character that lacks it (`store/hobby`).
      tradeskills: [
        store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
      ],
      current_craft: None,
      talent_picks: [],
      hidden_centres: [],
      achievements: [],
      path_missions: [],
      path_rewards: [],
      titles: [],
      materials: [],
      daily_login: store.no_daily_login,
      taxi_nodes: [],
      generic_unlocks: [],
      account_items: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      friendships: [],
      friend_cards: [],
      neighbours: [],
      privacy: residence_privacy_level.Public,
      residence: None,
      decor: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      unlocked_paths: character_support.only_its_own_path(character:),
      path_changed_at: None,
      saved_at_unix_ms: 0,
      return_place: None,
      copy: None,
    ))
    as "the load reads the same row the same way, and raises the epoch of a character made at 0 to 1"
  account_store_support.stop(store)
}

pub fn the_table_refuses_a_character_with_no_world_that_has_a_zone_or_a_position_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let AccountId(id) = account
  let insert = fn(name, world_id, world_zone_id, x, y, z) {
    pog.query(
      "insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, unlocked_paths) values ($1, $2, 1, 1, 1, 167, 1, 0, $3, $4, $5, $6, $7, 1)",
    )
    |> pog.parameter(pog.int(id))
    |> pog.parameter(pog.text(name))
    |> pog.parameter(pog.int(world_id))
    |> pog.parameter(pog.int(world_zone_id))
    |> pog.parameter(pog.float(x))
    |> pog.parameter(pog.float(y))
    |> pog.parameter(pog.float(z))
    |> pog.execute(store.pool)
    |> result.map_error(fn(error) {
      let assert pog.ConstraintViolated(constraint:, ..) = error
        as "the table refused with a constraint"
      constraint
    })
    |> result.replace(Nil)
  }
  let refused = Error("character_no_world_has_no_zone_or_position")
  assert insert("Zone Ab", 0, 7, 0.0, 0.0, 0.0) == refused
    as "world 0 is no World row (opcode.0xad), so a zone of it means nothing"
  assert insert("Xxx Ab", 0, 0, 1.5, 0.0, 0.0) == refused
  assert insert("Yyy Ab", 0, 0, 0.0, 2.5, 0.0) == refused
  assert insert("Zzz Ab", 0, 0, 0.0, 0.0, 3.5) == refused
    as "nor does any one coordinate"
  assert insert("None Ab", 0, 0, 0.0, 0.0, 0.0) == Ok(Nil)
    as "a character with no place is world 0, zone 0 and position 0"
  assert insert("Placed Ab", 1387, 1100, 1.5, 2.5, 3.5) == Ok(Nil)
    as "a character with a world keeps its zone and position"
  account_store_support.stop(store)
}

pub fn a_load_gives_the_accounts_character_with_its_saved_place_and_not_another_accounts_or_a_missing_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  // Class 12 has no Dominion Novice set, so the characters hold no item and
  // this test checks the place, the epoch and the health alone.
  let mine =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 12,
      path: 2,
    )
  let theirs =
    character_support.insert(
      pool: store.pool,
      account: other,
      name: "Abe Qu",
      class_id: 12,
      path: 2,
    )
  assert account_store_support.with_saved_time_near_now(
      answer: account_store_support.ask(
        store:,
        request: World(LoadCharacter(account, store.character_id(mine), 0)),
      ),
      limit: 600,
    )
    == ForWorld(CharacterLoaded(
      Character(
        character_id: store.character_id(mine),
        name: "Zed Qu",
        gender: 1,
        race_id: RaceId(3),
        class_id: ClassId(12),
        faction_id: 166,
        level: 9,
        path: 2,
        place: Some(place_support.at(
          world_id: 1387,
          world_zone_id: 1100,
          x: 1.5,
          y: 2.5,
          z: 3.5,
        )),
        look: [],
        bones: [],
        naming: NameStands,
        shown_title_id: 0,
        input_key_set: 3,
      ),
      character_support.epoch(1),
      None,
      None,
      [],
      [],
      [],
      [],
      limited_action_set.rows(saved: limited_action_set.none()),
      [],
      [],
      reward_tracks: [],
      bind_point_id: 0,
      account_currencies: [],
      // Cooking, which a load gives a character that lacks it (`store/hobby`).
      tradeskills: [
        store.HeldTradeskill(tradeskill_id: 2, experience: 0, active: True),
      ],
      current_craft: None,
      talent_picks: [],
      hidden_centres: [],
      achievements: [],
      path_missions: [],
      path_rewards: [],
      titles: [],
      materials: [],
      daily_login: store.no_daily_login,
      taxi_nodes: [],
      generic_unlocks: [],
      account_items: [],
      account_entitlements: [],
      own_status: store.no_own_status,
      friendships: [],
      friend_cards: [],
      neighbours: [],
      privacy: residence_privacy_level.Public,
      residence: None,
      decor: [],
      rest_experience: 0,
      path_experience: character_support.no_path_experience,
      unlocked_paths: 4,
      path_changed_at: None,
      saved_at_unix_ms: 0,
      return_place: None,
      copy: None,
    ))
    as "the row as character_support inserted it: the saved world, zone and position come with it, the epoch the load raised from 0 to 1, and no saved health: a character never saved enters at full health"
  assert account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(theirs), 0)),
    )
    == ForWorld(NotTheAccounts)
    as "a modified client could name any id: the read is scoped by the account's id (genesis_prime/platform/store/store)"
  assert account_store_support.ask(
      store:,
      request: World(LoadCharacter(
        account,
        store.character_id(account_id_nobody_has),
        0,
      )),
    )
    == ForWorld(NotTheAccounts)
    as "no row has the id"
  account_store_support.stop(store)
}

pub fn a_name_taken_in_any_case_is_name_taken_and_nothing_is_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(_) =
    create(store:, account: account, name: "Ab Cd", slots: 2)
  assert create(store:, account: other, name: "aB cD", slots: 2) == NameTaken
    as "lua.Character.OnCreateCharacterFailed: 6; a name is unique ignoring case, across accounts, held by a unique index on the lower-cased name"
  assert create(store:, account: account, name: "AB CD", slots: 2) == NameTaken
    as "the same account too"
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(other)),
    )
    == ForSelect(Listed([], []))
    as "nothing was stored for the refused create"
  let assert ForSelect(Listed([_], _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "the account still holds its one character"
  let assert CharacterCreated(_) =
    create(store:, account: other, name: "Éb Cd", slots: 2)
  assert create(store:, account: account, name: "éB cD", slots: 2) == NameTaken
    as "the Latin-1 letters the client lists fold too (IsTextRuleLetter 0x1403e09d0), so 'É' and 'é' are one letter"
  account_store_support.stop(store)
}

pub fn a_name_taken_in_any_case_is_refused_on_a_database_made_with_the_c_locale_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("real_process")
  let shared = database_support.shared()
  let store =
    account_store_support.start_store_in(
      database: database_support.new_database_with_locale(
        on: shared,
        locale: "C",
      ),
      pool_size: 2,
    )
  let assert Ok(pog.Returned(rows: ["C c"], ..)) =
    pog.query(
      "select datcollate || ' ' || datlocprovider::text from pg_database where datname = current_database()",
    )
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(store.pool)
    as "the database says it was made with the C locale and the libc provider, not the ICU one the index folds under"
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(_) =
    create(store:, account: account, name: "Éb Cd", slots: 2)
  assert create(store:, account: other, name: "éB cD", slots: 2) == NameTaken
    as "lua.Character.OnCreateCharacterFailed: 6; a name is unique ignoring case on any database locale, and the Latin-1 letters the client lists fold too (IsTextRuleLetter 0x1403e09d0), so 'É' and 'é' are one letter, though the C locale's own lower() leaves 'É' alone"
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(other)),
    )
    == ForSelect(Listed([], []))
    as "nothing was stored for the refused create"
  account_store_support.stop(store)
}

pub fn an_account_at_its_slot_count_gets_no_free_slot_and_nothing_is_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(_) =
    create(store:, account: account, name: "Ab Cd", slots: 2)
  let assert CharacterCreated(_) =
    create(store:, account: account, name: "Ef Gh", slots: 2)
  assert create(store:, account: account, name: "Ij Kl", slots: 2) == NoFreeSlot
    as "lua.CharacterSelection.OnLoadFromCharacter: 2 slots without an entitlement; a create past them is account full (9)"
  let assert ForSelect(Listed([_, _], _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "nothing was stored for the refused create"
  let assert CharacterCreated(_) =
    create(store:, account: other, name: "Mn Op", slots: 2)
    as "another account's slots are its own"
  assert create(store:, account: account, name: "Ij Kl", slots: 3)
    |> is_created
    as "with 3 slots the same account may make a third"
  account_store_support.stop(store)
}

pub fn with_6_slots_an_account_with_6_characters_gets_no_free_slot_and_with_5_gets_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let names = ["Ab Cd", "Ef Gh", "Ij Kl", "Mn Op", "Qr St", "Uv Wx"]
  list.each(list.take(names, 5), fn(name) {
    let assert CharacterCreated(_) =
      create(store:, account: account, name: name, slots: 6)
      as "5 characters are below 6 slots, so the create is accepted"
  })
  let assert CharacterCreated(_) =
    create(store:, account: account, name: "Uv Wx", slots: 6)
    as "with 5 characters and 6 slots the sixth is accepted"
  assert create(store:, account: account, name: "Yz Ab", slots: 6) == NoFreeSlot
    as "lua.CharacterSelection.OnLoadFromCharacter: 2 slots and an entitlement 12 of 4 are 6; the client shows no create entry at 6 of 6, and the server's refusal is account full (9)"
  let assert ForSelect(Listed(six, _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "the characters are listed"
  assert list.length(six) == 6 as "nothing was stored for the refused create"
  account_store_support.stop(store)
}

pub fn two_creates_at_once_for_an_account_with_one_slot_make_one_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let answers = process.new_subject()
  list.each(["Ab Cd", "Ef Gh", "Ij Kl", "Mn Op"], fn(name) {
    let _spawned =
      process.spawn(fn() {
        process.send(answers, create(store:, account:, name:, slots: 1))
      })
  })
  let received =
    list.map(number_support.counting(from: 1, count: 4), fn(_) {
      open_wait.received(from: answers, what: "every create to be answered")
    })
  assert list.count(received, is_created) == 1
    as "storing-data: the slot count is held by Postgres, in one statement under the account's row lock, so racing creates of one account make one character"
  assert list.count(received, fn(answer) { answer == NoFreeSlot }) == 3
  let assert ForSelect(Listed([_], _)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
  account_store_support.stop(store)
}

pub fn the_table_refuses_a_look_whose_labels_and_values_differ_in_number_and_a_third_in_bones_beyond_48_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let AccountId(id) = account
  let insert = fn(labels, values, bones) {
    pog.query(
      "insert into character (account_id, name, gender, race_id, class_id, faction_id, level, path, world_id, world_zone_id, position_x, position_y, position_z, look_labels, look_values, bones, unlocked_paths) values ($1, 'Ab Cd', 1, 1, 1, 167, 1, 0, 0, 0, 0, 0, 0, $2::bigint[], $3::bigint[], $4::bigint[], 1)",
    )
    |> pog.parameter(pog.int(id))
    |> pog.parameter(pog.array(pog.int, labels))
    |> pog.parameter(pog.array(pog.int, values))
    |> pog.parameter(pog.array(pog.int, bones))
    |> pog.execute(store.pool)
    |> result.map_error(fn(error) {
      let assert pog.ConstraintViolated(constraint:, ..) = error
        as "the table refused with a constraint"
      constraint
    })
    |> result.replace(Nil)
  }
  assert insert([1, 2], [1], []) == Error("character_look_pairs")
    as "a look is label and value pairs"
  assert insert(
      number_support.counting(from: 1, count: 28),
      number_support.counting(from: 1, count: 28),
      [],
    )
    == Error("character_look_pairs")
    as "opcode.0x25b.counts: the label table allows at most 27"
  assert insert([], [], list.repeat(0, 49))
    == Error("character_bones_at_most_48")
    as "opcode.0x25b.counts: at most 48 bone values"
  assert insert(
      number_support.counting(from: 1, count: 27),
      number_support.counting(from: 1, count: 27),
      list.repeat(0, 48),
    )
    == Ok(Nil)
    as "27 pairs and 48 bones are the most a request carries"
  account_store_support.stop(store)
}

// ---- the epoch and the save of the player's place ----

/// The epoch a character's load answers with, for a character that exists.
fn epoch_of_load(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> Int {
  let assert ForWorld(CharacterLoaded(session_epoch:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  store.session_epoch_number(session_epoch)
}

/// Saves the place under the epoch and sequence of a login, with no health to
/// keep.
fn save(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  place place: start_place.Place,
) -> store.Answer {
  save_keeping(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    place:,
    health: None,
  )
}

/// Saves the place under the epoch and sequence of a login, with the health. The
/// experience and level it saves with are the stored characters' own level 9 and
/// no experience beyond it: these tests are about the place and the health.
fn save_keeping(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  place place: start_place.Place,
  health health: Option(Int),
) -> store.Answer {
  save_progress(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    place:,
    health:,
    experience: 0,
    level: 9,
  )
}

/// Saves the place under the epoch and sequence of a login, with the experience
/// and level the player has made.
fn save_progress(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  place place: start_place.Place,
  health health: Option(Int),
  experience experience: Int,
  level level: Int,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Move(
      SavePlace(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: character_support.epoch(epoch),
        save_sequence: sequence,
        saved_at_unix_ms: 0,
        place:,
        health:,
        experience:,
        rest_experience: 0,
        path_experience: character_support.no_path_experience,
        level:,
        quests: [],
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        daily_login: store.no_daily_login,
        return_place: None,
        copy: None,
        wear: [],
      ),
    ),
  )
}

/// The experience and level the character's next load answers with (which raises
/// the epoch), as a pair.
fn experience_and_level_loaded(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(Option(Int), Int) {
  let assert ForWorld(CharacterLoaded(character:, saved_experience:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(saved_experience, character.level)
}

/// The health the character's row holds and the saved health its next load
/// answers with (which raises the epoch), as a pair.
fn health_row_and_load(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> #(Option(Int), Option(Int)) {
  let row = character_support.place_row(pool: store.pool, character_id:)
  let assert ForWorld(CharacterLoaded(saved_health:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  #(row.health, saved_health)
}

/// A place in World 3460, zone 6009, at x, y, z (each exactly a 32-bit float)
/// facing yaw, pitch, roll.
fn place_facing(
  x x: Float,
  y y: Float,
  z z: Float,
  yaw yaw: Float,
  pitch pitch: Float,
  roll roll: Float,
) -> start_place.Place {
  start_place.turned(
    place_support.at(world_id: 3460, world_zone_id: 6009, x:, y:, z:),
    Facing(yaw:, pitch:, roll:),
  )
}

/// An account with one character that the account's first login holds, and
/// the character's id.
fn one_character(store store: Store) -> #(AccountId, Int) {
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let id =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  #(account, id)
}

pub fn a_session_epoch_is_1_or_more_and_only_that_makes_one_test() -> Nil {
  use <- owned_test.run(5000)
  assert store.session_epoch(0) == Error(Nil)
    as "no login is told 0: a load raises the epoch by one from 0 at least"
  assert store.session_epoch(-4) == Error(Nil)
  let assert Ok(epoch) = store.session_epoch(7)
  assert store.session_epoch_number(epoch) == 7
}

pub fn each_load_raises_the_epoch_by_one_and_starts_the_saves_of_its_login_again_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  assert epoch_of_load(store:, account:, character_id: id) == 1
    as "a character that was never loaded is at 0, and the first login raises it to 1"
  let here =
    place_facing(x: 1.5, y: 2.5, z: 3.5, yaw: 0.5, pitch: 0.0, roll: 0.0)
  assert save(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 4,
      place: here,
    )
    == ForMove(PlaceSaved)
  assert character_support.place_row(pool: store.pool, character_id: id).save_sequence
    == 4
  assert epoch_of_load(store:, account:, character_id: id) == 2
    as "the next login raises it again"
  let row = character_support.place_row(pool: store.pool, character_id: id)
  assert row.session_epoch == 2 && row.save_sequence == 0
    as "and its saves are numbered from 1 again, whatever the last login reached"
  assert epoch_of_load(store:, account:, character_id: id) == 3
  account_store_support.stop(store)
}

pub fn a_save_stores_the_place_and_the_facing_and_the_next_load_reads_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _epoch = epoch_of_load(store:, account:, character_id: id)
  let here =
    place_facing(
      x: 4110.7099609375,
      y: -658.6248779296875,
      z: -5145.47998046875,
      yaw: 1.5,
      pitch: -0.25,
      roll: 0.5,
    )
  assert save(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: here,
    )
    == ForMove(PlaceSaved)
    as "the epoch is the login's and the sequence is its first"
  assert character_support.place_row(pool: store.pool, character_id: id)
    == character_support.PlaceRow(
      world_id: 3460,
      world_zone_id: 6009,
      position: #(4110.7099609375, -658.6248779296875, -5145.47998046875),
      rotation: #(1.5, -0.25, 0.5),
      session_epoch: 1,
      save_sequence: 1,
      health: None,
    )
    as "the world, zone, position and facing of the save, in the row, and the login's numbers; a save with no health to keep leaves none"
  let assert ForWorld(CharacterLoaded(character:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(id), 0)),
    )
  assert character.place == Some(here)
    as "the next login finds the character where the last one left it, facing the way it faced"
  account_store_support.stop(store)
}

pub fn a_save_naming_an_older_epoch_changes_nothing_and_the_newer_logins_saves_do_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let first =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let second =
    place_facing(x: 11.0, y: 21.0, z: 31.0, yaw: 1.0, pitch: 0.0, roll: 0.0)
  let _first_login = epoch_of_load(store:, account:, character_id: id)
  let _second_login = epoch_of_load(store:, account:, character_id: id)
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: first,
      health: Some(400),
    )
    == ForMove(NothingSaved)
    as "the first login's epoch is 1 and the character is at 2: a save of an older login changes nothing (opcode.0x36a reason 19: the older connection was taken over)"
  assert character_support.place_row(pool: store.pool, character_id: id).position
    == #(1.5, 2.5, 3.5)
    as "the row still holds the place it was made at"
  assert character_support.place_row(pool: store.pool, character_id: id).health
    == None
    as "and none of the health the older login's save carried"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 1,
      place: second,
      health: Some(250),
    )
    == ForMove(PlaceSaved)
    as "the newer login's save is written"
  let row = character_support.place_row(pool: store.pool, character_id: id)
  assert row.position == #(11.0, 21.0, 31.0)
  assert row.health == Some(250) as "with its health"
  account_store_support.stop(store)
}

pub fn a_save_that_reaches_the_database_after_a_newer_one_of_its_login_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let older =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let newer =
    place_facing(x: 11.0, y: 21.0, z: 31.0, yaw: 1.0, pitch: 0.0, roll: 0.0)
  let _login = epoch_of_load(store:, account:, character_id: id)
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 2,
      place: newer,
      health: Some(500),
    )
    == ForMove(PlaceSaved)
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: older,
      health: Some(300),
    )
    == ForMove(NothingSaved)
    as "a save cut short by a stop can still commit after the next one: the sequence it was asked under is older, so it changes nothing"
  let row = character_support.place_row(pool: store.pool, character_id: id)
  assert row.position == #(11.0, 21.0, 31.0)
    as "the place of the newer save stands"
  assert row.health == Some(500)
    as "and so does its health: an older save writes neither"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 2,
      place: older,
      health: Some(300),
    )
    == ForMove(NothingSaved)
    as "the same sequence twice is no newer, for the place and for the health"
  assert character_support.place_row(pool: store.pool, character_id: id).health
    == Some(500)
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 3,
      place: older,
      health: Some(200),
    )
    == ForMove(PlaceSaved)
    as "a newer one is written"
  let row = character_support.place_row(pool: store.pool, character_id: id)
  assert row.save_sequence == 3
  assert row.health == Some(200)
  account_store_support.stop(store)
}

pub fn a_save_for_a_character_the_account_does_not_have_or_that_does_not_exist_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let _login = epoch_of_load(store:, account:, character_id: id)
  let there =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save(
      store:,
      account: other,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: there,
    )
    == ForMove(NothingSaved)
    as "the save names the account too, so a modified client's id of another account's character is never written"
  assert save(
      store:,
      account:,
      character_id: id + 1000,
      epoch: 1,
      sequence: 1,
      place: there,
    )
    == ForMove(NothingSaved)
    as "no such character"
  assert character_support.place_row(pool: store.pool, character_id: id).position
    == #(1.5, 2.5, 3.5)
  account_store_support.stop(store)
}

pub fn the_table_refuses_a_position_a_rotation_or_a_save_sequence_it_cannot_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_account, id) = one_character(store:)
  let update = fn(set) {
    pog.query("update character set " <> set <> " where character_id = $1")
    |> pog.parameter(pog.int(id))
    |> pog.execute(store.pool)
    |> result.map_error(fn(error) {
      let assert pog.ConstraintViolated(constraint:, ..) = error
        as "the table refused with a constraint"
      constraint
    })
    |> result.replace(Nil)
  }
  list.each(["'Infinity'", "'-Infinity'", "'NaN'"], fn(value) {
    assert update("position_x = " <> value <> "::real")
      == Error("character_position_is_finite")
      as "the client places the player by the saved position, and the server never writes one that is no number"
    assert update("position_z = " <> value <> "::real")
      == Error("character_position_is_finite")
    assert update("rotation_pitch = " <> value <> "::real")
      == Error("character_rotation_is_finite")
  })
  assert update("health = -1") == Error("character_health_is_not_negative")
    as "a saved health is never below 0"
  assert update("health = 0") == Ok(Nil)
    as "0 is a player who left dead (the client's own meaning: health 0 is dead)"
  assert update("health = 1") == Ok(Nil)
    as "the least health a living player has"
  assert update("health = null") == Ok(Nil)
    as "NULL is nothing saved, which a check passes: the character enters alive at full health"
  assert update("save_sequence = -1")
    == Error("character_save_sequence_is_not_negative")
  assert update("position_y = -2048, rotation_yaw = 3.5, save_sequence = 0")
    == Ok(Nil)
    as "any finite place is held"
  account_store_support.stop(store)
}

pub fn a_save_writes_the_health_with_the_place_and_the_next_load_reads_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let here =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert health_row_and_load(store:, account:, character_id: id)
    == #(None, None)
    as "a character never saved has no health: it enters at full health"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: here,
      health: Some(512),
    )
    == ForMove(PlaceSaved)
  assert health_row_and_load(store:, account:, character_id: id)
    == #(Some(512), Some(512))
    as "the save wrote the health with the place, and the next login's load answers it"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 1,
      place: here,
      health: Some(0),
    )
    == ForMove(PlaceSaved)
  assert health_row_and_load(store:, account:, character_id: id)
    == #(Some(0), Some(0))
    as "a dead player's save writes 0 with the place, and the next login's load answers 0, which enters dead"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 3,
      sequence: 1,
      place: here,
      health: None,
    )
    == ForMove(PlaceSaved)
  assert health_row_and_load(store:, account:, character_id: id)
    == #(None, None)
    as "a save that asks to keep no health clears the saved one: nothing saved enters alive at full health"
  account_store_support.stop(store)
}

pub fn a_save_with_a_health_the_table_refuses_is_answered_health_refused_and_saves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let there =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: there,
      health: Some(-1),
    )
    == ForMove(HealthRefused)
    as "character_health_is_not_negative refused a -1 planted straight into the query: its own answer, not the place's, and the worker does not crash"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: there,
      health: Some(-5),
    )
    == ForMove(HealthRefused)
  let row = character_support.place_row(pool: store.pool, character_id: id)
  assert row.position == #(1.5, 2.5, 3.5) && row.health == None
    as "the statement is one: the place beside the refused health was not written either"
  assert row.save_sequence == 0 as "and the refused save took no sequence"
  assert save_keeping(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: there,
      health: Some(1),
    )
    == ForMove(PlaceSaved)
    as "the store answers the next save"
  account_store_support.stop(store)
}

pub fn a_save_keeps_the_experience_and_level_for_the_next_load_and_a_create_writes_its_xp_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(created) =
    create(store:, account:, name: "Ab Cd", slots: 2)
    as "the account has a free slot"
  let created = store.character_id_number(created)
  assert experience_and_level_loaded(store:, account:, character_id: created)
    == #(Some(1710), 3)
    as "a create writes the experience of its level 3 row (xp 1710) and its level, which the first load answers"
  let there =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save_progress(
      store:,
      account:,
      character_id: created,
      epoch: 1,
      sequence: 1,
      place: there,
      health: None,
      experience: 1840,
      level: 4,
    )
    == ForMove(PlaceSaved)
  assert experience_and_level_loaded(store:, account:, character_id: created)
    == #(Some(1840), 4)
    as "the save's experience and level, which the next login enters with"
  account_store_support.stop(store)
}

pub fn a_save_with_an_experience_the_table_refuses_is_answered_experience_refused_and_saves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let there =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save_progress(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: there,
      health: None,
      experience: -1,
      level: 4,
    )
    == ForMove(ExperienceRefused)
    as "character_experience_is_not_negative refused a -1 planted straight into the query: its own answer, and the worker does not crash"
  let row = character_support.place_row(pool: store.pool, character_id: id)
  assert row.position == #(1.5, 2.5, 3.5) && row.save_sequence == 0
    as "the statement is one: neither the place nor the sequence beside the refused experience was written"
  assert experience_and_level_loaded(store:, account:, character_id: id)
    == #(None, 9)
    as "and the level beside it was not written either"
  account_store_support.stop(store)
}

pub fn a_save_the_database_refuses_for_a_check_is_answered_place_refused_with_the_constraints_name_and_the_store_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  execute(
    store.pool,
    "alter table character add constraint test_refuses_far_x check (position_x < 1000), add constraint test_refuses_far_y check (position_y < 1000)",
  )
  let far_x =
    place_facing(x: 2000.0, y: 0.0, z: 0.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: far_x,
    )
    == ForMove(PlaceRefused(constraint: "test_refuses_far_x"))
    as "a constraint the database holds refused the place: the asker is told which, and the worker does not crash"
  let far_y =
    place_facing(x: 0.0, y: 2000.0, z: 0.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: far_y,
    )
    == ForMove(PlaceRefused(constraint: "test_refuses_far_y"))
    as "another constraint is named as itself"
  assert character_support.place_row(pool: store.pool, character_id: id).position
    == #(1.5, 2.5, 3.5)
  let near =
    place_facing(x: 5.0, y: 0.0, z: 0.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      place: near,
    )
    == ForMove(PlaceSaved)
    as "the store answers the next save, and the refused ones took no sequence"
  account_store_support.stop(store)
}

pub fn a_create_with_a_name_that_breaks_rule_0_is_name_breaks_rule_and_nothing_is_stored_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  list.each(["Abcd", "Ab  Cd", "Ab1 Cd", " Ab Cd", ""], fn(name) {
    assert create(store:, account:, name:, slots: 2) == NameBreaksRule
      as "lua.Character.OnCreateCharacterFailed: 10, the name's length; CheckTextRule 0x1403e1170 refuses it, and the table's check is the one copy of the rule"
  })
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(account)),
    )
    == ForSelect(Listed([], []))
    as "nothing was stored for a refused create"
  let assert CharacterCreated(_) =
    create(store:, account:, name: "Ab Cd", slots: 2)
    as "the store answers the next create, so the refusal did not crash its worker"
  account_store_support.stop(store)
}

pub fn a_rename_to_a_name_that_breaks_rule_0_is_new_name_breaks_rule_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let zed =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Zed Qu",
      class_id: 4,
      path: 2,
    )
  character_support.mark_for_rename(pool: store.pool, name: "Zed Qu")
  list.each(["Abcd", "Ab  Cd", "Ab1 Cd", " Ab Cd"], fn(name) {
    assert renamed(store:, account: account, character_id: zed, name:)
      == NewNameBreaksRule
      as "lua.CharacterSelection.OnCharacterRenameResult: 15, the name's length; CheckTextRule 0x1403e1170 refuses it, and the table's check is the one copy of the rule"
  })
  assert names_listed(store, account) == ["Zed Qu"]
  assert naming_of(store, account) == [NeedsRename]
    as "the refused rename left the mark, so the player can pick another name"
  assert renamed(store:, account: account, character_id: zed, name: "Ab Cd")
    == CharacterRenamed("Ab Cd")
    as "and another name is taken"
  account_store_support.stop(store)
}

pub fn a_create_for_an_account_that_does_not_exist_is_create_for_no_such_account_and_the_store_goes_on_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  assert create(
      store:,
      account: AccountId(account_id_nobody_has),
      name: "Ab Cd",
      slots: 2,
    )
    == CreateForNoSuchAccount
    as "the lock of the account's row finds no row, so no character is inserted to break the foreign key"
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(_) =
    create(store:, account:, name: "Ab Cd", slots: 2)
    as "the store answers the next create: the worker did not crash"
  account_store_support.stop(store)
}

pub fn every_constraint_the_worker_maps_exists_in_the_schema_by_that_name_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.tag("registry")
  let store = account_store_support.start_store(pool_size: 2)
  assert worker.mapped_constraints() != []
    as "the worker maps at least one constraint, so the check below reads the catalogue"
  list.each(worker.mapped_constraints(), fn(name) {
    let assert Ok(returned) =
      pog.query(
        "select count(*)::int from (select conname::text as name from pg_constraint union all select c.relname::text from pg_class c where c.relkind = 'i' and not exists (select 1 from pg_constraint k where k.conindid = c.oid and k.contype in ('p', 'u', 'x'))) as names where name = $1",
      )
      |> pog.parameter(pog.text(name))
      |> pog.returning(decode.at([0], decode.int))
      |> pog.execute(store.pool)
      as "the catalogue was read"
    assert returned.rows == [1]
      as {
        "the schema has one constraint or unique index named "
        <> name
        <> " (the index of a unique or primary key constraint is the constraint, counted once)"
      }
  })
  account_store_support.stop(store)
}

pub fn the_schema_names_its_constraints_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let named = fn(table, constraint) {
    let assert Ok(returned) =
      pog.query(
        "select count(*)::int from pg_constraint where conrelid = $1::text::regclass and conname = $2",
      )
      |> pog.parameter(pog.text(table))
      |> pog.parameter(pog.text(constraint))
      |> pog.returning(decode.at([0], decode.int))
      |> pog.execute(store.pool)
      as "the catalogue was read"
    assert returned.rows == [1]
      as { table <> " has the constraint " <> constraint }
  }
  named("account", "account_login_name_is_unique")
  named("account", "account_game_account_id_is_unique")
  named("account", "account_login_name_is_not_empty")
  named("account", "account_srp_salt_is_not_empty")
  named("account", "account_srp_verifier_is_not_empty")
  named("character", "character_session_epoch_is_not_negative")
  named("character", "character_account_is_an_account")
  named("spawn_stat", "spawn_stat_spawn_is_a_spawn")
  account_store_support.stop(store)
}

pub fn the_table_refuses_an_empty_login_name_and_a_second_account_with_one_by_their_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let attempt = fn(login_name) {
    case
      pog.query(
        "insert into account (login_name, srp_salt, srp_verifier, game_account_id) values ($1, '\\x01', '\\x02', gen_random_uuid())",
      )
      |> pog.parameter(pog.text(login_name))
      |> pog.execute(store.pool)
    {
      Ok(_) -> "accepted"
      Error(pog.ConstraintViolated(constraint:, ..)) -> constraint
      Error(error) -> worker.describe_query_error(error)
    }
  }
  assert attempt("") == "account_login_name_is_not_empty"
    as "an account with no login name has none to log in by"
  assert attempt("login-1") == "accepted"
  assert attempt("login-1") == "account_login_name_is_unique"
    as "a login name is held by one account"
  account_store_support.stop(store)
}

pub fn a_save_with_the_database_pool_not_running_is_unavailable_test() -> Nil {
  use <- owned_test.run(60_000)
  let pool = pog.named_connection(process.new_name("absent_pool"))
  let name = process.new_name("store")
  let assert Ok(started) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(worker.supervised(name:, pool:))
    |> supervisor.start
    as "the store started"
  process.unlink(started.pid)
  ask_support.guard(started.pid)
  let store = Store(tree: started.pid, pool:, name:)
  let there =
    place_facing(x: 10.0, y: 20.0, z: 30.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  assert save(
      store:,
      account: AccountId(1),
      character_id: 1,
      epoch: 1,
      sequence: 1,
      place: there,
    )
    == Unavailable
    as "the pool is not running, so the save cannot reach the database, and the place saved before it stands"
  account_store_support.stop(store)
}

fn is_created(answer: store.CreateAnswer) -> Bool {
  case answer {
    CharacterCreated(..) -> True
    NameTaken | NameBreaksRule | NoFreeSlot | CreateForNoSuchAccount -> False
  }
}

// ---- helpers ----

/// An account id no test account has.
const account_id_nobody_has = 999_999

/// Starts a listener whose connections ask this store, and report each worker
/// they ask to `sent`.
fn start_asker(
  store: Store,
  sent: fn(service.Sent) -> Nil,
) -> ask_support.Server {
  ask_support.start_on(
    time: driven_time.new(),
    rule: asking_rule.rule(),
    directory: ask_support.directory(
      gate: process.new_name("gate"),
      store: Some(store.name),
      sent:,
    ),
    with: fn(builder) { builder },
  )
}

/// The GUID of the text the tests insert as an account's game account id.
fn a_game_account_id() -> guid.Guid {
  let assert Ok(game_account_id) =
    guid.from_text("01234567-89ab-cdef-0123-456789abcdef")
    as "the text is a GUID"
  game_account_id
}

fn execute(pool: pog.Connection, sql: String) -> Nil {
  let assert Ok(_) = pog.query(sql) |> pog.execute(pool) as "the statement ran"
  Nil
}

// ---- held items ----

/// An item as the create gave it: what a row holds besides its guid.
fn without_guid(item: store.HeldItem) -> store.NewItem {
  NewItem(
    item2_id: item.item2_id,
    location: item.location,
    bag_index: item.bag_index,
    stack_count: item.stack_count,
    charges: 0,
  )
}

/// How many item rows the table holds, for every character.
fn item_rows(store store: Store) -> Int {
  let assert Ok(pog.Returned(rows: [count], ..)) =
    pog.query("select count(*)::int from character_item")
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the item table was counted"
  count
}

/// The table refused an item row, by the name of the check that did.
type ItemRefused {
  ItemRefused(constraint: String)
}

/// Inserts one item row straight into the table, answering the guid it was given
/// or the name of the check that refused it.
fn put_item(
  store store: Store,
  character_id character_id: store.CharacterId,
  item2_id item2_id: Int,
  location location: Int,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
) -> Result(Int, ItemRefused) {
  let number = store.character_id_number(character_id)
  pog.query(
    "insert into character_item (character_id, item2_id, location, bag_index, stack_count) values ($1, $2, $3::int, $4, $5) returning item_guid",
  )
  |> pog.parameter(pog.int(number))
  |> pog.parameter(pog.int(item2_id))
  |> pog.parameter(pog.int(location))
  |> pog.parameter(pog.int(bag_index))
  |> pog.parameter(pog.int(stack_count))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(store.pool)
  |> result.map(fn(returned) {
    let assert [guid] = returned.rows as "one row was inserted"
    guid
  })
  |> result.map_error(fn(error) {
    let assert pog.ConstraintViolated(constraint:, ..) = error
      as "the table refused with a constraint"
    ItemRefused(constraint:)
  })
}

pub fn a_create_stores_the_novice_set_with_new_guids_and_the_load_returns_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id: first) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 2,
      items: character_support.row_466_items(),
    )
    as "a create with the Novice set is stored"
  let assert CharacterCreated(character_id: second) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ef Gh",
      slots: 2,
      items: character_support.row_466_items(),
    )
    as "a second character gets the same set"
  let first_items =
    account_store_support.held_by(store:, account:, character_id: first)
  let second_items =
    account_store_support.held_by(store:, account:, character_id: second)
  assert list.map(first_items, without_guid)
    == character_support.row_466_items()
    as "opcode.0x111.equipped_set: seven items at location 0 in the bag indexes 0, 1, 3, 4, 5, 15 and 16, as the create gave them, in the order of their places"
  assert list.map(second_items, without_guid)
    == character_support.row_466_items()
  let guids =
    list.map(list.append(first_items, second_items), fn(item) { item.item_guid })
  assert list.all(guids, fn(guid) { guid != 0 })
    as "opcode.0x111.equipped_set: a held item's guid is never 0"
  assert list.length(list.unique(guids)) == 14
    as "opcode.0x111.guid: every item has a guid of its own, and the second character's differ from the first's"
  account_store_support.stop(store)
}

pub fn a_refused_create_stores_no_items_and_a_delete_removes_the_characters_items_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(character_id: kept) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "the first create is stored"
  assert item_rows(store:) == 7
  assert account_store_support.create_holding(
      store:,
      account:,
      name: "Ef Gh",
      slots: 1,
      items: character_support.row_466_items(),
    )
    == NoFreeSlot
    as "lua.CharacterSelection.OnLoadFromCharacter: an account holds its slots only, so a create past them is refused"
  assert account_store_support.create_holding(
      store:,
      account: other,
      name: "ab cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    == NameTaken
    as "a name is unique ignoring case"
  assert item_rows(store:) == 7
    as "a refused create stores its character's items with the character or not at all: the table holds only the first character's seven"
  let assert CharacterCreated(character_id: theirs) =
    account_store_support.create_holding(
      store:,
      account: other,
      name: "Ij Kl",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "another account's create is stored"
  assert item_rows(store:) == 14
  let kept_number = store.character_id_number(kept)
  assert deleted(store:, account:, character_id: kept_number)
    == CharacterDeleted
  assert item_rows(store:) == 7
    as "a delete removes the character's seven rows with it (character_item_character_exists, on delete cascade)"
  assert list.length(account_store_support.held_by(
      store:,
      account: other,
      character_id: theirs,
    ))
    == 7
    as "and the other character's rows stay"
  account_store_support.stop(store)
}

pub fn the_table_refuses_a_second_item_in_one_place_a_place_the_client_has_not_and_a_stack_of_0_by_their_names_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    create(store:, account:, name: "Ab Cd", slots: 1)
    as "a character that holds nothing yet"
  let put = fn(item2_id, location, bag_index, stack_count) {
    result.replace(
      put_item(
        store:,
        character_id:,
        item2_id:,
        location:,
        bag_index:,
        stack_count:,
      ),
      Nil,
    )
  }
  assert put(81_359, 0, 3, 1) == Ok(Nil)
    as "an item in a free place of the equipped slots is stored"
  assert put(81_344, 0, 3, 1)
    == Error(ItemRefused("character_item_one_per_slot"))
    as "a place holds one item"
  assert put(81_344, 1, 3, 1) == Ok(Nil)
    as "the same index of another location is another place"
  assert put(81_344, 3, 0, 1)
    == Error(ItemRefused("character_item_location_is_held_by_the_client"))
    as "the client holds items at locations 0 (equipped), 1 (inventory) and 2 (bank)"
  assert put(81_344, 0, 30, 1) == Ok(Nil)
    as "the client's move check refuses only equipped indexes above 30"
  assert put(81_344, 0, 31, 1)
    == Error(ItemRefused("character_item_bag_index_is_a_slot_of_its_location"))
    as "the equipped slots end at index 30 (opcode.0x111.shared_item_unnamed)"
  assert put(81_344, 1, 95, 1) == Ok(Nil)
  assert put(81_344, 1, 96, 1)
    == Error(ItemRefused("character_item_bag_index_is_a_slot_of_its_location"))
    as "the inventory's 96 slots end at index 95"
  assert put(81_344, 2, 231, 1) == Ok(Nil)
  assert put(81_344, 2, 232, 1)
    == Error(ItemRefused("character_item_bag_index_is_a_slot_of_its_location"))
    as "the bank's 232 slots end at index 231"
  assert put(81_344, 1, 4, 0)
    == Error(ItemRefused("character_item_stack_count_is_positive"))
    as "the client reads a stack of 0 as 1, so only 1 or more is stored (opcode.0x111.shared_item_unnamed)"
  assert item_rows(store:) == 5 as "only the five accepted rows are stored"
  account_store_support.stop(store)
}

pub fn an_item_keeps_its_guid_when_its_place_changes_and_two_items_swap_places_in_one_update_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let number = store.character_id_number(character_id)
  let update = fn(sql) {
    let assert Ok(_) =
      pog.query(sql)
      |> pog.parameter(pog.int(number))
      |> pog.execute(store.pool)
      as "the update was accepted"
    Nil
  }
  let before = account_store_support.held_by(store:, account:, character_id:)
  let assert [chest, legs, shoulder, feet, hands, shield, weapon] = before
    as "the Novice set is seven items"
  update(
    "update character_item set location = 1, bag_index = 2 where character_id = $1 and location = 0 and bag_index = 5",
  )
  assert account_store_support.held_by(store:, account:, character_id:)
    == [
      chest,
      legs,
      shoulder,
      feet,
      shield,
      weapon,
      HeldItem(..hands, location: 1, bag_index: 2),
    ]
    as "opcode.0x111.guid: an item moved to another place keeps its guid, its item and its stack"
  update(
    "update character_item set bag_index = case bag_index when 0 then 1 else 0 end where character_id = $1 and location = 0 and bag_index in (0, 1)",
  )
  assert account_store_support.held_by(store:, account:, character_id:)
    == [
      HeldItem(..legs, bag_index: 0),
      HeldItem(..chest, bag_index: 1),
      shoulder,
      feet,
      shield,
      weapon,
      HeldItem(..hands, location: 1, bag_index: 2),
    ]
    as "one update swaps two items' places, each keeping its guid (a plain unique key would refuse it row by row)"
  let assert Ok(made) =
    put_item(
      store:,
      character_id:,
      item2_id: 81_380,
      location: 0,
      bag_index: 5,
      stack_count: 1,
    )
    as "the place the hands left is free"
  assert !list.contains(list.map(before, fn(item) { item.item_guid }), made)
    as "opcode.0x111.guid: a guid is never made again, so an item that takes a freed place does not take the guid of the item that left it"
  account_store_support.stop(store)
}

// ---- moving held items ----

/// The store's answer to the moves of a character's items under a login's epoch.
fn moved(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  moves moves: List(store.ItemMove),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(MoveItems(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      moves:,
    )),
  )
}

pub fn a_moved_and_a_swapped_item_are_where_the_next_login_finds_them_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let number = store.character_id_number(character_id)
  let assert [chest, legs, shoulder, feet, hands, shield, weapon] =
    account_store_support.held_by(store:, account:, character_id:)
    as "the Novice set is seven items"
  let epoch = epoch_of_load(store:, account:, character_id: number)
  assert moved(store:, account:, character_id:, epoch:, moves: [
      ItemMove(
        item_guid: hands.item_guid,
        from: ItemPlace(location: 0, bag_index: 5),
        to: ItemPlace(location: 1, bag_index: 2),
        flags_set: 0,
        durability_lost: 0,
      ),
    ])
    == ForItems(ItemsSaved)
    as "an unequip to a free inventory slot is stored"
  assert moved(store:, account:, character_id:, epoch:, moves: [
      ItemMove(
        item_guid: chest.item_guid,
        from: ItemPlace(location: 0, bag_index: 0),
        to: ItemPlace(location: 1, bag_index: 2),
        flags_set: 0,
        durability_lost: 0,
      ),
      ItemMove(
        item_guid: hands.item_guid,
        from: ItemPlace(location: 1, bag_index: 2),
        to: ItemPlace(location: 0, bag_index: 0),
        flags_set: 0,
        durability_lost: 0,
      ),
    ])
    == ForItems(ItemsSaved)
    as "migration 0019's unique key is deferrable and checked at the end of the statement, so the equipped chest piece and the inventory item trade places in one update"
  assert account_store_support.held_by(store:, account:, character_id:)
    == [
      HeldItem(..hands, location: 0, bag_index: 0),
      legs,
      shoulder,
      feet,
      shield,
      weapon,
      HeldItem(..chest, location: 1, bag_index: 2),
    ]
    as "opcode.0x111.guid: each item is at its new place with the guid, item and stack it had"
  account_store_support.stop(store)
}

pub fn a_move_moves_every_item_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let number = store.character_id_number(character_id)
  let before = account_store_support.held_by(store:, account:, character_id:)
  let assert [chest, _, _, _, hands, ..] = before
    as "the Novice set is seven items"
  let chest_to_inventory =
    ItemMove(
      item_guid: chest.item_guid,
      from: ItemPlace(location: 0, bag_index: 0),
      to: ItemPlace(location: 1, bag_index: 2),
      flags_set: 0,
      durability_lost: 0,
    )
  let stale = epoch_of_load(store:, account:, character_id: number)
  let current = epoch_of_load(store:, account:, character_id: number)
  assert current > stale as "a later login raised the epoch"
  assert moved(store:, account:, character_id:, epoch: stale, moves: [
      chest_to_inventory,
    ])
    == ForItems(ItemsNotSaved)
    as "a later login holds the character, so the earlier login's move is dropped (the storing-data fencing rule)"
  assert moved(store:, account:, character_id:, epoch: current, moves: [
      chest_to_inventory,
      ItemMove(
        item_guid: hands.item_guid,
        from: ItemPlace(location: 1, bag_index: 9),
        to: ItemPlace(location: 0, bag_index: 0),
        flags_set: 0,
        durability_lost: 0,
      ),
    ])
    == ForItems(ItemsNotSaved)
    as "a swap with one item not at its old place moves neither item"
  assert moved(store:, account: other, character_id:, epoch: current, moves: [
      chest_to_inventory,
    ])
    == ForItems(ItemsNotSaved)
    as "another account moves nothing of this character's"
  assert moved(store:, account:, character_id:, epoch: current, moves: [
      ItemMove(
        item_guid: chest.item_guid,
        from: ItemPlace(location: 0, bag_index: 0),
        to: ItemPlace(location: 0, bag_index: 31),
        flags_set: 0,
        durability_lost: 0,
      ),
    ])
    == ForItems(SaveRefused(
      constraint: "character_item_bag_index_is_a_slot_of_its_location",
    ))
    as "the equipped slots end at index 30"
  assert moved(store:, account:, character_id:, epoch: current, moves: [
      chest_to_inventory,
      ItemMove(
        item_guid: hands.item_guid,
        from: ItemPlace(location: 0, bag_index: 5),
        to: ItemPlace(location: 1, bag_index: 2),
        flags_set: 0,
        durability_lost: 0,
      ),
    ])
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "a place holds one item"
  assert account_store_support.held_by(store:, account:, character_id:)
    == before
    as "every move that did not happen left every item where it was"
  account_store_support.stop(store)
}

pub fn a_bag_off_and_its_displaced_items_save_all_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  // A bag of 8 (Item2 5423) worn at equipped 17 and an item in each of inventory
  // slots 20, 21 and 23, which an inventory of 16 does not show.
  let bag = 5423
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: list.append(character_support.row_466_items(), [
        NewItem(
          item2_id: Item2Id(bag),
          location: 0,
          bag_index: 17,
          stack_count: 1,
          charges: 0,
        ),
        NewItem(
          item2_id: Item2Id(account_store_support.stackable_item2),
          location: 1,
          bag_index: 20,
          stack_count: 1,
          charges: 0,
        ),
        NewItem(
          item2_id: Item2Id(account_store_support.stackable_item2),
          location: 1,
          bag_index: 21,
          stack_count: 1,
          charges: 0,
        ),
        NewItem(
          item2_id: Item2Id(account_store_support.stackable_item2),
          location: 1,
          bag_index: 23,
          stack_count: 1,
          charges: 0,
        ),
      ]),
    )
    as "a character holding the Novice set, a worn bag and three items past slot 16"
  let number = store.character_id_number(character_id)
  let before = account_store_support.held_by(store:, account:, character_id:)
  let at = fn(items: List(store.HeldItem), location, index) {
    let assert Ok(item) =
      list.find(items, fn(item) {
        item.location == location && item.bag_index == index
      })
      as "the character holds an item at the place"
    item
  }
  let worn_bag = at(before, 0, 17)
  let far_20 = at(before, 1, 20)
  let far_21 = at(before, 1, 21)
  let far_23 = at(before, 1, 23)
  let moves = fn(last_from: Int) {
    [
      ItemMove(
        item_guid: worn_bag.item_guid,
        from: ItemPlace(location: 0, bag_index: 17),
        to: ItemPlace(location: 1, bag_index: 3),
        flags_set: 0,
        durability_lost: 0,
      ),
      ItemMove(
        item_guid: far_20.item_guid,
        from: ItemPlace(location: 1, bag_index: 20),
        to: ItemPlace(location: 1, bag_index: 5),
        flags_set: 0,
        durability_lost: 0,
      ),
      ItemMove(
        item_guid: far_21.item_guid,
        from: ItemPlace(location: 1, bag_index: 21),
        to: ItemPlace(location: 1, bag_index: 7),
        flags_set: 0,
        durability_lost: 0,
      ),
      ItemMove(
        item_guid: far_23.item_guid,
        from: ItemPlace(location: 1, bag_index: last_from),
        to: ItemPlace(location: 1, bag_index: 9),
        flags_set: 0,
        durability_lost: 0,
      ),
    ]
  }
  // Each load raises the epoch, so every move takes the epoch of its own load.
  // The last move starts at slot 22, where the item is not: the four moves are
  // one statement, so the bag and the two items that did move stay where they
  // were (`move_character_items.sql` saves all its moves or none).
  let epoch = epoch_of_load(store:, account:, character_id: number)
  assert moved(store:, account:, character_id:, epoch:, moves: moves(22))
    == ForItems(ItemsNotSaved)
    as "one move from a place that holds no such item saves none of the four"
  assert account_store_support.held_by(store:, account:, character_id:)
    == before
    as "the bag and the three items are where they were"
  let epoch = epoch_of_load(store:, account:, character_id: number)
  assert moved(store:, account:, character_id:, epoch:, moves: moves(23))
    == ForItems(ItemsSaved)
    as "the four moves of a bag taken off and its displaced items are saved together"
  let after = account_store_support.held_by(store:, account:, character_id:)
  assert at(after, 1, 3) == HeldItem(..worn_bag, location: 1, bag_index: 3)
  assert at(after, 1, 5) == HeldItem(..far_20, bag_index: 5)
  assert at(after, 1, 7) == HeldItem(..far_21, bag_index: 7)
  assert at(after, 1, 9) == HeldItem(..far_23, bag_index: 9)
    as "each item is at its new place with the guid it had"
  assert list.length(after) == list.length(before) as "no item was made or lost"
  account_store_support.stop(store)
}

// ---- splitting, merging and deleting stacks ----

fn split(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  source source: store.HeldItem,
  count count: Int,
  to to: Int,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(SplitItem(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      source:,
      count:,
      to: ItemPlace(location: 1, bag_index: to),
    )),
  )
}

fn merge(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  source source: store.HeldItem,
  target target: store.HeldItem,
  count count: Int,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(MergeItems(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      source:,
      target:,
      count:,
    )),
  )
}

fn destroy(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  item item: store.HeldItem,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(
      DeleteItem(
        open_sets: [],
        account_id: account,
        character_id:,
        session_epoch: character_support.epoch(epoch),
        item:,
        learn: [],
        unlock: [],
      ),
    ),
  )
}

pub fn a_split_item_is_found_with_its_new_guid_after_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [stack] = stacks
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  let assert ForItems(ItemMade(item_guid: first)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: stack,
      count: 3,
      to: 2,
    )
    as "a split onto an empty slot makes a stack"
  let #(epoch, after) =
    account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: after, index: 1)
    == HeldItem(..stack, stack_count: 7)
    as "the source keeps its guid and what is left of it"
  assert account_store_support.item_in_bag(items: after, index: 2)
    == HeldItem(
      item_guid: first,
      item2_id: stack.item2_id,
      location: 1,
      bag_index: 2,
      stack_count: 3,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
        durability_lost: 0,
        crafted: None,
        runes: None,
      ),
    )
    as "opcode.0x111.guid: the new row has the guid the store answered, the same Item2, the destination and the count"
  assert first != stack.item_guid
    as "migration 0019: the new row's guid is the database's own"
  assert list.length(after) == list.length(before) + 1 as "one row was made"
  let assert ForItems(ItemMade(item_guid: second)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: account_store_support.item_in_bag(items: after, index: 1),
      count: 2,
      to: 3,
    )
    as "a second split of the stack as it now is"
  assert second != first && second != stack.item_guid
    as "the identity column never makes a guid twice"
  let #(_, last) = account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: last, index: 1).stack_count
    == 5
  assert account_store_support.item_in_bag(items: last, index: 3).item_guid
    == second
  account_store_support.stop(store)
}

pub fn a_merge_saved_whole_or_in_part_is_found_after_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  // Item2 1039 holds 20: 3 and 4 fit in one stack; 5 and 18 fill one to 20 and
  // leave 3.
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [
      #(1, 3),
      #(2, 4),
      #(3, 5),
      #(4, 18),
    ])
  let assert [whole_source, whole_target, part_source, part_target] = stacks
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  assert merge(
      store:,
      account:,
      character_id:,
      epoch:,
      source: whole_source,
      target: whole_target,
      count: 3,
    )
    == ForItems(ItemsSaved)
    as "a whole merge is stored"
  let #(epoch, after) =
    account_store_support.login(store:, account:, character_id:)
  assert list.find(after, fn(item) { item.item_guid == whole_source.item_guid })
    == Error(Nil)
    as "the source's row is gone"
  assert account_store_support.item_in_bag(items: after, index: 2)
    == HeldItem(..whole_target, stack_count: 7)
    as "the target's row holds the sum and keeps its guid"
  assert merge(
      store:,
      account:,
      character_id:,
      epoch:,
      source: part_source,
      target: part_target,
      count: 2,
    )
    == ForItems(ItemsSaved)
    as "a partial merge is stored"
  let #(_, after) = account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: after, index: 3)
    == HeldItem(..part_source, stack_count: 3)
    as "the source keeps what did not fit"
  assert account_store_support.item_in_bag(items: after, index: 4)
    == HeldItem(..part_target, stack_count: 20)
    as "the target holds 20, the Item2's maxStackCount"
  account_store_support.stop(store)
}

pub fn a_deleted_item_is_gone_after_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [doomed, kept] = stacks
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  assert destroy(store:, account:, character_id:, epoch:, item: doomed)
    == ForItems(ItemsSaved)
    as "a delete of the stack as held is stored"
  let #(_, after) = account_store_support.login(store:, account:, character_id:)
  assert after
    == list.filter(before, fn(item) { item.item_guid != doomed.item_guid })
    as "the row is gone and no other item changed"
  assert list.contains(after, kept)
  account_store_support.stop(store)
}

pub fn a_split_merge_or_delete_with_a_stale_epoch_or_count_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [first, second] = stacks
  let #(stale, _) = account_store_support.login(store:, account:, character_id:)
  let #(current, before) =
    account_store_support.login(store:, account:, character_id:)
  assert current > stale as "a later login raised the epoch"
  // Stacks that are no longer as the rule held them.
  let first_counted_wrong = HeldItem(..first, stack_count: 9)
  let second_counted_wrong = HeldItem(..second, stack_count: 5)
  let refused = [
    #(
      "a split under an older login's epoch",
      split(
        store:,
        account:,
        character_id:,
        epoch: stale,
        source: first,
        count: 3,
        to: 5,
      ),
    ),
    #(
      "a merge under an older login's epoch",
      merge(
        store:,
        account:,
        character_id:,
        epoch: stale,
        source: first,
        target: second,
        count: 4,
      ),
    ),
    #(
      "a delete under an older login's epoch",
      destroy(store:, account:, character_id:, epoch: stale, item: first),
    ),
    #(
      "a split of a stack whose count is no longer true",
      split(
        store:,
        account:,
        character_id:,
        epoch: current,
        source: first_counted_wrong,
        count: 3,
        to: 5,
      ),
    ),
    #(
      "a merge of a source whose count is no longer true",
      merge(
        store:,
        account:,
        character_id:,
        epoch: current,
        source: first_counted_wrong,
        target: second,
        count: 4,
      ),
    ),
    #(
      "a merge onto a target whose count is no longer true",
      merge(
        store:,
        account:,
        character_id:,
        epoch: current,
        source: first,
        target: second_counted_wrong,
        count: 4,
      ),
    ),
    #(
      "a delete of a stack whose count is no longer true",
      destroy(
        store:,
        account:,
        character_id:,
        epoch: current,
        item: first_counted_wrong,
      ),
    ),
  ]
  list.each(refused, fn(row) {
    assert row.1 == ForItems(ItemsNotSaved) as { row.0 <> " saves nothing" }
  })
  let #(current, after) =
    account_store_support.login(store:, account:, character_id:)
  assert after == before
    as "every change that did not happen left every row as it was"
  assert split(
      store:,
      account:,
      character_id:,
      epoch: current,
      source: first,
      count: 3,
      to: 2,
    )
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "migration 0019's unique key refuses a split onto a taken slot"
  let #(_, last) = account_store_support.login(store:, account:, character_id:)
  assert last == before as "the refused split left its source as it was"
  account_store_support.stop(store)
}

// ---- the quest log ----

/// A quest the character completed, at Unix seconds 1_700_000_000.
fn completed_quest(quest_id: Int) -> QuestRow {
  CompletedRow(quest_id:, at: 1_700_000_000)
}

/// A quest the character botched: a state of the client's second list, with no
/// active entry.
fn botched_quest(quest_id: Int) -> QuestRow {
  KnownRow(quest_id:, state: Botched)
}

/// A quest the character has accepted, with the entry the client's active list
/// carries: a placeholder objective, tracked, objectives 1 and 3 done, three
/// progress values and a timer for each.
fn accepted_quest(quest_id: Int) -> QuestRow {
  ActiveRow(quest_id:, state: Accepted, active: accepted_entry())
}

fn accepted_entry() -> ActiveQuest {
  ActiveQuest(
    placeholder_objective_id: 4321,
    tracked: True,
    done_mask: 5,
    progress: [3, 0, 1],
    quest_ms_left: 90_000,
    objective_ms_left: [0, 60_000, 0],
    kill_mask: [0, 0, 0, 0, 0, 0],
    used: [],
  )
}

/// Saves the place under the epoch and sequence of a login with the whole quest
/// log, and the health left unsaved.
fn save_log(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  quests quests: List(QuestRow),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Move(
      SavePlace(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: character_support.epoch(epoch),
        save_sequence: sequence,
        saved_at_unix_ms: 0,
        place: place_facing(
          x: 10.0,
          y: 20.0,
          z: 30.0,
          yaw: 0.0,
          pitch: 0.0,
          roll: 0.0,
        ),
        health: None,
        experience: 0,
        rest_experience: 0,
        path_experience: character_support.no_path_experience,
        level: 1,
        quests:,
        action_sets: limited_action_set.rows(saved: limited_action_set.none()),
        daily_login: store.no_daily_login,
        return_place: None,
        copy: None,
        wear: [],
      ),
    ),
  )
}

/// The quest log a load answers with, which raises the epoch.
fn quests_of_load(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
) -> List(QuestRow) {
  let assert ForWorld(CharacterLoaded(quests:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, store.character_id(character_id), 0)),
    )
    as "the account has the character"
  quests
}

/// The quest ids and states the table holds for the character, read straight
/// from the database, in quest id order.
fn quest_states(
  store store: Store,
  character_id character_id: Int,
) -> List(#(Int, Int)) {
  let assert Ok(returned) =
    pog.query(
      "select quest_id, state::int from character_quest where character_id = $1 order by quest_id",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use quest_id <- decode.field(0, decode.int)
      use state <- decode.field(1, decode.int)
      decode.success(#(quest_id, state))
    })
    |> pog.execute(store.pool)
    as "the quest rows read"
  returned.rows
}

pub fn a_save_writes_the_quest_log_with_the_place_and_the_next_load_reads_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  assert quests_of_load(store:, account:, character_id: id) == []
    as "a character never saved has an empty quest log"
  let log = [completed_quest(1001), botched_quest(1002), accepted_quest(1003)]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: log,
    )
    == ForMove(PlaceSaved)
  assert quests_of_load(store:, account:, character_id: id) == log
    as "opcode.0x35f: a completed quest keeps its time and an active one its placeholder, tracked flag, done mask, progress and the time left of the quest and of each objective, in quest id order"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 1,
      quests: [completed_quest(1001), accepted_quest(1003)],
    )
    == ForMove(PlaceSaved)
  assert quests_of_load(store:, account:, character_id: id)
    == [completed_quest(1001), accepted_quest(1003)]
    as "the log is the whole log: a save without the botched quest removes its row"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 3,
      sequence: 1,
      quests: [completed_quest(1001), completed_quest(1003)],
    )
    == ForMove(PlaceSaved)
  assert quests_of_load(store:, account:, character_id: id)
    == [completed_quest(1001), completed_quest(1003)]
    as "an active quest that was completed is rewritten, its active columns cleared (a completed quest is in the completed list only, opcode.0x35f.adds_not_replaces)"
  account_store_support.stop(store)
}

/// A checklist objective's progress is the 32-bit mask of the targets counted
/// (opcode.0x35f, opcode.0x361), which the client reads as an unsigned value: bit 31 is a
/// target, so 0x80000001 is a progress the table must keep.
pub fn a_checklist_mask_with_bit_31_is_saved_and_read_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let with_progress = fn(progress) {
    ActiveRow(
      quest_id: 1003,
      state: Accepted,
      active: ActiveQuest(..accepted_entry(), progress:),
    )
  }
  let log = [with_progress([0x80000001, 0xffffffff, 0])]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: log,
    )
    == ForMove(PlaceSaved)
    as "a progress of 2147483649 is within the 32 bits a mask has"
  assert quests_of_load(store:, account:, character_id: id) == log
    as "the load reads each mask back whole, bit 31 set"
  account_store_support.stop(store)
}

/// A group objective's kill mask is a server-only value the table keeps with the quest
/// row (migration 0028): one 7-bit value for each of the six objective slots, whose bit i is
/// the group's entry i killed (TargetGroup type 1 holds data0 to data6, seven entries).
pub fn a_partial_group_mask_is_saved_and_read_back_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let log = [
    ActiveRow(
      quest_id: 1003,
      state: Accepted,
      active: ActiveQuest(..accepted_entry(), kill_mask: [0, 3, 0, 0, 0, 127]),
    ),
  ]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: log,
    )
    == ForMove(PlaceSaved)
    as "a mask of 3 in slot 1 and of 127 (all seven entries) in slot 5 is within 7 bits and six slots"
  assert quests_of_load(store:, account:, character_id: id) == log
    as "the load reads the row back equal, each slot's mask whole"
  account_store_support.stop(store)
}

pub fn a_group_mask_outside_7_bits_is_refused_by_its_named_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let refused = fn(kill_mask: List(Int), constraint: String, why: String) {
    assert save_log(
        store:,
        account:,
        character_id: id,
        epoch: 1,
        sequence: 1,
        quests: [
          ActiveRow(
            quest_id: 1003,
            state: Accepted,
            active: ActiveQuest(..accepted_entry(), kill_mask:),
          ),
        ],
      )
      == ForMove(QuestLogRefused(constraint:))
      as why
  }
  refused(
    [128, 0, 0, 0, 0, 0],
    "character_quest_kill_mask_fits_7_bits",
    "TargetGroup.type.1: a group has at most 7 entries (data0 to data6), so bit 7 is no entry",
  )
  refused(
    [-1, 0, 0, 0, 0, 0],
    "character_quest_kill_mask_fits_7_bits",
    "a mask of killed entries is not negative",
  )
  refused(
    [0, 0, 0, 0, 0],
    "character_quest_kill_mask_has_six_slots",
    "0x1405510d0: a quest has six objective slots (kQuestMaxObjective), so five masks are refused",
  )
  account_store_support.stop(store)
}

pub fn an_active_quest_row_without_a_group_mask_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let put = fn(
    quest_id: Int,
    state: Int,
    completed_at: String,
    kill_mask: String,
  ) {
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, "
      <> int.to_string(quest_id)
      <> ", "
      <> int.to_string(state)
      <> ", "
      <> completed_at
      <> ", "
      <> case state {
        3 -> "null, null, null, null, null, null, "
        _ -> "0, true, 0, '{0}', 0, '{0}', "
      }
      <> kill_mask
      <> case state {
        3 -> ", null, null"
        _ -> ", '{}', '{}'"
      }
      <> ")",
    )
    |> pog.parameter(pog.int(id))
    |> pog.execute(store.pool)
  }
  // An active entry with no mask and a completed row with one cannot come from a
  // `QuestRow` (an entry holds all its columns, and only an active row has an entry), so
  // the rows are put into the table directly.
  let assert Error(pog.ConstraintViolated(constraint:, ..)) =
    put(1009, 1, "null", "null")
    as "the table refused an active row with no kill mask"
  assert constraint == "character_quest_active_has_its_kill_mask"
    as "an active quest holds its kill mask (migration 0028), as it holds its whole entry (migration 0021)"
  let assert Error(pog.ConstraintViolated(constraint:, ..)) =
    put(1010, 3, "now()", "'{0,0,0,0,0,0}'")
    as "the table refused a completed row that holds a kill mask"
  assert constraint == "character_quest_active_has_its_kill_mask"
    as "a completed quest holds no entry, so no kill mask"
  assert result.is_ok(put(1011, 3, "now()", "null"))
    as "a completed row with none of the active columns is accepted"
  assert result.is_ok(put(1012, 1, "null", "'{0,0,0,0,0,0}'"))
    as "an active row with every column is accepted"
  account_store_support.stop(store)
}

pub fn a_quest_log_save_naming_an_older_epoch_or_sequence_changes_no_quest_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 4)
  let #(account, id) = one_character(store:)
  let _first_login = epoch_of_load(store:, account:, character_id: id)
  let _second_login = epoch_of_load(store:, account:, character_id: id)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 1,
      quests: [completed_quest(1001), botched_quest(1002)],
    )
    == ForMove(PlaceSaved)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 5,
      quests: [accepted_quest(1003)],
    )
    == ForMove(NothingSaved)
    as "the first login's epoch is 1 and the character is at 2: its save changes nothing, neither the place nor any quest row"
  assert quest_states(store:, character_id: id) == [#(1001, 3), #(1002, 4)]
    as "every quest row is as the newer login wrote it: none added, none deleted"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 3,
      quests: [
        completed_quest(1001),
        botched_quest(1002),
        accepted_quest(1003),
      ],
    )
    == ForMove(PlaceSaved)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 2,
      quests: [],
    )
    == ForMove(NothingSaved)
    as "a save of this login older than the last stored one changes nothing, for the quest rows too"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 3,
      quests: [],
    )
    == ForMove(NothingSaved)
    as "the same sequence twice is no newer"
  assert quest_states(store:, character_id: id)
    == [#(1001, 3), #(1002, 4), #(1003, 1)]
    as "an older or repeated save deleted no quest row"
  // The save of the sequence 4 is still open on another connection, which holds
  // the character's row, when the save of the sequence 5 starts: the later save,
  // which drops the accepted quest, must not leave the quest the earlier one wrote
  // (a statement takes its snapshot before it waits for a row lock).
  let earlier = hold_an_earlier_save(store:, character_id: id)
  let later = process.new_subject()
  let _later_save =
    process.spawn(fn() {
      process.send(
        later,
        save_log(
          store:,
          account:,
          character_id: id,
          epoch: 2,
          sequence: 5,
          quests: [completed_quest(1001), botched_quest(1002)],
        ),
      )
    })
  await_a_statement_waiting_for_a_lock(store:)
  release_earlier_save(earlier)
  let answered =
    open_wait.received(
      from: later,
      what: "the later save to be answered once the earlier one commits",
    )
  assert answered == ForMove(PlaceSaved)
  assert quest_states(store:, character_id: id) == [#(1001, 3), #(1002, 4)]
    as "two saves of one character run one after another: the later log, which dropped the quest, is the whole log"
  account_store_support.stop(store)
}

/// A save of the character that is still open: another connection's transaction
/// that has written the character's row and a quest row of the sequence 4, and
/// holds the row's lock until `release_earlier_save`.
type EarlierSave {
  EarlierSave(release: process.Subject(Nil), committed: process.Subject(Nil))
}

/// Opens the earlier save and returns once it holds the character's row.
fn hold_an_earlier_save(
  store store: Store,
  character_id character_id: Int,
) -> EarlierSave {
  let locked = process.new_subject()
  let committed = process.new_subject()
  let _holder =
    process.spawn(fn() {
      let release = process.new_subject()
      let assert Ok(Nil) =
        pog.transaction(store.pool, fn(connection) {
          let assert Ok(_) =
            pog.query(
              "update character set save_sequence = 4 where character_id = $1",
            )
            |> pog.parameter(pog.int(character_id))
            |> pog.execute(connection)
            as "the earlier save wrote the character's row"
          let assert Ok(_) =
            pog.query(
              "insert into character_quest (character_id, quest_id, state, completed_at) values ($1, 1004, 3, to_timestamp(1700000000))",
            )
            |> pog.parameter(pog.int(character_id))
            |> pog.execute(connection)
            as "and a quest row the later log does not have"
          process.send(locked, release)
          let Nil =
            open_wait.received(
              from: release,
              what: "the test to release the row",
            )
          Ok(Nil)
        })
        as "the earlier save's transaction ran"
      process.send(committed, Nil)
    })
  let release =
    open_wait.received(from: locked, what: "the earlier save holds the row")
  EarlierSave(release:, committed:)
}

/// Commits the earlier save and returns once it has.
fn release_earlier_save(earlier: EarlierSave) -> Nil {
  process.send(earlier.release, Nil)
  open_wait.received(
    from: earlier.committed,
    what: "the earlier save committed",
  )
}

/// Returns once a statement of this database waits for a lock, which is the
/// later save waiting for the row the earlier one holds. Postgres sends the test
/// no event for a statement that starts to wait, so the test reads the
/// database's own wait state every millisecond; the wait has no limit of its
/// own, and the test's deadline only warns while it goes on (`event_wait`).
fn await_a_statement_waiting_for_a_lock(store store: Store) -> Nil {
  event_wait.until("a statement of the database to wait for a lock", fn() {
    load_wait_lock.waiting(pool: store.pool) != 0
  })
}

// ---- the objects a quest's objectives have counted (migration 0052) ----

/// A quest the character has accepted whose objectives have counted these objects, each an
/// objective index and a spawn id, in the order the rows hold them.
fn accepted_using(quest_id: Int, used: List(#(Int, Int))) -> QuestRow {
  ActiveRow(
    quest_id: quest_id,
    state: Accepted,
    active: ActiveQuest(
      ..accepted_entry(),
      used: list.map(used, fn(one) {
        UsedSpawn(objective_index: one.0, spawn_id: one.1)
      }),
    ),
  )
}

/// The two arrays of objects counted that the table holds for each quest of the
/// character, read straight from the database, in quest id order: the quest id, the
/// objective indexes and the spawn ids, each array `None` where the row holds NULL.
fn used_stored(
  store store: Store,
  character_id character_id: Int,
) -> List(#(Int, Option(List(Int)), Option(List(Int)))) {
  let assert Ok(returned) =
    pog.query(
      "select quest_id, used_objective, used_spawn from character_quest where character_id = $1 order by quest_id",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use quest_id <- decode.field(0, decode.int)
      use objectives <- decode.field(
        1,
        decode.optional(decode.list(decode.int)),
      )
      use spawns <- decode.field(2, decode.optional(decode.list(decode.int)))
      decode.success(#(quest_id, objectives, spawns))
    })
    |> pog.execute(store.pool)
    as "the quest rows read"
  returned.rows
}

pub fn the_used_spawns_round_trip_with_the_quest_save_and_load_test() -> Nil {
  use <- owned_test.run(10_000)
  // `quest_log.used` drops an objective's objects when the objective is done, and an accept
  // starts a quest with none; the rows the log builds hold what remains, objective then
  // spawn, and the table keeps and gives back exactly that.
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let log = [
    completed_quest(1001),
    accepted_using(1003, [#(0, 5), #(0, 9), #(1, 1_000_038_127), #(2, 3)]),
  ]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: log,
    )
    == ForMove(PlaceSaved)
  assert used_stored(store:, character_id: id)
    == [
      #(1001, None, None),
      #(1003, Some([0, 0, 1, 2]), Some([5, 9, 1_000_038_127, 3])),
    ]
    as "the objects are two arrays of one length, NULL for a row that is not active; the last spawn the server places (1,000,000,000 plus the last of 38,128 ranks) fits the integer column"
  assert quests_of_load(store:, account:, character_id: id) == log
    as "the load gives back the rows saved, the used objects equal"
  let done = [completed_quest(1001), accepted_using(1003, [#(2, 3)])]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 1,
      quests: done,
    )
    == ForMove(PlaceSaved)
  assert used_stored(store:, character_id: id)
    == [#(1001, None, None), #(1003, Some([2]), Some([3]))]
    as "the objective that is done dropped its objects, and the next save wrote that"
  assert quests_of_load(store:, account:, character_id: id) == done
  let abandoned = KnownRow(quest_id: 1003, state: Abandoned)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 3,
      sequence: 1,
      quests: [completed_quest(1001), abandoned],
    )
    == ForMove(PlaceSaved)
  assert used_stored(store:, character_id: id)
    == [#(1001, None, None), #(1003, None, None)]
    as "an abandoned quest keeps no object: its arrays go from a value to NULL"
  assert quests_of_load(store:, account:, character_id: id)
    == [completed_quest(1001), abandoned]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 4,
      sequence: 1,
      quests: [completed_quest(1001), accepted_using(1003, [])],
    )
    == ForMove(PlaceSaved)
  assert used_stored(store:, character_id: id)
    == [#(1001, None, None), #(1003, Some([]), Some([]))]
    as "the quest taken again starts with no object, and an active row holds the empty arrays, not NULL"
  account_store_support.stop(store)
}

pub fn a_save_with_a_stale_epoch_or_sequence_changes_and_deletes_no_used_spawn_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _first_login = epoch_of_load(store:, account:, character_id: id)
  let _second_login = epoch_of_load(store:, account:, character_id: id)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 1,
      quests: [accepted_using(1003, [#(0, 5), #(0, 9)])],
    )
    == ForMove(PlaceSaved)
  assert used_stored(store:, character_id: id)
    == [#(1003, Some([0, 0]), Some([5, 9]))]
    as "the newer login saved two objects"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 5,
      quests: [accepted_using(1003, [#(0, 5)])],
    )
    == ForMove(NothingSaved)
    as "the first login's epoch is 1 and the character is at 2: its save changes nothing"
  assert used_stored(store:, character_id: id)
    == [#(1003, Some([0, 0]), Some([5, 9]))]
    as "an older epoch with fewer objects deleted none"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 3,
      quests: [accepted_using(1003, [#(0, 5), #(0, 9), #(1, 4)])],
    )
    == ForMove(PlaceSaved)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 2,
      quests: [accepted_using(1003, [])],
    )
    == ForMove(NothingSaved)
    as "a save of this login older than the last stored one changes nothing"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 2,
      sequence: 3,
      quests: [accepted_using(1003, [#(0, 5)])],
    )
    == ForMove(NothingSaved)
    as "the same sequence twice is no newer"
  assert used_stored(store:, character_id: id)
    == [#(1003, Some([0, 0, 1]), Some([5, 9, 4]))]
    as "an older or repeated save, each with fewer objects, deleted none"
  account_store_support.stop(store)
}

pub fn a_save_after_an_unknown_commit_leaves_the_used_spawns_equal_to_the_log_test() -> Nil {
  use <- owned_test.run(10_000)
  // The connection saves the whole log. When the answer of a save is lost it cannot know
  // whether the save committed, so it sends the next save, of a higher sequence, with the
  // log as it is then. The objects the table holds are that log's either way.
  let run = fn(first_committed: Bool, why: String) {
    let store = account_store_support.start_store(pool_size: 2)
    let #(account, id) = one_character(store:)
    let _login = epoch_of_load(store:, account:, character_id: id)
    case first_committed {
      True -> {
        assert save_log(
            store:,
            account:,
            character_id: id,
            epoch: 1,
            sequence: 1,
            quests: [accepted_using(1003, [#(0, 5), #(0, 6)])],
          )
          == ForMove(PlaceSaved)
        Nil
      }
      False -> Nil
    }
    assert save_log(
        store:,
        account:,
        character_id: id,
        epoch: 1,
        sequence: 2,
        quests: [accepted_using(1003, [#(0, 6), #(1, 2)])],
      )
      == ForMove(PlaceSaved)
    assert used_stored(store:, character_id: id)
      == [#(1003, Some([0, 1]), Some([6, 2]))]
      as why
    account_store_support.stop(store)
  }
  run(True, "the first save committed: the next log replaces its objects")
  run(False, "the first save did not commit: the next log is written whole")
}

pub fn two_saves_at_once_leave_the_later_logs_used_spawns_test() -> Nil {
  use <- owned_test.run(10_000)
  // One save adds spawn 6 to quest 1003's objects (sequence 2); the other removes spawn 5,
  // abandons quest 1003 and leaves quest 1005 out (sequence 3). The saves of one character
  // run one after another (`lock_character_for_save.sql`) and the later sequence is the log
  // stored, whichever runs first.
  let first = [
    accepted_using(1003, [#(0, 5), #(1, 2)]),
    accepted_using(1004, [#(0, 7)]),
    accepted_using(1005, [#(0, 8)]),
  ]
  let adds = [
    accepted_using(1003, [#(0, 5), #(0, 6), #(1, 2)]),
    accepted_using(1004, [#(0, 7)]),
    accepted_using(1005, [#(0, 8)]),
  ]
  let abandoned = KnownRow(quest_id: 1003, state: Abandoned)
  let removes = [abandoned, accepted_using(1004, [#(0, 7)])]
  let run = fn(at_once: Bool, why: String) {
    let store = account_store_support.start_store(pool_size: 4)
    let #(account, id) = one_character(store:)
    let _login = epoch_of_load(store:, account:, character_id: id)
    let save = fn(sequence, quests) {
      save_log(store:, account:, character_id: id, epoch: 1, sequence:, quests:)
    }
    assert save(1, first) == ForMove(PlaceSaved)
    case at_once {
      True -> {
        let answers = process.new_subject()
        let _adding =
          process.spawn(fn() { process.send(answers, #(2, save(2, adds))) })
        let _removing =
          process.spawn(fn() { process.send(answers, #(3, save(3, removes))) })
        let one = open_wait.received(from: answers, what: "a save's answer")
        let other =
          open_wait.received(from: answers, what: "the other save's answer")
        let by_sequence = dict.from_list([one, other])
        assert dict.get(by_sequence, 3) == Ok(ForMove(PlaceSaved))
          as "the later sequence is saved whichever save runs first"
        assert dict.get(by_sequence, 2) == Ok(ForMove(PlaceSaved))
          || dict.get(by_sequence, 2) == Ok(ForMove(NothingSaved))
          as "the earlier sequence is saved before it, or is stale after it"
      }
      False -> {
        assert save(2, adds) == ForMove(PlaceSaved)
        assert save(3, removes) == ForMove(PlaceSaved)
      }
    }
    assert used_stored(store:, character_id: id)
      == [#(1003, None, None), #(1004, Some([0]), Some([7]))]
      as why
    assert quest_states(store:, character_id: id) == [#(1003, 6), #(1004, 1)]
      as { why <> ": no row for the quest the later log left out" }
    account_store_support.stop(store)
  }
  run(
    False,
    "the later log's objects: none for the abandoned quest, one for 1004",
  )
  run(True, "two saves started together leave the later log's objects")
}

pub fn a_turn_in_saves_the_used_spawns_under_the_same_fence_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let id = store.character_id_number(character_id)
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence: 1,
      quests: [accepted_using(1001, [#(0, 4)]), accepted_using(1003, [#(0, 5)])],
    )
    == ForMove(PlaceSaved)
  let turned_in = [
    completed_quest(1001),
    accepted_using(1003, [#(0, 5), #(1, 2)]),
  ]
  let assert ForItems(store.TurnedIn(..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      quests: turned_in,
      credits_held: 1000,
      credits_after: 1100,
      placed: [],
    )
    as "the turn-in is saved"
  assert used_stored(store:, character_id: id)
    == [#(1001, None, None), #(1003, Some([0, 1]), Some([5, 2]))]
    as "the log's objects are saved with the turn-in, and the quest turned in has NULL"
  assert turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      quests: [completed_quest(1001), accepted_using(1003, [])],
      credits_held: 1100,
      credits_after: 1200,
      placed: [],
    )
    == ForItems(ItemsNotSaved)
    as "a turn-in of a stale sequence is not saved"
  let #(newer_epoch, _) =
    account_store_support.login(store:, account:, character_id:)
  assert turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 3,
      quests: [completed_quest(1001), accepted_using(1003, [])],
      credits_held: 1100,
      credits_after: 1200,
      placed: [],
    )
    == ForItems(ItemsNotSaved)
    as {
      "a turn-in of the older login (epoch "
      <> int.to_string(newer_epoch - 1)
      <> ") is not saved"
    }
  assert used_stored(store:, character_id: id)
    == [#(1001, None, None), #(1003, Some([0, 1]), Some([5, 2]))]
    as "a stale turn-in changed and deleted no object"
  account_store_support.stop(store)
}

pub fn the_quest_read_returns_the_used_arrays_only_for_an_active_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  // One row of each state of the client's list (lua QuestState 1 to 7), and what the read
  // gives for its two arrays: a value for the active list's states 1 and 2, none for the rest,
  // the rule `character_quest_active_has_its_entry` states for every active-only column.
  let rows = [
    #(
      accepted_using(1001, [#(0, 5), #(1, 2)]),
      #(Some([0, 1]), Some([5, 2])),
      "state 1 holds the objects it counted",
    ),
    #(
      ActiveRow(
        quest_id: 1002,
        state: Achieved,
        active: ActiveQuest(..accepted_entry(), used: []),
      ),
      #(Some([]), Some([])),
      "state 2 that counted none holds two empty arrays: a value, not none",
    ),
    #(completed_quest(1003), #(None, None), "state 3, completed, is not active"),
    #(botched_quest(1004), #(None, None), "state 4 is a known state"),
    #(
      KnownRow(quest_id: 1005, state: Mentioned),
      #(None, None),
      "state 5 is a known state",
    ),
    #(
      KnownRow(quest_id: 1006, state: Abandoned),
      #(None, None),
      "state 6 is a known state",
    ),
    #(
      KnownRow(quest_id: 1007, state: Ignored),
      #(None, None),
      "state 7 is a known state",
    ),
  ]
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: list.map(rows, fn(row) { row.0 }),
    )
    == ForMove(PlaceSaved)
  let assert Ok(read) = sql.load_quest_log(store.pool, id)
    as "the quest read ran"
  assert list.length(read.rows) == list.length(rows)
    as "the read gives every row of the log"
  list.zip(read.rows, rows)
  |> list.each(fn(pair) {
    let #(read_row, #(saved, arrays, why)) = pair
    assert read_row.quest_id == saved.quest_id
    assert #(read_row.used_objective, read_row.used_spawn) == arrays as why
  })
  account_store_support.stop(store)
}

pub fn a_mention_from_a_call_survives_a_relog_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let tables = character_tables.shared()
  let in_zone_459 = top_zone.chain_or_zone(tables:, world_zone_id: 459)
  let assert Ok(empty) = quest_log.from_rows(rows: [], tables:)
  assert list.contains(
    communicator_call.calls_due(tables:, log: empty, zone_chain: in_zone_459),
    2083,
  )
    as "a player who holds no state of quest 4536 is called for it in zone 459"
  // The client answers the call with 0x0360 and the character saves the state 5 (Mentioned,
  // lua QuestState 5) it holds; the next login reads it back, and the call is not rung again.
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence: 1,
      quests: [KnownRow(quest_id: 4536, state: Mentioned)],
    )
    == ForMove(PlaceSaved)
  let reloaded = quests_of_load(store:, account:, character_id: id)
  assert reloaded == [KnownRow(quest_id: 4536, state: Mentioned)]
    as "the mention is the state 5 row the save wrote"
  let assert Ok(log) = quest_log.from_rows(rows: reloaded, tables:)
  assert quest_log.stored_state(log:, quest_id: 4536) == 5
    as "the reloaded log holds the quest Mentioned"
  assert !list.contains(
    communicator_call.calls_due(tables:, log:, zone_chain: in_zone_459),
    2083,
  )
    as "the call is not rung again after the relog"
  account_store_support.stop(store)
}

pub fn the_used_spawn_checks_refuse_unequal_arrays_an_objective_above_five_and_a_spawn_below_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let refused = fn(used: List(#(Int, Int)), constraint: String, why: String) {
    assert save_log(
        store:,
        account:,
        character_id: id,
        epoch: 1,
        sequence: 1,
        quests: [accepted_using(1003, used)],
      )
      == ForMove(QuestLogRefused(constraint:))
      as why
  }
  refused(
    [#(6, 5)],
    "character_quest_used_objective_in_six",
    "0x1405510d0: a quest has six objective slots (kQuestMaxObjective), so index 6 is none",
  )
  refused(
    [#(-1, 5)],
    "character_quest_used_objective_in_six",
    "an objective index is not negative",
  )
  refused(
    [#(0, 0)],
    "character_quest_used_spawn_is_positive",
    "a spawn row's id is above 0 (`spawn_id_is_positive`, migration 0008), so 0 names none",
  )
  refused(
    [#(0, -1)],
    "character_quest_used_spawn_is_positive",
    "a negative id is a summoned spawn of one map run, which is never saved",
  )
  // The save writes the two arrays from one list, so unequal arrays cannot come from a
  // `QuestRow`: the row is put into the table directly.
  let assert Error(pog.ConstraintViolated(constraint:, ..)) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask, used_objective, used_spawn) values ($1, 1009, 1, 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}', '{0,1}', '{5}')",
    )
    |> pog.parameter(pog.int(id))
    |> pog.execute(store.pool)
    as "the table refused a row of two arrays of different lengths"
  assert constraint == "character_quest_used_match"
    as "an object is an objective index and a spawn id, so the arrays have one length"
  // A completed row holds no entry, so no object; a `QuestRow` of another state than 1 and 2
  // has none to write, so the row is put into the table directly.
  let assert Error(pog.ConstraintViolated(constraint:, ..)) =
    pog.query(
      "insert into character_quest (character_id, quest_id, state, completed_at, used_objective, used_spawn) values ($1, 1010, 3, now(), '{0}', '{5}')",
    )
    |> pog.parameter(pog.int(id))
    |> pog.execute(store.pool)
    as "the table refused a completed row that holds used objects"
  assert constraint == "character_quest_active_has_its_used_objects"
    as "only a quest of the client's active list (states 1 and 2) holds the objects its objectives counted"
  // A row of a state, put into the table directly with the SQL text of its two arrays: the
  // constraint that refused it, or "no check" when it was written; any other failure is an
  // `Error`.
  let put = fn(quest_id: Int, state: Int, arrays: #(String, String)) {
    let columns = case state {
      1 | 2 ->
        ", placeholder_objective_id, tracked, done_mask, progress, quest_ms_left, objective_ms_left, kill_mask"
      _ -> ""
    }
    let values = case state {
      1 | 2 -> ", 0, true, 0, '{0}', 0, '{0}', '{0,0,0,0,0,0}'"
      _ -> ""
    }
    let #(completed_column, completed_value) = case state {
      3 -> #(", completed_at", ", now()")
      _ -> #("", "")
    }
    case
      pog.query(
        "insert into character_quest (character_id, quest_id, state"
        <> completed_column
        <> columns
        <> ", used_objective, used_spawn) values ($1, "
        <> int.to_string(quest_id)
        <> ", "
        <> int.to_string(state)
        <> completed_value
        <> values
        <> ", "
        <> arrays.0
        <> ", "
        <> arrays.1
        <> ")",
      )
      |> pog.parameter(pog.int(id))
      |> pog.execute(store.pool)
    {
      Error(pog.ConstraintViolated(constraint:, ..)) -> Ok(constraint)
      Error(failure) -> Error(failure)
      Ok(_) -> Ok("no check")
    }
  }
  let present = "character_quest_active_has_its_used_objects"
  assert put(1011, 3, #("'{}'", "'{}'")) == Ok(present)
    as "an empty array is the form of an active row only: a completed row holds NULL"
  assert put(1012, 1, #("null", "null")) == Ok(present)
    as "an active row holds both arrays, empty while it has counted nothing"
  assert put(1013, 1, #("'{0}'", "null")) == Ok(present)
    as "the two arrays are set together or not at all: an active row with only the objectives"
  assert put(1014, 4, #("null", "'{5}'")) == Ok(present)
    as "the same for a known row with only the spawns"
  assert put(1015, 3, #("null", "null")) == Ok("no check")
    as "a row that is not active holds NULL in both"
  assert put(1016, 1, #("'{}'", "'{}'")) == Ok("no check")
    as "an active row that counted nothing holds two empty arrays"
  account_store_support.stop(store)
}

pub fn a_constraint_of_the_quest_table_the_worker_does_not_map_is_refused_as_a_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  // The primary key and the foreign key of the table share its `character_quest_`
  // start with its checks, and neither is a limit of the client's. A save's upsert
  // cannot break either, so a constraint of the table the worker does not map is
  // put in to stand for them.
  execute(
    store.pool,
    "alter table character_quest add constraint character_quest_test_refuses_1100 check (quest_id <> 1100)",
  )
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: [completed_quest(1001), completed_quest(1100)],
    )
    == ForMove(PlaceRefused(constraint: "character_quest_test_refuses_1100"))
    as "only the thirteen checks the client's limits name are a refused quest log: any other constraint of the table is a refused place"
  account_store_support.stop(store)
}

pub fn a_quest_row_the_client_would_refuse_is_refused_by_its_named_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let _login = epoch_of_load(store:, account:, character_id: id)
  let refused = fn(quest: QuestRow, constraint: String, why: String) {
    assert save_log(
        store:,
        account:,
        character_id: id,
        epoch: 1,
        sequence: 1,
        quests: [completed_quest(1001), quest],
      )
      == ForMove(QuestLogRefused(constraint:))
      as why
  }
  refused(
    ActiveRow(
      quest_id: 1003,
      state: Accepted,
      active: ActiveQuest(
        ..accepted_entry(),
        progress: [1, 1, 1, 1, 1, 1, 1],
        objective_ms_left: [0, 0, 0, 0, 0, 0, 0],
      ),
    ),
    "character_quest_progress_fits_six_objectives",
    "0x1405510d0: a quest has at most 6 objectives (kQuestMaxObjective), so 7 progress values are refused",
  )
  refused(
    ActiveRow(
      quest_id: 1003,
      state: Accepted,
      active: ActiveQuest(..accepted_entry(), objective_ms_left: [0, 0]),
    ),
    "character_quest_timers_match_progress",
    "opcode.0x35f: an objective's time left is sent for each progress value, so 3 progress values with 2 timers are refused",
  )
  refused(
    ActiveRow(
      quest_id: 1003,
      state: Accepted,
      active: ActiveQuest(..accepted_entry(), progress: [4_294_967_296, 0, 0]),
    ),
    "character_quest_progress_fits_32_bits",
    "opcode.0x35f, opcode.0x361: a checklist's progress is a mask of 32 bits, so 2^32 has none",
  )
  refused(
    accepted_quest(32_768),
    "character_quest_id_fits_15_bits",
    "opcode.0x35f: a quest id is 15 bits on the wire, so 32768 is refused",
  )
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch: 1,
      sequence: 1,
      quests: [completed_quest(1001), accepted_quest(1003)],
    )
    == ForMove(PlaceSaved)
    as "each refusal was one statement that stored nothing and took no sequence, and the store goes on: the next save is written"
  // A row of a state outside the active list that holds an active column cannot come
  // from a `QuestRow`, so it is put into the table directly.
  let put = fn(column: String, value: String) {
    pog.query(
      "insert into character_quest (character_id, quest_id, state, "
      <> column
      <> ") values ($1, 1009, 4, "
      <> value
      <> ")",
    )
    |> pog.parameter(pog.int(id))
    |> pog.execute(store.pool)
  }
  let assert Error(pog.ConstraintViolated(constraint:, ..)) =
    put("tracked", "true")
    as "the table refused a botched row that holds a tracked flag"
  assert constraint == "character_quest_active_has_its_entry"
    as "opcode.0x35f.active_state_crash: a quest outside the active list has none of the active entry's columns, not some of them"
  let assert Error(pog.ConstraintViolated(constraint:, ..)) =
    put("quest_ms_left", "0")
    as "the table refused a botched row that holds a time left"
  assert constraint == "character_quest_active_has_its_entry"
  assert result.is_ok(put("tracked", "null"))
    as "a botched row with none of them is accepted"
  account_store_support.stop(store)
}

// ---- buying from a vendor ----

/// A purchase of the stackable Item2 under a login's epoch.
fn buy(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  held held: Int,
  cost cost: Int,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> store.Answer {
  buy_in(
    store:,
    account:,
    character_id:,
    epoch:,
    currency_type_id: 1,
    held:,
    cost:,
    grow:,
    make:,
  )
}

/// A purchase of the stackable Item2 paid in the currency type `currency_type_id`.
fn buy_in(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  currency_type_id currency_type_id: Int,
  held held: Int,
  cost cost: Int,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> store.Answer {
  buy_item(
    store:,
    account:,
    character_id:,
    epoch:,
    item2_id: account_store_support.stackable_item2,
    currency_type_id:,
    held:,
    cost:,
    grow:,
    make:,
  )
}

/// A purchase of the Item2 `item2_id` paid in the currency type `currency_type_id`.
fn buy_item(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  item2_id item2_id: Int,
  currency_type_id currency_type_id: Int,
  held held: Int,
  cost cost: Int,
  grow grow: List(store.StackGrowth),
  make make: List(store.NewStack),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(
      store.BuyFromVendor(
        account_id: account,
        character_id:,
        session_epoch: character_support.epoch(epoch),
        currency_type_id:,
        held:,
        cost:,
        grow:,
        make:,
        item2_id: Item2Id(item2_id),
        reuse_item_guid: None,
        satchel: [],
      ),
    ),
  )
}

pub fn a_buy_takes_the_credits_and_adds_the_items_in_one_statement_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [first, second] = stacks
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let assert ForItems(store.Bought(amount:, made:)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      cost: 300,
      grow: [
        store.StackGrowth(
          item_guid: first.item_guid,
          held_count: 10,
          new_count: 15,
        ),
        store.StackGrowth(
          item_guid: second.item_guid,
          held_count: 4,
          new_count: 20,
        ),
      ],
      make: [
        store.NewStack(
          location: 1,
          bag_index: 5,
          stack_count: 7,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
        store.NewStack(
          location: 1,
          bag_index: 6,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ],
    )
    as "a purchase the character can pay and place is saved"
  assert amount == 700
    as "the cost came off the 1,000 credits the character held"
  let #(saved_credits, items) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert saved_credits == 700 as "the next login finds the lower credits"
  assert account_store_support.item_in_bag(items:, index: 1)
    == HeldItem(..first, stack_count: 15)
    as "a grown stack keeps its guid and holds its new count"
  assert account_store_support.item_in_bag(items:, index: 2)
    == HeldItem(..second, stack_count: 20)
  assert list.map(made, fn(item) { #(item.bag_index, item.stack_count) })
    == [#(5, 7), #(6, 1)]
    as "a stack is made at each place, in the order of the request"
  assert list.all(made, fn(item) {
    item.item2_id == Item2Id(account_store_support.stackable_item2)
    && item.location == 1
  })
    as "each made stack is of the purchased Item2, in the inventory"
  let assert [made_first, made_second] = made as "two stacks were made"
  assert account_store_support.item_in_bag(items:, index: 5) == made_first
    as "the next login finds the made stack with the guid the answer gave"
  assert account_store_support.item_in_bag(items:, index: 6) == made_second
  assert list.length(items) == 11
    as "the Novice set's seven, the two stacks and the two made"
  account_store_support.stop(store)
}

pub fn a_buy_with_only_grown_stacks_answers_the_credits_left_and_no_made_stack_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  assert buy(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      cost: 1000,
      grow: [
        store.StackGrowth(
          item_guid: first.item_guid,
          held_count: 10,
          new_count: 11,
        ),
      ],
      make: [],
    )
    == ForItems(store.Bought(amount: 0, made: []))
    as "a purchase that spends every credit leaves a row of 0 and makes no stack"
  let #(saved_credits, items) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert saved_credits == 0
  assert account_store_support.item_in_bag(items:, index: 1)
    == HeldItem(..first, stack_count: 11)
  account_store_support.stop(store)
}

/// The credits rows and the items a login finds.
fn loaded_rows(
  stored stored: account_store_support.Stored,
) -> #(List(store.HeldCurrency), List(store.HeldItem)) {
  let assert ForWorld(CharacterLoaded(currencies:, items:, ..)) =
    account_store_support.ask(
      store: stored.store,
      request: World(LoadCharacter(stored.account, stored.character_id, 0)),
    )
    as "the account's character loads"
  #(currencies, items)
}

/// A purchase of a stack of 3 of the stackable Item2 at the first bag slot, for `cost` of the
/// credits, by a character that holds `held` of them.
fn buy_one_stack(
  stored stored: account_store_support.Stored,
  held held: Int,
  cost cost: Int,
) -> store.Answer {
  let #(epoch, _) =
    account_store_support.login(
      store: stored.store,
      account: stored.account,
      character_id: stored.character_id,
    )
  buy(
    store: stored.store,
    account: stored.account,
    character_id: stored.character_id,
    epoch:,
    held:,
    cost:,
    grow: [],
    make: [
      store.NewStack(
        location: 1,
        bag_index: 0,
        stack_count: 3,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
          durability_lost: 0,
          crafted: None,
          runes: None,
        ),
      ),
    ],
  )
}

pub fn a_buy_of_cost_0_for_a_character_with_no_credits_row_makes_the_row_and_the_stacks_test() -> Nil {
  use <- owned_test.run(60_000)
  list.each(
    [
      #(0, True, "no row and a cost of 0: a row of 0 is made with the stack"),
      #(
        5,
        False,
        "no row and a cost above 0: the character holds 0, so nothing is saved",
      ),
    ],
    fn(row) {
      let stored =
        account_store_support.stored_holding_credits(
          worn: [],
          items: [],
          starting_credits: 0,
        )
      assert loaded_rows(stored:).0 == []
        as "create_character.sql makes a credits row only above 0 starting credits"
      let answer = buy_one_stack(stored:, held: 0, cost: row.0)
      let #(rows, items) = loaded_rows(stored:)
      case row.1 {
        True -> {
          let assert ForItems(store.Bought(amount: 0, made: [made])) = answer
            as row.2
          assert rows == [store.HeldCurrency(currency_type_id: 1, amount: 0)]
            as row.2
          assert items == [made] as row.2
          assert made.stack_count == 3
        }
        False -> {
          assert answer == ForItems(ItemsNotSaved) as row.2
          assert rows == [] as "no row is made"
          assert items == [] as "no stack is made"
        }
      }
      account_store_support.stop(stored.store)
    },
  )
}

pub fn a_cost_0_buy_with_a_credits_row_leaves_the_credits_as_they_are_test() -> Nil {
  use <- owned_test.run(60_000)
  let stored =
    account_store_support.stored_holding_credits(
      worn: [],
      items: [],
      starting_credits: 700,
    )
  let assert ForItems(store.Bought(amount: 700, made: [made])) =
    buy_one_stack(stored:, held: 700, cost: 0)
    as "a purchase of cost 0 answers the credits as they are"
  let #(rows, items) = loaded_rows(stored:)
  assert rows == [store.HeldCurrency(currency_type_id: 1, amount: 700)]
    as "the row still holds 700"
  assert items == [made]
  account_store_support.stop(stored.store)
}

pub fn a_buy_under_a_stale_epoch_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let #(stale, _) = account_store_support.login(store:, account:, character_id:)
  let #(current, before) =
    account_store_support.login(store:, account:, character_id:)
  assert current > stale as "a later login raised the epoch"
  assert buy(
      store:,
      account:,
      character_id:,
      epoch: stale,
      held: 1000,
      cost: 300,
      grow: [
        store.StackGrowth(
          item_guid: first.item_guid,
          held_count: 10,
          new_count: 15,
        ),
      ],
      make: [
        store.NewStack(
          location: 1,
          bag_index: 5,
          stack_count: 7,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ],
    )
    == ForItems(ItemsNotSaved)
    as "an older login's purchase is not saved"
  assert account_store_support.bought_state(store:, account:, character_id:)
    == #(1000, before)
    as "neither the credits nor an item changed"
  account_store_support.stop(store)
}

pub fn a_buy_with_too_few_credits_saved_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  let assert Ok(novice_item) =
    list.find(before, fn(item) { item.location == 0 })
    as "the character holds the Novice set, of other Item2s"
  let grow = [
    store.StackGrowth(item_guid: first.item_guid, held_count: 10, new_count: 15),
  ]
  let make = [
    store.NewStack(
      location: 1,
      bag_index: 5,
      stack_count: 7,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags: 0,
        expires_at_unix_ms: None,
        refund: None,
        durability_lost: 0,
        crafted: None,
        runes: None,
      ),
    ),
  ]
  let refused = [
    #(
      "a cost over the credits saved",
      buy(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        cost: 1001,
        grow:,
        make:,
      ),
    ),
    #(
      "credits held that are not the credits saved",
      buy(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1200,
        cost: 300,
        grow:,
        make:,
      ),
    ),
    #(
      "a grown stack whose count is not the count saved",
      buy(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        cost: 300,
        grow: [
          store.StackGrowth(
            item_guid: first.item_guid,
            held_count: 9,
            new_count: 15,
          ),
        ],
        make:,
      ),
    ),
    #(
      "a cost in a currency the character holds none of",
      buy_in(
        store:,
        account:,
        character_id:,
        epoch:,
        currency_type_id: 7,
        held: 0,
        cost: 5,
        grow:,
        make:,
      ),
    ),
    #(
      "a currency held that is not the currency saved",
      buy_in(
        store:,
        account:,
        character_id:,
        epoch:,
        currency_type_id: 7,
        held: 1000,
        cost: 300,
        grow:,
        make:,
      ),
    ),
    #(
      "a grown stack that is not of the purchased Item2",
      buy(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        cost: 300,
        grow: [
          store.StackGrowth(
            item_guid: novice_item.item_guid,
            held_count: 1,
            new_count: 2,
          ),
        ],
        make:,
      ),
    ),
  ]
  list.each(refused, fn(row) {
    assert row.1 == ForItems(ItemsNotSaved) as { row.0 <> " is not saved" }
  })
  assert account_store_support.bought_state(store:, account:, character_id:)
    == #(1000, before)
    as "each refusal changed nothing, the credits and the stack included"
  account_store_support.stop(store)
}

pub fn a_buy_into_a_taken_place_changes_nothing_and_names_the_constraint_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [first, _] = stacks
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  assert buy(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      cost: 300,
      grow: [
        store.StackGrowth(
          item_guid: first.item_guid,
          held_count: 10,
          new_count: 15,
        ),
      ],
      make: [
        store.NewStack(
          location: 1,
          bag_index: 2,
          stack_count: 7,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ],
    )
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "a made stack at a place that holds an item breaks the table's unique key"
  assert account_store_support.bought_state(store:, account:, character_id:)
    == #(1000, before)
    as "the credits were not taken and the stack not grown: the statement changed nothing"
  account_store_support.stop(store)
}

// ---- selling to a vendor ----

/// A sale of the stacks under a login's epoch.
fn sell(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  held held: Int,
  after after: Int,
  sold sold: List(store.SoldStack),
) -> store.Answer {
  sell_in(
    store:,
    account:,
    character_id:,
    epoch:,
    currency_type_id: 1,
    held:,
    after:,
    sold:,
  )
}

/// The store's answer to a sale of stacks that carry no random stats: the credits held
/// after, and the word 0 of each stack sold.
fn sold_with_no_word(
  amount amount: Int,
  guids guids: List(Int),
) -> store.Answer {
  ForItems(store.Sold(
    amount:,
    words: list.map(guids, fn(guid) {
      store.SoldWord(
        item_guid: guid,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
          durability_lost: 0,
          crafted: None,
          runes: None,
        ),
      )
    }),
  ))
}

/// A sale of the stacks paid in the currency type `currency_type_id`.
fn sell_in(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  currency_type_id currency_type_id: Int,
  held held: Int,
  after after: Int,
  sold sold: List(store.SoldStack),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(store.SellToVendor(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      currency_type_id:,
      held:,
      after:,
      sold:,
    )),
  )
}

pub fn a_sale_writes_the_credits_and_removes_or_lowers_the_stacks_in_one_statement_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [
      #(1, 10),
      #(2, 4),
      #(3, 6),
    ])
  let assert [first, second, third] = stacks
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1050,
      sold: [
        store.SoldStack(
          item_guid: first.item_guid,
          location: 1,
          held_count: 10,
          sold_count: 3,
        ),
        store.SoldStack(
          item_guid: second.item_guid,
          location: 1,
          held_count: 4,
          sold_count: 4,
        ),
      ],
    )
    == sold_with_no_word(amount: 1050, guids: [
      first.item_guid,
      second.item_guid,
    ])
    as "a sale of part of one stack and all of another is saved and answers the credits held after"
  let #(saved_credits, items) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert saved_credits == 1050 as "the next login finds the higher credits"
  assert account_store_support.item_in_bag(items:, index: 1)
    == HeldItem(..first, stack_count: 7)
    as "a stack sold in part keeps its guid and holds the count not sold"
  assert list.any(items, fn(item) { item.item_guid == second.item_guid })
    == False
    as "a stack sold whole is deleted"
  assert account_store_support.item_in_bag(items:, index: 3) == third
    as "a stack not named is as it was"
  assert list.length(items) == list.length(before) - 1
    as "only the whole stack left"
  account_store_support.stop(store)
}

pub fn a_sale_under_a_stale_guard_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [first, second] = stacks
  let #(stale, _) = account_store_support.login(store:, account:, character_id:)
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  assert epoch > stale as "a later login raised the epoch"
  let part =
    store.SoldStack(
      item_guid: first.item_guid,
      location: 1,
      held_count: 10,
      sold_count: 3,
    )
  let whole =
    store.SoldStack(
      item_guid: second.item_guid,
      location: 1,
      held_count: 4,
      sold_count: 4,
    )
  let refused = [
    #(
      "an older login's sale",
      sell(
        store:,
        account:,
        character_id:,
        epoch: stale,
        held: 1000,
        after: 1050,
        sold: [part],
      ),
    ),
    #(
      "credits held that are not the credits saved",
      sell(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1200,
        after: 1250,
        sold: [part],
      ),
    ),
    #(
      "a stack sold in part whose count is not the count saved",
      sell(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        after: 1050,
        sold: [store.SoldStack(..part, held_count: 9)],
      ),
    ),
    #(
      "a stack sold whole whose count is not the count saved",
      sell(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        after: 1050,
        sold: [store.SoldStack(..whole, held_count: 5, sold_count: 5)],
      ),
    ),
    #(
      "an amount held of the sale's currency that is not the amount saved",
      sell_in(
        store:,
        account:,
        character_id:,
        epoch:,
        currency_type_id: 7,
        held: 10,
        after: 70,
        sold: [part],
      ),
    ),
    #(
      "an amount held of the sale's currency that is the credits saved",
      sell_in(
        store:,
        account:,
        character_id:,
        epoch:,
        currency_type_id: 7,
        held: 1000,
        after: 1060,
        sold: [part],
      ),
    ),
    #(
      "a stack that is not held",
      sell(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        after: 1050,
        sold: [
          store.SoldStack(
            item_guid: second.item_guid + 1_000_000,
            location: 1,
            held_count: 1,
            sold_count: 1,
          ),
        ],
      ),
    ),
    #(
      "a stack named at a location it is not held at",
      sell(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        after: 1050,
        sold: [store.SoldStack(..part, location: 0)],
      ),
    ),
    #(
      "one stack of two that is stale, though the other matches",
      sell(
        store:,
        account:,
        character_id:,
        epoch:,
        held: 1000,
        after: 1050,
        sold: [part, store.SoldStack(..whole, held_count: 3, sold_count: 3)],
      ),
    ),
  ]
  list.each(refused, fn(row) {
    assert row.1 == ForItems(ItemsNotSaved) as { row.0 <> " is not saved" }
  })
  assert account_store_support.bought_state(store:, account:, character_id:)
    == #(1000, before)
    as "each refusal changed nothing, the credits and the matching stack included"
  // The Glory row, made by selling the worn chest for 70, so the guard compares a saved
  // amount: the refusals above reached only the missing-row path of the currency guard. The
  // check above loaded the character, which raised the epoch, so the sales log in again.
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  let chest = worn_chest(items: before)
  assert sell_in(
      store:,
      account:,
      character_id:,
      epoch:,
      currency_type_id: 7,
      held: 0,
      after: 70,
      sold: [worn_whole(item: chest)],
    )
    == sold_with_no_word(amount: 70, guids: [chest.item_guid])
    as "the chest's sale for 70 Glory is saved, which leaves a Glory row of 70"
  assert sell_in(
      store:,
      account:,
      character_id:,
      epoch:,
      currency_type_id: 7,
      held: 10,
      after: 80,
      sold: [part],
    )
    == ForItems(ItemsNotSaved)
    as "a sale that holds 10 Glory against a saved 70, with the stack still held, is not saved"
  let #(_, currencies, items) = held_everything(store:, account:, character_id:)
  assert currencies
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1000),
      store.HeldCurrency(currency_type_id: 7, amount: 70),
    ]
    as "the Glory is the 70 the chest sold for, and the credits are as they were"
  assert items
    == list.filter(before, fn(item) { item.item_guid != chest.item_guid })
    as "the stack of the refused sale is as it was"
  account_store_support.stop(store)
}

/// A login: the epoch it is told, every amount it finds sorted by currency type, and the
/// items it finds. Each load raises the epoch, so a request is made under the epoch of the
/// login just before it.
fn held_everything(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, List(store.HeldCurrency), List(store.HeldItem)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, currencies:, items:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, character_id, 0)),
    )
    as "the account's character loads"
  #(
    store.session_epoch_number(session_epoch),
    list.sort(currencies, fn(a, b) {
      int.compare(a.currency_type_id, b.currency_type_id)
    }),
    items,
  )
}

/// The Novice chest, the one item the set wears at location 0, slot 0.
fn worn_chest(items items: List(store.HeldItem)) -> store.HeldItem {
  let assert Ok(chest) =
    list.find(items, fn(item) { item.location == 0 && item.bag_index == 0 })
    as "the Novice set wears an item at location 0, bag index 0"
  chest
}

/// A sale of the whole of a worn item.
fn worn_whole(item item: store.HeldItem) -> store.SoldStack {
  store.SoldStack(
    item_guid: item.item_guid,
    location: 0,
    held_count: item.stack_count,
    sold_count: item.stack_count,
  )
}

pub fn a_sale_in_another_currency_writes_that_currency_and_makes_its_row_when_none_is_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [first, second] = stacks
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  assert sell_in(
      store:,
      account:,
      character_id:,
      epoch:,
      currency_type_id: 7,
      held: 0,
      after: 60,
      sold: [
        store.SoldStack(
          item_guid: first.item_guid,
          location: 1,
          held_count: 10,
          sold_count: 10,
        ),
      ],
    )
    == sold_with_no_word(amount: 60, guids: [first.item_guid])
    as "a sale for 60 Glory (type 7) of a character with no Glory row is saved and answers the Glory held after"
  let #(_, currencies, items) = held_everything(store:, account:, character_id:)
  assert currencies
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1000),
      store.HeldCurrency(currency_type_id: 7, amount: 60),
    ]
    as "the next login finds 60 Glory in a row the sale made, and the credits as they were"
  assert list.length(items) == list.length(before) - 1
    as "only the stack sold left"
  assert account_store_support.item_in_bag(items:, index: 2) == second
    as "the other stack is as it was"
  account_store_support.stop(store)
}

/// One `set_currency` row: what the request holds, the answer, and every amount the next
/// login finds.
type CurrencyRow {
  CurrencyRow(
    name: String,
    stale: Bool,
    currency_type_id: Int,
    held: Int,
    after: Int,
    answer: store.Answer,
    found: List(store.HeldCurrency),
  )
}

pub fn set_currency_makes_or_sets_the_row_only_for_the_current_login_and_the_held_amount_test() -> Nil {
  use <- owned_test.run(60_000)
  let credits = store.HeldCurrency(currency_type_id: 1, amount: 1000)
  let unchanged = [credits]
  list.each(
    [
      CurrencyRow(
        name: "no row and held 0 makes it",
        stale: False,
        currency_type_id: 7,
        held: 0,
        after: 60,
        answer: ForItems(store.CurrencySet(amount: 60)),
        found: [credits, store.HeldCurrency(currency_type_id: 7, amount: 60)],
      ),
      CurrencyRow(
        name: "an existing row is set",
        stale: False,
        currency_type_id: 1,
        held: 1000,
        after: 5000,
        answer: ForItems(store.CurrencySet(amount: 5000)),
        found: [store.HeldCurrency(currency_type_id: 1, amount: 5000)],
      ),
      CurrencyRow(
        name: "a lower total is set",
        stale: False,
        currency_type_id: 1,
        held: 1000,
        after: 100,
        answer: ForItems(store.CurrencySet(amount: 100)),
        found: [store.HeldCurrency(currency_type_id: 1, amount: 100)],
      ),
      CurrencyRow(
        name: "a held total that is not the saved one changes nothing",
        stale: False,
        currency_type_id: 1,
        held: 999,
        after: 5000,
        answer: ForItems(store.ItemsNotSaved),
        found: unchanged,
      ),
      CurrencyRow(
        name: "an older login's request changes nothing",
        stale: True,
        currency_type_id: 1,
        held: 1000,
        after: 5000,
        answer: ForItems(store.ItemsNotSaved),
        found: unchanged,
      ),
      CurrencyRow(
        name: "a type the client keeps no row for is refused by the table's check",
        stale: False,
        currency_type_id: 15,
        held: 0,
        after: 1,
        answer: ForItems(store.SaveRefused(
          constraint: "character_currency_type_is_kept",
        )),
        found: unchanged,
      ),
    ],
    fn(row) {
      let store = account_store_support.start_store(pool_size: 2)
      let #(account, character_id, _) =
        account_store_support.holding_stacks(store:, stacks: [])
      let #(stale, _) =
        account_store_support.login(store:, account:, character_id:)
      let #(epoch, _) =
        account_store_support.login(store:, account:, character_id:)
      assert account_store_support.ask(
          store:,
          request: Items(store.SetCurrency(
            account_id: account,
            character_id:,
            session_epoch: character_support.epoch(case row.stale {
              True -> stale
              False -> epoch
            }),
            currency_type_id: row.currency_type_id,
            held: row.held,
            after: row.after,
          )),
        )
        == row.answer
        as row.name
      assert held_everything(store:, account:, character_id:).1 == row.found
        as { row.name <> ": what the next login finds" }
      account_store_support.stop(store)
    },
  )
}

pub fn a_sale_of_a_worn_stack_deletes_it_from_its_worn_place_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  let chest = worn_chest(items: before)
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1078,
      sold: [worn_whole(item: chest)],
    )
    == sold_with_no_word(amount: 1078, guids: [chest.item_guid])
    as "a sale of the worn chest at location 0 is saved"
  let #(_, currencies, items) = held_everything(store:, account:, character_id:)
  assert currencies == [store.HeldCurrency(currency_type_id: 1, amount: 1078)]
  assert list.any(items, fn(item) { item.item_guid == chest.item_guid })
    == False
    as "the chest is gone at the next load"
  assert list.filter(before, fn(item) { item.item_guid != chest.item_guid })
    == items
    as "the rest of the set stays where it was worn"
  account_store_support.stop(store)
}

pub fn a_buy_back_in_another_currency_takes_that_currency_in_one_statement_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  assert sell_in(
      store:,
      account:,
      character_id:,
      epoch:,
      currency_type_id: 7,
      held: 0,
      after: 60,
      sold: [
        store.SoldStack(
          item_guid: first.item_guid,
          location: 1,
          held_count: 10,
          sold_count: 10,
        ),
      ],
    )
    == sold_with_no_word(amount: 60, guids: [first.item_guid])
    as "the character earns 60 Glory"
  let assert ForItems(store.Bought(amount:, made:)) =
    buy_in(
      store:,
      account:,
      character_id:,
      epoch:,
      currency_type_id: 7,
      held: 60,
      cost: 25,
      grow: [],
      make: [
        store.NewStack(
          location: 1,
          bag_index: 1,
          stack_count: 10,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ],
    )
    as "a buy back for 25 Glory, which the character holds, is saved"
  assert amount == 35 as "the Glory left"
  let #(_, currencies, items) = held_everything(store:, account:, character_id:)
  assert currencies
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1000),
      store.HeldCurrency(currency_type_id: 7, amount: 35),
    ]
    as "the Glory fell by the cost and the credits did not change"
  let assert [made_stack] = made as "the one stack is made"
  assert account_store_support.item_in_bag(items:, index: 1) == made_stack
  assert made_stack.stack_count == 10
  account_store_support.stop(store)
}

pub fn the_same_sale_sent_twice_to_the_store_changes_nothing_the_second_time_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, before) =
    account_store_support.login(store:, account:, character_id:)
  let chest = worn_chest(items: before)
  let send = fn() {
    sell_in(
      store:,
      account:,
      character_id:,
      epoch:,
      currency_type_id: 7,
      held: 0,
      after: 60,
      sold: [worn_whole(item: chest)],
    )
  }
  assert send() == sold_with_no_word(amount: 60, guids: [chest.item_guid])
    as "the first sale of a worn item for 60 Glory, with no Glory row, is saved"
  assert send() == ForItems(ItemsNotSaved)
    as "the same request again names a stack that is gone and a Glory total that is no longer 0, so it is refused"
  let #(_, currencies, items) = held_everything(store:, account:, character_id:)
  assert currencies
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1000),
      store.HeldCurrency(currency_type_id: 7, amount: 60),
    ]
    as "the Glory is the first sale's, paid once"
  assert list.filter(before, fn(item) { item.item_guid != chest.item_guid })
    == items
    as "the worn item is gone once and nothing else changed"
  account_store_support.stop(store)
}

pub fn a_new_character_starts_with_the_starting_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id: first) =
    create(store:, account:, name: "Ab Cd", slots: 2)
    as "a create with the starting credits of the tests"
  let assert CharacterCreated(character_id: second) =
    account_store_support.create_saved_at(
      store:,
      account:,
      character: NewCharacter(
        ..account_store_support.a_new_character("Ef Gh"),
        starting_credits: 250,
      ),
      slots: 2,
      saved_at_unix_ms: account_store_support.machine_unix_ms(),
    )
    as "a create with other starting credits"
  assert account_store_support.bought_state(
      store:,
      account:,
      character_id: first,
    ).0
    == 1000
    as "a character holds the credits it was created with"
  assert account_store_support.bought_state(
      store:,
      account:,
      character_id: second,
    ).0
    == 250
  account_store_support.stop(store)
}

// ---- turning in a quest ----

/// A turn-in under a login's epoch and save sequence: the place saved with the quest log
/// `quests` and the experience 300 at level 2, the credits `credits_held` set to
/// `credits_after`, and the items `placed` grown and made.
fn turn_in(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  sequence sequence: Int,
  quests quests: List(QuestRow),
  credits_held credits_held: Int,
  credits_after credits_after: Int,
  placed placed: List(store.Placed),
) -> store.Answer {
  turn_in_saving(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    quests:,
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    credits_held:,
    credits_after:,
    currencies: [],
    placed:,
    reputations: [],
    account_currencies: [],
  )
}

/// A turn-in that carries these action sets as its save of the place.
fn turn_in_saving(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  sequence sequence: Int,
  quests quests: List(QuestRow),
  action_sets action_sets: store.ActionSets,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
  currencies currencies: List(store.CurrencyChange),
  placed placed: List(store.Placed),
  reputations reputations: List(store.HeldReputation),
  account_currencies account_currencies: List(store.AccountCurrencyChange),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: account_store_support.turn_in_request(
      account:,
      character_id:,
      epoch:,
      sequence:,
      quests:,
      action_sets:,
      credits_held:,
      credits_after:,
      currencies:,
      placed:,
      reputations:,
      account_currencies:,
      tradeskills: [],
      achievements: [],
      path_experience: character_support.no_path_experience,
    ),
  )
}

/// A purchase's items without a grown stack: one new stack of the stackable Item2 at the
/// inventory slot, and one of another Item2 at the slot after it.
fn two_made(bag_index bag_index: Int) -> List(store.Placed) {
  [
    store.Placed(
      item2_id: Item2Id(account_store_support.stackable_item2),
      grow: [],
      make: [
        store.NewStack(
          location: 1,
          bag_index:,
          stack_count: 7,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ],
    ),
    store.Placed(item2_id: Item2Id(1154), grow: [], make: [
      store.NewStack(
        location: 1,
        bag_index: bag_index + 1,
        stack_count: 1,
        words: store.ItemWords(
          random_stats: 0,
          charges: 0,
          item_flags: 0,
          expires_at_unix_ms: None,
          refund: None,
          durability_lost: 0,
          crafted: None,
          runes: None,
        ),
      ),
    ]),
  ]
}

pub fn turn_in_saves_quest_progress_and_rewards_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10), #(2, 4)])
  let assert [first, _] = stacks
  let id = store.character_id_number(character_id)
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let assert ForItems(store.TurnedIn(credits:, made:, ..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1145,
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [
            store.StackGrowth(
              item_guid: first.item_guid,
              held_count: 10,
              new_count: 15,
            ),
          ],
          make: [
            store.NewStack(
              location: 1,
              bag_index: 5,
              stack_count: 7,
              words: store.ItemWords(
                random_stats: 0,
                charges: 0,
                item_flags: 0,
                expires_at_unix_ms: None,
                refund: None,
                durability_lost: 0,
                crafted: None,
                runes: None,
              ),
            ),
          ],
        ),
        store.Placed(item2_id: Item2Id(1154), grow: [], make: [
          store.NewStack(
            location: 1,
            bag_index: 6,
            stack_count: 1,
            words: store.ItemWords(
              random_stats: 0,
              charges: 0,
              item_flags: 0,
              expires_at_unix_ms: None,
              refund: None,
              durability_lost: 0,
              crafted: None,
              runes: None,
            ),
          ),
        ]),
      ],
    )
    as "a turn-in the character can be paid and placed is saved"
  assert credits == 1145
    as "the credits held after, from the 1,000 the character held"
  assert list.map(made, fn(item) {
      #(item.item2_id, item.location, item.bag_index, item.stack_count)
    })
    == [
      #(Item2Id(account_store_support.stackable_item2), 1, 5, 7),
      #(Item2Id(1154), 1, 6, 1),
    ]
    as "a stack is made for each place, of its own Item2, in the order of the request"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
    as "the quest row is saved Completed in the same transaction"
  let #(saved_credits, items) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert saved_credits == 1145 as "the next login finds the credits"
  assert account_store_support.item_in_bag(items:, index: 1)
    == HeldItem(..first, stack_count: 15)
    as "a grown stack keeps its guid and holds its new count"
  let assert [made_first, made_second] = made as "two stacks were made"
  assert account_store_support.item_in_bag(items:, index: 5) == made_first
    as "the next login finds the made stack with the guid the answer gave"
  assert account_store_support.item_in_bag(items:, index: 6) == made_second
  assert experience_and_level_loaded(store:, account:, character_id: id)
    == #(Some(300), 2)
    as "the experience and level are saved with the place"
  account_store_support.stop(store)
}

pub fn turn_in_changes_nothing_when_any_part_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let id = store.character_id_number(character_id)
  let #(_, before) =
    account_store_support.login(store:, account:, character_id:)
  let refused = fn(
    case_: String,
    answer: store.Answer,
    expected: store.ItemsAnswer,
  ) {
    assert answer == ForItems(expected) as case_
    assert account_store_support.bought_state(store:, account:, character_id:)
      == #(1000, before)
      as { case_ <> ": the credits and the items are as they were" }
    assert quest_states(store:, character_id: id) == []
      as { case_ <> ": no quest row was written" }
    assert experience_and_level_loaded(store:, account:, character_id: id)
      == #(Some(1710), 3)
      as { case_ <> ": the experience and level are as the create wrote them" }
  }
  // Each load raises the epoch: the checks above load, so every request below is made
  // under the epoch of the load just before it.
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  refused(
    "credits not as the login held them",
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 999,
      credits_after: 1100,
      placed: two_made(bag_index: 5),
    ),
    ItemsNotSaved,
  )
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  refused(
    "a stale epoch",
    turn_in(
      store:,
      account:,
      character_id:,
      epoch: epoch - 1,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1100,
      placed: two_made(bag_index: 5),
    ),
    ItemsNotSaved,
  )
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  refused(
    "a stack to grow that is not as held",
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1100,
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [
            store.StackGrowth(
              item_guid: first.item_guid,
              held_count: 9,
              new_count: 12,
            ),
          ],
          make: [],
        ),
      ],
    ),
    ItemsNotSaved,
  )
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  refused(
    "a made stack's slot already taken",
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1100,
      placed: two_made(bag_index: 1),
    ),
    store.SaveRefused(constraint: "character_item_one_per_slot"),
  )
  // The refused attempts took no save sequence: the same turn-in under sequence 1 is
  // saved, and a second under the same sequence is stale.
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let assert ForItems(store.TurnedIn(..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1100,
      placed: two_made(bag_index: 5),
    )
    as "the refusals above rolled back the save of the place too, so sequence 1 is free"
  assert turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001), completed_quest(1002)],
      credits_held: 1100,
      credits_after: 1200,
      placed: [],
    )
    == ForItems(ItemsNotSaved)
    as "a stale save_sequence: the place's own fence refuses it and the rewards go with it"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
    as "the stale turn-in wrote no second quest row"
  let #(saved_credits, _) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert saved_credits == 1100 as "and gave no credits"
  account_store_support.stop(store)
}

pub fn turn_in_saves_each_currency_with_the_quest_items_and_credits_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let id = store.character_id_number(character_id)
  let #(epoch, found, _) = held_everything(store:, account:, character_id:)
  assert found == [store.HeldCurrency(currency_type_id: 1, amount: 1000)]
    as "the character holds credits only, so each other currency starts with no row"
  let assert ForItems(store.TurnedIn(credits: 1145, made:, ..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [
        store.CurrencyChange(currency_type_id: 2, held: 0, after: 300),
        store.CurrencyChange(currency_type_id: 4, held: 0, after: 5),
      ],
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [
            store.StackGrowth(
              item_guid: first.item_guid,
              held_count: 10,
              new_count: 15,
            ),
          ],
          make: [],
        ),
      ],
      reputations: [],
    )
    as "a turn-in with credits, items and two other currencies is saved whole"
  assert made == [] as "no stack was made"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
    as "the quest row is saved Completed in the same transaction"
  let #(epoch, found, items) = held_everything(store:, account:, character_id:)
  assert found
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1145),
      store.HeldCurrency(currency_type_id: 2, amount: 300),
      store.HeldCurrency(currency_type_id: 4, amount: 5),
    ]
    as "the next login finds the credits and each other currency, in rows the turn-in made"
  assert account_store_support.item_in_bag(items:, index: 1)
    == HeldItem(..first, stack_count: 15)
    as "the grown stack holds its new count"
  let assert ForItems(store.TurnedIn(credits: 1145, ..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      credits_held: 1145,
      credits_after: 1145,
      currencies: [
        store.CurrencyChange(currency_type_id: 2, held: 300, after: 450),
      ],
      placed: [],
      reputations: [],
    )
    as "a later turn-in sets a currency whose row exists, from the amount held"
  let #(_, found, _) = held_everything(store:, account:, character_id:)
  assert found
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1145),
      store.HeldCurrency(currency_type_id: 2, amount: 450),
      store.HeldCurrency(currency_type_id: 4, amount: 5),
    ]
    as "the currency holds its new total and the other is as it was"
  account_store_support.stop(store)
}

pub fn turn_in_changes_nothing_when_a_currency_held_amount_is_stale_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [first] = stacks
  let id = store.character_id_number(character_id)
  let grown = [
    store.Placed(
      item2_id: Item2Id(account_store_support.stackable_item2),
      grow: [
        store.StackGrowth(
          item_guid: first.item_guid,
          held_count: 10,
          new_count: 15,
        ),
      ],
      make: [],
    ),
  ]
  let #(epoch, _, _) = held_everything(store:, account:, character_id:)
  assert turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [
        store.CurrencyChange(currency_type_id: 2, held: 50, after: 100),
      ],
      placed: grown,
      reputations: [],
    )
    == ForItems(ItemsNotSaved)
    as "a currency held where the character has no row"
  let #(_, found, items) = held_everything(store:, account:, character_id:)
  assert found == [store.HeldCurrency(currency_type_id: 1, amount: 1000)]
    as "the credits are as they were and no currency row was made"
  assert quest_states(store:, character_id: id) == []
    as "no quest row was written"
  assert account_store_support.item_in_bag(items:, index: 1) == first
    as "the stack to grow is as it was"
  assert experience_and_level_loaded(store:, account:, character_id: id)
    == #(Some(1710), 3)
    as "the experience and level are as the create wrote them"
  let #(epoch, _, _) = held_everything(store:, account:, character_id:)
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits_held: 1000,
      credits_after: 1000,
      currencies: [
        store.CurrencyChange(currency_type_id: 2, held: 0, after: 300),
      ],
      placed: [],
      reputations: [],
    )
    as "the refusal took no save sequence: the turn-in with the held amount is saved under 1"
  let #(epoch, found, _) = held_everything(store:, account:, character_id:)
  assert found
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1000),
      store.HeldCurrency(currency_type_id: 2, amount: 300),
    ]
    as "the row of Renown holds 300"
  assert turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [
        store.CurrencyChange(currency_type_id: 2, held: 299, after: 400),
      ],
      placed: grown,
      reputations: [],
    )
    == ForItems(ItemsNotSaved)
    as "a currency held that differs from the saved row"
  let #(epoch, found, items) = held_everything(store:, account:, character_id:)
  assert found
    == [
      store.HeldCurrency(currency_type_id: 1, amount: 1000),
      store.HeldCurrency(currency_type_id: 2, amount: 300),
    ]
    as "the credits and the currency are as they were"
  assert account_store_support.item_in_bag(items:, index: 1) == first
    as "the stack to grow is as it was"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
    as "no second quest row was written"
  let assert ForItems(store.TurnedIn(credits: 1145, ..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [
        store.CurrencyChange(currency_type_id: 2, held: 300, after: 400),
      ],
      placed: grown,
      reputations: [],
    )
    as "the same turn-in with the amount held is saved under the same sequence"
  account_store_support.stop(store)
}

pub fn older_place_save_after_turn_in_changes_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let id = store.character_id_number(character_id)
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let assert ForItems(store.TurnedIn(..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 5,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1100,
      placed: [],
    )
    as "the turn-in is saved"
  assert save_log(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence: 3,
      quests: [],
    )
    == ForMove(NothingSaved)
    as "a place saved under an older sequence matches no row"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
    as "the quest stays Completed: the older log did not delete it"
  assert experience_and_level_loaded(store:, account:, character_id: id)
    == #(Some(300), 2)
    as "and the experience of the turn-in stands, not the older save's 0"
  account_store_support.stop(store)
}

// ---- random stats ----

/// Item2 48169, a bracer whose ItemStat names three random stat entries. The store keeps
/// what it is given and checks no word against the item.
const rolled_item2 = 48_169

/// A made stack of one `rolled_item2` at the inventory slot `bag_index` with the word.
fn rolled_stack(
  bag_index bag_index: Int,
  random_stats random_stats: Int,
) -> store.NewStack {
  store.NewStack(
    location: 1,
    bag_index:,
    stack_count: 1,
    words: store.ItemWords(
      random_stats:,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms: None,
      refund: None,
      durability_lost: 0,
      crafted: None,
      runes: None,
    ),
  )
}

/// A purchase of `rolled_item2` that costs nothing and makes these stacks.
fn buy_rolled(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  make make: List(store.NewStack),
) -> store.Answer {
  buy_item(
    store:,
    account:,
    character_id:,
    epoch:,
    item2_id: rolled_item2,
    currency_type_id: 1,
    held: 1000,
    cost: 0,
    grow: [],
    make:,
  )
}

pub fn an_items_random_stats_are_kept_across_a_save_and_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, novice) =
    account_store_support.login(store:, account:, character_id:)
  let word = 0x0100000000030201
  let assert ForItems(store.Bought(made: [made], ..)) =
    buy_rolled(store:, account:, character_id:, epoch:, make: [
      rolled_stack(bag_index: 5, random_stats: word),
    ])
    as "the purchase is saved"
  assert made.words.random_stats == word
    as "the answer carries the word it saved"
  let items = account_store_support.held_by(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items:, index: 5).words.random_stats
    == word
    as "the next load finds the item with its word"
  assert novice != []
    && list.all(novice, fn(item) { item.words.random_stats == 0 })
    as "an item stored without one, the Novice set's, loads with 0"
  account_store_support.stop(store)
}

pub fn a_random_stats_value_the_client_would_clear_or_refuse_is_rejected_by_its_check_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let number = store.character_id_number(character_id)
  let put = fn(bag_index, random_stats) {
    pog.query(
      "insert into character_item (character_id, item2_id, location, bag_index, stack_count, random_stats) values ($1, $2, 1, $3, 1, $4)",
    )
    |> pog.parameter(pog.int(number))
    |> pog.parameter(pog.int(rolled_item2))
    |> pog.parameter(pog.int(bag_index))
    |> pog.parameter(pog.int(random_stats))
    |> pog.execute(store.pool)
    |> result.map_error(fn(error) {
      let assert pog.ConstraintViolated(constraint:, ..) = error
        as "the table refused with a constraint"
      constraint
    })
  }
  assert result.is_ok(put(20, 0x0100000000030201))
    as "a version 1 word with choices is kept"
  list.index_map(
    [
      0x0100000000000000,
      0x0000000000030201,
      0x0200000000030201,
      0x0100010000030201,
    ],
    fn(random_stats, index) {
      assert put(21 + index, random_stats)
        == Error("character_item_random_stats_version")
        as "a word with no choice byte, in version 0 (the client clears it), in version 2, or with a byte in bits 40 to 55 is refused by the check"
    },
  )
  account_store_support.stop(store)
}

pub fn a_buy_makes_each_stack_with_its_own_word_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let first = 0x0100000000030201
  let second = 0x0100000000050401
  let assert ForItems(store.Bought(made:, ..)) =
    buy_rolled(store:, account:, character_id:, epoch:, make: [
      rolled_stack(bag_index: 5, random_stats: first),
      rolled_stack(bag_index: 6, random_stats: second),
    ])
    as "a buy of two units of a kind-2 item is saved"
  assert list.map(made, fn(item) { #(item.bag_index, item.words.random_stats) })
    == [#(5, first), #(6, second)]
    as "each stack is answered with the word it was given"
  let items = account_store_support.held_by(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items:, index: 5).words.random_stats
    == first
  assert account_store_support.item_in_bag(items:, index: 6).words.random_stats
    == second
    as "and saved with it, one row for each"
  account_store_support.stop(store)
}

pub fn a_sale_returns_the_sold_items_word_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let word = 0x0100000000050401
  let assert ForItems(store.Bought(made: [made], ..)) =
    buy_rolled(store:, account:, character_id:, epoch:, make: [
      rolled_stack(bag_index: 5, random_stats: word),
    ])
    as "the purchase is saved"
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1050,
      sold: [
        store.SoldStack(
          item_guid: made.item_guid,
          location: 1,
          held_count: 1,
          sold_count: 1,
        ),
      ],
    )
    == ForItems(
      store.Sold(amount: 1050, words: [
        store.SoldWord(
          item_guid: made.item_guid,
          words: store.ItemWords(
            random_stats: word,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ]),
    )
    as "the sale answers the word the sold stack was saved with, for the buyback entry"
  account_store_support.stop(store)
}

pub fn a_turn_ins_reward_is_made_and_saved_with_its_word_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let word = 0x0100000000050401
  let assert ForItems(store.TurnedIn(made: [made], ..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1000,
      placed: [
        store.Placed(item2_id: Item2Id(rolled_item2), grow: [], make: [
          rolled_stack(bag_index: 5, random_stats: word),
        ]),
      ],
    )
    as "a turn-in whose reward is made rolled is saved"
  assert made.words.random_stats == word
    as "the answer carries the word it saved"
  let items = account_store_support.held_by(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items:, index: 5).words.random_stats
    == word
    as "the next load finds the reward with its word"
  account_store_support.stop(store)
}

// ---- item charges ----

/// Inserts one item row of the stackable Item2 at an inventory slot straight into the
/// table with the charges given (`None` leaves the column null, as a row saved before it
/// existed), answering the guid or the name of the check that refused it.
fn put_charged(
  store store: Store,
  character_id character_id: store.CharacterId,
  bag_index bag_index: Int,
  charges charges: Option(Int),
) -> Result(Int, ItemRefused) {
  let number = store.character_id_number(character_id)
  pog.query(
    "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges) values ($1, $2, 1, $3, 1, $4) returning item_guid",
  )
  |> pog.parameter(pog.int(number))
  |> pog.parameter(pog.int(account_store_support.stackable_item2))
  |> pog.parameter(pog.int(bag_index))
  |> pog.parameter(pog.nullable(pog.int, charges))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(store.pool)
  |> result.map(fn(returned) {
    let assert [guid] = returned.rows as "one row was inserted"
    guid
  })
  |> result.map_error(fn(error) {
    let assert pog.ConstraintViolated(constraint:, ..) = error
      as "the table refused with a constraint"
    ItemRefused(constraint:)
  })
}

/// The charges the table holds for the item, read without a login (a load raises the epoch).
fn charges_of(store store: Store, guid guid: Int) -> Option(Int) {
  let assert Ok(pog.Returned(rows: [charges], ..)) =
    pog.query("select charges from character_item where item_guid = $1")
    |> pog.parameter(pog.int(guid))
    |> pog.returning(decode.at([0], decode.optional(decode.int)))
    |> pog.execute(store.pool)
    as "the item's row was read"
  charges
}

/// A login's epoch, the items it finds with their charges recorded and the items it finds
/// with none.
fn login_unset(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, List(store.HeldItem), List(store.UnsetItem)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, items:, unset:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, character_id, 0)),
    )
    as "the account's character loads"
  #(store.session_epoch_number(session_epoch), items, unset)
}

fn fill(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  fills fills: List(#(Int, Int)),
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: World(store.FillCharges(
      account_id: account,
      character_id:,
      session_epoch: character_support.epoch(epoch),
      fills: list.map(fills, fn(fill) {
        store.ItemFill(item_guid: fill.0, charges: fill.1)
      }),
    )),
  )
}

/// A fill sets the charges of the items that hold none, all or none, as the character's
/// login holds it: a null row is set, a replay changes nothing, a stale epoch, a row that
/// already holds charges and another character's row each refuse the whole fill and leave
/// every row as it was, and a fill never asked leaves the next load finding the rows unset.
pub fn fill_charges_sets_only_null_rows_as_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [])
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(character_id: others) =
    account_store_support.create_holding(
      store:,
      account: other,
      name: "Ef Gh",
      slots: 1,
      items: [],
    )
    as "a second character of another account"
  let assert Ok(first) =
    put_charged(store:, character_id:, bag_index: 8, charges: None)
  let assert Ok(second) =
    put_charged(store:, character_id:, bag_index: 9, charges: None)
  let assert Ok(theirs) =
    put_charged(store:, character_id: others, bag_index: 8, charges: None)
  let #(_, _, unset) = login_unset(store:, account:, character_id:)
  assert list.map(unset, fn(item) { item.item_guid }) == [first, second]
    as "a row with no charges recorded loads as unset"
  let #(epoch, items, unset) = login_unset(store:, account:, character_id:)
  assert list.map(unset, fn(item) { item.item_guid }) == [first, second]
    as "the fill never asked: the next load finds the rows unset again"
  let assert [set, ..] = items
    as "the character holds the Novice set, which holds charges"
  let refused = ForWorld(store.ChargesFilled(store.ItemsNotSaved))
  let refusals = [
    #("a stale epoch", epoch - 1, [#(first, 99), #(second, 0)]),
    #("a row that already holds charges", epoch, [
      #(first, 99),
      #(set.item_guid, 5),
    ]),
    #("another character's row", epoch, [#(first, 99), #(theirs, 5)]),
  ]
  list.each(refusals, fn(refusal) {
    let #(why, epoch, fills) = refusal
    assert fill(store:, account:, character_id:, epoch:, fills:) == refused
      as why
    assert charges_of(store:, guid: first) == None
      as { why <> ": the null row stays null" }
    assert charges_of(store:, guid: set.item_guid) == Some(set.words.charges)
    assert charges_of(store:, guid: theirs) == None
  })
  assert fill(store:, account:, character_id:, epoch:, fills: [
      #(first, 99),
      #(second, 0),
    ])
    == ForWorld(store.ChargesFilled(store.ItemsSaved))
    as "the null rows are set"
  assert #(charges_of(store:, guid: first), charges_of(store:, guid: second))
    == #(Some(99), Some(0))
  assert charges_of(store:, guid: theirs) == None
    as "another character's row is unchanged"
  assert fill(store:, account:, character_id:, epoch:, fills: [
      #(first, 99),
      #(second, 0),
    ])
    == refused
    as "a replay changes no row"
  let #(_, _, unset) = login_unset(store:, account:, character_id:)
  assert unset == [] as "the next login finds none unset"
  account_store_support.stop(store)
}

/// Every statement that makes an item row writes the charges it is given and the load
/// returns them: a create's starting item, a purchase, a turn-in's reward, a split (which
/// copies its source's) and a sale's answer; none of the rows is null, and a row inserted
/// with no charges column loads as unset.
pub fn charges_survive_every_statement_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: list.append(character_support.row_466_items(), [
        NewItem(
          item2_id: Item2Id(account_store_support.stackable_item2),
          location: 1,
          bag_index: 0,
          stack_count: 10,
          charges: 4,
        ),
      ]),
    )
    as "a character holding the Novice set and a stack that holds 4 charges"
  let #(epoch, items, unset) = login_unset(store:, account:, character_id:)
  assert unset == [] as "a create writes every starting item's charges"
  let stack = account_store_support.item_in_bag(items:, index: 0)
  assert stack.words.charges == 4 as "a create stores the charges it was given"
  let assert ForItems(store.Bought(made: [bought], ..)) =
    buy_item(
      store:,
      account:,
      character_id:,
      epoch:,
      item2_id: account_store_support.stackable_item2,
      currency_type_id: 1,
      held: 1000,
      cost: 0,
      grow: [],
      make: [
        store.NewStack(
          location: 1,
          bag_index: 5,
          stack_count: 1,
          words: store.ItemWords(
            random_stats: 0,
            charges: 5,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ],
    )
    as "a purchase is saved"
  assert bought.words.charges == 5 as "a purchase answers the charges it stored"
  let assert ForItems(store.TurnedIn(made: [rewarded], ..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1000,
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [],
          make: [
            store.NewStack(
              location: 1,
              bag_index: 6,
              stack_count: 1,
              words: store.ItemWords(
                random_stats: 0,
                charges: 7,
                item_flags: 0,
                expires_at_unix_ms: None,
                refund: None,
                durability_lost: 0,
                crafted: None,
                runes: None,
              ),
            ),
          ],
        ),
      ],
    )
    as "a turn-in whose reward holds 7 charges is saved"
  assert rewarded.words.charges == 7
    as "a turn-in answers the charges it stored"
  let assert ForItems(store.ItemMade(item_guid: split_guid)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: stack,
      count: 3,
      to: 7,
    )
    as "a split is saved"
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1010,
      sold: [
        store.SoldStack(
          item_guid: bought.item_guid,
          location: 1,
          held_count: 1,
          sold_count: 1,
        ),
      ],
    )
    == ForItems(
      store.Sold(amount: 1010, words: [
        store.SoldWord(
          item_guid: bought.item_guid,
          words: store.ItemWords(
            random_stats: 0,
            charges: 5,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ]),
    )
    as "a sale answers the charges the sold stack held, for the buyback entry"
  let #(_, loaded, unset) = login_unset(store:, account:, character_id:)
  assert unset == [] as "no row a statement made is null"
  let charges_at = fn(index) {
    account_store_support.item_in_bag(items: loaded, index:).words.charges
  }
  assert #(charges_at(0), charges_at(6), charges_at(7)) == #(4, 7, 4)
    as "the load returns the created stack's charges, the reward's, and the split's copy of its source's"
  assert account_store_support.item_in_bag(items: loaded, index: 7).item_guid
    == split_guid
  let assert Ok(_) =
    put_item(
      store:,
      character_id:,
      item2_id: account_store_support.stackable_item2,
      location: 1,
      bag_index: 9,
      stack_count: 1,
    )
  let #(_, _, unset) = login_unset(store:, account:, character_id:)
  assert list.map(unset, fn(item) { item.bag_index }) == [9]
    as "a row inserted with no charges column loads as unset"
  account_store_support.stop(store)
}

/// The column holds 0 or more, or nothing: 0 and a large count are stored, null is stored,
/// and -1 is refused by its check.
pub fn a_negative_charge_count_is_refused_by_its_check_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: [],
    )
    as "a character that holds nothing yet"
  let put = fn(bag_index, charges) {
    result.replace(
      put_charged(store:, character_id:, bag_index:, charges:),
      Nil,
    )
  }
  assert put(0, Some(0)) == Ok(Nil) as "0 charges are stored"
  assert put(1, Some(99_999)) == Ok(Nil) as "a large count is stored"
  assert put(2, None) == Ok(Nil) as "no charges recorded is stored"
  assert put(3, Some(-1))
    == Error(ItemRefused("character_item_charges_not_negative"))
    as "a negative count is refused by its check"
  account_store_support.stop(store)
}

// ---- spending charges ----

/// A stack of 5 of Item2 1039 with 1 charge each at bag 1 and an item of Item2 2509 with 3
/// charges at bag 2, held with the Novice set: the account, the character, and a second
/// character of another account that holds neither.
fn holding_charges(
  store store: Store,
) -> #(AccountId, store.CharacterId, store.CharacterId) {
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: list.append(character_support.row_466_items(), [
        NewItem(
          item2_id: Item2Id(account_store_support.stackable_item2),
          location: 1,
          bag_index: 1,
          stack_count: 5,
          charges: 1,
        ),
        NewItem(
          item2_id: Item2Id(2509),
          location: 1,
          bag_index: 2,
          stack_count: 1,
          charges: 3,
        ),
      ]),
    )
    as "a character holding a stack and a charged item"
  let other_account =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(character_id: other) =
    account_store_support.create_holding(
      store:,
      account: other_account,
      name: "Ef Gh",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character of another account"
  #(account, character_id, other)
}

fn spend(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  item item: store.HeldItem,
  stack_count stack_count: Int,
  charges charges: Int,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Items(
      SpendItem(
        open_sets: [],
        account_id: account,
        character_id:,
        session_epoch: character_support.epoch(epoch),
        item:,
        stack_count:,
        charges:,
        learn: [],
        unlock: [],
      ),
    ),
  )
}

pub fn a_spend_changes_the_row_only_as_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, other) = holding_charges(store:)
  let #(epoch, items) =
    account_store_support.login(store:, account:, character_id:)
  let stack = account_store_support.item_in_bag(items:, index: 1)
  let charged = account_store_support.item_in_bag(items:, index: 2)
  assert spend(
      store:,
      account:,
      character_id:,
      epoch:,
      item: stack,
      stack_count: 4,
      charges: 1,
    )
    == ForItems(ItemsSaved)
    as "a spend with the values held lowers the count"
  let #(epoch, after) =
    account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: after, index: 1)
    == HeldItem(..stack, stack_count: 4)
    as "the row holds the lowered count and keeps its guid and charges"
  assert spend(
      store:,
      account:,
      character_id:,
      epoch:,
      item: stack,
      stack_count: 4,
      charges: 1,
    )
    == ForItems(ItemsNotSaved)
    as "the same request again holds a count of 5 that the row no longer has: it changes nothing"
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  assert spend(
      store:,
      account:,
      character_id:,
      epoch:,
      item: HeldItem(
        ..charged,
        words: store.ItemWords(..charged.words, charges: 2),
      ),
      stack_count: 1,
      charges: 1,
    )
    == ForItems(ItemsNotSaved)
    as "an item held with other charges than the row's changes nothing"
  let #(stale, _) = account_store_support.login(store:, account:, character_id:)
  let #(_, _) = account_store_support.login(store:, account:, character_id:)
  assert spend(
      store:,
      account:,
      character_id:,
      epoch: stale,
      item: charged,
      stack_count: 1,
      charges: 2,
    )
    == ForItems(ItemsNotSaved)
    as "a request under the epoch of an older login changes nothing"
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  assert spend(
      store:,
      account:,
      character_id: other,
      epoch:,
      item: charged,
      stack_count: 1,
      charges: 2,
    )
    == ForItems(ItemsNotSaved)
    as "a row of another character is not changed by a request that names the other"
  let #(epoch, held) =
    account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: held, index: 2) == charged
    as "no refused spend changed the charged item"
  assert spend(
      store:,
      account:,
      character_id:,
      epoch:,
      item: charged,
      stack_count: 1,
      charges: 2,
    )
    == ForItems(ItemsSaved)
    as "the spend of the charged item as held lowers its charges"
  let #(epoch, held) =
    account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: held, index: 2)
    == HeldItem(..charged, words: store.ItemWords(..charged.words, charges: 2))
    as "the row holds the lowered charges"
  // The delete a last charge asks is fenced on the held charges too.
  assert destroy(
      store:,
      account:,
      character_id:,
      epoch:,
      item: HeldItem(
        ..charged,
        words: store.ItemWords(..charged.words, charges: 3),
      ),
    )
    == ForItems(ItemsNotSaved)
    as "a delete with the held place and count but other charges changes nothing"
  let #(epoch, held) =
    account_store_support.login(store:, account:, character_id:)
  assert account_store_support.item_in_bag(items: held, index: 2)
    == HeldItem(..charged, words: store.ItemWords(..charged.words, charges: 2))
    as "the charged item is still held"
  assert destroy(
      store:,
      account:,
      character_id:,
      epoch:,
      item: HeldItem(
        ..charged,
        words: store.ItemWords(..charged.words, charges: 2),
      ),
    )
    == ForItems(ItemsSaved)
    as "a delete with the values held removes it"
  account_store_support.stop(store)
}

// ---- item flags ----

/// The flags byte the table holds for the item, read without a login (a load raises the
/// epoch).
fn item_flags_of(store store: Store, guid guid: Int) -> Int {
  let assert Ok(pog.Returned(rows: [item_flags], ..)) =
    pog.query("select item_flags::int from character_item where item_guid = $1")
    |> pog.parameter(pog.int(guid))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the item's row was read"
  item_flags
}

/// Inserts one item row of the stackable Item2 at an inventory slot straight into the table
/// with the flags byte given (and no charges), answering the guid or the name of the check
/// that refused it.
fn put_flagged(
  store store: Store,
  character_id character_id: store.CharacterId,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
  item_flags item_flags: Int,
) -> Result(Int, ItemRefused) {
  let number = store.character_id_number(character_id)
  pog.query(
    "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges, item_flags) values ($1, $2, 1, $3, $4, 0, $5) returning item_guid",
  )
  |> pog.parameter(pog.int(number))
  |> pog.parameter(pog.int(account_store_support.stackable_item2))
  |> pog.parameter(pog.int(bag_index))
  |> pog.parameter(pog.int(stack_count))
  |> pog.parameter(pog.int(item_flags))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(store.pool)
  |> result.map(fn(returned) {
    let assert [guid] = returned.rows as "one row was inserted"
    guid
  })
  |> result.map_error(fn(error) {
    let assert pog.ConstraintViolated(constraint:, ..) = error
      as "the table refused with a constraint"
    ItemRefused(constraint:)
  })
}

/// A move sets the bits it carries in the item's flags byte, in the statement that moves
/// the item, and never clears one: a move with bit 0 sets it, a move with none keeps it, a
/// move with bit 3 on an item holding bit 0 leaves both, and the two items of a swap take the
/// bits of their own moves. The next login finds the byte on the item.
pub fn a_move_sets_the_flag_bits_it_carries_and_never_clears_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let number = store.character_id_number(character_id)
  let assert [chest, legs, _, _, hands, ..] =
    account_store_support.held_by(store:, account:, character_id:)
    as "the Novice set is seven items"
  let epoch = epoch_of_load(store:, account:, character_id: number)
  let chest_move = fn(from: #(Int, Int), to: #(Int, Int), flags_set: Int) {
    ItemMove(
      item_guid: chest.item_guid,
      from: ItemPlace(location: from.0, bag_index: from.1),
      to: ItemPlace(location: to.0, bag_index: to.1),
      flags_set:,
      durability_lost: 0,
    )
  }
  let chest_flags = fn() { item_flags_of(store:, guid: chest.item_guid) }
  assert chest_flags() == 0 as "an item is made unbound"
  assert moved(store:, account:, character_id:, epoch:, moves: [
      chest_move(#(0, 0), #(1, 2), 1),
    ])
    == ForItems(ItemsSaved)
  assert chest_flags() == 1 as "a move that sets bit 0 sets it"
  assert moved(store:, account:, character_id:, epoch:, moves: [
      chest_move(#(1, 2), #(0, 0), 0),
    ])
    == ForItems(ItemsSaved)
  assert chest_flags() == 1 as "a move that sets none keeps the bit"
  assert moved(store:, account:, character_id:, epoch:, moves: [
      chest_move(#(0, 0), #(1, 2), 8),
    ])
    == ForItems(ItemsSaved)
  assert chest_flags() == 9 as "a move that sets bit 3 adds it to bit 0"
  assert moved(store:, account:, character_id:, epoch:, moves: [
      ItemMove(
        item_guid: legs.item_guid,
        from: ItemPlace(location: 0, bag_index: 1),
        to: ItemPlace(location: 0, bag_index: 5),
        flags_set: 1,
        durability_lost: 0,
      ),
      ItemMove(
        item_guid: hands.item_guid,
        from: ItemPlace(location: 0, bag_index: 5),
        to: ItemPlace(location: 0, bag_index: 1),
        flags_set: 0,
        durability_lost: 0,
      ),
    ])
    == ForItems(ItemsSaved)
  assert #(
      item_flags_of(store:, guid: legs.item_guid),
      item_flags_of(store:, guid: hands.item_guid),
    )
    == #(1, 0)
    as "a swap's two items take the bits of their own moves"
  let #(_, items) = account_store_support.login(store:, account:, character_id:)
  let loaded =
    list.filter_map(items, fn(item) {
      case
        list.contains(
          [chest.item_guid, legs.item_guid, hands.item_guid],
          item.item_guid,
        )
      {
        True -> Ok(#(item.item_guid, item.words.item_flags))
        False -> Error(Nil)
      }
    })
  assert list.sort(loaded, fn(a, b) { int.compare(a.0, b.0) })
    == list.sort(
      [#(chest.item_guid, 9), #(legs.item_guid, 1), #(hands.item_guid, 0)],
      fn(a, b) { int.compare(a.0, b.0) },
    )
    as "the next login's load returns the byte of each item"
  account_store_support.stop(store)
}

/// A move that does not happen binds nothing: a stale epoch, a swap with one item not at the
/// place the request holds and another account's request each change no row, so neither
/// item moves and neither holds a bit.
pub fn a_move_that_does_not_match_binds_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let number = store.character_id_number(character_id)
  let before = account_store_support.held_by(store:, account:, character_id:)
  let assert [chest, _, _, _, hands, ..] = before
    as "the Novice set is seven items"
  let stale = epoch_of_load(store:, account:, character_id: number)
  let current = epoch_of_load(store:, account:, character_id: number)
  let chest_binding =
    ItemMove(
      item_guid: chest.item_guid,
      from: ItemPlace(location: 0, bag_index: 0),
      to: ItemPlace(location: 1, bag_index: 2),
      flags_set: 1,
      durability_lost: 0,
    )
  assert moved(store:, account:, character_id:, epoch: stale, moves: [
      chest_binding,
    ])
    == ForItems(ItemsNotSaved)
    as "a later login holds the character, so the earlier login's bind is dropped"
  assert moved(store:, account:, character_id:, epoch: current, moves: [
      chest_binding,
      ItemMove(
        item_guid: hands.item_guid,
        from: ItemPlace(location: 1, bag_index: 9),
        to: ItemPlace(location: 0, bag_index: 0),
        flags_set: 1,
        durability_lost: 0,
      ),
    ])
    == ForItems(ItemsNotSaved)
    as "a swap with one item not at its old place moves and binds neither item"
  assert moved(store:, account: other, character_id:, epoch: current, moves: [
      chest_binding,
    ])
    == ForItems(ItemsNotSaved)
    as "another account binds nothing of this character's"
  assert #(
      item_flags_of(store:, guid: chest.item_guid),
      item_flags_of(store:, guid: hands.item_guid),
    )
    == #(0, 0)
    as "no item holds a bit"
  assert account_store_support.held_by(store:, account:, character_id:)
    == before
    as "every move that did not happen left every item where it was"
  account_store_support.stop(store)
}

/// A move that carries a bit the column refuses (bit 1) is answered with the failed
/// constraint, `SaveRefused("character_item_item_flags_are_set_bits")`, and moves nothing: the
/// item stays at the place and holds no bit.
pub fn a_move_with_a_refused_flag_bit_is_save_refused_and_moves_nothing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let number = store.character_id_number(character_id)
  let before = account_store_support.held_by(store:, account:, character_id:)
  let assert [chest, ..] = before as "the Novice set is seven items"
  let epoch = epoch_of_load(store:, account:, character_id: number)
  assert moved(store:, account:, character_id:, epoch:, moves: [
      ItemMove(
        item_guid: chest.item_guid,
        from: ItemPlace(location: 0, bag_index: 0),
        to: ItemPlace(location: 1, bag_index: 2),
        flags_set: 2,
        durability_lost: 0,
      ),
    ])
    == ForItems(SaveRefused(
      constraint: "character_item_item_flags_are_set_bits",
    ))
    as "the check's name is the answer"
  assert account_store_support.held_by(store:, account:, character_id:)
    == before
    as "the refused move left the item where it was, unbound"
  account_store_support.stop(store)
}

/// The column holds the bits the server sets, 0 and 3, and nothing else: 0, 1, 8 and 9 are
/// stored, and every other bit the client reads (2, 4, 16, 64, 128), a bit past a byte and a
/// negative value are refused by the check `character_item_item_flags_are_set_bits`.
pub fn the_flags_column_refuses_bits_the_server_does_not_set_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: [],
    )
    as "a character that holds nothing yet"
  let put = fn(bag_index, item_flags) {
    result.replace(
      put_flagged(
        store:,
        character_id:,
        bag_index:,
        stack_count: 1,
        item_flags:,
      ),
      Nil,
    )
  }
  list.each([0, 1, 8, 9], fn(item_flags) {
    assert put(item_flags, item_flags) == Ok(Nil)
      as { "the byte " <> int.to_string(item_flags) <> " is stored" }
  })
  list.each([2, 4, 16, 64, 128, 256, -1], fn(item_flags) {
    assert put(10, item_flags)
      == Error(ItemRefused("character_item_item_flags_are_set_bits"))
      as { "the byte " <> int.to_string(item_flags) <> " is refused" }
  })
  account_store_support.stop(store)
}

/// A split keeps the flags byte of its source, a sale answers the byte of each stack it
/// sold (for the buyback entry), and a purchase and a turn-in store the byte they are given:
/// 1 for a bought-back stack and 0 for a purchase or a reward.
pub fn split_sale_and_purchase_rows_hold_their_flags_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  let assert Ok(_) =
    put_flagged(
      store:,
      character_id:,
      bag_index: 0,
      stack_count: 10,
      item_flags: 1,
    )
    as "a stack holding the soulbound bit"
  let assert Ok(unbound) =
    put_flagged(
      store:,
      character_id:,
      bag_index: 1,
      stack_count: 5,
      item_flags: 0,
    )
    as "a stack holding none"
  let #(epoch, items, unset) = login_unset(store:, account:, character_id:)
  assert unset == [] as "both rows hold their charges"
  let stack = account_store_support.item_in_bag(items:, index: 0)
  assert stack.words.item_flags == 1 as "the load returns the byte"
  let new_stack = fn(bag_index, item_flags) {
    store.NewStack(
      location: 1,
      bag_index:,
      stack_count: 1,
      words: store.ItemWords(
        random_stats: 0,
        charges: 0,
        item_flags:,
        expires_at_unix_ms: None,
        refund: None,
        durability_lost: 0,
        crafted: None,
        runes: None,
      ),
    )
  }
  let assert ForItems(store.Bought(made: [bought_back, bought], ..)) =
    buy_item(
      store:,
      account:,
      character_id:,
      epoch:,
      item2_id: account_store_support.stackable_item2,
      currency_type_id: 1,
      held: 1000,
      cost: 0,
      grow: [],
      make: [new_stack(5, 1), new_stack(6, 0)],
    )
    as "a purchase is saved"
  assert #(bought_back.words.item_flags, bought.words.item_flags) == #(1, 0)
    as "a purchase stores and answers the byte each new stack is given"
  let assert ForItems(store.TurnedIn(made: [rewarded_back, rewarded], ..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1000,
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [],
          make: [
            new_stack(7, 1),
            new_stack(8, 0),
          ],
        ),
      ],
    )
    as "a turn-in is saved"
  assert #(rewarded_back.words.item_flags, rewarded.words.item_flags) == #(1, 0)
    as "a turn-in stores and answers the byte each new stack is given"
  assert #(
      item_flags_of(store:, guid: bought_back.item_guid),
      item_flags_of(store:, guid: bought.item_guid),
      item_flags_of(store:, guid: rewarded_back.item_guid),
      item_flags_of(store:, guid: rewarded.item_guid),
    )
    == #(1, 0, 1, 0)
    as "the rows hold the bytes"
  let assert ForItems(store.ItemMade(item_guid: split_guid)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: stack,
      count: 3,
      to: 9,
    )
    as "a split is saved"
  assert item_flags_of(store:, guid: split_guid) == 1
    as "the new stack holds the byte of its source"
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1010,
      sold: [
        store.SoldStack(
          item_guid: unbound,
          location: 1,
          held_count: 5,
          sold_count: 2,
        ),
        store.SoldStack(
          item_guid: split_guid,
          location: 1,
          held_count: 3,
          sold_count: 3,
        ),
      ],
    )
    == ForItems(
      store.Sold(amount: 1010, words: [
        store.SoldWord(
          item_guid: unbound,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
        store.SoldWord(
          item_guid: split_guid,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 1,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ]),
    )
    as "a sale answers the byte of the stack sold in part and of the stack sold whole, for the buyback entries"
  account_store_support.stop(store)
}

// ---- the moment a timed item runs out ----

/// The moment (Unix milliseconds) the table holds for the item, read without a login (a load
/// raises the epoch); none for an item that does not run out.
fn expires_at_of(store store: Store, guid guid: Int) -> Option(Int) {
  let assert Ok(pog.Returned(rows: [expires_at_unix_ms], ..)) =
    pog.query(
      "select expires_at_unix_ms from character_item where item_guid = $1",
    )
    |> pog.parameter(pog.int(guid))
    |> pog.returning(decode.at([0], decode.optional(decode.int)))
    |> pog.execute(store.pool)
    as "the item's row was read"
  expires_at_unix_ms
}

/// How many item rows the character holds, read without a login.
fn rows_of(
  store store: Store,
  character_id character_id: store.CharacterId,
) -> Int {
  let number = store.character_id_number(character_id)
  let assert Ok(pog.Returned(rows: [count], ..)) =
    pog.query(
      "select count(*)::int from character_item where character_id = $1",
    )
    |> pog.parameter(pog.int(number))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the rows were counted"
  count
}

/// Inserts one item row of the stackable Item2 at an inventory slot straight into the table
/// with the moment it runs out (`None` for NULL), answering the guid or the name of the check
/// that refused it.
fn put_timed(
  store store: Store,
  character_id character_id: store.CharacterId,
  bag_index bag_index: Int,
  stack_count stack_count: Int,
  expires_at_unix_ms expires_at_unix_ms: Option(Int),
) -> Result(Int, ItemRefused) {
  let number = store.character_id_number(character_id)
  pog.query(
    "insert into character_item (character_id, item2_id, location, bag_index, stack_count, charges, expires_at_unix_ms) values ($1, $2, 1, $3, $4, 0, $5) returning item_guid",
  )
  |> pog.parameter(pog.int(number))
  |> pog.parameter(pog.int(account_store_support.stackable_item2))
  |> pog.parameter(pog.int(bag_index))
  |> pog.parameter(pog.int(stack_count))
  |> pog.parameter(pog.nullable(pog.int, expires_at_unix_ms))
  |> pog.returning(decode.at([0], decode.int))
  |> pog.execute(store.pool)
  |> result.map(fn(returned) {
    let assert [guid] = returned.rows as "one row was inserted"
    guid
  })
  |> result.map_error(fn(error) {
    let assert pog.ConstraintViolated(constraint:, ..) = error
      as "the table refused with a constraint"
    ItemRefused(constraint:)
  })
}

/// A new stack at an inventory slot that runs out at the moment.
fn timed_stack(
  bag_index bag_index: Int,
  expires_at_unix_ms expires_at_unix_ms: Option(Int),
) -> store.NewStack {
  store.NewStack(
    location: 1,
    bag_index:,
    stack_count: 1,
    words: store.ItemWords(
      random_stats: 0,
      charges: 0,
      item_flags: 0,
      expires_at_unix_ms:,
      refund: None,
      durability_lost: 0,
      crafted: None,
      runes: None,
    ),
  )
}

/// A character holding the Novice set on a store of its own, and its account.
fn holding_the_novice_set(
  store store: Store,
) -> #(AccountId, store.CharacterId) {
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: character_support.row_466_items(),
    )
    as "a character holding the Novice set"
  #(account, character_id)
}

/// The moment a timed item runs out is written by the statement that makes or changes the
/// row, under the login's epoch and the row held, and no other: a purchase, a turn-in and a
/// buy back store and answer the moment each new stack is given, a split copies its source's,
/// a merge leaves the target the earlier moment of the two, a sale answers the moment of each
/// stack it sold, and a statement of a stale epoch writes none.
pub fn an_item_moment_is_saved_only_for_the_row_and_epoch_held_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id) = holding_the_novice_set(store:)
  let assert Ok(later) =
    put_timed(
      store:,
      character_id:,
      bag_index: 0,
      stack_count: 10,
      expires_at_unix_ms: Some(5_000_000_000_000),
    )
    as "a stack that runs out at 5,000,000,000,000"
  let assert Ok(earlier) =
    put_timed(
      store:,
      character_id:,
      bag_index: 1,
      stack_count: 4,
      expires_at_unix_ms: Some(2_000_000_000_000),
    )
    as "a stack that runs out earlier"
  let assert Ok(lasting) =
    put_timed(
      store:,
      character_id:,
      bag_index: 2,
      stack_count: 3,
      expires_at_unix_ms: None,
    )
    as "a stack that never runs out"
  let #(epoch, items, unset) = login_unset(store:, account:, character_id:)
  assert unset == [] as "the rows hold their charges"
  assert list.map([0, 1, 2], fn(index) {
      account_store_support.item_in_bag(items:, index:).words.expires_at_unix_ms
    })
    == [Some(5_000_000_000_000), Some(2_000_000_000_000), None]
    as "the load returns the moment each row holds"
  // A stale epoch writes nothing: a later login raised the epoch, so no row is made and no
  // moment is written.
  let rows = rows_of(store:, character_id:)
  let #(current, _, _) = login_unset(store:, account:, character_id:)
  assert buy_item(
      store:,
      account:,
      character_id:,
      epoch:,
      item2_id: account_store_support.stackable_item2,
      currency_type_id: 1,
      held: 1000,
      cost: 0,
      grow: [],
      make: [
        timed_stack(bag_index: 5, expires_at_unix_ms: Some(7_777_000_000_000)),
      ],
    )
    == ForItems(ItemsNotSaved)
    as "a purchase under the epoch of an earlier login is refused"
  assert rows_of(store:, character_id:) == rows
    as "a refused purchase made no row, so it wrote no moment"
  let epoch = current
  // A purchase and a buy back store and answer the moment each new stack is given.
  let assert ForItems(store.Bought(made: [bought, bought_back], ..)) =
    buy_item(
      store:,
      account:,
      character_id:,
      epoch:,
      item2_id: account_store_support.stackable_item2,
      currency_type_id: 1,
      held: 1000,
      cost: 0,
      grow: [],
      make: [
        timed_stack(bag_index: 5, expires_at_unix_ms: Some(9_000_000_000_000)),
        timed_stack(bag_index: 6, expires_at_unix_ms: Some(1_000_000_000_000)),
      ],
    )
    as "a purchase is saved"
  assert #(
      bought.words.expires_at_unix_ms,
      bought_back.words.expires_at_unix_ms,
    )
    == #(Some(9_000_000_000_000), Some(1_000_000_000_000))
    as "the answer names the moment each new stack was made with"
  assert #(
      expires_at_of(store:, guid: bought.item_guid),
      expires_at_of(store:, guid: bought_back.item_guid),
    )
    == #(Some(9_000_000_000_000), Some(1_000_000_000_000))
    as "the rows hold them"
  // A turn-in's reward stack stores the moment it is given.
  let assert ForItems(store.TurnedIn(made: [rewarded], ..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1000,
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [],
          make: [
            timed_stack(
              bag_index: 7,
              expires_at_unix_ms: Some(3_000_000_000_000),
            ),
          ],
        ),
      ],
    )
    as "a turn-in is saved"
  assert rewarded.words.expires_at_unix_ms == Some(3_000_000_000_000)
    && expires_at_of(store:, guid: rewarded.item_guid)
    == Some(3_000_000_000_000)
    as "a reward stack is made with its moment"
  // A split copies the source's moment, whatever it is.
  let #(epoch, items, _) = login_unset(store:, account:, character_id:)
  let assert ForItems(store.ItemMade(item_guid: split_timed)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: account_store_support.item_in_bag(items:, index: 0),
      count: 3,
      to: 8,
    )
    as "a split of the timed stack is saved"
  let assert ForItems(store.ItemMade(item_guid: split_lasting)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: account_store_support.item_in_bag(items:, index: 2),
      count: 1,
      to: 9,
    )
    as "a split of the stack that never runs out is saved"
  assert #(
      expires_at_of(store:, guid: split_timed),
      expires_at_of(store:, guid: split_lasting),
      expires_at_of(store:, guid: later),
    )
    == #(Some(5_000_000_000_000), None, Some(5_000_000_000_000))
    as "the new stack holds its source's moment, or none, and the source keeps its own"
  // A merge leaves the target the earlier moment of the two, and the source's row goes
  // when none is left. The cases: the source is the earlier, the target is, one has none.
  let merged = fn(source: Int, target: Int, count: Int) {
    let #(epoch, items, _) = login_unset(store:, account:, character_id:)
    let find = fn(guid) {
      let assert Ok(item) =
        list.find(items, fn(item) { item.item_guid == guid })
        as "the item is held"
      item
    }
    merge(
      store:,
      account:,
      character_id:,
      epoch:,
      source: find(source),
      target: find(target),
      count:,
    )
  }
  assert merged(earlier, later, 4) == ForItems(ItemsSaved)
    as "the earlier stack is merged onto the later"
  assert expires_at_of(store:, guid: later) == Some(2_000_000_000_000)
    as "the target holds the earlier moment of the two"
  assert merged(split_timed, later, 3) == ForItems(ItemsSaved)
    as "the stack split off, which runs out at the later moment, is merged back"
  assert expires_at_of(store:, guid: later) == Some(2_000_000_000_000)
    as "the target keeps its earlier moment when the source's is later"
  assert merged(lasting, later, 2) == ForItems(ItemsSaved)
    as "a stack that never runs out is merged on"
  assert expires_at_of(store:, guid: later) == Some(2_000_000_000_000)
    as "a source with no moment leaves the target its own"
  // A sale answers the moment of each stack it sold, none for a stack that never runs out.
  let #(epoch, _, _) = login_unset(store:, account:, character_id:)
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1010,
      sold: [
        store.SoldStack(
          item_guid: bought.item_guid,
          location: 1,
          held_count: 1,
          sold_count: 1,
        ),
        store.SoldStack(
          item_guid: split_lasting,
          location: 1,
          held_count: 1,
          sold_count: 1,
        ),
      ],
    )
    == ForItems(
      store.Sold(amount: 1010, words: [
        store.SoldWord(
          item_guid: bought.item_guid,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: Some(9_000_000_000_000),
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
        store.SoldWord(
          item_guid: split_lasting,
          words: store.ItemWords(
            random_stats: 0,
            charges: 0,
            item_flags: 0,
            expires_at_unix_ms: None,
            refund: None,
            durability_lost: 0,
            crafted: None,
            runes: None,
          ),
        ),
      ]),
    )
    as "the sale answers the moment each stack sold held, for the buyback entry"
  account_store_support.stop(store)
}

/// A statement that makes a row for an item that does not run out stores no moment: the
/// character's starting items (the Novice set never runs out), a purchase and a reward given
/// none, and a split of a stack that holds none, and a load returns none for each.
pub fn an_item_that_never_runs_out_is_stored_with_no_moment_by_each_statement_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id) = holding_the_novice_set(store:)
  let assert Ok(_) =
    put_timed(
      store:,
      character_id:,
      bag_index: 0,
      stack_count: 10,
      expires_at_unix_ms: None,
    )
    as "a stack that never runs out"
  let #(epoch, items, _) = login_unset(store:, account:, character_id:)
  assert list.all(items, fn(item) { item.words.expires_at_unix_ms == None })
    as "the starting items and the stack hold no moment, and the load returns none"
  let assert ForItems(store.Bought(made: [bought], ..)) =
    buy_item(
      store:,
      account:,
      character_id:,
      epoch:,
      item2_id: account_store_support.stackable_item2,
      currency_type_id: 1,
      held: 1000,
      cost: 0,
      grow: [],
      make: [timed_stack(bag_index: 5, expires_at_unix_ms: None)],
    )
    as "a purchase is saved"
  let assert ForItems(store.TurnedIn(made: [rewarded], ..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1000,
      placed: [
        store.Placed(
          item2_id: Item2Id(account_store_support.stackable_item2),
          grow: [],
          make: [
            timed_stack(bag_index: 6, expires_at_unix_ms: None),
          ],
        ),
      ],
    )
    as "a turn-in is saved"
  let assert ForItems(store.ItemMade(item_guid: split_guid)) =
    split(
      store:,
      account:,
      character_id:,
      epoch:,
      source: account_store_support.item_in_bag(items:, index: 0),
      count: 3,
      to: 8,
    )
    as "a split is saved"
  assert [bought.words.expires_at_unix_ms, rewarded.words.expires_at_unix_ms]
    == [None, None]
    as "the answers name no moment"
  assert list.map([bought.item_guid, rewarded.item_guid, split_guid], fn(guid) {
      expires_at_of(store:, guid:)
    })
    == [None, None, None]
    as "the rows hold none"
  account_store_support.stop(store)
}

/// The moment is 0 or more or none: the table's check refuses a negative one by its name.
pub fn an_item_moment_below_0_is_refused_by_its_check_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 1,
      items: [],
    )
    as "a character that holds nothing yet"
  let put = fn(bag_index, expires_at_unix_ms) {
    result.replace(
      put_timed(
        store:,
        character_id:,
        bag_index:,
        stack_count: 1,
        expires_at_unix_ms:,
      ),
      Nil,
    )
  }
  assert put(0, None) == Ok(Nil) as "no moment is stored"
  assert put(1, Some(0)) == Ok(Nil) as "0 is stored"
  assert put(2, Some(1_728_000_000_000)) == Ok(Nil)
    as "a moment of the size a real clock gives is stored"
  assert put(3, Some(-1))
    == Error(ItemRefused("character_item_expires_at_not_negative"))
    as "a negative moment is refused by the check of that name"
  account_store_support.stop(store)
}

/// An item that ran out while its owner was logged out is gone at the next load: the load
/// deletes the character's items whose moment is the time it is given or earlier before it
/// reads them, so the answer never holds one, the table no longer does, and an item with a later
/// moment or none stays.
pub fn an_item_that_expires_while_its_owner_is_logged_out_is_gone_at_the_next_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id) = holding_the_novice_set(store:)
  let put = fn(bag_index, moment) {
    let assert Ok(guid) =
      put_timed(
        store:,
        character_id:,
        bag_index:,
        stack_count: 1,
        expires_at_unix_ms: moment,
      )
      as "the row is stored"
    guid
  }
  let ran_out = put(0, Some(1000))
  let runs_out_now = put(1, Some(2000))
  let runs_out_later = put(2, Some(3000))
  let lasting = put(3, None)
  let load = fn(now_unix_ms) {
    let assert ForWorld(CharacterLoaded(items:, ..)) =
      account_store_support.ask(
        store:,
        request: World(LoadCharacter(account, character_id, now_unix_ms)),
      )
      as "the account's character loads"
    list.map(items, fn(item) { item.item_guid })
  }
  let held = fn(guids) {
    list.filter(guids, fn(guid) {
      list.contains([ran_out, runs_out_now, runs_out_later, lasting], guid)
    })
  }
  assert held(load(1999)) == [runs_out_now, runs_out_later, lasting]
    as "a load before the second moment deletes the first item only"
  assert held(load(2000)) == [runs_out_later, lasting]
    as "a load at the second moment deletes it too: a moment that has come is gone"
  assert rows_with_guid(store:, guid: ran_out) == 0
    && rows_with_guid(store:, guid: runs_out_now) == 0
    as "the table holds neither row any more"
  assert held(load(0)) == [runs_out_later, lasting]
    as "an earlier time brings nothing back, and an item with a later moment or none stays"
  account_store_support.stop(store)
}

/// How many rows the table holds with this guid, read without a login.
fn rows_with_guid(store store: Store, guid guid: Int) -> Int {
  let assert Ok(pog.Returned(rows: [count], ..)) =
    pog.query("select count(*)::int from character_item where item_guid = $1")
    |> pog.parameter(pog.int(guid))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the rows were counted"
  count
}

// ---- the action slots saved with the place ----

/// A place save of a login naming these action slots, with no quest and no health to keep.
fn save_slots(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  place place: start_place.Place,
  action_sets action_sets: store.ActionSets,
) -> store.Answer {
  save_sets_and_quests(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    place:,
    quests: [],
    action_sets:,
  )
}

/// A place save of a login naming these quests and action sets, with no health to keep.
fn save_sets_and_quests(
  store store: Store,
  account account: AccountId,
  character_id character_id: Int,
  epoch epoch: Int,
  sequence sequence: Int,
  place place: start_place.Place,
  quests quests: List(QuestRow),
  action_sets action_sets: store.ActionSets,
) -> store.Answer {
  account_store_support.ask(
    store:,
    request: Move(
      SavePlace(
        account_id: account,
        character_id: store.character_id(character_id),
        session_epoch: character_support.epoch(epoch),
        save_sequence: sequence,
        saved_at_unix_ms: 0,
        place:,
        health: None,
        experience: 0,
        rest_experience: 0,
        path_experience: character_support.no_path_experience,
        level: 1,
        quests:,
        action_sets:,
        daily_login: store.no_daily_login,
        return_place: None,
        copy: None,
        wear: [],
      ),
    ),
  )
}

/// The rows of a table that hangs off `character`, read straight from the database in the
/// order given, each with the row version it has (`xmin`, which a write of the row changes,
/// and `xmax`, which a row lock sets too). `row` reads the columns `columns` names, from index 1 on: the version is column 0.
fn versioned(
  store store: Store,
  character_id character_id: Int,
  table table: String,
  columns columns: String,
  order order: String,
  row row: decode.Decoder(row),
) -> List(#(row, String)) {
  let assert Ok(returned) =
    pog.query(
      "select xmin::text || '/' || xmax::text, "
      <> columns
      <> " from "
      <> table
      <> " where character_id = $1 order by "
      <> order,
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.returning({
      use version <- decode.field(0, decode.string)
      use row <- decode.then(row)
      decode.success(#(row, version))
    })
    |> pog.execute(store.pool)
    as "the rows were read"
  returned.rows
}

/// The tier rows the table holds for the character, in set then Spell4Base order, with their
/// versions.
fn stored_tiers(
  store store: Store,
  character_id character_id: Int,
) -> List(#(store.AbilityTierRow, String)) {
  versioned(
    store:,
    character_id:,
    table: "character_ability_tier",
    columns: "action_set::int, spell4_base_id, tier::int",
    order: "action_set, spell4_base_id",
    row: {
      use action_set <- decode.field(1, decode.int)
      use spell4_base_id <- decode.field(2, decode.int)
      use tier <- decode.field(3, decode.int)
      decode.success(store.AbilityTierRow(action_set:, spell4_base_id:, tier:))
    },
  )
}

/// The AMP rows the table holds for the character, in set then id order, with their versions.
fn stored_amps(
  store store: Store,
  character_id character_id: Int,
) -> List(#(store.AmpRow, String)) {
  versioned(
    store:,
    character_id:,
    table: "character_action_amp",
    columns: "action_set::int, eldan_augmentation_id",
    order: "action_set, eldan_augmentation_id",
    row: {
      use action_set <- decode.field(1, decode.int)
      use eldan_augmentation_id <- decode.field(2, decode.int)
      decode.success(store.AmpRow(action_set:, eldan_augmentation_id:))
    },
  )
}

/// The AMP rows without their versions.
fn stored_amp_rows(
  store store: Store,
  character_id character_id: Int,
) -> List(store.AmpRow) {
  list.map(stored_amps(store:, character_id:), fn(held) { held.0 })
}

/// The tier rows without their versions.
fn stored_tier_rows(
  store store: Store,
  character_id character_id: Int,
) -> List(store.AbilityTierRow) {
  list.map(stored_tiers(store:, character_id:), fn(held) { held.0 })
}

/// The slots of a saved set as the store holds them: the rows of `ids` in set `set`.
fn slots_of(set set: Int, ids ids: List(Int)) -> store.ActionSets {
  limited_action_set_support.with_rows(
    slots: limited_action_set_support.rows_of(set:, ids:),
    tiers: [],
    amps: [],
  )
}

/// What a load answers with, which raises the epoch: the epoch it gave, the action sets and
/// the place the character holds.
fn action_sets_of_load(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, store.ActionSets, Option(start_place.Place)) {
  let assert ForWorld(CharacterLoaded(
    session_epoch:,
    action_sets:,
    character:,
    ..,
  )) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, character_id, 0)),
    )
    as "the account has the character"
  #(store.session_epoch_number(session_epoch), action_sets, character.place)
}

/// The slot rows the table holds for the character, in set then slot order, with their
/// versions.
fn stored_slots(
  store store: Store,
  character_id character_id: Int,
) -> List(#(ActionSlotRow, String)) {
  versioned(
    store:,
    character_id:,
    table: "character_action_slot",
    columns: "action_set::int, slot::int, spell4_base_id",
    order: "action_set, slot",
    row: {
      use action_set <- decode.field(1, decode.int)
      use slot <- decode.field(2, decode.int)
      use spell4_base_id <- decode.field(3, decode.optional(decode.int))
      decode.success(ActionSlotRow(action_set:, slot:, spell4_base_id:))
    },
  )
}

/// The quest rows the table holds for the character, in quest id order, with their versions:
/// the quest, its state, whether it has a completed time, the time left of the quest and how
/// many objects it has counted (a row not active holds NULL and counts none).
fn stored_quests(
  store store: Store,
  character_id character_id: Int,
) -> List(#(#(Int, Int, Bool, Option(Int), Int), String)) {
  versioned(
    store:,
    character_id:,
    table: "character_quest",
    columns: "quest_id, state::int, completed_at is not null, quest_ms_left, coalesce(cardinality(used_spawn), 0)",
    order: "quest_id",
    row: {
      use quest_id <- decode.field(1, decode.int)
      use state <- decode.field(2, decode.int)
      use completed <- decode.field(3, decode.bool)
      use ms_left <- decode.field(4, decode.optional(decode.int))
      use used <- decode.field(5, decode.int)
      decode.success(#(quest_id, state, completed, ms_left, used))
    },
  )
}

/// The rows of `after` whose version is not the one `before` holds for them, rows with no
/// version before included.
fn rewritten(
  before before: List(#(row, String)),
  after after: List(#(row, String)),
) -> List(row) {
  list.filter(after, fn(held) { !list.contains(before, held) })
  |> list.map(fn(held) { held.0 })
}

pub fn an_unchanged_place_save_locks_no_quest_slot_or_tier_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let log = [completed_quest(1001), botched_quest(1002), accepted_quest(1003)]
  let tiers = [#(0, 20_684, 3), #(0, 27_638, 2)]
  let saved = fn(sequence) {
    save_sets_and_quests(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place: place_facing(
        x: 1.0,
        y: 2.0,
        z: 3.0,
        yaw: 0.0,
        pitch: 0.0,
        roll: 0.0,
      ),
      quests: log,
      action_sets: store.ActionSets(
        ..slots_of(set: 0, ids: limited_action_set_support.ids_a),
        tiers: list.map(tiers, limited_action_set_support.tier_row),
      ),
    )
  }
  assert saved(1) == ForMove(PlaceSaved)
  let quests = stored_quests(store:, character_id: id)
  let slots = stored_slots(store:, character_id: id)
  let held_tiers = stored_tiers(store:, character_id: id)
  assert list.length(quests) == 3
  assert list.length(slots) == 12
  assert list.length(held_tiers) == 2
  assert saved(2) == ForMove(PlaceSaved)
  assert stored_sequence(store:, character_id: id) == 2
    as "the second save was stored: the fence took it"
  assert stored_quests(store:, character_id: id) == quests
    as "every quest row keeps its xmin and its xmax: no row was written or locked"
  assert stored_slots(store:, character_id: id) == slots
    as "every slot row keeps its xmin and its xmax"
  assert stored_tiers(store:, character_id: id) == held_tiers
    as "every tier row keeps its xmin and its xmax"
  account_store_support.stop(store)
}

pub fn a_place_save_writes_only_the_changed_quest_slot_and_tier_rows_and_locks_no_other_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let log = fn(progress) {
    [
      completed_quest(1001),
      botched_quest(1002),
      ActiveRow(
        quest_id: 1003,
        state: Accepted,
        active: ActiveQuest(..accepted_entry(), progress:),
      ),
      accepted_quest(1004),
    ]
  }
  let saved = fn(sequence, progress, ids, tiers) {
    save_sets_and_quests(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place: place_facing(
        x: 1.0,
        y: 2.0,
        z: 3.0,
        yaw: 0.0,
        pitch: 0.0,
        roll: 0.0,
      ),
      quests: log(progress),
      action_sets: store.ActionSets(
        ..slots_of(set: 0, ids:),
        tiers: list.map(tiers, limited_action_set_support.tier_row),
      ),
    )
  }
  assert saved(1, [3, 0, 1], limited_action_set_support.ids_a, [
      #(0, 20_684, 3),
      #(0, 27_638, 2),
    ])
    == ForMove(PlaceSaved)
  let quests = stored_quests(store:, character_id: id)
  let slots = stored_slots(store:, character_id: id)
  let held_tiers = stored_tiers(store:, character_id: id)
  let other_slots = [27_638, 20_684, 20_325, 0, ..list.repeat(0, 8)]
  assert saved(2, [4, 0, 1], other_slots, [#(0, 20_684, 4), #(0, 27_638, 2)])
    == ForMove(PlaceSaved)
  assert rewritten(
      before: quests,
      after: stored_quests(store:, character_id: id),
    )
    |> list.map(fn(row) { row.0 })
    == [1003]
    as "only the quest whose progress changed has a new version; the others keep xmin and xmax"
  assert rewritten(before: slots, after: stored_slots(store:, character_id: id))
    == [ActionSlotRow(action_set: 0, slot: 3, spell4_base_id: None)]
    as "only the slot that changed has a new version"
  assert rewritten(
      before: held_tiers,
      after: stored_tiers(store:, character_id: id),
    )
    == [store.AbilityTierRow(action_set: 0, spell4_base_id: 20_684, tier: 4)]
    as "only the tier that changed has a new version"
  account_store_support.stop(store)
}

pub fn a_quest_field_that_goes_from_empty_to_set_or_back_is_written_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let saved = fn(sequence, log) {
    save_log(store:, account:, character_id: id, epoch:, sequence:, quests: log)
  }
  assert saved(1, [
      botched_quest(1001),
      accepted_quest(1002),
      accepted_using(1003, []),
      completed_quest(1004),
    ])
    == ForMove(PlaceSaved)
  let first = stored_quests(store:, character_id: id)
  assert saved(2, [
      completed_quest(1001),
      botched_quest(1002),
      accepted_using(1003, [#(0, 5)]),
      completed_quest(1004),
    ])
    == ForMove(PlaceSaved)
  let second = stored_quests(store:, character_id: id)
  assert list.map(second, fn(held) { held.0 })
    == [
      #(1001, 3, True, None, 0),
      #(1002, 4, False, None, 0),
      #(1003, 1, False, Some(90_000), 1),
      #(1004, 3, True, None, 0),
    ]
    as "completed_at null to set, quest_ms_left set to null and used_spawn empty to one id were each written"
  assert rewritten(before: first, after: second)
    |> list.map(fn(row) { row.0 })
    == [1001, 1002, 1003]
    as "the three rows that changed are new versions and the one that did not keeps its own"
  assert saved(3, [
      botched_quest(1001),
      accepted_quest(1002),
      accepted_using(1003, []),
      completed_quest(1004),
    ])
    == ForMove(PlaceSaved)
  assert list.map(stored_quests(store:, character_id: id), fn(held) { held.0 })
    == list.map(first, fn(held) { held.0 })
    as "completed_at set to null, quest_ms_left null to set and used_spawn one id to empty were each written back"
  account_store_support.stop(store)
}

/// The slot rows without their versions.
fn stored_rows(
  store store: Store,
  character_id character_id: Int,
) -> List(ActionSlotRow) {
  list.map(stored_slots(store:, character_id:), fn(held) { held.0 })
}

/// The constraints a table holds, by name, each with whether it is deferrable and deferred,
/// read from the catalogue.
fn constraints_of(
  store store: Store,
  table table: String,
) -> List(#(String, Bool, Bool)) {
  let assert Ok(returned) =
    pog.query(
      "select conname::text, condeferrable, condeferred from pg_constraint where conrelid = $1::text::regclass and contype <> 'n' order by conname",
    )
    |> pog.parameter(pog.text(table))
    |> pog.returning({
      use name <- decode.field(0, decode.string)
      use deferrable <- decode.field(1, decode.bool)
      use deferred <- decode.field(2, decode.bool)
      decode.success(#(name, deferrable, deferred))
    })
    |> pog.execute(store.pool)
    as "the catalogue was read"
  returned.rows
}

/// The save sequence the character's row holds.
fn stored_sequence(store store: Store, character_id character_id: Int) -> Int {
  account_store_support.character_int(
    store:,
    column: "save_sequence",
    character_id:,
  )
}

pub fn a_saved_set_is_loaded_after_a_login_and_a_save_the_fence_refuses_writes_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let id = store.character_id_number(character_id)
  let first =
    place_facing(x: 1.0, y: 2.0, z: 3.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let second =
    place_facing(x: 4.0, y: 5.0, z: 6.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let other =
    place_facing(x: 7.0, y: 8.0, z: 9.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let saved = fn(epoch, sequence, place, sets) {
    save_slots(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place:,
      action_sets: sets,
    )
  }
  let #(first_login, loaded, _) =
    action_sets_of_load(store:, account:, character_id:)
  assert loaded == limited_action_set.rows(saved: limited_action_set.none())
    as "a character that never saved a bar loads no rows: its bar is the class's"
  assert saved(
      first_login,
      1,
      first,
      slots_of(set: 0, ids: limited_action_set_support.ids_a),
    )
    == ForMove(PlaceSaved)
  assert stored_rows(store:, character_id: id)
    == limited_action_set_support.rows_of(
      set: 0,
      ids: limited_action_set_support.ids_a,
    )
    as "twelve rows of set 0 in slot order, the empty slots with no ability"
  let #(second_login, loaded, place) =
    action_sets_of_load(store:, account:, character_id:)
  assert loaded == slots_of(set: 0, ids: limited_action_set_support.ids_a)
    as "a new login loads the saved set's twelve rows, in set then slot order"
  assert place == Some(first)
  assert saved(
      second_login,
      3,
      second,
      slots_of(set: 0, ids: limited_action_set_support.ids_b),
    )
    == ForMove(PlaceSaved)
  assert saved(
      second_login,
      2,
      other,
      slots_of(set: 0, ids: limited_action_set_support.ids_c),
    )
    == ForMove(NothingSaved)
    as "a save of this login older than the last stored one changes nothing"
  assert stored_rows(store:, character_id: id)
    == limited_action_set_support.rows_of(
      set: 0,
      ids: limited_action_set_support.ids_b,
    )
    as "no slot row changed for the older sequence"
  let #(_, _, place) = action_sets_of_load(store:, account:, character_id:)
  assert place == Some(second)
    as "nor did the place: the older save's place was not written"
  assert saved(
      second_login,
      9,
      other,
      slots_of(set: 0, ids: limited_action_set_support.ids_c),
    )
    == ForMove(NothingSaved)
    as "a save under the epoch of a login another login has since replaced changes nothing"
  assert stored_rows(store:, character_id: id)
    == limited_action_set_support.rows_of(
      set: 0,
      ids: limited_action_set_support.ids_b,
    )
    as "no slot row changed for the stale epoch"
  let #(fourth_login, _, place) =
    action_sets_of_load(store:, account:, character_id:)
  assert place == Some(second)
    as "nor did the place: the stale save's place was not written"
  let assert ForItems(store.TurnedIn(..)) =
    turn_in(
      store:,
      account:,
      character_id:,
      epoch: fourth_login,
      sequence: 1,
      quests: [completed_quest(1001)],
      credits_held: 1000,
      credits_after: 1145,
      placed: [],
    )
    as "a quest turn-in saves the place in its own transaction"
  assert stored_rows(store:, character_id: id)
    == limited_action_set_support.rows_of(
      set: 0,
      ids: limited_action_set_support.ids_b,
    )
    as "the turn-in carries no slot rows and writes none: the saved set stands"
  let before = stored_slots(store:, character_id: id)
  assert saved(
      fourth_login,
      2,
      second,
      slots_of(set: 0, ids: limited_action_set_support.ids_b),
    )
    == ForMove(PlaceSaved)
  assert stored_slots(store:, character_id: id) == before
    as "the same twelve rows again write no row: every row keeps its version"
  assert saved(
      fourth_login,
      3,
      second,
      slots_of(set: 0, ids: [
        20_684,
        27_638,
        20_718,
        20_325,
        ..list.repeat(0, 8)
      ]),
    )
    == ForMove(PlaceSaved)
  let changed =
    list.zip(before, stored_slots(store:, character_id: id))
    |> list.filter(fn(pair) { pair.0.1 != pair.1.1 })
    |> list.map(fn(pair) { pair.1.0 })
  assert changed
    == [ActionSlotRow(action_set: 0, slot: 3, spell4_base_id: Some(20_325))]
    as "only the slot that changed is written"
  account_store_support.stop(store)
}

pub fn a_slot_row_the_table_refuses_is_refused_by_name_and_a_swap_in_one_save_is_accepted_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let place =
    place_facing(x: 1.0, y: 2.0, z: 3.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let saved = fn(sequence, sets) {
    save_slots(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place:,
      action_sets: sets,
    )
  }
  let row = fn(set, slot, ability) {
    ActionSlotRow(action_set: set, slot:, spell4_base_id: ability)
  }
  let refusals = [
    #(
      "a set of 4: the client has four sets, 0 to 3",
      [row(4, 0, Some(27_638))],
      "character_action_slot_set_is_one_of_four",
    ),
    #(
      "slot 12: a bar has twelve slots, 0 to 11",
      [row(0, 12, Some(27_638))],
      "character_action_slot_slot_is_one_of_twelve",
    ),
    #(
      "id 0: no ability has it, an empty slot is a row with none",
      [row(0, 0, Some(0))],
      "character_action_slot_ability_fits_the_message",
    ),
    #(
      "id 262144: the message carries 18 bits (opcode.0x1a0)",
      [row(0, 0, Some(262_144))],
      "character_action_slot_ability_fits_the_message",
    ),
    #(
      "the same ability in two slots of one set",
      [row(0, 0, Some(27_638)), row(0, 1, Some(27_638))],
      "character_action_slot_one_place_per_ability",
    ),
  ]
  list.each(refusals, fn(refusal) {
    let #(why, rows, constraint) = refusal
    assert saved(
        1,
        limited_action_set_support.with_rows(slots: rows, tiers: [], amps: []),
      )
      == ForMove(ActionSetRefused(constraint:))
      as why
    assert stored_rows(store:, character_id: id) == []
      as "a refused save writes no slot row"
    assert stored_sequence(store:, character_id: id) == 0
      as "nor the place beside it: the save took no sequence"
  })
  assert saved(1, slots_of(set: 0, ids: [27_638, 20_684, ..list.repeat(0, 10)]))
    == ForMove(PlaceSaved)
    as "each refusal was one statement that stored nothing, and the store goes on"
  assert saved(2, slots_of(set: 0, ids: [20_684, 27_638, ..list.repeat(0, 10)]))
    == ForMove(PlaceSaved)
    as "two abilities swapped between two slots in one save: the unique key is checked at the statement's end"
  assert stored_rows(store:, character_id: id)
    == limited_action_set_support.rows_of(set: 0, ids: [
      20_684,
      27_638,
      ..list.repeat(0, 10)
    ])
    as "the swap is saved"
  let refused = [row(0, 0, Some(27_638)), row(0, 1, Some(27_638))]
  assert saved(
      3,
      limited_action_set_support.with_rows(slots: refused, tiers: [], amps: []),
    )
    == ForMove(ActionSetRefused(
      constraint: "character_action_slot_one_place_per_ability",
    ))
  assert saved(
      4,
      limited_action_set_support.with_rows(slots: refused, tiers: [], amps: []),
    )
    == ForMove(ActionSetRefused(
      constraint: "character_action_slot_one_place_per_ability",
    ))
    as "the next place save of the session that carries the same rows is refused again, as a quest row the table refuses is"
  assert stored_sequence(store:, character_id: id) == 2
    as "no later save wrote the place: the last one stored is the swap"
  account_store_support.stop(store)
}

pub fn the_action_slot_migration_makes_the_table_with_its_named_checks_and_cascades_with_the_character_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, id) = one_character(store:)
  assert constraints_of(store:, table: "character_action_slot")
    == [
      #("character_action_slot_ability_fits_the_message", False, False),
      #("character_action_slot_character_exists", False, False),
      #("character_action_slot_one_place_per_ability", True, False),
      #("character_action_slot_pkey", False, False),
      #("character_action_slot_set_is_one_of_four", False, False),
      #("character_action_slot_slot_is_one_of_twelve", False, False),
    ]
    as "the primary key and the five named constraints; only the one-place key is deferrable, and it is checked at each statement's end"
  let insert = fn(character_id) {
    pog.query(
      "insert into character_action_slot (character_id, action_set, slot, spell4_base_id) values ($1, 0, 0, 27638)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(store.pool)
  }
  let assert Ok(_) = insert(id) as "a row for a character that exists"
  assert list.length(stored_rows(store:, character_id: id)) == 1
  let assert Error(pog.ConstraintViolated(constraint:, ..)) = insert(id + 1000)
    as "a row for no character is refused"
  assert constraint == "character_action_slot_character_exists"
  execute(
    store.pool,
    "delete from character where character_id = " <> int.to_string(id),
  )
  assert stored_rows(store:, character_id: id) == []
    as "deleting the character deletes its slot rows"
  account_store_support.stop(store)
}

pub fn the_ability_tier_migration_makes_the_table_with_its_named_checks_and_cascades_with_the_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, id) = one_character(store:)
  assert constraints_of(store:, table: "character_ability_tier")
    == [
      #("character_ability_tier_ability_fits_the_message", False, False),
      #("character_ability_tier_character_exists", False, False),
      #(
        "character_ability_tier_is_above_the_first_and_fits_the_message",
        False,
        False,
      ),
      #("character_ability_tier_pkey", False, False),
      #("character_ability_tier_set_is_one_of_four", False, False),
    ]
    as "the primary key and the four named constraints, none deferrable"
  let insert = fn(character_id) {
    pog.query(
      "insert into character_ability_tier (character_id, action_set, spell4_base_id, tier) values ($1, 0, 27638, 2)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(store.pool)
  }
  let assert Ok(_) = insert(id) as "a row for a character that exists"
  assert list.length(stored_tier_rows(store:, character_id: id)) == 1
  let assert Error(pog.ConstraintViolated(constraint:, ..)) = insert(id + 1000)
    as "a row for no character is refused"
  assert constraint == "character_ability_tier_character_exists"
  execute(
    store.pool,
    "delete from character where character_id = " <> int.to_string(id),
  )
  assert stored_tier_rows(store:, character_id: id) == []
    as "deleting the character deletes its tier rows"
  account_store_support.stop(store)
}

pub fn a_tier_row_the_table_refuses_is_refused_by_name_and_writes_nothing_of_the_save_and_deletes_no_held_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let first =
    place_facing(x: 1.0, y: 2.0, z: 3.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let second =
    place_facing(x: 4.0, y: 5.0, z: 6.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let saved = fn(sequence, place, quest, ids, tiers) {
    save_sets_and_quests(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place:,
      quests: [completed_quest(quest)],
      action_sets: store.ActionSets(
        ..slots_of(set: 0, ids:),
        tiers: list.map(tiers, limited_action_set_support.tier_row),
      ),
    )
  }
  let tier_check =
    "character_ability_tier_is_above_the_first_and_fits_the_message"
  let set_check = "character_ability_tier_set_is_one_of_four"
  let ability_check = "character_ability_tier_ability_fits_the_message"
  assert saved(1, first, 1001, limited_action_set_support.ids_a, [
      #(0, 27_638, 2),
    ])
    == ForMove(PlaceSaved)
  let held_row =
    store.AbilityTierRow(action_set: 0, spell4_base_id: 27_638, tier: 2)
  let refusals = [
    #("tier 1: a tier row is above the first", #(0, 27_638, 1), tier_check),
    #("tier 16: the message carries 4 bits", #(0, 27_638, 16), tier_check),
    #("tier 0", #(0, 27_638, 0), tier_check),
    #("a set of 4: the client has four sets", #(4, 27_638, 2), set_check),
    #("id 0: no ability has it", #(0, 0, 2), ability_check),
    #("id 262144: the message carries 18 bits", #(0, 262_144, 2), ability_check),
  ]
  list.each(refusals, fn(refusal) {
    let #(why, row, constraint) = refusal
    assert list.contains(worker.mapped_constraints(), constraint)
      as "the worker maps the constraint it names"
    assert saved(2, second, 1002, limited_action_set_support.ids_b, [row])
      == ForMove(ActionSetRefused(constraint:))
      as why
    assert stored_rows(store:, character_id: id)
      == limited_action_set_support.rows_of(
        set: 0,
        ids: limited_action_set_support.ids_a,
      )
      as "the new bar of the refused save is not written"
    assert quest_states(store:, character_id: id) == [#(1001, 3)]
      as "nor its quest"
    assert character_support.place_row(pool: store.pool, character_id: id).position.0
      == 1.0
      as "nor its place"
    assert stored_sequence(store:, character_id: id) == 1
      as "the save took no sequence"
    assert stored_tier_rows(store:, character_id: id) == [held_row]
      as "the held tier row, which the refused save's list left out, was not deleted: the delete in the same statement rolled back too"
  })
  assert saved(2, second, 1002, limited_action_set_support.ids_b, [
      #(0, 20_684, 3),
      #(0, 27_638, 2),
    ])
    == ForMove(PlaceSaved)
    as "each refusal stored nothing, and a good save after them is written"
  assert stored_tier_rows(store:, character_id: id)
    == list.map(
      [#(0, 20_684, 3), #(0, 27_638, 2)],
      limited_action_set_support.tier_row,
    )
  account_store_support.stop(store)
}

pub fn saved_tiers_are_loaded_after_a_login_a_whole_list_replaces_the_held_rows_and_a_turn_in_writes_its_rows_while_a_stale_save_changes_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let id = store.character_id_number(character_id)
  let other =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Other One",
      class_id: 4,
      path: 2,
    )
  execute(
    store.pool,
    "insert into character_ability_tier (character_id, action_set, spell4_base_id, tier) values ("
      <> int.to_string(other)
      <> ", 1, 20718, 4)",
  )
  let others_row = [
    store.AbilityTierRow(action_set: 1, spell4_base_id: 20_718, tier: 4),
  ]
  let first =
    place_facing(x: 1.0, y: 2.0, z: 3.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let second =
    place_facing(x: 4.0, y: 5.0, z: 6.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let elsewhere =
    place_facing(x: 7.0, y: 8.0, z: 9.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let saved = fn(epoch, sequence, place, tiers) {
    save_slots(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place:,
      action_sets: limited_action_set_support.with_rows(
        slots: [],
        tiers:,
        amps: [],
      ),
    )
  }
  let three = [#(0, 20_684, 3), #(0, 27_638, 2), #(2, 27_638, 5)]
  let quick_draws = [#(0, 27_638, 2), #(2, 27_638, 5)]
  let #(first_login, loaded, _) =
    action_sets_of_load(store:, account:, character_id:)
  assert loaded.tiers == [] as "a character that never saved a tier loads none"
  assert saved(first_login, 1, first, three) == ForMove(PlaceSaved)
  assert stored_tier_rows(store:, character_id: id)
    == list.map(three, limited_action_set_support.tier_row)
    as "the three tier rows, in set then Spell4Base order"
  let #(second_login, loaded, _) =
    action_sets_of_load(store:, account:, character_id:)
  assert loaded.tiers == list.map(three, limited_action_set_support.tier_row)
    as "a new login loads them in that order"
  let before = stored_tiers(store:, character_id: id)
  assert saved(second_login, 2, second, quick_draws) == ForMove(PlaceSaved)
  let after = stored_tiers(store:, character_id: id)
  assert list.map(after, fn(held) { held.0 })
    == list.map(quick_draws, limited_action_set_support.tier_row)
    as "the whole list replaces the held rows: the Charged Shot row is deleted"
  assert list.drop(before, 1) == after
    as "the Quick Draw rows keep their versions: only a changed row is written"
  assert saved(second_login, 3, second, quick_draws) == ForMove(PlaceSaved)
  assert stored_tiers(store:, character_id: id) == after
    as "the same list again writes no row"
  let #(third_login, _, _) =
    action_sets_of_load(store:, account:, character_id:)
  let turned_in = fn(sequence, credits_held, tiers) {
    turn_in_saving(
      store:,
      account:,
      character_id:,
      epoch: third_login,
      sequence:,
      quests: [completed_quest(1001)],
      action_sets: limited_action_set_support.with_rows(
        slots: [],
        tiers:,
        amps: [],
      ),
      credits_held:,
      credits_after: credits_held + 145,
      currencies: [],
      placed: [],
      reputations: [],
      account_currencies: [],
    )
  }
  let with_charged_shot = [#(0, 20_684, 2), ..quick_draws]
  let assert ForItems(store.TurnedIn(..)) =
    turned_in(1, 1000, with_charged_shot)
    as "a quest turn-in saves the place in its own transaction"
  assert stored_tier_rows(store:, character_id: id)
    == list.map(with_charged_shot, limited_action_set_support.tier_row)
    as "the turn-in writes the Charged Shot row at tier 2, beside its quest and its place"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
  assert character_support.place_row(pool: store.pool, character_id: id).position.0
    == 10.0
  let assert ForItems(store.TurnedIn(..)) =
    turned_in(2, 1145, [#(0, 27_638, 2)])
    as "a second turn-in"
  assert stored_tier_rows(store:, character_id: id)
    == [store.AbilityTierRow(action_set: 0, spell4_base_id: 27_638, tier: 2)]
    as "a turn-in saves the whole list: the rows it does not carry are deleted"
  let held = stored_tiers(store:, character_id: id)
  assert saved(third_login, 2, elsewhere, [#(1, 20_718, 4)])
    == ForMove(NothingSaved)
    as "a save older than the last stored one writes and deletes no tier row"
  assert saved(first_login, 99, elsewhere, [#(1, 20_718, 4)])
    == ForMove(NothingSaved)
    as "a save under the epoch of a login another login has replaced writes and deletes none"
  assert stored_tiers(store:, character_id: id) == held
  assert character_support.place_row(pool: store.pool, character_id: id).position.0
    == 10.0
    as "and moves no place"
  assert stored_tier_rows(store:, character_id: other) == others_row
    as "the other character's row was untouched by every save and turn-in"
  assert saved(third_login, 3, second, []) == ForMove(PlaceSaved)
  assert stored_tier_rows(store:, character_id: id) == []
    as "the empty list deletes the character's rows"
  assert stored_tier_rows(store:, character_id: other) == others_row
    as "and no one else's"
  account_store_support.stop(store)
}

pub fn the_action_amp_migration_makes_the_table_with_its_named_checks_and_cascades_with_the_character_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, id) = one_character(store:)
  assert constraints_of(store:, table: "character_action_amp")
    == [
      #("character_action_amp_character_exists", False, False),
      #("character_action_amp_id_fits_the_message", False, False),
      #("character_action_amp_pkey", False, False),
      #("character_action_amp_set_is_one_of_four", False, False),
    ]
    as "the primary key and the three named constraints, none deferrable"
  let insert = fn(character_id) {
    pog.query(
      "insert into character_action_amp (character_id, action_set, eldan_augmentation_id) values ($1, 0, 220)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.execute(store.pool)
  }
  let assert Ok(_) = insert(id) as "a row for a character that exists"
  assert list.length(stored_amp_rows(store:, character_id: id)) == 1
  let assert Error(pog.ConstraintViolated(constraint:, ..)) = insert(id + 1000)
    as "a row for no character is refused"
  assert constraint == "character_action_amp_character_exists"
  execute(
    store.pool,
    "delete from character where character_id = " <> int.to_string(id),
  )
  assert stored_amp_rows(store:, character_id: id) == []
    as "deleting the character deletes its AMP rows"
  account_store_support.stop(store)
}

pub fn an_amp_row_the_table_refuses_is_refused_by_name_and_writes_nothing_of_the_save_and_deletes_no_held_row_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, id) = one_character(store:)
  let epoch = epoch_of_load(store:, account:, character_id: id)
  let first =
    place_facing(x: 1.0, y: 2.0, z: 3.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let second =
    place_facing(x: 4.0, y: 5.0, z: 6.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let saved = fn(sequence, place, quest, ids, tiers, amps) {
    save_sets_and_quests(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place:,
      quests: [completed_quest(quest)],
      action_sets: limited_action_set_support.with_rows(
        slots: limited_action_set_support.rows_of(set: 0, ids:),
        tiers:,
        amps:,
      ),
    )
  }
  let set_check = "character_action_amp_set_is_one_of_four"
  let id_check = "character_action_amp_id_fits_the_message"
  assert saved(
      1,
      first,
      1001,
      limited_action_set_support.ids_a,
      [#(0, 27_638, 2)],
      [#(0, 220)],
    )
    == ForMove(PlaceSaved)
  let held_row = store.AmpRow(action_set: 0, eldan_augmentation_id: 220)
  let refusals = [
    #("a set of 4: the client has four sets", #(4, 221), set_check),
    #("id 0: no AMP has it", #(0, 0), id_check),
    #("id 65536: the message carries 16 bits", #(0, 65_536), id_check),
  ]
  list.each(refusals, fn(refusal) {
    let #(why, row, constraint) = refusal
    assert list.contains(worker.mapped_constraints(), constraint)
      as "the worker maps the constraint it names"
    assert saved(
        2,
        second,
        1002,
        limited_action_set_support.ids_b,
        [#(0, 20_684, 3)],
        [row],
      )
      == ForMove(ActionSetRefused(constraint:))
      as why
    assert stored_rows(store:, character_id: id)
      == limited_action_set_support.rows_of(
        set: 0,
        ids: limited_action_set_support.ids_a,
      )
      as "the new bar of the refused save is not written"
    assert stored_tier_rows(store:, character_id: id)
      == [
        store.AbilityTierRow(action_set: 0, spell4_base_id: 27_638, tier: 2),
      ]
      as "nor its tier"
    assert quest_states(store:, character_id: id) == [#(1001, 3)]
      as "nor its quest"
    assert character_support.place_row(pool: store.pool, character_id: id).position.0
      == 1.0
      as "nor its place"
    assert stored_sequence(store:, character_id: id) == 1
      as "the save took no sequence"
    assert stored_amp_rows(store:, character_id: id) == [held_row]
      as "the held AMP row, which the refused save's list left out, was not deleted: the delete in the same statement rolled back too"
  })
  assert saved(
      2,
      second,
      1002,
      limited_action_set_support.ids_b,
      [#(0, 20_684, 3)],
      [#(0, 220), #(0, 221)],
    )
    == ForMove(PlaceSaved)
    as "each refusal stored nothing, and a good save after them is written"
  assert stored_amp_rows(store:, character_id: id)
    == list.map([#(0, 220), #(0, 221)], limited_action_set_support.amp_row)
  account_store_support.stop(store)
}

pub fn saved_amps_are_loaded_after_a_login_a_whole_list_replaces_the_held_rows_and_a_turn_in_writes_its_rows_while_a_stale_save_changes_none_test() -> Nil {
  use <- owned_test.run(10_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let id = store.character_id_number(character_id)
  let other =
    character_support.insert(
      pool: store.pool,
      account:,
      name: "Other One",
      class_id: 4,
      path: 2,
    )
  execute(
    store.pool,
    "insert into character_action_amp (character_id, action_set, eldan_augmentation_id) values ("
      <> int.to_string(other)
      <> ", 1, 770)",
  )
  let others_row = [store.AmpRow(action_set: 1, eldan_augmentation_id: 770)]
  let first =
    place_facing(x: 1.0, y: 2.0, z: 3.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let second =
    place_facing(x: 4.0, y: 5.0, z: 6.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let elsewhere =
    place_facing(x: 7.0, y: 8.0, z: 9.0, yaw: 0.0, pitch: 0.0, roll: 0.0)
  let saved = fn(epoch, sequence, place, amps) {
    save_slots(
      store:,
      account:,
      character_id: id,
      epoch:,
      sequence:,
      place:,
      action_sets: limited_action_set_support.with_rows(
        slots: [],
        tiers: [],
        amps:,
      ),
    )
  }
  let four = [#(0, 220), #(0, 221), #(0, 222), #(0, 259), #(2, 220)]
  let two = [#(0, 220), #(0, 221), #(2, 220)]
  let #(first_login, loaded, _) =
    action_sets_of_load(store:, account:, character_id:)
  assert loaded.amps == [] as "a character that never saved an AMP loads none"
  assert saved(first_login, 1, first, four) == ForMove(PlaceSaved)
  assert stored_amp_rows(store:, character_id: id)
    == list.map(four, limited_action_set_support.amp_row)
    as "the five AMP rows, in set then id order"
  let #(second_login, loaded, _) =
    action_sets_of_load(store:, account:, character_id:)
  assert loaded.amps == list.map(four, limited_action_set_support.amp_row)
    as "a new login loads them in that order"
  let before = stored_amps(store:, character_id: id)
  assert saved(second_login, 2, second, two) == ForMove(PlaceSaved)
  let after = stored_amps(store:, character_id: id)
  assert list.map(after, fn(held) { held.0 })
    == list.map(two, limited_action_set_support.amp_row)
    as "the whole list replaces the held rows: the rows of 222 and 259 are deleted"
  assert list.take(before, 2) == list.take(after, 2)
    && list.drop(before, 4) == list.drop(after, 2)
    as "the rows that stay keep their versions: only a changed row is written"
  assert saved(second_login, 3, second, two) == ForMove(PlaceSaved)
  assert stored_amps(store:, character_id: id) == after
    as "the same list again writes no row"
  let #(third_login, _, _) =
    action_sets_of_load(store:, account:, character_id:)
  let turned_in = fn(sequence, credits_held, amps) {
    turn_in_saving(
      store:,
      account:,
      character_id:,
      epoch: third_login,
      sequence:,
      quests: [completed_quest(1001)],
      action_sets: limited_action_set_support.with_rows(
        slots: [],
        tiers: [],
        amps:,
      ),
      credits_held:,
      credits_after: credits_held + 145,
      currencies: [],
      placed: [],
      reputations: [],
      account_currencies: [],
    )
  }
  let with_222 = [#(0, 220), #(0, 221), #(0, 222), #(2, 220)]
  let assert ForItems(store.TurnedIn(..)) = turned_in(1, 1000, with_222)
    as "a quest turn-in saves the place in its own transaction"
  assert stored_amp_rows(store:, character_id: id)
    == list.map(with_222, limited_action_set_support.amp_row)
    as "the turn-in writes the row of 222, beside its quest and its place"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
  assert character_support.place_row(pool: store.pool, character_id: id).position.0
    == 10.0
  let assert ForItems(store.TurnedIn(..)) = turned_in(2, 1145, [#(0, 220)])
    as "a second turn-in"
  assert stored_amp_rows(store:, character_id: id)
    == [store.AmpRow(action_set: 0, eldan_augmentation_id: 220)]
    as "a turn-in saves the whole list: the rows it does not carry are deleted"
  let held = stored_amps(store:, character_id: id)
  assert saved(third_login, 2, elsewhere, [#(1, 770)]) == ForMove(NothingSaved)
    as "a save older than the last stored one writes and deletes no AMP row"
  assert saved(first_login, 99, elsewhere, [#(1, 770)]) == ForMove(NothingSaved)
    as "a save under the epoch of a login another login has replaced writes and deletes none"
  assert stored_amps(store:, character_id: id) == held
  assert character_support.place_row(pool: store.pool, character_id: id).position.0
    == 10.0
    as "and moves no place"
  assert stored_amp_rows(store:, character_id: other) == others_row
    as "the other character's row was untouched by every save and turn-in"
  assert saved(third_login, 3, second, []) == ForMove(PlaceSaved)
  assert stored_amp_rows(store:, character_id: id) == []
    as "the empty list deletes the character's rows"
  assert stored_amp_rows(store:, character_id: other) == others_row
    as "and no one else's"
  account_store_support.stop(store)
}

pub fn a_database_with_no_migration_record_table_is_read_as_no_record_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  execute(store.pool, "drop table schema_migration")
  assert account_store_support.probed(store)
    == worker.Reached(recorded: migration.NoRecord)
    as "Postgres answers a read of a missing table with undefined_table (42P01), which the probe reads as no record, not as a database that is away"
  account_store_support.stop(store)
}

pub fn a_migration_record_of_another_shape_is_read_as_unreadable_with_its_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  // The table has a column of another name, so the read fails in Postgres with
  // undefined_column (42703), not undefined_table.
  execute(
    store.pool,
    "alter table schema_migration rename column sha256 to hash",
  )
  let assert worker.Reached(recorded: migration.Unreadable(reason:)) =
    account_store_support.probed(store)
    as "the database answered, so the probe reached it, and the record could not be read"
  assert string.contains(reason, "undefined_column (42703)")
    as "the reason is Postgres's own name and code for the failure"
  account_store_support.stop(store)
}

// ---- reputation ----

/// A login: the epoch it is told, the credits it finds and the standings it finds. Each load
/// raises the epoch, so a request is made under the epoch of the login just before it.
fn login_standing(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, Int, List(store.HeldReputation)) {
  let assert ForWorld(CharacterLoaded(
    session_epoch:,
    currencies:,
    reputations:,
    ..,
  )) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, character_id, 0)),
    )
    as "the account's character loads"
  let assert [store.HeldCurrency(currency_type_id: 1, amount:)] = currencies
    as "the character holds credits only"
  #(store.session_epoch_number(session_epoch), amount, reputations)
}

/// A turn-in of the quest 1001 that takes the credits from `credits_held` to `credits_after`,
/// sets these other currencies, places `placed` and sets these standings.
fn turn_in_standing(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  sequence sequence: Int,
  credits_held credits_held: Int,
  credits_after credits_after: Int,
  currencies currencies: List(store.CurrencyChange),
  placed placed: List(store.Placed),
  reputations reputations: List(store.HeldReputation),
) -> store.Answer {
  turn_in_saving(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    quests: [completed_quest(1001)],
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    credits_held:,
    credits_after:,
    currencies:,
    placed:,
    reputations:,
    account_currencies: [],
  )
}

pub fn turn_in_saves_reputation_with_place_items_and_credits_or_none_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let standings = [
    store.HeldReputation(faction2_id: 260, value: 200.0),
    store.HeldReputation(faction2_id: 261, value: -12.5),
  ]
  let turn_in = fn(epoch, sequence, placed, reputations) {
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence:,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [],
      placed:,
      reputations:,
    )
  }
  let #(epoch, _, _) = login_standing(store:, account:, character_id:)
  assert turn_in(epoch, 1, two_made(bag_index: 1), standings)
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "a made stack on a taken slot is refused"
  let #(epoch, credits, found) = login_standing(store:, account:, character_id:)
  assert #(credits, found) == #(1000, [])
    as "the refused row rolls the standings back with the credits"
  assert turn_in(epoch, 1, [], [
      store.HeldReputation(faction2_id: 16_384, value: 1.0),
      ..standings
    ])
    == ForItems(SaveRefused(
      constraint: "character_reputation_faction_fits_14_bits",
    ))
    as "a standing the table refuses is refused by its name"
  let #(epoch, credits, found) = login_standing(store:, account:, character_id:)
  assert #(credits, found) == #(1000, [])
    as "and it rolls back the credits and writes no other standing"
  let assert ForItems(store.TurnedIn(credits: 1145, ..)) =
    turn_in(epoch, 1, two_made(bag_index: 5), standings)
    as "the turn-in the tables accept is saved whole; the refused ones took no save sequence"
  let #(epoch, credits, found) = login_standing(store:, account:, character_id:)
  assert #(credits, found) == #(1145, standings)
    as "the next login finds the credits and each standing, by faction"
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      credits_held: 1145,
      credits_after: 1145,
      currencies: [],
      placed: [],
      reputations: [],
    )
    as "a turn-in with no reputation is saved"
  let #(epoch, _, found) = login_standing(store:, account:, character_id:)
  assert found == standings
    as "a turn-in with no reputation leaves the standings as they were"
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 3,
      credits_held: 1145,
      credits_after: 1145,
      currencies: [],
      placed: [],
      reputations: [store.HeldReputation(faction2_id: 260, value: 450.5)],
    )
    as "a later turn-in that sets a standing again"
  let #(_, _, found) = login_standing(store:, account:, character_id:)
  assert found
    == [
      store.HeldReputation(faction2_id: 260, value: 450.5),
      store.HeldReputation(faction2_id: 261, value: -12.5),
    ]
    as "the standing is set to its new total and the other is as it was"
  account_store_support.stop(store)
}

pub fn a_login_no_longer_the_characters_changes_no_standing_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let #(first, _, _) = login_standing(store:, account:, character_id:)
  let #(second, _, _) = login_standing(store:, account:, character_id:)
  assert second > first as "the second login raised the epoch"
  assert turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch: first,
      sequence: 1,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [],
      placed: [],
      reputations: [store.HeldReputation(faction2_id: 260, value: 200.0)],
    )
    == ForItems(ItemsNotSaved)
    as "a turn-in under the epoch of a login another login has replaced changes nothing"
  let #(third, credits, found) = login_standing(store:, account:, character_id:)
  assert #(credits, found) == #(1000, [])
    as "no standing is written, and the credits are as they were"
  let held = [store.HeldReputation(faction2_id: 260, value: 200.0)]
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch: third,
      sequence: 1,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [],
      placed: [],
      reputations: held,
    )
    as "the same turn-in under the epoch of the login that holds the character is saved"
  let #(_, _, found) = login_standing(store:, account:, character_id:)
  assert found == held as "and it writes the standing"
  account_store_support.stop(store)
}

pub fn reputation_loads_with_the_character_and_survives_a_restart_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let standings = [store.HeldReputation(faction2_id: 260, value: 200.0)]
  let #(epoch, _, found) = login_standing(store:, account:, character_id:)
  assert found == [] as "a character with no standing loads none"
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_standing(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits_held: 1000,
      credits_after: 1145,
      currencies: [],
      placed: [],
      reputations: standings,
    )
    as "the turn-in is saved"
  account_store_support.stop(store)
  let restarted = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, _, found) = login_standing(store: restarted, account:, character_id:)
  assert found == standings
    as "a new store on the same database loads the standing with the character"
  assert reputation_standing.held(
      standings: reputation_standing.from_held(held: found),
      faction2_id: 261,
    )
    == Error(Nil)
    as "a faction with no row is not held: its start comes from the client's relationship"
  account_store_support.stop(restarted)
}

pub fn reputation_table_constraints_hold_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(_, id) = one_character(store:)
  assert constraints_of(store:, table: "character_reputation")
    == [
      #("character_reputation_character_exists", False, False),
      #("character_reputation_faction_fits_14_bits", False, False),
      #("character_reputation_pkey", False, False),
      #("character_reputation_value_is_finite", False, False),
    ]
    as "the primary key and the three named constraints, none deferrable"
  let insert = fn(character_id, faction, value) {
    pog.query(
      "insert into character_reputation (character_id, faction2_id, value) values ($1, $2, $3::text::real)",
    )
    |> pog.parameter(pog.int(character_id))
    |> pog.parameter(pog.int(faction))
    |> pog.parameter(pog.text(value))
    |> pog.execute(store.pool)
  }
  let refused = fn(result) {
    let assert Error(pog.ConstraintViolated(constraint:, ..)) = result
      as "the row is refused by a constraint"
    constraint
  }
  let assert Ok(_) = insert(id, 1, "-1.5")
    as "the least faction id, a negative standing"
  let assert Ok(_) = insert(id, 16_383, "3e38")
    as "the greatest 14-bit faction id"
  assert refused(insert(id, 0, "1"))
    == "character_reputation_faction_fits_14_bits"
    as "faction 0 is no Faction2 row"
  assert refused(insert(id, 16_384, "1"))
    == "character_reputation_faction_fits_14_bits"
    as "the client reads the faction id in 14 bits (opcode.0x1a5)"
  assert refused(insert(id, 2, "NaN")) == "character_reputation_value_is_finite"
  assert refused(insert(id, 2, "Infinity"))
    == "character_reputation_value_is_finite"
  assert refused(insert(id, 2, "-Infinity"))
    == "character_reputation_value_is_finite"
  assert refused(insert(id, 1, "2")) == "character_reputation_pkey"
    as "one row for each faction of a character"
  assert refused(insert(id + 1000, 3, "1"))
    == "character_reputation_character_exists"
    as "a standing for no character"
  execute(
    store.pool,
    "delete from character where character_id = " <> int.to_string(id),
  )
  let assert Ok(returned) =
    pog.query("select count(*)::int from character_reputation")
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(store.pool)
    as "the rows were counted"
  assert returned.rows == [0] as "deleting the character deletes its standings"
  account_store_support.stop(store)
}

// ---- account currency ----

/// A login: the epoch it is told and the account totals it finds, by currency type. Each load
/// raises the epoch, so a request is made under the epoch of the login just before it.
fn login_account_currencies(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
) -> #(Int, List(store.HeldAccountCurrency)) {
  let assert ForWorld(CharacterLoaded(session_epoch:, account_currencies:, ..)) =
    account_store_support.ask(
      store:,
      request: World(LoadCharacter(account, character_id, 0)),
    )
    as "the account's character loads"
  #(store.session_epoch_number(session_epoch), account_currencies)
}

/// A turn-in of the quest 1001 that holds the credits at `credits`, leaves them at
/// `credits_after` and adds these account currency amounts, with the stacks `placed` made.
fn turn_in_account_currencies(
  store store: Store,
  account account: AccountId,
  character_id character_id: store.CharacterId,
  epoch epoch: Int,
  sequence sequence: Int,
  credits credits: Int,
  credits_after credits_after: Int,
  placed placed: List(store.Placed),
  adds adds: List(#(Int, Int)),
) -> store.Answer {
  turn_in_saving(
    store:,
    account:,
    character_id:,
    epoch:,
    sequence:,
    quests: [completed_quest(1001)],
    action_sets: limited_action_set.rows(saved: limited_action_set.none()),
    credits_held: credits,
    credits_after:,
    currencies: [],
    placed:,
    reputations: [],
    account_currencies: list.map(adds, fn(add) {
      store.AccountCurrencyChange(
        account_currency_type_id: add.0,
        amount: add.1,
      )
    }),
  )
}

/// An account total as the store holds and answers it.
fn account_total(id: Int, amount: Int) -> store.HeldAccountCurrency {
  store.HeldAccountCurrency(account_currency_type_id: id, amount:)
}

pub fn a_list_answer_carries_the_account_totals_the_store_holds_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let other =
    account_store_support.insert_account(store:, login_name: "login-2")
  let #(epoch, _) = login_account_currencies(store:, account:, character_id:)
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits: 1000,
      credits_after: 1000,
      placed: [],
      adds: [#(15, 100), #(6, 1)],
    )
    as "the account earns two currencies, the higher id first"
  let assert ForSelect(Listed(characters: [_], account_currencies: listed)) =
    account_store_support.ask(store:, request: Select(ListCharacters(account)))
    as "the list answers the account's one character with its totals"
  assert listed == [account_total(6, 1), account_total(15, 100)]
    as "the list carries each total the account holds now, in ascending currency id"
  assert account_store_support.ask(
      store:,
      request: Select(ListCharacters(other)),
    )
    == ForSelect(Listed([], []))
    as "another account of the same database holds none of them"
  account_store_support.stop(store)
}

pub fn turn_in_saves_each_account_currency_with_the_quest_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let id = store.character_id_number(character_id)
  let #(epoch, found) =
    login_account_currencies(store:, account:, character_id:)
  assert found == [] as "an account that earned none loads none"
  let assert ForItems(store.TurnedIn(
    credits: 1145,
    account_currencies: answered,
    ..,
  )) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits: 1000,
      credits_after: 1145,
      placed: two_made(bag_index: 5),
      adds: [#(6, 1), #(15, 100)],
    )
    as "the turn-in with two account changes is saved with its quest, items and credits"
  assert answered == [account_total(6, 1), account_total(15, 100)]
    as "the answer carries each total the store saved, in ascending currency id"
  assert quest_states(store:, character_id: id) == [#(1001, 3)]
    as "the quest log is saved with it"
  let #(epoch, found) =
    login_account_currencies(store:, account:, character_id:)
  assert found == [account_total(6, 1), account_total(15, 100)]
    as "the next login reads each total"
  let assert ForItems(store.TurnedIn(account_currencies: answered, ..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits: 1145,
      credits_after: 1145,
      placed: [],
      adds: [#(6, 4)],
    )
    as "a later turn-in adds to one currency"
  assert answered == [account_total(6, 5)]
    as "the answer names the currency it changed with the total after the add, and not the other"
  let assert ForItems(store.TurnedIn(account_currencies: answered, ..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 2,
      credits: 1145,
      credits_after: 1145,
      placed: [],
      adds: [],
    )
    as "a turn-in with no account change is saved"
  assert answered == [] as "and its answer names no currency"
  let #(_, found) = login_account_currencies(store:, account:, character_id:)
  assert found == [account_total(6, 5), account_total(15, 100)]
    as "the totals are the sums, and a turn-in with no change left them"
  account_store_support.stop(store)
}

pub fn a_turn_in_adds_to_the_account_total_another_session_of_the_account_saved_meanwhile_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, first, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let second =
    store.character_id(character_support.insert(
      pool: store.pool,
      account:,
      name: "Ef Gh",
      class_id: 4,
      path: 2,
    ))
  let #(epoch, _) =
    login_account_currencies(store:, account:, character_id: first)
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id: first,
      epoch:,
      sequence: 1,
      credits: 1000,
      credits_after: 1000,
      placed: [],
      adds: [#(6, 2)],
    )
    as "the first character earns 2"
  let #(epoch, loaded) =
    login_account_currencies(store:, account:, character_id: first)
  assert loaded == [account_total(6, 2)]
    as "the login that turns in below loaded the total as 2"
  let #(other_epoch, _) =
    login_account_currencies(store:, account:, character_id: second)
  let assert ForItems(store.TurnedIn(account_currencies: meanwhile, ..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id: second,
      epoch: other_epoch,
      sequence: 1,
      credits: 0,
      credits_after: 0,
      placed: [],
      adds: [#(6, 3)],
    )
    as "another session of the account adds 3 meanwhile"
  assert meanwhile == [account_total(6, 5)]
    as "the account holds 5 while the first login still holds 2"
  let assert ForItems(store.TurnedIn(account_currencies: answered, ..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id: first,
      epoch:,
      sequence: 1,
      credits: 1000,
      credits_after: 1000,
      placed: [],
      adds: [#(6, 1)],
    )
    as "the turn-in of the login that loaded 2 is saved"
  assert answered == [account_total(6, 6)]
    as "it added 1 to the 5 the store holds, and its answer carries 6, not the 3 a held 2 would give"
  let #(_, found) =
    login_account_currencies(store:, account:, character_id: first)
  assert found == [account_total(6, 6)]
    as "the next login reads 6: the add lost nothing the other session saved"
  account_store_support.stop(store)
}

pub fn a_refused_turn_in_adds_nothing_to_the_account_total_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let turn_in = fn(epoch, sequence, placed, adds) {
    turn_in_account_currencies(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence:,
      credits: 1000,
      credits_after: 1000,
      placed:,
      adds:,
    )
  }
  let #(first, _) = login_account_currencies(store:, account:, character_id:)
  let assert ForItems(store.TurnedIn(account_currencies: saved, ..)) =
    turn_in(first, 1, [], [#(6, 2)])
    as "the turn-in that gives the account 2 is saved"
  assert saved == [account_total(6, 2)]
  assert turn_in(first, 1, [], [#(6, 2)]) == ForItems(ItemsNotSaved)
    as "the same request sent twice is refused: its save sequence is already saved, and an additive reward is not paid twice"
  assert turn_in(first, 2, two_made(bag_index: 1), [#(6, 7)])
    == ForItems(SaveRefused(constraint: "character_item_one_per_slot"))
    as "a made stack on a taken slot is refused, and rolls its account change back"
  assert turn_in(first, 2, [], [#(6, 7), #(0, 1)])
    == ForItems(SaveRefused(constraint: "account_currency_type_is_positive"))
    as "a currency type the table refuses is refused by its constraint's name, and rolls back the change of the type before it"
  let #(second, found) =
    login_account_currencies(store:, account:, character_id:)
  assert found == [account_total(6, 2)]
    as "the total is as the one saved turn-in left it"
  assert turn_in(first, 1, [], [#(6, 9)]) == ForItems(ItemsNotSaved)
    as "a turn-in under the epoch of a login another login has replaced changes nothing"
  let #(third, found) =
    login_account_currencies(store:, account:, character_id:)
  assert third > second as "the last login raised the epoch"
  assert found == [account_total(6, 2)]
    as "and it added nothing to the account total"
  let assert ForItems(store.TurnedIn(account_currencies: saved, ..)) =
    turn_in(third, 1, [], [#(6, 9)])
    as "the same turn-in under the epoch of the login that holds the character is saved"
  assert saved == [account_total(6, 11)]
    as "the refused turn-ins took no save sequence and added nothing"
  account_store_support.stop(store)
}

pub fn two_characters_of_one_account_share_one_account_total_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, first, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let second =
    store.character_id(character_support.insert(
      pool: store.pool,
      account:,
      name: "Ef Gh",
      class_id: 4,
      path: 2,
    ))
  let stranger =
    account_store_support.insert_account(store:, login_name: "login-2")
  let strangers_character =
    store.character_id(character_support.insert(
      pool: store.pool,
      account: stranger,
      name: "Ij Kl",
      class_id: 4,
      path: 2,
    ))
  let #(epoch, _) =
    login_account_currencies(store:, account:, character_id: first)
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id: first,
      epoch:,
      sequence: 1,
      credits: 1000,
      credits_after: 1000,
      placed: [],
      adds: [#(6, 2), #(15, 100)],
    )
    as "the first character earns two account currencies"
  let #(epoch, found) =
    login_account_currencies(store:, account:, character_id: second)
  assert found == [account_total(6, 2), account_total(15, 100)]
    as "the second character of the account loads the totals the first earned"
  let assert ForItems(store.TurnedIn(account_currencies: answered, ..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id: second,
      epoch:,
      sequence: 1,
      credits: 0,
      credits_after: 0,
      placed: [],
      adds: [#(6, 1)],
    )
    as "the second character earns 1 more"
  assert answered == [account_total(6, 3)]
    as "the answer is the one total of the account"
  let #(_, found) =
    login_account_currencies(store:, account:, character_id: first)
  assert found == [account_total(6, 3), account_total(15, 100)]
    as "the first character loads the total the second one raised"
  let #(_, found) =
    login_account_currencies(
      store:,
      account: stranger,
      character_id: strangers_character,
    )
  assert found == [] as "a character of another account loads none of them"
  account_store_support.stop(store)
}

pub fn the_character_load_returns_the_account_totals_test() -> Nil {
  use <- owned_test.run(60_000)
  let database = database_support.new_database(on: database_support.shared())
  let store = account_store_support.start_store_in(database:, pool_size: 2)
  let #(account, character_id, _) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let #(epoch, found) =
    login_account_currencies(store:, account:, character_id:)
  assert found == []
    as "an account with no row holds nothing, and the load names no currency"
  let assert ForItems(store.TurnedIn(..)) =
    turn_in_account_currencies(
      store:,
      account:,
      character_id:,
      epoch:,
      sequence: 1,
      credits: 1000,
      credits_after: 1000,
      placed: [],
      adds: [#(18, 5000), #(6, 1), #(15, 100)],
    )
    as "the turn-in is saved"
  let #(_, found) = login_account_currencies(store:, account:, character_id:)
  assert found
    == [account_total(6, 1), account_total(15, 100), account_total(18, 5000)]
    as "the load names each currency the account has a row for, in ascending id, and none of the other currencies"
  account_store_support.stop(store)
  let restarted = account_store_support.start_store_in(database:, pool_size: 2)
  let #(_, found) =
    login_account_currencies(store: restarted, account:, character_id:)
  assert found
    == [account_total(6, 1), account_total(15, 100), account_total(18, 5000)]
    as "a new store on the same database loads the same totals"
  account_store_support.stop(restarted)
}

/// One `set_account_currency` row: the totals the account held before, what the request holds
/// and the answer, and every total the next login finds.
type AccountSetRow {
  AccountSetRow(
    name: String,
    stale: Bool,
    of_another_account: Bool,
    before: List(store.HeldAccountCurrency),
    account_currency_type_id: Int,
    held: Int,
    after: Int,
    answer: store.Answer,
    found: List(store.HeldAccountCurrency),
  )
}

pub fn set_account_currency_makes_or_sets_the_row_only_for_the_current_login_and_the_held_total_test() -> Nil {
  use <- owned_test.run(60_000)
  let other_type = account_total(6, 7)
  let nine_is_15 = [other_type, account_total(9, 15)]
  let largest = 9_223_372_036_854_775_807
  let set = fn(amount) { ForItems(store.CurrencySet(amount:)) }
  list.each(
    [
      AccountSetRow(
        name: "no row and held 0 makes it",
        stale: False,
        of_another_account: False,
        before: [other_type],
        account_currency_type_id: 9,
        held: 0,
        after: 60,
        answer: set(60),
        found: [other_type, account_total(9, 60)],
      ),
      AccountSetRow(
        name: "an existing row is set",
        stale: False,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: 60,
        answer: set(60),
        found: [other_type, account_total(9, 60)],
      ),
      AccountSetRow(
        name: "a lower total is set",
        stale: False,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: 5,
        answer: set(5),
        found: [other_type, account_total(9, 5)],
      ),
      AccountSetRow(
        name: "a total of 0 is set, and the row stays with 0",
        stale: False,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: 0,
        answer: set(0),
        found: [other_type, account_total(9, 0)],
      ),
      AccountSetRow(
        name: "the largest total the column holds is set",
        stale: False,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: largest,
        answer: set(largest),
        found: [other_type, account_total(9, largest)],
      ),
      AccountSetRow(
        name: "a held total that is not the saved one changes nothing",
        stale: False,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 14,
        after: 60,
        answer: ForItems(store.ItemsNotSaved),
        found: nine_is_15,
      ),
      AccountSetRow(
        name: "a held total above 0 for a currency with no row changes nothing",
        stale: False,
        of_another_account: False,
        before: [other_type],
        account_currency_type_id: 9,
        held: 15,
        after: 60,
        answer: ForItems(store.ItemsNotSaved),
        found: [other_type],
      ),
      AccountSetRow(
        name: "an older login's request changes nothing",
        stale: True,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: 60,
        answer: ForItems(store.ItemsNotSaved),
        found: nine_is_15,
      ),
      AccountSetRow(
        name: "a character of another account changes nothing",
        stale: False,
        of_another_account: True,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: 60,
        answer: ForItems(store.ItemsNotSaved),
        found: nine_is_15,
      ),
      AccountSetRow(
        name: "a type below 1 is refused by the table's check",
        stale: False,
        of_another_account: False,
        before: [other_type],
        account_currency_type_id: 0,
        held: 0,
        after: 1,
        answer: ForItems(store.SaveRefused(
          constraint: "account_currency_type_is_positive",
        )),
        found: [other_type],
      ),
      AccountSetRow(
        name: "a total below 0 is refused by the table's check",
        stale: False,
        of_another_account: False,
        before: nine_is_15,
        account_currency_type_id: 9,
        held: 15,
        after: -1,
        answer: ForItems(store.SaveRefused(
          constraint: "account_currency_amount_is_not_negative",
        )),
        found: nine_is_15,
      ),
    ],
    fn(row) {
      let store = account_store_support.start_store(pool_size: 2)
      let #(account, character_id, _) =
        account_store_support.holding_stacks(store:, stacks: [])
      let other_account =
        account_store_support.insert_account(store:, login_name: "login-2")
      let other_character =
        store.character_id(character_support.insert(
          pool: store.pool,
          account: other_account,
          name: "Ef Gh",
          class_id: 4,
          path: 2,
        ))
      let AccountId(account_number) = account
      let AccountId(other_number) = other_account
      let insert_total = fn(account_number, total: store.HeldAccountCurrency) {
        execute(
          store.pool,
          "insert into account_currency (account_id, account_currency_type_id, amount) values ("
            <> int.to_string(account_number)
            <> ", "
            <> int.to_string(total.account_currency_type_id)
            <> ", "
            <> int.to_string(total.amount)
            <> ")",
        )
      }
      list.each(row.before, insert_total(account_number, _))
      // Another account holds a total of the same currency the request names.
      let others = [account_total(9, 40)]
      list.each(others, insert_total(other_number, _))
      let #(stale, _) =
        login_account_currencies(store:, account:, character_id:)
      let #(epoch, _) =
        login_account_currencies(store:, account:, character_id:)
      let #(other_epoch, _) =
        login_account_currencies(
          store:,
          account: other_account,
          character_id: other_character,
        )
      let #(requested_character, requested_epoch) = case
        row.of_another_account,
        row.stale
      {
        True, _ -> #(other_character, other_epoch)
        False, True -> #(character_id, stale)
        False, False -> #(character_id, epoch)
      }
      assert account_store_support.ask(
          store:,
          request: Items(store.SetAccountCurrency(
            account_id: account,
            character_id: requested_character,
            session_epoch: character_support.epoch(requested_epoch),
            account_currency_type_id: row.account_currency_type_id,
            held: row.held,
            after: row.after,
          )),
        )
        == row.answer
        as row.name
      assert login_account_currencies(store:, account:, character_id:).1
        == row.found
        as { row.name <> ": what the next login finds" }
      assert login_account_currencies(
          store:,
          account: other_account,
          character_id: other_character,
        ).1
        == others
        as { row.name <> ": the other account's totals are as they were" }
      account_store_support.stop(store)
    },
  )
}

pub fn a_buy_back_makes_the_row_again_under_its_old_item_id_test() -> Nil {
  use <- owned_test.run(60_000)
  let store = account_store_support.start_store(pool_size: 2)
  let #(account, character_id, stacks) =
    account_store_support.holding_stacks(store:, stacks: [#(1, 10)])
  let assert [sold] = stacks
  let #(epoch, _) = account_store_support.login(store:, account:, character_id:)
  let buy_back = fn(held, cost, bag_index) {
    account_store_support.ask(
      store:,
      request: Items(
        store.BuyFromVendor(
          account_id: account,
          character_id:,
          session_epoch: character_support.epoch(epoch),
          currency_type_id: 1,
          held:,
          cost:,
          grow: [],
          make: [character_support.plain_stack(index: bag_index, count: 1)],
          item2_id: Item2Id(1139),
          reuse_item_guid: Some(sold.item_guid),
          satchel: [],
        ),
      ),
    )
  }
  assert sell(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      after: 1010,
      sold: [
        store.SoldStack(
          item_guid: sold.item_guid,
          location: 1,
          held_count: 10,
          sold_count: 10,
        ),
      ],
    )
    == sold_with_no_word(amount: 1010, guids: [sold.item_guid])
  // `opcode.0x111.guid`: the client takes a 0x111 with an id a 0x148 removed.
  let assert ForItems(store.Bought(amount: 1000, made: [back])) =
    buy_back(1010, 10, 0)
    as "the buy back is saved"
  assert back.item_guid == sold.item_guid
    as "the row is made again under the id it was sold with"
  let assert ForItems(store.Bought(made: [fresh], ..)) =
    buy(
      store:,
      account:,
      character_id:,
      epoch:,
      held: 1000,
      cost: 0,
      grow: [],
      make: [character_support.plain_stack(index: 3, count: 1)],
    )
    as "a purchase after the buy back is saved"
  assert fresh.item_guid > sold.item_guid
    as "a stack that is not a buy back gets a fresh id"
  assert buy_back(1000, 0, 4)
    == ForItems(SaveRefused(constraint: "character_item_pkey"))
    as "an id that is held is not given twice"
  // Read last: the read is a login, and a request of an earlier login is refused for that alone.
  let #(credits, items) =
    account_store_support.bought_state(store:, account:, character_id:)
  assert #(credits, list.filter(items, fn(item) { item.location == 1 }))
    == #(1000, [back, fresh])
    as "the refused buy back changed neither the credits nor the bag"
  account_store_support.stop(store)
}
