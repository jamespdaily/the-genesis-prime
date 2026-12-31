//// What the database test helper shares across a test run: where the Postgres
//// server is, one template database migrated from `priv/migrations` by
//// `scripts/data/apply_migrations.sh` (the script `./check` and the play database use
//// too, so a database a test makes is migrated and recorded the one way), one
//// administration pool, and a watcher that drops what the run made when the
//// VM ends however it ends, except when it is killed with its process group
//// and the watcher with it: the next run's `sweep` drops what that run left.

import envoy
import genesis_prime/platform/step/runtime
import gleam/bool
import gleam/dynamic.{type Dynamic}
import gleam/dynamic/decode
import gleam/erlang/process.{type Name}
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/string
import pog
import root/ask_support
import simplifile
import tools/open_wait

/// Where the Postgres server is. Read from PGHOST, PGPORT, PGUSER and
/// PGPASSWORD with the defaults `./check` uses: the socket directory /tmp,
/// port 5433 and user postgres. A socket directory is reached over TCP at
/// PGTCPHOST (default ::1), because pog connects over TCP only.
pub type Settings {
  Settings(
    host: String,
    tcp_host: String,
    port: Int,
    user: String,
    password: Option(String),
  )
}

/// What one run of the test suite owns in Postgres. `run` begins the name of
/// every database the run creates, `template` is the migrated template and `admin` is a pool on
/// the `postgres` database for creating and dropping.
pub type Shared {
  Shared(
    settings: Settings,
    run: String,
    template: String,
    admin: pog.Connection,
    sweeper: process.Pid,
  )
}

/// A program that did not run or did not end well, with what it printed.
pub type CommandFailed {
  CommandFailed(output: String)
}

/// A shared start that did not end with a value, and why: how its worker ended, as Erlang
/// writes the exit reason.
pub type StartFailed {
  StartFailed(cause: String)
}

/// Reads the server's address from the environment.
pub fn settings() -> Settings {
  let host = result.unwrap(envoy.get("PGHOST"), "/tmp")
  let tcp_host = case string.starts_with(host, "/") {
    True -> result.unwrap(envoy.get("PGTCPHOST"), "::1")
    False -> host
  }
  let port =
    envoy.get("PGPORT")
    |> result.try(int.parse)
    |> result.unwrap(5433)
  Settings(
    host:,
    tcp_host:,
    port:,
    user: result.unwrap(envoy.get("PGUSER"), "postgres"),
    password: option.from_result(envoy.get("PGPASSWORD")),
  )
}

/// The configuration of a pool of `pool_size` connections to one database.
/// Waiting for a connection is allowed to take seconds, so a busy run queues
/// instead of dropping a request.
pub fn config(
  for settings: Settings,
  database database: String,
  pool_name pool_name: Name(pog.Message),
  pool_size pool_size: Int,
) -> pog.Config {
  pog.default_config(pool_name)
  |> connect_to(settings, database:)
  |> pog.pool_size(pool_size)
  |> pog.queue_target(5000)
  |> pog.queue_interval(10_000)
}

/// The pool configuration with a short queue, for a test that takes its database away: an ask
/// with no connection to take is refused within a few hundred milliseconds, not after the 5 s
/// target of `config`.
pub fn refusing_soon(pool: pog.Config) -> pog.Config {
  pool |> pog.queue_target(50) |> pog.queue_interval(100)
}

/// The pool configuration with its connection part set to the Postgres server
/// `settings` describe and the database: host, port, database, user, password
/// and internet protocol. The pool's sizes are the configuration's own.
pub fn connect_to(
  config config: pog.Config,
  settings settings: Settings,
  database database: String,
) -> pog.Config {
  let ip_version = case string.contains(settings.tcp_host, ":") {
    True -> pog.Ipv6
    False -> pog.Ipv4
  }
  config
  |> pog.host(settings.tcp_host)
  |> pog.port(settings.port)
  |> pog.database(database)
  |> pog.user(settings.user)
  |> pog.password(settings.password)
  |> pog.ip_version(ip_version)
}

