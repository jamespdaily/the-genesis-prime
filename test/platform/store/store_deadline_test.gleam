//// A store unit ends in Postgres before its asker's deadline: a unit whose statement waits
//// for a row lock that another transaction holds is cancelled by Postgres itself
//// (`set local statement_timeout`, from the time left to the deadline less a margin), so the
//// backend does not stay waiting after the asker has ended the worker. Expected values come
//// from these places.
//// - The asker ends a worker at its deadline and answers `NoAnswerInTime`; a worker that
////   answers `Unavailable` first leaves no backend waiting (`platform/store/worker.gleam`).
//// - A backend that waits for a lock shows in `pg_stat_activity` with wait_event_type `Lock`
////   (`load/load_wait_lock` `waiting`); a client that is gone does not end it while the lock
////   is held (`client_connection_check_interval` is 0).
//// - The holder's transaction is the test's own, on a pool of its own, so it is none of the
////   store's.
//// The asker here is the test: it waits for the answer, or for the deadline it gave the
//// worker by the node's monotonic clock, and then ends the worker as the asker does.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/character_ask.{
  type Outcome, Answered, EndedBeforeAnswer, NoAnswerInTime,
}
import genesis_prime/platform/service/service.{type Sent, ToWorker}
import genesis_prime/platform/socket/exchange
import genesis_prime/platform/step/deadline
import genesis_prime/platform/store/store.{
  type AccountId, type CharacterId, type SessionEpoch, AccountId,
  CharacterCreated, CreateCharacter, DeleteCharacter, FindAccount, ForLogin,
  ForMove, LoadCharacter, Login, NoSuchAccount, PlaceSaved, RenameCharacter,
  Schematics, Select, Unavailable, World,
}
import genesis_prime/platform/store/worker
import genesis_prime/root/server
import gleam/dynamic/decode
import gleam/erlang/process.{type Name, type Pid}
import gleam/list
import gleam/string
import load/load_wait_lock
import platform/readiness_support
import platform/store/account_store_support.{type Store}
import pog
import root/ask_support
import support/already_there
import support/character_support
import support/content_support
import support/database_support
import support/driven_time
import support/event_wait
import support/login_support
import support/table_lock_support
import tools/log_capture
import tools/owned_test

/// The time a held ask is given: the worker's limit is this less the margin, which
/// leaves the margin for the answer to reach the asker.
const within_ms = 2000

/// How long past the worker's deadline the test's own wait runs. The worker's limit ends
/// the statement before its deadline; this wait is long, so a slow answer on a loaded
/// host is not read as no answer.
const wait_past_deadline_ms = 10_000

/// A store on a database of its own, an account of it holding one character, and a pool of
/// two connections on the same database for the holder, with the pool's process and name, so
/// `stop_scene` ends it.
type Scene {
  Scene(
    store: Store,
    locks: pog.Connection,
    locks_pid: Pid,
    locks_name: Name(pog.Message),
    account: AccountId,
    character_id: CharacterId,
    epoch: SessionEpoch,
  )
}

/// A pool of two connections on the database for a holder, apart from the store's pool: its
/// process, its name and the connection.
fn lock_pool(
  shared shared: database_support.Shared,
  database database: String,
) -> #(Pid, Name(pog.Message), pog.Connection) {
  let name = process.new_name("lock_pool")
  let #(pid, connection) =
    content_support.start_pool(config: database_support.config(
      for: shared.settings,
      database:,
      pool_name: name,
      pool_size: 2,
    ))
  #(pid, name, connection)
}

fn scene() -> Scene {
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  let store = account_store_support.start_store_in(database:, pool_size: 3)
  let #(locks_pid, locks_name, locks) = lock_pool(shared:, database:)
  let account =
    account_store_support.insert_account(store:, login_name: "login-1")
  let assert CharacterCreated(character_id:) =
    account_store_support.create_holding(
      store:,
      account:,
      name: "Ab Cd",
      slots: 2,
      items: [],
    )
    as "the character was created"
  let epoch = account_store_support.login_epoch(store:, account:, character_id:)
  Scene(
    store:,
    locks:,
    locks_pid:,
    locks_name:,
    account:,
    character_id:,
    epoch:,
  )
}

