//// The house designs of the house plot.

import genesis_prime/data/table/loader/store as table_store

/// Which way a design's foundation prop is turned about y.
pub type Turn {
  QuarterTurn
  Unturned
}

/// Where a design's foundation prop stands, and how it is turned.
pub type PropFrame {
  PropFrame(x: Float, y: Float, z: Float, turn: Turn)
}

/// The five values of the residence record that build a house.
pub type Parts {
  Parts(
    residence_info_id: Int,
    wallpaper_info_id: Int,
    entryway_decor_info_id: Int,
    roof_decor_info_id: Int,
    door_decor_info_id: Int,
  )
}

/// One plug that stands on the house plot.
pub type Design {
  Design(
    plug_item_id: Int,
    world_id: Int,
    price_words: List(Int),
    parts: Parts,
    frame: PropFrame,
  )
}

/// The designs a home owner can buy, in plug id order.
pub fn listed(tables _tables: table_store.Tables) -> List(Design) {
  []
}
