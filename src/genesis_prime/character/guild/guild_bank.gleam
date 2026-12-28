//// The frames of a guild bank, which a member's connection writes
//// (`genesis_prime/character/guild/guild`): the influence and money (0x48D), what the player
//// has taken today (0x4A1), the lines of its money log (0x489), and the count (0x478) and
//// names (0x479) of its tabs and the perk a purchase unlocks (0x4BD). Also the reading of the
//// amount of the client's money move (0x4A8) and of the key of its log request, the perks that
//// are bank tabs and the table rows a guild's influence turns on.
////
//// ```
//// 0x7EA {banker, 72} ──▶ the banker's window is held; the client opens it itself
//// 0x4A8 ──▶ checked ──▶ BankMoney asked of the guilds service ──▶ 0x919
////                        every member online ◀── FundsChanged ──▶ 0x48D
////                                  the asker ◀── BankUseChanged ──▶ 0x4A1
//// 0x4B1 {31, 1000} ──▶ BankLog ──▶ 0x489
//// 0x4B1 {25, perk} ──▶ BuyTab  ──▶ every member online ──▶ 0x48D, 0x478, 0x4BD, 0x4C9
//// 0x4B3 {22, tab}  ──▶ NameTab ──▶ every member online ──▶ 0x479
//// ```