/// Ends the scene: the locks in `held` (each releaser of a lock a test still holds) are
/// released first, so no holder commits on a closed socket, then the lock pool stops, then
/// the store.
fn stop_scene(scene scene: Scene, held held: List(fn() -> Nil)) -> Nil {
  list.each(held, fn(release) { release() })
  stop_lock_pool(scene.locks_pid)
  account_store_support.stop(scene.store)
}

/// Stops a lock pool that `lock_pool` started, unlinked first so the test does not die of
/// it. A pool already dead is not an error: the stop of a dead process finds no process.
fn stop_lock_pool(pool: Pid) -> Nil {
  process.unlink(pool)
  let _reason = ask_support.stop_tree(pool)
  Nil
}

/// What a test sees of an ask: how it ended, and how many backends of the database waited
/// for a lock when it ended.
type Observed {
  Observed(asked: Outcome, waiting: Int)
}

/// The asker's wait for an ask that `send` makes, handing it the reply: the answer or the
/// worker's end if one comes before `wait_ms` from now has passed, else the end of the time,
/// which ends the worker with `shutdown` as the asker does. The wait looks at the node's clock
/// every millisecond.
fn asked_by(
  send send: fn(fn(store.Answer) -> Nil) -> Result(Sent, Nil),
  wait_ms wait_ms: Int,
) -> Outcome {
  let started_ms = ask_support.monotonic_ms()
  let replies = process.new_subject()
  let assert Ok(ToWorker(pid)) =
    send(fn(answer) { process.send(replies, answer) })
    as "the store started a worker"
  let selector =
    process.new_selector()
    |> process.select_map(replies, Answered)
    |> process.select_specific_monitor(process.monitor(pid), fn(_down) {
      EndedBeforeAnswer
    })
  let outcome = process.new_subject()
  event_wait.until("the answer, or the end of the asker's time", fn() {
    case
      already_there.look_selected(
        from: selector,
        because: "the wait looks again every millisecond, so a message that has not arrived yet is found by a later look",
      )
    {
      Ok(asked) -> {
        process.send(outcome, asked)
        True
      }
      Error(Nil) -> ask_support.monotonic_ms() >= started_ms + wait_ms
    }
  })
  case
    already_there.look(
      from: outcome,
      because: "the wait sent what it took from the mailbox before it ended",
    )
  {
    Ok(asked) -> asked
    Error(Nil) -> {
      process.send_abnormal_exit(pid, "shutdown")
      NoAnswerInTime
    }
  }
}

/// The asker's wait for the store's answer to `request`, given the deadline `within_ms` from
/// now.
fn asked_within(
  store store: Store,
  request request: store.Request,
  within_ms within_ms: Int,
  wait_ms wait_ms: Int,
) -> Outcome {
  asked_by(
    send: fn(reply) {
      worker.ask(
        store.name,
        request,
        account_store_support.ends_in(within_ms:),
        reply,
      )
    },
    wait_ms:,
  )
}

/// A transaction of the test that holds the row lock of the character, until the release.
fn hold_character(scene scene: Scene) -> fn() -> Nil {
  load_wait_lock.hold(pool: scene.locks, character_ids: [
    store.character_id_number(scene.character_id),
  ])
}

/// A transaction of the test that holds the account's row lock, which a create waits for.
fn hold_account(scene scene: Scene) -> fn() -> Nil {
  let AccountId(account_number) = scene.account
  let lock =
    table_lock_support.hold_open(pool: scene.locks, work: fn(connection) {
      let assert Ok(_) =
        pog.query(
          "select account_id from account where account_id = $1 for update",
        )
        |> pog.parameter(pog.int(account_number))
        |> pog.execute(connection)
        as "the account's row was locked"
      Nil
    })
  fn() { table_lock_support.release_lock(lock) }
}

/// The request asked while `hold` keeps its row, as the asker asks it: the observation is
/// taken at the end of the ask while the holder still holds, then the holder commits.
fn asked_behind(
  scene scene: Scene,
  hold hold: fn(Scene) -> fn() -> Nil,
  request request: store.Request,
) -> Observed {
  let release = hold(scene)
  let asked =
    asked_within(
      store: scene.store,
      request:,
      within_ms:,
      wait_ms: within_ms + wait_past_deadline_ms,
    )
  let waiting = load_wait_lock.waiting(pool: scene.locks)
  release()
  Observed(asked:, waiting:)
}