/// The run's shared state, made by the first caller and the same for every
/// later one. The template is built from `priv/migrations/*.sql` in name order, recorded.
pub fn shared() -> Shared {
  once("shared", fn() {
    case start_for_the_run(create_shared) {
      Ok(shared) -> shared
      Error(StartFailed(cause)) ->
        panic as { "the run's shared database state did not start: " <> cause }
    }
  })
}

/// Runs one statement as the administrator, on the `postgres` database.
pub fn execute(
  on shared: Shared,
  sql sql: String,
) -> Result(Nil, pog.QueryError) {
  open_wait.named("the database's answer to a statement", fn() {
    pog.query(sql)
    |> pog.timeout(ask_support.beyond_the_test_ms)
    |> pog.execute(on: shared.admin)
    |> result.replace(Nil)
  })
}

/// A database of its own for one test: a copy of the migrated template, with
/// a name no other test has, and the settings the template carries (a copy made with
/// `template` alone does not keep them, and the tables are found through its `search_path`).
/// The run's watcher drops it when the VM ends.
pub fn new_database(on shared: Shared) -> String {
  let name = unused_name(on: shared)
  copy_of_template(on: shared, name:)
  name
}

/// Makes the database `name`, which `unused_name` gave, as `new_database` makes its copy.
pub fn copy_of_template(on shared: Shared, name name: String) -> Nil {
  create_database(
    on: shared,
    name:,
    options: "template \"" <> shared.template <> "\"",
  )
  list.each(
    settings_statements(of: shared.template, for: name, on: shared),
    fn(sql) {
      let assert Ok(Nil) = execute(on: shared, sql:)
        as "a setting of the template was not copied"
      Nil
    },
  )
}

/// The statements that give the database `copy` the settings `source` carries
/// (`scripts/data/database_settings.sh` prints them), one each.
pub fn settings_statements(
  of source: String,
  for copy: String,
  on shared: Shared,
) -> List(String) {
  let assert Ok(printed) =
    run_command(
      "bash",
      ["scripts/data/database_settings.sh", source, copy],
      psql_environment(shared.settings),
    )
    as "the settings were not read"
  printed
  |> string.split("\n")
  |> list.map(string.trim)
  |> list.filter(fn(line) { line != "" })
}

/// A migrated database of its own for one test, made with `template0`, the
/// libc locale provider and the given LC_COLLATE and LC_CTYPE (as
/// `createdb --locale` sets both), so a test can show what the schema does on
/// a locale other than the server's. The run's watcher drops it when the VM
/// ends.
pub fn new_database_with_locale(
  on shared: Shared,
  locale locale: String,
) -> String {
  let name =
    new_empty_database(
      on: shared,
      options: "template template0 encoding 'UTF8' locale_provider libc lc_collate '"
        <> locale
        <> "' lc_ctype '"
        <> locale
        <> "'",
    )
  let assert Ok(_) =
    migrate(with: shared.settings, database: name, arguments: [
      without_places,
    ])
    as "the migrations did not apply to the database"
  name
}

/// A database of its own made with `options` after its name in `create
/// database` (a template, a locale, or nothing for the server's default
/// template). The run's watcher drops it when the VM ends.
pub fn new_empty_database(
  on shared: Shared,
  options options: String,
) -> String {
  let name = unused_name(on: shared)
  create_database(on: shared, name:, options:)
  name
}

/// A database name no other test has, for a database the test makes later with
/// `create_database`.
pub fn unused_name(on shared: Shared) -> String {
  shared.run <> "_" <> int.to_string(runtime.unique_id())
}

/// Makes the database `name`, which `unused_name` gave, with `options` after
/// its name in `create database`. The run's watcher drops it when the VM ends.
pub fn create_database(
  on shared: Shared,
  name name: String,
  options options: String,
) -> Nil {
  let assert Ok(Nil) =
    execute(on: shared, sql: "create database \"" <> name <> "\" " <> options)
    as "a database was not made"
  Nil
}

/// Runs `scripts/data/apply_migrations.sh` on the database, with `arguments` before the
/// database's name, as the script is run from a shell.
pub fn migrate(
  with settings: Settings,
  database database: String,
  arguments arguments: List(String),
) -> Result(String, CommandFailed) {
  run_command(
    "bash",
    ["scripts/data/apply_migrations.sh", ..list.append(arguments, [database])],
    psql_environment(settings),
  )
}

