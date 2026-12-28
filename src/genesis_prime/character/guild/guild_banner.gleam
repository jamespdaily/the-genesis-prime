//// Whether a guild's banner is one the client's tables allow. Stub: every banner passes.

import genesis_prime/data/message/guild_result.{type GuildResult}
import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/table/loader/store as table_store

/// The banner, or the result it is refused with.
pub fn checked(
  tables _tables: table_store.Tables,
  standard standard: GuildStandard,
) -> Result(GuildStandard, GuildResult) {
  Ok(standard)
}
