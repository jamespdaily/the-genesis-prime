//// The frames of a guild bank, which a member's connection writes
//// (`genesis_prime/character/guild/guild`): the influence and money (0x48D), what the player
//// has taken today (0x4A1), the lines of a log (0x489), the count (0x478) and names (0x479) of
//// its tabs and the perk a purchase unlocks (0x4BD), a tab's content (0x47A) and its changes
//// (0x46F, 0x470, 0x476). Also the reading of the amount of the client's money move (0x4A8)
//// and of the key of its log request, the perks that are bank tabs and the table rows the bank
//// and a guild's influence turn on.
////
//// ```
//// 0x7EA {banker, 72} ──▶ the banker's window is held; the client opens it itself
//// 0x4A8 ──▶ checked ──▶ BankMoney asked of the guilds service ──▶ 0x919
////                        every member online ◀── FundsChanged ──▶ 0x48D
////                                  the asker ◀── BankUseChanged ──▶ 0x4A1
//// 0x477 {tab} ──▶ BankTab ──▶ 0x47A
//// 0x473 / 0x471 ──▶ checked (guild/guild_items) ──▶ BankItem asked ──▶ the bags' frames
////                        every member online ◀── BankItemsChanged ──▶ 0x470, 0x46F, 0x476
//// 0x4B1 {31, 1000 or 100000 + 1000 x tab} ──▶ BankLog ──▶ 0x489
//// 0x4B1 {25, perk} ──▶ BuyTab  ──▶ every member online ──▶ 0x48D, 0x478, 0x4BD, 0x4C9
//// 0x4B3 {22, tab}  ──▶ NameTab ──▶ every member online ──▶ 0x479
//// ```

import genesis_prime/character/guild/guild_perk_bonus
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_bank_item_added.{GuildBankItemAdded}
import genesis_prime/data/message/guild_bank_item_count.{GuildBankItemCount}
import genesis_prime/data/message/guild_bank_item_removed.{GuildBankItemRemoved}
import genesis_prime/data/message/guild_bank_state.{
  type GuildBankState, GuildBankState,
}
import genesis_prime/data/message/guild_bank_tab.{GuildBankTab}
import genesis_prime/data/message/guild_bank_tab_count.{GuildBankTabCount}
import genesis_prime/data/message/guild_bank_tab_names.{GuildBankTabNames}
import genesis_prime/data/message/guild_funds.{GuildFunds}
import genesis_prime/data/message/guild_log.{GuildLog}
import genesis_prime/data/message/guild_log_entry.{GuildLogEntry}
import genesis_prime/data/message/guild_own_bank_state.{GuildOwnBankState}
import genesis_prime/data/message/guild_perk_unlocked.{GuildPerkUnlocked}
import genesis_prime/data/message/shared_item.{type SharedItem}
import genesis_prime/data/table/guild_perk
import genesis_prime/data/table/id.{GuildPerkId}
import genesis_prime/data/table/loader/formula_requirement
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/guilds/guild_change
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

/// The key of the repair log, which also is the type of each of its lines: a line holds what a
/// line of money does (`0x14057f020`, `0x14057acf0`).
const repair_key = 2000

/// The signed amount of a 0x4A8, which the client writes in two's complement: below 0 puts
/// money in and above 0 takes it out (`0x14057fb20`).
pub fn amount(written written: Int) -> Int {
  case written >= 0x8000_0000_0000_0000 {
    True -> written - 0x1_0000_0000_0000_0000
    False -> written
  }
}

/// The GameFormula row whose dataint0 is the most influence a guild holds.
const cap_formula = 744

/// The GameFormula row of the daily bonus: dataint0 is the pool and datafloat0 the factor.
const bonus_formula = 1020

/// The GameFormula row whose dataint0 is the slots of one tab.
const slots_formula = 644

/// The GameFormula rows whose dataint0 is the withdrawals a day that a rank's limit indexes 1
/// to 6 allow, in the order of the indexes.
const daily_formulas = [757, 758, 759, 760, 761, 762]

/// The tab, counted from 0, that the perk `perk` unlocks; `Error(Nil)` for a perk that is no
/// tab.
pub fn tab_of(perk perk: Int) -> Result(Int, Nil) {
  guild_change.tab_perks
  |> list.index_map(fn(row, tab) { #(row, tab) })
  |> list.key_find(perk)
}

/// The perks of a guild with `count` tabs and the other perks `perks` as the client keeps
/// them: two 64-bit words, perk n bit n mod 64 of word n / 64 (`0x14057d900`).
pub fn unlocked(count count: Int, perks perks: List(Int)) -> BitArray {
  let bits =
    list.take(guild_change.tab_perks, count)
    |> list.append(perks)
    |> list.fold(0, fn(bits, perk) {
      int.bitwise_or(bits, int.bitwise_shift_left(1, perk))
    })
  <<bits:little-size(64), int.bitwise_shift_right(bits, 64):little-size(64)>>
}

/// The age of what happened at `at_ms` as the client keeps it: in days, below 0.0.
pub fn age_days(at_ms: Int, now_unix_ms: Int) -> Int {
  float32.to_bits(last_online.days_ago(int.max(now_unix_ms - at_ms, 0)))
}

/// The cap and the daily bonus of the tables.
pub fn limits(tables tables: table_store.Tables) -> guild_influence.Limits {
  let cap = formula_requirement.required_row(tables:, id: cap_formula)
  let bonus = formula_requirement.required_row(tables:, id: bonus_formula)
  guild_influence.Limits(
    cap: cap.dataint0,
    pool: bonus.dataint0,
    bonus_factor: bonus.datafloat0,
    perks: guild_perk_bonus.influence_perks(tables:),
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
        list.filter(guild_change.tab_perks, fn(perk) {
          result.is_error(guild_perk.get(tables:, id: GuildPerkId(perk)))
        })
      },
    ),
    ..list.map(
      [cap_formula, bonus_formula, slots_formula, ..daily_formulas],
      fn(id) {
        formula_requirement.row_present(
          from_table: "the server's guild bank and influence",
          id:,
        )
      },
    )
  ]
}

