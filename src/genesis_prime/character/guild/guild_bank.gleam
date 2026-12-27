//// The frames of a guild bank's money, which a member's connection writes
//// (`genesis_prime/character/guild/guild`): the bank's money (0x48D), what the player has taken
//// from it today (0x4A1) and the lines of its money log (0x489). Also the reading of the
//// amount of the client's money move (0x4A8).
////
//// ```
//// 0x7EA {banker, 72} ──▶ the banker's window is held; the client opens it itself
//// 0x4A8 ──▶ checked ──▶ BankMoney asked of the guilds service ──▶ 0x919, 0x4A1
////                        every member online ◀── FundsChanged ──▶ 0x48D
//// 0x4B1 {31, 1000} ──▶ BankLog ──▶ 0x489
//// ```

import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/float32
import genesis_prime/data/message/guild_bank_state.{
  type GuildBankState, GuildBankState,
}
import genesis_prime/data/message/guild_funds.{GuildFunds}
import genesis_prime/data/message/guild_log.{GuildLog}
import genesis_prime/data/message/guild_log_entry.{GuildLogEntry}
import genesis_prime/data/message/guild_own_bank_state.{GuildOwnBankState}
import genesis_prime/platform/last_online
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/store/store
import gleam/int
import gleam/list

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

/// What the player has taken from the bank today, as the client keeps it. The items of each tab
/// are sent as none, since a guild has no tab.
pub fn state(use_: store.BankUse) -> GuildBankState {
  GuildBankState(
    money_withdrawn_today: use_.money_taken,
    items_withdrawn_today: <<0:size(320)>>,
    money_repair_today: use_.repair_spent,
  )
}

/// 0x48D with the money in the bank. Influence and war coins are not built and sent as 0.
pub fn funds(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  money money: Int,
) -> Frame {
  sent(
    guild_funds.message_id,
    GuildFunds(
      realm_id:,
      guild_id:,
      influence: 0,
      bonus_influence_remaining: 0,
      money:,
      war_coins: 0,
    ),
    guild_funds.encode,
  )
}

/// 0x4A1 with what the player has taken today.
pub fn own_use(
  realm_id realm_id: Int,
  guild_id guild_id: Int,
  use_ own_use: store.BankUse,
) -> Frame {
  sent(
    guild_own_bank_state.message_id,
    GuildOwnBankState(realm_id:, guild_id:, bank_state: state(own_use)),
    guild_own_bank_state.encode,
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
      GuildLogEntry(
        entry_id: entry.entry_id,
        entry_type: money_key + entry.kind,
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
  sent(
    guild_log.message_id,
    GuildLog(realm_id:, guild_id:, bank_log: 1, entries:),
    guild_log.encode,
  )
}

fn sent(
  message_id: Int,
  message: a,
  encode: fn(a) -> Result(BitArray, bit_stream.EncodeError),
) -> Frame {
  frame.of(message_id:, message:, encode:)
}
