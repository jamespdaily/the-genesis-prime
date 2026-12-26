//// What a map answers a character, through the character's unit. It sits in `shared/player`, like
//// `character_address`, because the map may import no character module (`code_rule/import_rule`)
//// and the character's inbox (`character/message`) imports `character_ask`, which imports
//// `map/message`. The map sends it as
//// `map_message.ForCharacter`; the unit adds the facts it holds at that moment and hands it on as
//// `character_message.MapAnswered`, unchanged. Types only.
////
//// ```
//// character ─ TellMap(ClaimChair) ─▶ unit ─ ClaimChair ─▶ map
//// map ─ Noticed(ForCharacter(Answer)) ─▶ unit ─ Event(from, facts, MapAnswered(Answer)) ─▶ character
//// ```

import gleam/option.{type Option}

/// The map's answer to a tell the character made through its unit.
pub type Answer {
  /// The map recorded the player's claim of the chair `chair_unit_id`: the player sits in it.
  ChairClaimed(chair_unit_id: Int)
  /// The map refused the player's claim of the chair `chair_unit_id`: it has a holder, it is not
  /// shown to the player, it is released, or the player is not in the map.
  ChairRefused(chair_unit_id: Int)
  /// The prop of the decor `decor_id` stands as the unit `unit_id`.
  PropStood(decor_id: Int, unit_id: Int)
  /// The owner saved a change of the home the player stands on.
  PlotChanged(change: PlotChange)
}

/// What one saved change of a home changed: the decor ids placed after it, the decor ids that
/// no longer stand, and the house on the house plot.
pub type PlotChange {
  PlotChange(placed: List(Int), gone: List(Int), house: HouseChange)
}

/// The house a change left on the house plot.
pub type HouseChange {
  /// The change saved no plug.
  SameHouse
  /// The change saved the house plot's plug: this HousingPlugItem stands on it, `None` for no
  /// house.
  HouseNow(plug_item_id: Option(Int))
}
