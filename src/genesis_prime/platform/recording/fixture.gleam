//// The rows a recorded session starts from, saved beside its recordings as a
//// file of data-only SQL (`INSERT` statements for the account, character,
//// character item, crafted item, item runes, character currency, character quest and
//// character action slot tables, no schema), so a replay applies every migration and then the fixture,
//// and the session finds the same account, characters, held items, currencies,
//// quests and saved action bars it found live.
////
//// - **What is kept.** The accounts the session names by login name, their
////   characters and the items, currencies, quests and action slots those
////   characters hold, with what each held item that was crafted or filled with runes
////   keeps, never the rest of the database, and every column of the eight tables but
////   `created_at`, which no flow reads. A character's `last_saved_at` is kept to the
////   millisecond (the precision its load answers it at), so a replay counts the
////   time away from the recorded clock and the saved time, and not from the apply
////   of the fixture. The ability tiers, the AMPs and the tradeskill entries a character holds
////   (`character_ability_tier`, `character_action_amp`, `character_tradeskill`) and its picked talents (`character_tradeskill_talent`) are not kept (a gap, listed in `gaps`). The ids and an item's guid are identity
////   columns, so each insert overrides its own. A statement after the rows of each table sets its
////   sequence to where the live database's stood (its last value and whether it
////   had given one), so a row a replay makes gets the id or guid it got live,
////   whatever rows the live database lost since: a deleted character or item, a
////   rolled-back insert, a row of another account. The currency, quest and action
////   slot tables have no id to restore. No mail row is kept (a gap, listed in `gaps`), yet
////   the mail id sequence is set too, so a mail sent in a replay gets the id it got live
////   and the client's recorded messages about it name it.
//// - **The order.** Accounts first, then the characters that reference them,
////   then the items, what the crafted and the filled ones keep, currencies, quests and action
////   slots that reference the characters.
//// - **The file.** One statement for each row, each ending in a semicolon and a
////   line feed. A text is quoted by doubling its quotes and a byte string is
////   written in hexadecimal, so no value is read as SQL; the tables' columns
////   hold no line feed followed by a semicolon (a login name or a character
////   name is letters and a space; an item row holds numbers only).
//// - **Applying.** The statements run in one transaction, so a statement the
////   database refuses leaves no row of the file behind. A file with no currency,
////   quest or action slot statement leaves those tables empty, as a file written
////   before they were kept does.

import genesis_prime/data/gap
import genesis_prime/platform/recording/fixture/sql
import genesis_prime/platform/recording/wire_recording
import genesis_prime/platform/store/worker
import gleam/bool
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option}
import gleam/result
import gleam/string
import pog
import simplifile

/// What the fixture leaves undone, for the coverage measure.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no ability tier, no AMP, no tradeskill entry (`character_tradeskill`) and no picked talent (`character_tradeskill_talent`), so a character that held spent tiers, picked AMPs or talents or learned tradeskills when the session was recorded enters every ability at tier 1 with no AMP and no tradeskill, the replay shows it with its points unspent, and a turn-in of a fixed tradeskill experience reward is refused in it as the client refuses a player with no active tradeskill.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no collected mount or vanity pet (`character_collected_spell`), so a character that owned them when the session was recorded enters with none, and a press of the Mount key or a request for a pet is refused in the replay.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no opened action set (`character_action_set_unlock`) but keep the active one, so only set 0 is open in the replay, a switch to a set the player had opened is refused in it, and a character saved on set 1, 2 or 3 enters on a set that is not open and is sent no bar for it.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no item of the account's realm bank (`realm_bank_item`), so the replay shows that bank empty and a move out of it is refused.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no entry of the account's inventory (`account_item`) and no entitlement the account gained (`account_entitlement`), so the replay shows neither, a take is refused in it, and its realm bank has 20 slots.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no own status of the account (`account_social`), so the replay enters available with no display name, public note, busy reply or box for strangers.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no account friend (`account_friendship`) and no account friend invite (`account_friend_invite`), so the replay lists none at entry and refuses an answer, a mark or a removal of one.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no unlocked look (`account_costume_item`) and no saved costume (`character_costume`), so the replay sends both lists empty and shows the worn items, whichever costume was worn when the session was recorded.",
    ),
    gap.Entry(
      area: "Recorded sessions",
      missing: "a replay's starting rows hold no mail (`character_mail`) and no mailed item (`mail_item`), so the replay lists no mail of before the recording and a take of it is refused in it.",
    ),
  ]
}