/// The slots of one tab.
pub fn tab_slots(tables tables: table_store.Tables) -> Int {
  formula_requirement.required_row(tables:, id: slots_formula).dataint0
}

/// The withdrawals a day that a rank's limit indexes 1 to 6 allow.
pub fn daily_limits(tables tables: table_store.Tables) -> List(Int) {
  list.map(daily_formulas, fn(id) {
    formula_requirement.required_row(tables:, id:).dataint0
  })
}

/// A log of a guild's bank that the client asks by its key.
pub type AskedLog {
  /// The money's, the repairs' or a tab's, which the guilds service reads:
  /// `store.guild_money_log`, `store.guild_repair_log` or the tab counted from 0.
  StoredLog(log: Int)
}

/// The key of the log of the tab 0, which also is the type of a line of an item put in; each
/// later tab's is 1000 more (`GuildBankLog.lua`).
const first_tab_key = 100_000

/// The log of a log request's key: 1000 the money's, 2000 the repairs' and 100000 plus 1000
/// for each tab the items' (`GuildBankLog.lua`, `0x14057f020`). `Error(Nil)` for another key.
pub fn asked_log(key key: Int) -> Result(AskedLog, Nil) {
  case key {
    _ if key == money_key -> Ok(StoredLog(store.guild_money_log))
    _ if key == repair_key -> Ok(StoredLog(store.guild_repair_log))
    100_000 | 101_000 | 102_000 | 103_000 | 104_000 ->
      Ok(StoredLog({ key - first_tab_key } / 1000))
    _ -> Error(Nil)
  }
}

/// What the player has taken from the bank today, as the client keeps it: the withdrawals from
/// each of ten tabs, of which a guild has five.
pub fn state(use_: store.BankUse) -> GuildBankState {
  let taken =
    list.append(use_.items_taken, list.repeat(0, 10))
    |> list.take(10)
    |> list.fold(<<>>, fn(bytes, count) {
      <<bytes:bits, count:little-size(32)>>
    })
  GuildBankState(
    money_withdrawn_today: use_.money_taken,
    items_withdrawn_today: taken,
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
  let unlocked =
    list.map(guild_change.tab_perk(tab:), perk_unlocked(
      realm_id:,
      guild_id:,
      perk_id: _,
    ))
  [counted, ..unlocked]
}

/// 0x4BD: the guild has the perk.
pub fn perk_unlocked(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  perk_id perk_id: Int,
) -> Frame {
  frame.of(
    message_id: guild_perk_unlocked.message_id,
    message: GuildPerkUnlocked(realm_id:, guild_id:, perk_id:),
    encode: guild_perk_unlocked.encode,
  )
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

/// 0x489 with the lines of the bank's log `log`, the newest first. A line is its type and 32
/// bytes: of money and of a repair, the character, 8 the client does not read, the credits and
/// 8 more (`0x14057acf0`); of an item, the character, the Item2 id, the count in 4 bytes and 12 more.
/// Its age is in days, below 0.0 for the past.
pub fn log(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  log log: Int,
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
      let money = <<
        character:little-size(64),
        0:size(64),
        entry.amount:little-size(64),
        0:size(64),
      >>
      let #(entry_type, data) = case log {
        _ if log == store.guild_money_log -> #(money_key + next, money)
        _ if log == store.guild_repair_log -> #(repair_key, money)
        _ -> #(first_tab_key + 1000 * log + next, <<
          character:little-size(64),
          entry.item2_id:little-size(64),
          entry.amount:little-size(32),
          0:size(96),
        >>)
      }
      GuildLogEntry(
        entry_id: entry.entry_id,
        entry_type:,
        data:,
        age_days: age_days(entry.at_ms, now_unix_ms),
      )
    })
  frame.of(
    message_id: guild_log.message_id,
    message: GuildLog(realm_id:, guild_id:, bank_log: 1, entries:),
    encode: guild_log.encode,
  )
}

/// 0x47A with what the tab `tab`, counted from 0, holds.
pub fn tab_content(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  tab tab: Int,
  items items: List(SharedItem),
) -> Frame {
  frame.of(
    message_id: guild_bank_tab.message_id,
    message: GuildBankTab(
      realm_id:,
      guild_id:,
      location: store.bank_location(tab),
      items:,
    ),
    encode: guild_bank_tab.encode,
  )
}

/// 0x46F with an item new in its tab's slot; the client ignores one whose guid it holds.
pub fn item_added(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  item item: SharedItem,
) -> Frame {
  frame.of(
    message_id: guild_bank_item_added.message_id,
    message: GuildBankItemAdded(realm_id:, guild_id:, item:),
    encode: guild_bank_item_added.encode,
  )
}

/// 0x470: the item is out of its tab.
pub fn item_removed(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  item_guid item_guid: Int,
) -> Frame {
  frame.of(
    message_id: guild_bank_item_removed.message_id,
    message: GuildBankItemRemoved(realm_id:, guild_id:, item_guid:),
    encode: guild_bank_item_removed.encode,
  )
}

/// 0x476: the stack of the tab has this count.
pub fn item_count(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  item_guid item_guid: Int,
  count count: Int,
) -> Frame {
  frame.of(
    message_id: guild_bank_item_count.message_id,
    message: GuildBankItemCount(realm_id:, guild_id:, item_guid:, count:),
    encode: guild_bank_item_count.encode,
  )
}
