//// The weapons toggle of the player's unit, a feature of the unit's rule (genesis_prime/unit/take).
////
//// ```
//// 0x177 {1 bit}  ─▶ take ─▶ stat 15 of the unit := the bit ─▶ TellMap(Sheathed): each viewer that
////                                                              shows the unit gets a 0x938 stat 15
//// ```
////
//// - **The bit is the unit's stat 15.** The client's `ToggleWeapons` (0x1404da9d0) sends 0x177 and
////   applies the bit to its own unit at once, and `ApplyUnitStat` (0x1403d9a60) case 15 calls
////   `SetUnitSheathed` (0x140470650) for a 0x938 about any other unit. So the sender is told
////   nothing and each viewer is told the stat. The 0x262 create reads stat 15 as an integer
////   (`opcode.0x262`), so the stored stat is also what a viewer created later is sent.
//// - **The server only sets the bit.** The combat the server starts or ends never resets it: the
////   client puts its weapons away or out itself.
//// - **A ghost's toggle changes nothing and tells nobody**: the player's own unit is a ghost of type
////   23 for its own client only (genesis_prime/unit/life/player_life), so no viewer shows the
////   body's state change (the server's choice, issue decision of 2026-12-11).

import genesis_prime/data/gap
import genesis_prime/data/message/toggle_weapons.{type ToggleWeapons}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/life/player_life
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell

/// What the toggle `toggle` of the player's unit does: a living player's stat 15 becomes the bit
/// and the viewers are told; a dead player's unit is left as it is.
pub fn took(
  entered entered: unit_state.State,
  toggle toggle: ToggleWeapons,
) -> #(unit_state.State, List(Out)) {
  case player_life.state(life: entered.life) {
    player_life.Dead -> #(entered, [])
    player_life.Alive -> {
      let sheathed = toggle.sheathe == 1
      let sheathed_value = case sheathed {
        True -> 1
        False -> 0
      }
      let unit =
        player_unit.with_integer_stat(
          record: entered.unit,
          stat_id: unit_fields.sheathed_stat,
          value: sheathed_value,
        )
      let news = unit_news.Sheathed(sheathed:)
      let next = unit_state.State(..entered, unit:)
      #(next, [out.TellMap(request: tell.broadcast(entered: next, news:))])
    }
  }
}

pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Weapons toggle",
      missing: "a refusal of a toggle while the unit is mounted, in a vehicle or holds an emote the client blocks it for (the guards before the send at 0x1404da9d0 read the unit's state and its current emote and are not mapped to game terms): the server stores and tells the toggle of every living player",
    ),
  ]
}
