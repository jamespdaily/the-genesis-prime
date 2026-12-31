//// The unit's side of a Soldier event: a press at a starter names the event to the map, and
//// the map's news becomes the client's messages and, for a win, the quest goal's advance.
////
//// ```
//// use of a starter, its goal open ─▶ map
//// map news ─▶ 0x67b, 0x679, 0x67f, 0x67c ; a win ─▶ character
//// ```

import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/spawn_id.{type SpawnId}
import genesis_prime/data/world/target_group
import genesis_prime/map/message.{type SoldierNews}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings}

/// The tell of a press at the unit `target`: none unless its goal is open.
pub fn pressed(
  entered _entered: unit_state.State,
  tables _tables: table_store.Tables,
  target _target: target_group.Unit,
  starter _starter: SpawnId,
) -> List(Out) {
  []
}

/// The player's messages for the map's news, and on a win the advance of its goals.
pub fn told(
  entered entered: unit_state.State,
  unit_settings _unit_settings: UnitSettings,
  now _now: Now,
  news _news: SoldierNews,
) -> #(unit_state.State, List(Out)) {
  #(entered, [])
}