/// The argument with which the script applies the migrations alone. The template holds no
/// place, so that a test of a rule reads no content it did not ask for.
pub const without_places = "--without-places"

/// The folder of the place files, one for each place (scripts/data/apply_migrations.sh).
pub const places_folder = "priv/places"

/// The names of the place files, in name order.
pub fn place_names() -> List(String) {
  list.map(sql_files(places_folder), string.drop_end(_, 4))
}

/// The names of the `.sql` files directly in the folder, in name order.
fn sql_files(folder: String) -> List(String) {
  let assert Ok(names) = simplifile.read_directory(folder)
    as { "the folder " <> folder }
  names
  |> list.filter(string.ends_with(_, ".sql"))
  |> list.sort(string.compare)
}

/// A database of its own for one test that holds every place too, as a server finds its own.
pub fn new_database_with_places(on shared: Shared) -> String {
  let database = new_database(on: shared)
  apply_places(with: shared.settings, database:)
  database
}

/// Applies the place files to a database that holds none of them, as the play server's are.
pub fn apply_places(with settings: Settings, database database: String) -> Nil {
  let assert Ok(_) = migrate(with: settings, database:, arguments: [])
    as "the place files did not apply to the database"
  Nil
}

/// The files of `priv/migrations`, each its name and its text, in name order: the `extra` of
/// `migrate_over` for a test that applies some of them, and the rest later.
pub fn migration_files() -> List(#(String, String)) {
  let folder = "priv/migrations"
  sql_files(folder)
  |> list.map(fn(name) {
    let assert Ok(text) = simplifile.read(folder <> "/" <> name)
      as "a migration file"
    #(name, text)
  })
}

/// A database of its own that holds every migration file before the one whose name ends
/// `_<called>.sql`, applied and recorded as the script does, and none from it on: the state a
/// database is in when the next file is applied. `migrate` then applies that file and the rest.
/// Panics when no file has that name.
pub fn database_before_migration(
  on shared: Shared,
  called called: String,
) -> String {
  let through = migration_files_through(called:)
  let database = new_empty_database(on: shared, options: "")
  let assert Ok(_) =
    migrate_over(
      shared:,
      database:,
      extra: list.take(through, list.length(through) - 1),
    )
    as "the files before it applied"
  database
}