/// Every character row and account row as text, so a unit that wrote changes it.
fn rows(scene scene: Scene) -> String {
  let assert Ok(returned) =
    pog.query(
      "select coalesce((select string_agg(to_jsonb(c)::text, ',' order by character_id) from character c), '') || '|' || coalesce((select string_agg(to_jsonb(a)::text, ',' order by account_id) from account a), '')",
    )
    |> pog.returning(decode.at([0], decode.string))
    |> pog.execute(scene.locks)
    as "the rows were read"
  let assert [text] = returned.rows as "the read gives one row"
  text
}

/// Asserts the three things a unit behind a held row must show: the worker answered
/// `Unavailable` itself (the wait runs well past its deadline, so an answer that came only
/// from the asker's end would be `NoAnswerInTime`), no backend waited for the lock while the
/// holder still held it, and the rows are as they were once it committed.
fn assert_ended_in_the_database(
  scene scene: Scene,
  path path: String,
  hold hold: fn(Scene) -> fn() -> Nil,
  request request: store.Request,
) -> Nil {
  let before = rows(scene:)
  let observed = asked_behind(scene:, hold:, request:)
  assert observed.asked == Answered(Unavailable)
    as {
      path <> ": the worker answers Unavailable itself at the end of its limit"
    }
  assert observed.waiting == 0
    as {
      path <> ": no backend waits for the lock while the holder still holds it"
    }
  assert rows(scene:) == before
    as { path <> ": the rows are unchanged after the holder commits" }
}

/// A save of the character's place, which a row that is not held lets through.
fn save_a_place(scene scene: Scene) -> store.Request {
  account_store_support.save_at_a_spot(
    account: scene.account,
    character_id: store.character_id_number(scene.character_id),
    epoch: scene.epoch,
    sequence: 1,
    saved_at_unix_ms: 0,
    rest_experience: 0,
    path_experience: character_support.no_path_experience,
  )
}

fn learn_a_recipe(scene scene: Scene) -> store.Request {
  Schematics(store.LearnSchematic(
    account_id: scene.account,
    character_id: scene.character_id,
    session_epoch: scene.epoch,
    tradeskill_schematic2_id: 1,
  ))
}

pub fn a_save_behind_a_held_character_ends_in_the_database_before_the_deadline_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  assert_ended_in_the_database(
    scene:,
    path: "a place save",
    hold: hold_character,
    request: save_a_place(scene:),
  )
  stop_scene(scene:, held: [])
}

pub fn every_store_write_behind_a_held_row_ends_before_the_deadline_test() -> Nil {
  use <- owned_test.run(120_000)
  let scene = scene()
  // `locked`: a learned recipe, one statement after the character's row lock.
  assert_ended_in_the_database(
    scene:,
    path: "locked (a learned recipe)",
    hold: hold_character,
    request: learn_a_recipe(scene:),
  )
  // `turn_in_quest` opens its own transaction.
  assert_ended_in_the_database(
    scene:,
    path: "turn_in_quest",
    hold: hold_character,
    request: account_store_support.turn_in_request(
      account: scene.account,
      character_id: scene.character_id,
      epoch: store.session_epoch_number(scene.epoch),
      sequence: 1,
      quests: [],
      action_sets: limited_action_set.rows(saved: limited_action_set.none()),
      credits_held: 1000,
      credits_after: 1000,
      currencies: [],
      placed: [],
      reputations: [],
      account_currencies: [],
      achievements: [],
      path_experience: character_support.no_path_experience,
    ),
  )
  // `load_character` raises the epoch under the character's row lock.
  assert_ended_in_the_database(
    scene:,
    path: "load_character",
    hold: hold_character,
    request: World(LoadCharacter(scene.account, scene.character_id, 0)),
  )
  // `create_character` takes the account's row lock.
  assert_ended_in_the_database(
    scene:,
    path: "create_character (the account held)",
    hold: hold_account,
    request: Select(CreateCharacter(
      account_id: scene.account,
      character: account_store_support.a_new_character("Cd Ef"),
      character_slots: 2,
      saved_at_unix_ms: 0,
    )),
  )
  // `rename_character` and `delete_character` are one statement each, in a unit.
  character_support.mark_for_rename(pool: scene.store.pool, name: "Ab Cd")
  assert_ended_in_the_database(
    scene:,
    path: "rename_character",
    hold: hold_character,
    request: Select(RenameCharacter(scene.account, scene.character_id, "Gh Ij")),
  )
  assert_ended_in_the_database(
    scene:,
    path: "delete_character",
    hold: hold_character,
    request: Select(DeleteCharacter(scene.account, scene.character_id)),
  )
  stop_scene(scene:, held: [])
}