/// Why the fixture could not be written or applied.
pub type FixtureError {
  /// The file could not be read or written.
  FileFailed(path: String, reason: String)
  /// The database refused a statement, naming it.
  StatementFailed(statement: String, reason: String)
  /// The database holds no account with this login name, so the session's
  /// fixture would hold nothing of it.
  NoSuchAccount(login_name: String)
  /// The database could not be asked for its rows, or could not be reached.
  DatabaseFailed(reason: String)
}

/// Saves the accounts of `login_names`, their characters and the items,
/// currencies, quests and action slots those characters hold from the database
/// `database` reaches, and where its four sequences stand, as data-only SQL in the file at
/// `path`, in an order that satisfies each table's references. A
/// login name the database has no account for is `NoSuchAccount`, and a file
/// already there is never overwritten. A sitting writes it before it accepts
/// the first connection (genesis_prime/root/sitting).
pub fn write(
  database database: pog.Connection,
  path path: String,
  login_names login_names: List(String),
) -> Result(Nil, FixtureError) {
  use accounts <- result.try(
    sql.accounts_named(database, login_names)
    |> result.map_error(database_failed),
  )
  use Nil <- result.try(
    list.try_each(login_names, fn(login_name) {
      case list.any(accounts.rows, fn(row) { row.login_name == login_name }) {
        True -> Ok(Nil)
        False -> Error(NoSuchAccount(login_name:))
      }
    }),
  )
  use characters <- result.try(read(
    sql.characters_of_accounts_named,
    database,
    login_names,
  ))
  use items <- result.try(read(
    sql.items_of_characters_of_accounts_named,
    database,
    login_names,
  ))
  use crafted_items <- result.try(read(
    sql.crafted_items_of_accounts_named,
    database,
    login_names,
  ))
  use item_runes <- result.try(read(
    sql.item_runes_of_accounts_named,
    database,
    login_names,
  ))
  use currencies <- result.try(read(
    sql.currencies_of_characters_of_accounts_named,
    database,
    login_names,
  ))
  use quests <- result.try(read(
    sql.quests_of_characters_of_accounts_named,
    database,
    login_names,
  ))
  use action_slots <- result.try(read(
    sql.action_slots_of_characters_of_accounts_named,
    database,
    login_names,
  ))
  use account_sequence <- result.try(
    sql.account_sequence(database) |> result.map_error(database_failed),
  )
  use character_sequence <- result.try(
    sql.character_sequence(database) |> result.map_error(database_failed),
  )
  use item_sequence <- result.try(
    sql.character_item_sequence(database) |> result.map_error(database_failed),
  )
  use mail_sequence <- result.try(
    sql.mail_sequence(database) |> result.map_error(database_failed),
  )
  let account_sequence = sole_row(account_sequence)
  let character_sequence = sole_row(character_sequence)
  let item_sequence = sole_row(item_sequence)
  let mail_sequence = sole_row(mail_sequence)
  use Nil <- result.try(
    simplifile.create_file(path) |> result.map_error(file_failed(path)),
  )
  simplifile.write(
    path,
    render(
      accounts: accounts.rows,
      account_sequence: Sequence(
        last_value: account_sequence.last_value,
        is_called: account_sequence.is_called,
      ),
      characters: characters.rows,
      character_sequence: Sequence(
        last_value: character_sequence.last_value,
        is_called: character_sequence.is_called,
      ),
      items: items.rows,
      crafted_items: crafted_items.rows,
      item_runes: item_runes.rows,
      item_sequence: Sequence(
        last_value: item_sequence.last_value,
        is_called: item_sequence.is_called,
      ),
      currencies: currencies.rows,
      quests: quests.rows,
      action_slots: action_slots.rows,
      mail_sequence: Sequence(
        last_value: mail_sequence.last_value,
        is_called: mail_sequence.is_called,
      ),
    ),
  )
  |> result.map_error(file_failed(path))
}

/// The row of a query that reads where one sequence stands.
fn sole_row(returned: pog.Returned(row)) -> row {
  let assert [row] = returned.rows as "a sequence holds one row"
  row
}

/// The rows one of the fixture's queries reads for the characters of the accounts
/// with these login names.
fn read(
  query: fn(pog.Connection, List(String)) ->
    Result(pog.Returned(row), pog.QueryError),
  database: pog.Connection,
  login_names: List(String),
) -> Result(pog.Returned(row), FixtureError) {
  query(database, login_names) |> result.map_error(database_failed)
}

/// Where an id sequence stands: the last value it gave, or the value it gives
/// first when `is_called` is false.
type Sequence {
  Sequence(last_value: Int, is_called: Bool)
}