import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_bank_state.{
  type GuildBankState, GuildBankState,
}
import genesis_prime/data/message/guild_bank_tab_count.{GuildBankTabCount}
import genesis_prime/data/message/guild_bank_tab_names.{GuildBankTabNames}
import genesis_prime/data/message/guild_funds.{GuildFunds}
import genesis_prime/data/message/guild_log.{GuildLog}
import genesis_prime/data/message/guild_log_entry.{GuildLogEntry}
import genesis_prime/data/message/guild_own_bank_state.{GuildOwnBankState}
import genesis_prime/data/message/guild_perk_unlocked.{GuildPerkUnlocked}
import genesis_prime/data/table/guild_perk
import genesis_prime/data/table/id.{GuildPerkId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/guilds/guild_influence
import genesis_prime/platform/last_online
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list
import gleam/result

/// The key of the money log in the client's log request, and the type of a line of money put
/// in; a line of money taken out has the next (`0x14057f020`, `0x14057dbd0`).
pub const money_key = 1000

/// The signed amount of a 0x4A8, which the client writes in two's complement: below 0 puts
/// money in and above 0 takes it out (`0x14057fb20`).
pub fn amount(written written: Int) -> Int {
  case written >= 0x8000_0000_0000_0000 {
    True -> written - 0x1_0000_0000_0000_0000
    False -> written
  }
}

/// The GuildPerk rows whose `luaName` is BankTab1 to BankTab5, in that order: the perk of the
/// tab counted from 0.
const tab_perks = [36, 3, 7, 8, 9]

/// The GameFormula row whose dataint0 is the most influence a guild holds.
const cap_formula = 744

/// The GameFormula row of the daily bonus: dataint0 is the pool and datafloat0 the factor.
const bonus_formula = 1020

/// The tab, counted from 0, that the perk `perk` unlocks; `Error(Nil)` for a perk that is no
/// tab.
pub fn tab_of(perk perk: Int) -> Result(Int, Nil) {
  tab_perks
  |> list.index_map(fn(row, tab) { #(row, tab) })
  |> list.key_find(perk)
}

/// The perks of a guild with `count` tabs as the client keeps them: two 64-bit words, perk n
/// bit n mod 64 of word n / 64 (`0x14057d900`).
pub fn unlocked(count count: Int) -> BitArray {
  let bits =
    list.take(tab_perks, count)
    |> list.fold(0, fn(bits, perk) {
      int.bitwise_or(bits, int.bitwise_shift_left(1, perk))
    })
  <<bits:little-size(64), int.bitwise_shift_right(bits, 64):little-size(64)>>
}

/// The cap and the daily bonus of the tables.
pub fn limits(tables tables: table_store.Tables) -> guild_influence.Limits {
  let cap = formula_requirement.required_row(tables:, id: cap_formula)
  let bonus = formula_requirement.required_row(tables:, id: bonus_formula)
  guild_influence.Limits(
    cap: cap.dataint0,
    pool: bonus.dataint0,
    bonus_factor: bonus.datafloat0,
  )
}

/// What is left of the day's bonus pool of which a guild has had `used`.
pub fn bonus_left(tables tables: table_store.Tables, used used: Int) -> Int {
  guild_influence.bonus_left(limits: limits(tables:), used:)
}

/// What the tables must hold at load: the five tabs' perks and the two rows of influence.
pub fn requirements() -> List(table_store.Requirement) {
  [
    table_store.Requirement(
      from_table: "the server's guild bank tabs",
      column: "GuildPerk id",
      to_table: "GuildPerk",
      missing: fn(tables) {
        list.filter(tab_perks, fn(perk) {
          result.is_error(guild_perk.get(tables:, id: GuildPerkId(perk)))
        })
      },
    ),
    ..list.map([cap_formula, bonus_formula], fn(id) {
      formula_requirement.row_present(
        from_table: "the server's guild influence",
        id:,
      )
    })
  ]
}

/// A log of a guild's bank that the client asks by its key.
pub type AskedLog {
  /// The money's, which the guilds service reads.
  MoneyLog
  /// The repairs' or a tab's, which no line is written to.
  EmptyLog
}

/// The log of a log request's key: 1000 the money's, 2000 the repairs' and 100000 plus 1000
/// for each tab the items' (`GuildBankLog.lua`, `0x14057f020`). `Error(Nil)` for another key.
pub fn asked_log(key key: Int) -> Result(AskedLog, Nil) {
  case key {
    _ if key == money_key -> Ok(MoneyLog)
    2000 | 100_000 | 101_000 | 102_000 | 103_000 | 104_000 -> Ok(EmptyLog)
    _ -> Error(Nil)
  }
}

/// What the player has taken from the bank today, as the client keeps it. The items of each tab
/// are sent as none, since no item is put in a tab yet.
pub fn state(use_: store.BankUse) -> GuildBankState {
  GuildBankState(
    money_withdrawn_today: use_.money_taken,
    items_withdrawn_today: <<0:size(320)>>,
    money_repair_today: use_.repair_spent,
  )
}

/// 0x48D with the guild's influence, what is left of today's bonus and the money in the bank.
/// War coins are not built and sent as 0.
pub fn funds(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  influence influence: Int,
  bonus_left bonus_left: Int,
  money money: Int,
) -> Frame {
  frame.of(
    message_id: guild_funds.message_id,
    message: GuildFunds(
      realm_id:,
      guild_id:,
      influence:,
      bonus_influence_remaining: bonus_left,
      money:,
      war_coins: 0,
    ),
    encode: guild_funds.encode,
  )
}

/// 0x478 with the number of tabs the guild has, then 0x4BD with the perk of the tab `tab` it
/// bought. Tabs are bought in order, so that tab is the last.
pub fn tab_bought(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  tab tab: Int,
) -> List(Frame) {
  let counted =
    frame.of(
      message_id: guild_bank_tab_count.message_id,
      message: GuildBankTabCount(realm_id:, guild_id:, count: tab + 1),
      encode: guild_bank_tab_count.encode,
    )
  // A tab's perk is the one at its place among the five.
  let unlocked =
    tab_perks
    |> list.drop(tab)
    |> list.take(1)
    |> list.map(fn(perk_id) {
      frame.of(
        message_id: guild_perk_unlocked.message_id,
        message: GuildPerkUnlocked(realm_id:, guild_id:, perk_id:),
        encode: guild_perk_unlocked.encode,
      )
    })
  [counted, ..unlocked]
}

/// The name of the tab `tab`, counted from 0, of the guild's `names`: empty for a tab it has
/// not bought. The client keeps ten.
pub fn tab_name(names names: List(String), tab tab: Int) -> String {
  names |> list.drop(tab) |> list.first |> result.unwrap("")
}

/// 0x479 with the names of the guild's tabs.
pub fn names(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  names names: List(String),
) -> Frame {
  let name = tab_name(names, _)
  frame.of(
    message_id: guild_bank_tab_names.message_id,
    message: GuildBankTabNames(
      realm_id:,
      guild_id:,
      name_1: name(0),
      name_2: name(1),
      name_3: name(2),
      name_4: name(3),
      name_5: name(4),
      name_6: name(5),
      name_7: name(6),
      name_8: name(7),
      name_9: name(8),
      name_10: name(9),
    ),
    encode: guild_bank_tab_names.encode,
  )
}

/// 0x4A1 with what the player has taken today.
pub fn own_use(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  use_ own_use: store.BankUse,
) -> Frame {
  frame.of(
    message_id: guild_own_bank_state.message_id,
    message: GuildOwnBankState(realm_id:, guild_id:, bank_state: state(own_use)),
    encode: guild_own_bank_state.encode,
  )
}

/// 0x489 with the lines of a bank's log, the newest first. A line of money is its type and 32
/// bytes: the character, 8 the client does not read for money, the credits and 8 more
/// (`0x14057acf0`). Its age is in days, below 0.0 for the past.
pub fn log(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  entries entries: List(store.BankLogEntry),
  now_unix_ms now_unix_ms: Int,
) -> Frame {
  let entries =
    list.map(entries, fn(entry) {
      let character = store.character_id_number(entry.character_id)
      let next = case entry.kind {
        store.PutIn -> 0
        store.TakenOut -> 1
      }
      GuildLogEntry(
        entry_id: entry.entry_id,
        entry_type: money_key + next,
        data: <<
          character:little-size(64),
          0:size(64),
          entry.amount:little-size(64),
          0:size(64),
        >>,
        age_days: float32.to_bits(
          last_online.days_ago(int.max(now_unix_ms - entry.at_ms, 0)),
        ),
      )
    })
  frame.of(
    message_id: guild_log.message_id,
    message: GuildLog(realm_id:, guild_id:, bank_log: 1, entries:),
    encode: guild_log.encode,
  )
}