pub fn the_time_left_for_a_unit_is_the_deadline_less_the_smaller_of_the_margin_and_half_the_time_test() -> Nil {
  use <- owned_test.run(10_000)
  // The deadline is the moment the asker ends the worker: 5,000 ms on, 500 ms of margin.
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 5000, margin_ms: 500)
    == Ok(4500)
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 9000, margin_ms: 500)
    == Ok(500)
  // Under 1,000 ms left the margin is half of it, so a short final save still runs.
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 9499, margin_ms: 500)
    == Ok(251)
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 9900, margin_ms: 500)
    == Ok(50)
  // One millisecond is the least there is to give.
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 9999, margin_ms: 500)
    == Ok(1)
  // Never 0, which would turn the limit off.
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 10_000, margin_ms: 500)
    == Error(Nil)
  // A deadline that has passed.
  assert worker.time_left_ms(ends_at_ms: 10_000, now_ms: 12_000, margin_ms: 500)
    == Error(Nil)
  // A moment too far on for Postgres's limit is given as its largest limit, 2^31 - 1 ms.
  assert worker.time_left_ms(
      ends_at_ms: 1_000_000_000_000,
      now_ms: 0,
      margin_ms: 500,
    )
    == Ok(2_147_483_647)
}

pub fn an_ask_with_no_time_left_answers_unavailable_without_a_statement_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  let before = rows(scene:)
  // The deadline passed a second ago. The row is not held, so a statement would save the
  // place and answer it saved.
  let answer =
    account_store_support.ask_within(
      store: scene.store,
      request: save_a_place(scene:),
      within_ms: -1000,
    )
  assert answer == Unavailable
    as "an ask whose time has passed is answered Unavailable"
  assert rows(scene:) == before
    as "no statement of the save ran: the rows are as they were"
  stop_scene(scene:, held: [])
}

pub fn an_ask_given_the_deadline_as_the_directory_gives_it_is_answered_by_the_store_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  // The directory (`root/server.gleam` `directory`, called by `step/asking.gleam` `start`)
  // gives the worker the ask's deadline as a moment on the node's monotonic clock, 5 s from
  // now here, which is the time `real_deadline` gives a connection's ask. The row is not
  // held, so the save is stored and answered.
  let #(sent, answer) =
    ask_support.ask_and_wait(send: fn(reply) {
      worker.ask(
        scene.store.name,
        save_a_place(scene:),
        account_store_support.ends_in(within_ms: 5000),
        reply,
      )
    })
  let assert ToWorker(_) = sent as "the store started a worker"
  assert answer == ForMove(PlaceSaved)
    as "an ask whose deadline is 5 s ahead on the node's clock has time left and is stored"
  stop_scene(scene:, held: [])
}