/// The text of a fixture file for these rows: an insert for each account, the
/// statement that sets the account id sequence, an insert for each character, the
/// statement that sets the character id sequence, an insert for each item, the
/// statement that sets the item guid sequence, an insert for each currency
/// and each quest and action slot, and the statement that sets the mail id sequence.
fn render(
  accounts accounts: List(sql.AccountsNamedRow),
  account_sequence account_sequence: Sequence,
  characters characters: List(sql.CharactersOfAccountsNamedRow),
  character_sequence character_sequence: Sequence,
  items items: List(sql.ItemsOfCharactersOfAccountsNamedRow),
  crafted_items crafted_items: List(sql.CraftedItemsOfAccountsNamedRow),
  item_runes item_runes: List(sql.ItemRunesOfAccountsNamedRow),
  item_sequence item_sequence: Sequence,
  currencies currencies: List(sql.CurrenciesOfCharactersOfAccountsNamedRow),
  quests quests: List(sql.QuestsOfCharactersOfAccountsNamedRow),
  action_slots action_slots: List(sql.ActionSlotsOfCharactersOfAccountsNamedRow),
  mail_sequence mail_sequence: Sequence,
) -> String {
  string.concat(
    list.flatten([
      list.map(accounts, account_statement),
      [
        sequence_statement(
          table: "account",
          column: "account_id",
          state: account_sequence,
        ),
      ],
      list.map(characters, character_statement),
      [
        sequence_statement(
          table: "character",
          column: "character_id",
          state: character_sequence,
        ),
      ],
      list.map(items, item_statement),
      [
        sequence_statement(
          table: "character_item",
          column: "item_guid",
          state: item_sequence,
        ),
      ],
      list.map(crafted_items, crafted_item_statement),
      list.map(item_runes, item_runes_statement),
      list.map(currencies, currency_statement),
      list.map(quests, quest_statement),
      list.map(action_slots, action_slot_statement),
      [
        sequence_statement(
          table: "character_mail",
          column: "mail_id",
          state: mail_sequence,
        ),
      ],
    ]),
  )
}

/// Runs the statements of the fixture file at `path`, in one transaction, on
/// the database `database` reaches, which holds the schema and no rows.
pub fn apply(
  database database: pog.Connection,
  path path: String,
) -> Result(Nil, FixtureError) {
  use text <- result.try(
    simplifile.read(path) |> result.map_error(file_failed(path)),
  )
  let statements =
    string.split(text, ";\n") |> list.filter(fn(statement) { statement != "" })
  pog.transaction(database, fn(connection) {
    list.try_each(statements, fn(statement) {
      pog.query(statement)
      |> pog.execute(connection)
      |> result.map(fn(_returned) { Nil })
      |> result.map_error(fn(error) {
        StatementFailed(statement:, reason: worker.describe_query_error(error))
      })
    })
  })
  |> result.map_error(fn(error) {
    case error {
      pog.TransactionRolledBack(failed) -> failed
      pog.TransactionQueryError(error) ->
        DatabaseFailed(reason: worker.describe_query_error(error))
    }
  })
}

/// The name of the fixture's file inside a recording folder.
pub const file_name = "fixture.sql"

/// The statement that inserts one row into `table`: `values` are the literals of
/// `columns`, in order. `identity` is true for a table whose id is an identity
/// column, which the insert then overrides with the row's own.
fn insert_statement(
  table table: String,
  identity identity: Bool,
  columns columns: List(String),
  values values: List(String),
) -> String {
  "insert into "
  <> table
  <> " ("
  <> string.join(columns, ", ")
  <> ")"
  <> case identity {
    True -> " overriding system value"
    False -> ""
  }
  <> " values ("
  <> string.join(values, ", ")
  <> ");\n"
}

fn account_statement(row: sql.AccountsNamedRow) -> String {
  insert_statement(
    table: "account",
    identity: True,
    columns: [
      "account_id", "login_name", "srp_salt", "srp_verifier", "game_account_id",
    ],
    values: [
      int.to_string(row.account_id),
      text(row.login_name),
      bytes(row.srp_salt),
      bytes(row.srp_verifier),
      text(row.game_account_id),
    ],
  )
}

