//// The player's item store: the client's catalog request and its purchases. A pure rule.

import genesis_prime/character/item_store/store_catalog.{type Catalog}
import genesis_prime/data/message/item_store_asked.{type ItemStoreAsked}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type LogLevel}

/// What the rule asks to have carried out.
pub type Effect {
  Send(frame: Frame)
  Log(level: LogLevel, text: String)
}

/// The client's store request, judged against the catalog at the FILETIME `now_filetime`.
pub fn asked(
  asked _asked: ItemStoreAsked,
  catalog _catalog: Catalog,
  now_filetime _now_filetime: Int,
) -> List(Effect) {
  []
}
