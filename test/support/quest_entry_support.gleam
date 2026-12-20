//// The quest log of a character as it stands at the tests' world entry.

import character/world_entry_support
import genesis_prime/character/quest/quest_log.{type QuestLog}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/step/step.{Now}
import genesis_prime/platform/store/store.{type QuestRow}
import shared/creature/spawn_support
import support/character_tables
import support/quest_support

/// The log of these rows as a character who enters the world at the tests' entry time holds
/// it (`quest_log.login`): it remembers the reset time of that entry, Unix second 1745488800,
/// the daily reset of Thursday 2025-04-24 10:00 UTC.
pub fn log_at_entry(rows rows: List(QuestRow)) -> QuestLog {
  log_after_entry(rows:, days: 0)
}

/// The log of these rows as a character who enters the world this many days after the tests'
/// entry time holds it: it remembers the daily reset of that day, 1745488800 plus 86400 for each.
pub fn log_after_entry(rows rows: List(QuestRow), days days: Int) -> QuestLog {
  log_after_entry_on(rows:, days:, tables: character_tables.shared())
}

/// The log of these rows as a character who enters the world at the tests' entry time holds it,
/// on these tables.
pub fn log_at_entry_on(
  rows rows: List(QuestRow),
  tables tables: table_store.Tables,
) -> QuestLog {
  log_after_entry_on(rows:, days: 0, tables:)
}

pub fn log_after_entry_on(
  rows rows: List(QuestRow),
  days days: Int,
  tables tables: table_store.Tables,
) -> QuestLog {
  let #(log, _) =
    quest_log.login(
      log: quest_support.log_of_on(rows:, tables:),
      numbers: spawn_support.numbers,
      tables:,
      now: Now(
        monotonic_ms: 0,
        filetime: world_entry_support.filetime + days * filetime_per_day,
      ),
    )
  log
}

/// A day in a FILETIME's 100-nanosecond intervals.
const filetime_per_day = 864_000_000_000