fn character_statement(row: sql.CharactersOfAccountsNamedRow) -> String {
  insert_statement(
    table: "character",
    identity: True,
    columns: [
      "character_id", "account_id", "session_epoch", "save_sequence", "name",
      "gender", "race_id", "class_id", "faction_id", "level", "path", "world_id",
      "world_zone_id", "position_x", "position_y", "position_z", "rotation_yaw",
      "rotation_pitch", "rotation_roll", "look_labels", "look_values", "bones",
      "needs_rename", "health", "experience", "bind_point_id", "rest_experience",
      "soldier_experience", "settler_experience", "scientist_experience",
      "explorer_experience", "unlocked_paths", "path_changed_at",
      "shown_title_id", "input_key_set", "active_action_set", "return_world_id",
      "return_world_zone_id", "return_position_x", "return_position_y",
      "return_position_z", "return_rotation_yaw", "return_rotation_pitch",
      "return_rotation_roll", "copy_instance", "friend_requests_blocked",
      "costume_index", "holomark", "nameplate_guild_id", "last_saved_at",
    ],
    values: [
      int.to_string(row.character_id),
      int.to_string(row.account_id),
      int.to_string(row.session_epoch),
      int.to_string(row.save_sequence),
      text(row.name),
      int.to_string(row.gender),
      int.to_string(row.race_id),
      int.to_string(row.class_id),
      int.to_string(row.faction_id),
      int.to_string(row.level),
      int.to_string(row.path),
      int.to_string(row.world_id),
      int.to_string(row.world_zone_id),
      real(row.position_x),
      real(row.position_y),
      real(row.position_z),
      real(row.rotation_yaw),
      real(row.rotation_pitch),
      real(row.rotation_roll),
      integers(row.look_labels),
      integers(row.look_values),
      integers(row.bones),
      bool(row.needs_rename),
      nullable(row.health, int.to_string),
      nullable(row.experience, int.to_string),
      int.to_string(row.bind_point_id),
      int.to_string(row.rest_experience),
      int.to_string(row.soldier_experience),
      int.to_string(row.settler_experience),
      int.to_string(row.scientist_experience),
      int.to_string(row.explorer_experience),
      int.to_string(row.unlocked_paths),
      nullable(row.path_changed_at, int.to_string),
      int.to_string(row.shown_title_id),
      int.to_string(row.input_key_set),
      int.to_string(row.active_action_set),
      nullable(row.return_world_id, int.to_string),
      nullable(row.return_world_zone_id, int.to_string),
      nullable(row.return_position_x, real),
      nullable(row.return_position_y, real),
      nullable(row.return_position_z, real),
      nullable(row.return_rotation_yaw, real),
      nullable(row.return_rotation_pitch, real),
      nullable(row.return_rotation_roll, real),
      nullable(row.copy_instance, int.to_string),
      bool(row.friend_requests_blocked),
      nullable(row.costume_index, int.to_string),
      int.to_string(row.holomark),
      nullable(row.nameplate_guild_id, int.to_string),
      instant(row.last_saved_at_unix_ms * 1000),
    ],
  )
}

fn item_statement(row: sql.ItemsOfCharactersOfAccountsNamedRow) -> String {
  insert_statement(
    table: "character_item",
    identity: True,
    columns: [
      "item_guid", "character_id", "item2_id", "location", "bag_index",
      "stack_count", "random_stats", "charges", "item_flags",
      "expires_at_unix_ms", "refund_until_unix_ms", "refund_unit_price",
      "refund_currency_type_id", "durability_lost",
    ],
    values: [
      int.to_string(row.item_guid),
      int.to_string(row.character_id),
      int.to_string(row.item2_id),
      int.to_string(row.location),
      int.to_string(row.bag_index),
      int.to_string(row.stack_count),
      int.to_string(row.random_stats),
      nullable(row.charges, int.to_string),
      int.to_string(row.item_flags),
      nullable(row.expires_at_unix_ms, int.to_string),
      nullable(row.refund_until_unix_ms, int.to_string),
      nullable(row.refund_unit_price, int.to_string),
      nullable(row.refund_currency_type_id, int.to_string),
      int.to_string(row.durability_lost),
    ],
  )
}

fn crafted_item_statement(row: sql.CraftedItemsOfAccountsNamedRow) -> String {
  insert_statement(
    table: "crafted_item",
    identity: False,
    columns: [
      "item_guid", "core_item2_id", "property_ids", "charges", "charge_step",
      "split", "crafter_character_id",
    ],
    values: [
      int.to_string(row.item_guid),
      int.to_string(row.core_item2_id),
      integers(row.property_ids),
      integers(row.charges),
      int.to_string(row.charge_step),
      int.to_string(row.split),
      int.to_string(row.crafter_character_id),
    ],
  )
}

