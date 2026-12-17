//// A /who request answered by a pure rule: filtered, capped and rate-limited.
//// Stub: the rule is not written yet.

import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/table/loader/store.{type Tables}
import gleam/option.{type Option}

/// A player the rule may list.
pub type WhoPlayer {
  WhoPlayer(
    character_id: Int,
    name: String,
    realm_name: String,
    guild_name: Option(String),
    level: Int,
    race_id: Int,
    class_id: Int,
    sex: Int,
    faction_id: Int,
    path: Int,
    world_zone_id: Int,
  )
}

pub type WhoResult {
  WhoOk
  WhoPartial
  WhoUnderCooldown
}

pub type Answer {
  Answer(rows: List(WhoPlayer), result: WhoResult)
}

/// One asker's count of recent requests.
pub opaque type Limiter {
  Limiter(window_start_ms: Int, used: Int)
}

pub fn new_limiter() -> Limiter {
  Limiter(window_start_ms: 0, used: 0)
}

pub fn answer(
  tables _tables: Tables,
  asker _asker: WhoPlayer,
  request _request: WhoRequest,
  candidates _candidates: List(WhoPlayer),
) -> Answer {
  panic as "who.answer is not written yet"
}

pub fn ask(
  tables _tables: Tables,
  limiter _limiter: Limiter,
  now_ms _now_ms: Int,
  asker _asker: WhoPlayer,
  request _request: WhoRequest,
  candidates _candidates: List(WhoPlayer),
) -> #(Limiter, Answer) {
  panic as "who.ask is not written yet"
}