pub fn a_statement_timeout_answers_unavailable_not_a_crash_test() -> Nil {
  use <- owned_test.run(60_000)
  let shared = database_support.shared()
  let database = database_support.new_database(on: shared)
  // Every connection of the pool ends a statement after 300 ms, as a unit's own limit does.
  let config =
    database_support.config(
      for: shared.settings,
      database:,
      pool_name: process.new_name("account_pool"),
      pool_size: 3,
    )
    |> pog.connection_parameter("statement_timeout", "300")
  let store = account_store_support.start_store_on(config)
  readiness_support.await(tree: store.tree, store: store.name)
  let #(locks_pid, _locks_name, locks) = lock_pool(shared:, database:)
  // A table lock makes the login's read of the account wait, until the 300 ms end it.
  let held = table_lock_support.lock_table(pool: locks, table: "account")
  let asked =
    asked_within(
      store:,
      request: Login(FindAccount(login_name: "login-none")),
      within_ms: 5000,
      wait_ms: 5000,
    )
  table_lock_support.release_lock(held)
  stop_lock_pool(locks_pid)
  assert asked == Answered(Unavailable)
    as "Postgres's statement timeout (57014) is answered Unavailable, and the worker does not crash"
  assert account_store_support.ask(
      store:,
      request: Login(FindAccount(login_name: "login-none")),
    )
    == ForLogin(NoSuchAccount)
    as "the store goes on answering after it"
  account_store_support.stop(store)
}

/// The log lines, from `log_capture.start_all`, that name the lock pool `name`, which only a
/// pool of this scene is called.
fn naming_the_pool(
  lines lines: process.Subject(#(String, String, List(#(String, String)))),
  name name: Name(pog.Message),
) -> List(String) {
  let pool = atom_text(name)
  already_there.drained(
    lines,
    because: "a crash of the pool is logged in the dying process, before the stop's DOWN was taken",
  )
  |> list.filter(fn(line) {
    string.contains(line.1, pool)
    || list.any(line.2, fn(pair) { string.contains(pair.1, pool) })
  })
  |> list.map(fn(line) { line.1 })
}

@external(erlang, "erlang", "atom_to_binary")
fn atom_text(name: Name(pog.Message)) -> String

pub fn the_deadline_tests_leave_no_lock_pool_running_test() -> Nil {
  use <- owned_test.run(60_000)
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let scene = scene()
  assert process.named(scene.locks_name) != Error(Nil)
    as "the scene's lock pool runs while the scene does"
  stop_scene(scene:, held: [])
  log_capture.stop(capture)
  assert process.named(scene.locks_name) == Error(Nil)
    as "no process is registered as the scene's lock pool once the scene is stopped"
  assert naming_the_pool(lines:, name: scene.locks_name) == []
    as "no error or crash report names the lock pool"
}

pub fn a_scene_stopped_with_its_lock_held_does_not_crash_the_store_test() -> Nil {
  use <- owned_test.run(60_000)
  let lines = process.new_subject()
  let capture = log_capture.start_all(into: lines)
  let scene = scene()
  let release = hold_character(scene:)
  stop_scene(scene:, held: [release])
  log_capture.stop(capture)
  assert process.named(scene.locks_name) == Error(Nil)
    as "no process is registered as the scene's lock pool once the scene is stopped"
  assert naming_the_pool(lines:, name: scene.locks_name) == []
    as "the lock was released before the pool stopped, so its commit found an open socket and no crash report names the pool"
}

pub fn the_directory_hands_the_store_a_deadline_the_store_accepts_test() -> Nil {
  use <- owned_test.run(60_000)
  let scene = scene()
  // The directory of the server's own code (`server.directory`), over the settings the
  // server starts with and the scene's store, as `asking.start` calls it: given a deadline made
  // from a duration of 2000 ms, it gives the store's worker a moment a unit can run to. A
  // duration taken as a moment would leave no time (`worker.time_left_ms`) or more than
  // Postgres's largest limit, 2^31 - 1 ms (error 22023), and the unit would end before
  // an answer.
  let directory =
    server.directory(
      server.Settings(
        ..login_support.servers_settings_on(time: driven_time.new()),
        store: scene.store.name,
      ),
    )
  let asked =
    asked_by(
      send: fn(reply) {
        directory(
          exchange.AskStore(request: save_a_place(scene:)),
          deadline.ending_within(
            within_ms: 2000,
            now_ms: ask_support.monotonic_ms(),
          ),
          fn(answer) {
            let assert exchange.FromStore(answer) = answer
              as "the store's answer is wrapped as the store's"
            reply(answer)
          },
        )
      },
      wait_ms: 10_000,
    )
  assert asked == Answered(ForMove(PlaceSaved))
    as "the store answered the save, not EndedBeforeAnswer"
  stop_scene(scene:, held: [])
}