fn item_runes_statement(row: sql.ItemRunesOfAccountsNamedRow) -> String {
  insert_statement(
    table: "item_runes",
    identity: False,
    columns: ["item_guid", "slot_word", "rune_item_ids"],
    values: [
      int.to_string(row.item_guid),
      int.to_string(row.slot_word),
      integers(row.rune_item_ids),
    ],
  )
}

fn currency_statement(
  row: sql.CurrenciesOfCharactersOfAccountsNamedRow,
) -> String {
  insert_statement(
    table: "character_currency",
    identity: False,
    columns: ["character_id", "currency_type_id", "amount"],
    values: [
      int.to_string(row.character_id),
      int.to_string(row.currency_type_id),
      int.to_string(row.amount),
    ],
  )
}

/// The state of a completed quest, the only state whose row holds a time
/// (`character_quest_completed_has_a_time`, migration 0021).
const completed_quest_state = 3

fn quest_statement(row: sql.QuestsOfCharactersOfAccountsNamedRow) -> String {
  insert_statement(
    table: "character_quest",
    identity: False,
    columns: [
      "character_id", "quest_id", "state", "completed_at",
      "placeholder_objective_id", "tracked", "done_mask", "progress",
      "quest_ms_left", "objective_ms_left", "kill_mask", "used_objective",
      "used_spawn",
    ],
    values: [
      int.to_string(row.character_id),
      int.to_string(row.quest_id),
      int.to_string(row.state),
      case row.state == completed_quest_state {
        True -> instant(row.completed_at_microseconds)
        False -> "null"
      },
      nullable(row.placeholder_objective_id, int.to_string),
      nullable(row.tracked, bool),
      nullable(row.done_mask, int.to_string),
      nullable(row.progress, integers),
      nullable(row.quest_ms_left, int.to_string),
      nullable(row.objective_ms_left, integers),
      nullable(row.kill_mask, integers),
      nullable(row.used_objective, integers),
      nullable(row.used_spawn, integers),
    ],
  )
}

fn action_slot_statement(
  row: sql.ActionSlotsOfCharactersOfAccountsNamedRow,
) -> String {
  insert_statement(
    table: "character_action_slot",
    identity: False,
    columns: ["character_id", "action_set", "slot", "spell4_base_id"],
    values: [
      int.to_string(row.character_id),
      int.to_string(row.action_set),
      int.to_string(row.slot),
      nullable(row.spell4_base_id, int.to_string),
    ],
  )
}

/// The statement that sets the id sequence of `table` to `state`.
fn sequence_statement(
  table table: String,
  column column: String,
  state state: Sequence,
) -> String {
  "select setval(pg_get_serial_sequence('"
  <> table
  <> "', '"
  <> column
  <> "'), "
  <> int.to_string(state.last_value)
  <> ", "
  <> bool(state.is_called)
  <> ");\n"
}

/// A text as an SQL literal, its quotes doubled.
fn text(value: String) -> String {
  "'" <> string.replace(value, "'", "''") <> "'"
}

/// A byte string as the call of `decode` on its hexadecimal, which does not
/// depend on how the database reads backslashes in a literal.
fn bytes(value: BitArray) -> String {
  "decode('" <> wire_recording.hex(value) <> "', 'hex')"
}

/// A `real` column's value as a literal of its own type: the float is the
/// column's 32 bits widened, so writing it back gives the same 32 bits.
fn real(value: Float) -> String {
  "'" <> float.to_string(value) <> "'::real"
}

/// A nullable column's value: `render` of its value, or NULL when there is none.
fn nullable(value: Option(a), render: fn(a) -> String) -> String {
  value |> option.map(render) |> option.unwrap("null")
}

/// A `timestamptz` column's value from its Unix time in whole microseconds, the
/// column's own precision, as an interval after the epoch so no float rounds it.
fn instant(microseconds: Int) -> String {
  "'epoch'::timestamptz + '"
  <> int.to_string(microseconds)
  <> " microseconds'::interval"
}

fn integers(values: List(Int)) -> String {
  "'{" <> string.join(list.map(values, int.to_string), ",") <> "}'::bigint[]"
}

fn bool(value: Bool) -> String {
  string.lowercase(bool.to_string(value))
}

fn file_failed(path: String) -> fn(simplifile.FileError) -> FixtureError {
  fn(error) { FileFailed(path:, reason: simplifile.describe_error(error)) }
}

fn database_failed(error: pog.QueryError) -> FixtureError {
  DatabaseFailed(reason: worker.describe_query_error(error))
}
