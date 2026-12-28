//// The holomark a guild member wears. Stub: no marks.

import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store

/// The item visuals of the marks the member may show.
pub fn marks(
  tables _tables: table_store.Tables,
  banner _banner: GuildStandard,
  choice _choice: store.HolomarkChoice,
  sides _sides: Bool,
) -> List(ItemVisual) {
  []
}