/// The files of `priv/migrations` up to and including the one whose name ends `_<called>.sql`:
/// the `extra` of `migrate_over` for a test that applies those and none of the later ones.
/// Panics when no file has that name.
pub fn migration_files_through(
  called called: String,
) -> List(#(String, String)) {
  let files = migration_files()
  let assert Ok(#(last, _)) =
    list.find(files, fn(file) {
      string.ends_with(file.0, "_" <> called <> ".sql")
    })
    as "a migration file with that name"
  let #(before, from) = list.split_while(files, fn(file) { file.0 != last })
  list.append(before, list.take(from, 1))
}

/// Runs a copy of the script on `database` beside a folder of migration files: the real first
/// one, which makes `schema_migration`, and `extra`, each a path under the folder and the
/// file's text. It applies no place (`apply_in_copy`). Gives what the script printed, or what
/// it printed when it failed. A database that holds rows before a later file is applied is
/// made by two calls with the earlier files and then the later ones.
pub fn migrate_over(
  shared shared: Shared,
  database database: String,
  extra extra: List(#(String, String)),
) -> Result(String, CommandFailed) {
  apply_in_copy(
    shared:,
    database:,
    migrations: extra,
    places: option.None,
    arguments: [without_places],
  )
}

/// Runs a copy of the script on `database`, with `arguments` before the database's name,
/// beside the real first migration file, `migrations` and, where `places` is given, a folder
/// of place files that holds them: each a path under its folder and the file's text. The
/// script reads its two folders from the folder two levels above it, so the copy is the
/// script, the file it sources and the folders in a folder of their own, one for each call,
/// removed afterwards.
pub fn apply_in_copy(
  shared shared: Shared,
  database database: String,
  migrations migrations: List(#(String, String)),
  places places: Option(List(#(String, String))),
  arguments arguments: List(String),
) -> Result(String, CommandFailed) {
  let folder =
    "build/apply_migrations_"
    <> database
    <> "_"
    <> int.to_string(runtime.unique_id())
  list.each(["/scripts/data", "/scripts/setup", "/priv/migrations"], fn(made) {
    let assert Ok(Nil) = simplifile.create_directory_all(folder <> made)
      as "a folder of the copy"
  })
  list.each(
    [
      "scripts/data/apply_migrations.sh",
      "scripts/setup/sha256.sh",
      "priv/migrations/0000_schema_migration.sql",
    ],
    fn(file) {
      let assert Ok(Nil) = simplifile.copy_file(file, folder <> "/" <> file)
        as "a file copied"
    },
  )
  write_files(folder <> "/priv/migrations", migrations)
  case places {
    option.None -> Nil
    option.Some(files) -> {
      let assert Ok(Nil) =
        simplifile.create_directory_all(folder <> "/" <> places_folder)
        as "the copy's folder of place files"
      write_files(folder <> "/" <> places_folder, files)
    }
  }
  let result =
    run_command(
      "bash",
      [
        folder <> "/scripts/data/apply_migrations.sh",
        ..list.append(arguments, [database])
      ],
      psql_environment(shared.settings),
    )
  let assert Ok(Nil) = simplifile.delete(folder) as "the copy removed"
  result
}

/// Writes each file, a path under `folder` and the file's text.
fn write_files(folder: String, files: List(#(String, String))) -> Nil {
  list.each(files, fn(file) {
    let path = folder <> "/" <> file.0
    let assert Ok(Nil) = simplifile.create_directory_all(parent_of(path))
      as "the file's folder"
    let assert Ok(Nil) = simplifile.write(path, file.1) as "a file written"
  })
}

/// The folder a path is in.
fn parent_of(path: String) -> String {
  let assert Ok(#(_file, parent)) =
    path |> string.reverse |> string.split_once("/")
    as "a path with a folder"
  string.reverse(parent)
}

/// Drops the databases that runs which ended left behind: those named
/// `genesis_test_<pid>_...` whose pid no program on this machine holds. A run
/// killed with its process group takes its watcher with it, so nothing else
/// would drop them. A pid held by any program is kept, because its run may be
/// going in another worktree. Gives how many databases it found abandoned.
pub fn sweep(on shared: Shared) -> Int {
  let assert Ok(listed) =
    psql(with: shared.settings, database: "postgres", arguments: [
      "-At",
      "-c",
      "select datname from pg_database where datname like 'genesis\\_test\\_%'",
    ])
    as "the list of databases was not read"
  let assert Ok(programs) = run_command("ps", ["-A", "-o", "pid="], [])
    as "the running programs were not listed"
  let live_pids =
    string.split(programs, "\n")
    |> list.filter_map(fn(line) { int.parse(string.trim(line)) })
  let names =
    string.split(listed, "\n")
    |> list.map(string.trim)
    |> abandoned(live_pids:)
  list.each(names, drop_abandoned(on: shared, name: _))
  list.length(names)
}

/// The sweep, with a notice that says how many databases it swept and how long it took, so a
/// reader of a run's log sees its cost apart from the template's build. It runs beside the tests
/// (`build_shared`), so a crash of it only logs, and the next run's sweep drops what it left.
pub fn sweep_and_log(shared: Shared) -> Nil {
  let started = runtime.now().monotonic_ms
  let swept = sweep(on: shared)
  let took = runtime.now().monotonic_ms - started
  notice("~ts", [
    "swept "
    <> int.to_string(swept)
    <> " databases in "
    <> int.to_string(took)
    <> " ms",
  ])
  Nil
}

/// Writes a line to Erlang's logger at the notice level, the level the build's own line uses.
@external(erlang, "logger", "notice")
fn notice(format: String, arguments: List(String)) -> Dynamic

/// Of these database names, those of runs that ended: named
/// `genesis_test_<pid>_<rest>`, with a plain positive pid that is not in
/// `live_pids`. Any other name is not a run's, so it is never chosen.
pub fn abandoned(
  names names: List(String),
  live_pids live_pids: List(Int),
) -> List(String) {
  list.filter(names, fn(name) {
    case run_pid(name) {
      Ok(pid) -> !list.contains(live_pids, pid)
      Error(Nil) -> False
    }
  })
}

/// The pid in a run's database name, or an error for a name that is not a
/// run's.
fn run_pid(name: String) -> Result(Int, Nil) {
  case name {
    "genesis_test_" <> rest -> {
      use #(text, after) <- result.try(string.split_once(rest, "_"))
      use pid <- result.try(int.parse(text))
      case pid > 0 && int.to_string(pid) == text && after != "" {
        True -> Ok(pid)
        False -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

/// Drops one database of a run that ended. A run that started at the same
/// moment may be dropping the same database, so a failed drop is only a
/// failure when the database is still there.
fn drop_abandoned(on shared: Shared, name name: String) -> Nil {
  let dropped =
    execute(
      on: shared,
      sql: "drop database if exists \""
        <> string.replace(name, "\"", "\"\"")
        <> "\" with (force)",
    )
  use <- bool.guard(when: result.is_ok(dropped), return: Nil)
  case database_exists(on: shared, name:) {
    False -> Nil
    True ->
      panic as { "a database of a run that ended was not dropped: " <> name }
  }
}

/// Whether the server holds a database called `name`.
pub fn database_exists(on shared: Shared, name name: String) -> Bool {
  let assert Ok(output) =
    psql(with: shared.settings, database: "postgres", arguments: [
      "-At",
      "-c",
      "select count(*) from pg_database where datname = '"
        <> string.replace(name, "'", "''")
        <> "'",
    ])
    as "the list of databases was not read"
  string.trim(output) == "1"
}

/// Returns once the sweep that `build_shared` started for this run has ended, at once when it has
/// ended already. A test that counts the abandoned databases it made waits here first, because the
/// run's own sweep would otherwise drop them before the test's sweep lists them.
pub fn wait_for_the_runs_sweep(on shared: Shared) -> Nil {
  process.new_selector()
  |> process.select_specific_monitor(process.monitor(shared.sweeper), fn(_down) {
    Nil
  })
  |> open_wait.selected(what: "the run's sweep to end")
}

/// The Postgres backends open on `database`, in order.
pub fn backends(on shared: Shared, database database: String) -> List(Int) {
  let assert Ok(pog.Returned(rows:, ..)) =
    pog.query(
      "select pid from pg_stat_activity where datname = $1 order by pid",
    )
    |> pog.parameter(pog.text(database))
    |> pog.returning(decode.at([0], decode.int))
    |> pog.execute(shared.admin)
    as "Postgres lists the backends"
  rows
}

/// Runs `work` in a process that lives as long as the VM and is linked to
/// nothing, so a pool the work starts outlives the test that asked. Gives what
/// the work returned, or why the process ended when the work crashes.
pub fn start_for_the_run(work: fn() -> a) -> Result(a, StartFailed) {
  let reply = process.new_subject()
  let ready = process.new_subject()
  // The worker holds its work back until the monitor exists: a monitor set on
  // a process that already ended reports no process, not the crash.
  let worker =
    process.spawn_unlinked(fn() {
      let go = process.new_subject()
      process.send(ready, go)
      process.receive_forever(go)
      process.send(reply, work())
      process.sleep_forever()
    })
  let go = process.receive_forever(ready)
  let monitor = process.monitor(worker)
  process.send(go, Nil)
  process.new_selector()
  |> process.select_map(reply, Ok)
  |> process.select_specific_monitor(monitor, fn(down) {
    Error(StartFailed(runtime.describe_exit(runtime.down_reason(down))))
  })
  |> open_wait.selected(what: "the run's shared database state to start")
}

/// Runs `create` once per key in this VM; every caller gets the same value.
@external(erlang, "database_support_ffi", "once")
pub fn once(key: String, create: fn() -> a) -> a

/// Whether `once` has already stored the value of `key` in this VM, so a call of `once` with it
/// opens no build.
@external(erlang, "database_support_ffi", "built")
pub fn built(key: String) -> Bool

fn create_shared() -> Shared {
  build_shared(
    run: "genesis_test_" <> run_identifier(),
    sweeping: sweep_and_log,
  )
}

/// Builds the state of the run named `run`: the watcher, the administration pool and the
/// migrated template. `sweeping`, the sweep of abandoned databases, starts in a process of its
/// own once the template is migrated and is not waited for: it drops one database at a time, and
/// each drop waits for a checkpoint on the server CI runs, so a sweep of many databases could hold the
/// build for tens of seconds (CI run 49757619082; the notice of `sweep_and_log` measures it). It
/// owns nothing a test uses and is linked to nothing; a name clash with a database it has yet to
/// drop cannot happen, because every name this run makes holds this VM's pid, which is alive.
pub fn build_shared(
  run run: String,
  sweeping sweeping: fn(Shared) -> Nil,
) -> Shared {
  let settings = settings()
  open_watcher(
    "cat >/dev/null
exec >/dev/null 2>&1
for database in $(psql -X -At -d postgres -c \"select datname from pg_database where datname like '$1%'\"); do
  psql -X -q -d postgres -c \"drop database if exists \\\"$database\\\" with (force)\"
done",
    [run],
    psql_environment(settings),
  )
  let assert Ok(_) =
    psql(with: settings, database: "postgres", arguments: ["-c", "select 1"])
    as "Postgres is not reachable: check PGHOST, PGPORT, PGUSER and PGPASSWORD"
  let pool_name = process.new_name("database_support_admin")
  let assert Ok(started) =
    pog.start(config(
      for: settings,
      database: "postgres",
      pool_name:,
      pool_size: 4,
    ))
    as "the administration pool did not start"
  // The sweeper exists now so `Shared` can name it, and holds back until the template is
  // migrated: it is sent the finished `Shared` then.
  let sweeper_waiting = process.new_subject()
  let sweeper =
    process.spawn_unlinked(fn() {
      let finished = process.new_subject()
      process.send(sweeper_waiting, finished)
      sweeping(process.receive_forever(finished))
    })
  let sweeper_ready = process.receive_forever(sweeper_waiting)
  let shared =
    Shared(
      settings:,
      run:,
      template: run <> "_template",
      admin: started.data,
      sweeper:,
    )
  let assert Ok(Nil) =
    execute(on: shared, sql: "create database \"" <> shared.template <> "\"")
    as "the template database was not created"
  let assert Ok(_) =
    migrate(with: settings, database: shared.template, arguments: [
      without_places,
    ])
    as "the migrations did not apply to the template"
  process.send(sweeper_ready, shared)
  shared
}

/// Runs `psql` on the database, stopping at the first error, with `arguments`
/// after its own, and gives what it printed.
pub fn psql(
  with settings: Settings,
  database database: String,
  arguments arguments: List(String),
) -> Result(String, CommandFailed) {
  run_command(
    "psql",
    list.append(
      ["-X", "-q", "-v", "ON_ERROR_STOP=1", "-d", database],
      arguments,
    ),
    psql_environment(settings),
  )
}

/// What `query` prints on the database, trimmed.
pub fn printed(
  shared shared: Shared,
  database database: String,
  query query: String,
) -> String {
  let assert Ok(printed) =
    psql(with: shared.settings, database:, arguments: ["-At", "-c", query])
    as "the query ran"
  string.trim(printed)
}

/// The environment that points a program at the Postgres server, as `psql` reads it.
pub fn psql_environment(settings: Settings) -> List(#(String, String)) {
  let base = [
    #("PGHOST", settings.host),
    #("PGPORT", int.to_string(settings.port)),
    #("PGUSER", settings.user),
  ]
  case settings.password {
    option.Some(password) -> [#("PGPASSWORD", password), ..base]
    option.None -> base
  }
}

@external(erlang, "database_support_ffi", "run_identifier")
fn run_identifier() -> String

/// Runs a program to its end with these arguments and environment, and gives
/// what it printed, or what it printed when it failed or was not found.
@external(erlang, "database_support_ffi", "run_command")
pub fn run_command(
  program: String,
  arguments: List(String),
  environment: List(#(String, String)),
) -> Result(String, CommandFailed)

@external(erlang, "database_support_ffi", "open_watcher")
fn open_watcher(
  script: String,
  arguments: List(String),
  environment: List(#(String, String)),
) -> Nil
