//// The unit id the player's target is, which the client's last set-target message (0x0185)
//// named and its picture showed (genesis_prime/unit/state `held_target`). Every function is
//// the client's own rule on the target, run on the server's copy of it.
////
//// ```
//// 0x0185 ─ chosen ──────────────────────────────▶ held: Some(id) | None
//// a unit's death news ─ health_told, unit_gone ─▶ None when it is the held unit
//// a unit's removal ─ unit_gone ─────────────────▶ None when it is the held unit
//// the player's own life ─ life_followed ────────▶ None when it comes back
//// ```
////
//// - SetPlayerTarget 0x14055b0e0 (`opcode.0x185`): it returns when the id is the held one,
////   looks the unit up with FindUnit 0x1403d90d0 (at 0x14055b106) and checks the found unit
////   only: a found unit whose word 0x28, the Creature2 row's `uiFlags`, has bit 0x4000 is
////   stopped, and an id it cannot find is sent unchecked, and the next frame's check of the
////   held unit sends 0 for it (UpdateGame 0x1403e85d0). It has no check against the player's
////   own unit, which FindUnit finds, so the client holds a target on itself.
//// - A unit that leaves clears it (RemoveUnit 0x1403d9590). A unit that dies clears it
////   (SetUnitDead 0x14045ec90 calls 0x14055afc0, which retargets): 26 of 26 deaths of a held
////   target in the sitting 2026-11-16-041106 were followed by a client 0 within 99 ms. Opcode
////   0x937 marks a unit dead only when the dead bit is set and the health is 0.
//// - The player's own coming back clears it (SetUnitDeathState 0x14045e740); its own death
////   does not.

import genesis_prime/data/gap
import genesis_prime/data/table/id.{type Creature2Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/combatant
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/unit/life/player_life.{type LifeEvent}
import genesis_prime/unit/sight/shown.{
  ShownCreature, ShownObject, ShownPet, ShownPlayer,
}
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// Why a target is refused.
pub type Refusal {
  /// The Creature2 row of the unit has bit 0x4000 in its `uiFlags`: the client never sends it.
  RefusedAsTarget(creature_id: Creature2Id)
}

/// The units that are the player's own for its client: its unit, and its ghost while it is
/// dead (the ghost exists for the dead player's client alone,
/// genesis_prime/unit/life/player_life). The picture holds none of them.
pub fn own_units(
  unit_id unit_id: Int,
  life life: player_life.Life,
) -> List(Int) {
  case player_life.state(life:) {
    player_life.Alive -> [unit_id]
    player_life.Dead -> [unit_id, unit_id_range.ghost_unit_id(unit_id:)]
  }
}

/// The target held after the client's 0x0185 for `unit_id`: none for 0 and for a unit that is
/// neither the player's own (`own_units`) nor in the picture (the client sends an id it cannot
/// find, and holds none), the unit otherwise; the refusal for a unit whose row the client
/// refuses. A shown creature or object whose Creature2 row the tables lack crashes the rule
/// (`spawn.row_of_spawned`).
pub fn chosen(
  held held: Option(Int),
  tables tables: table_store.Tables,
  picture picture: shown.Picture,
  own_units own_units: List(Int),
  unit_id unit_id: Int,
) -> Result(Option(Int), Refusal) {
  case unit_id == 0, Some(unit_id) == held {
    True, _ -> Ok(None)
    False, True -> Ok(held)
    False, False ->
      case list.contains(own_units, unit_id), dict.get(picture, unit_id) {
        True, _ -> Ok(Some(unit_id))
        False, Error(Nil) -> Ok(None)
        False, Ok(ShownPlayer(..)) | False, Ok(ShownPet(..)) ->
          Ok(Some(unit_id))
        False, Ok(ShownCreature(creature_id:, ..))
        | False, Ok(ShownObject(creature_id:, ..))
        ->
          case
            combatant.refused_as_target(creature: spawn.row_of_spawned(
              tables:,
              creature_id:,
            ))
          {
            True -> Error(RefusedAsTarget(creature_id:))
            False -> Ok(Some(unit_id))
          }
      }
  }
}

/// The text of a refusal, for the connection that ends.
pub fn describe(refusal refusal: Refusal) -> String {
  let RefusedAsTarget(creature_id:) = refusal
  "client message 0x0185 names a unit of Creature2 "
  <> int.to_string(creature_id.value)
  <> " whose uiFlags have bit 0x4000, which the client's SetPlayerTarget never sends"
}

/// The target held after the health news of `unit_id`, which marked the unit `dead` or not
/// (`shown.is_dead`).
pub fn health_told(
  held held: Option(Int),
  unit_id unit_id: Int,
  dead dead: Bool,
) -> Option(Int) {
  use <- bool.guard(when: !dead, return: held)
  unit_gone(held:, unit_id:)
}

/// The target held after `unit_id` died or left the picture: none when it is the held unit.
pub fn unit_gone(held held: Option(Int), unit_id unit_id: Int) -> Option(Int) {
  use <- bool.guard(when: held != Some(unit_id), return: held)
  None
}

/// The target held after the player's own life did `events`: none once the player comes back.
pub fn life_followed(
  held held: Option(Int),
  events events: List(LifeEvent),
) -> Option(Int) {
  list.fold(events, held, fn(held, event) {
    case event {
      player_life.CameBack -> None
      player_life.Died | player_life.CombatChanged(..) -> held
    }
  })
}

/// What the unit's target does not follow of the client's.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Target",
      missing: "A held target that dies is cleared, where the client's SetUnitDead (0x14045ec90) calls 0x14055afc0, which retargets to the first living member of the dying unit's group, so the group retarget is not mirrored: the unit's group word 0x138 is unread and every recorded death of a held target (26 of 26 in the sitting 2026-11-16-041106) was followed by the client's own 0.",
    ),
    gap.Entry(
      area: "Target",
      missing: "The player-type branch of 0x14055afc0 is not mirrored: a dying player unit whose slot 0x18 value equals the player's own leaves the client's target in place, and the server clears it, because what that slot returns is unread.",
    ),
    gap.Entry(
      area: "Target",
      missing: "The range leash 0x14055b960 is not mirrored: the client clears a target farther than its leash distances (the game words 0x6404 and 0x6408) when the player has no active effect on it, and the server clears a target only when it dies or leaves sight.",
    ),
    gap.Entry(
      area: "Target",
      missing: "The server does not refuse a Hostile unit with a stealth level above 1 as SetPlayerTarget (0x14055b0e0) does (GameFormula 0x303 is 0, so the refusal always applies), because it keeps no stealth level, and the type 7 branch of SetPlayerTarget is unread: the server holds the id a client sends for such a unit as for any other.",
    ),
    gap.Entry(
      area: "Target",
      missing: "The stealth clear is not mirrored: the client's stealth handler (0x14047dcf0) clears the target when the target unit stealths and its disposition to the player passes the handler's check, and the server keeps the target through a unit's stealth news.",
    ),
    gap.Entry(
      area: "Target",
      missing: "The clear a closing dialog makes is not mirrored: the client clears the target when a dialog with it closes (SayDialogClosingLine, 0x140557c30), and the server keeps it.",
    ),
    gap.Entry(
      area: "Target",
      missing: "The cast cancelled when its target dies is not mirrored: 0x14055afc0 cancels or releases the player's current cast when its target is the dying unit, and the server's cast rule takes no news of a cast's target dying.",
    ),
  ]
}
