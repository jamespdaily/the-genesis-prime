//// What the costume tests share: a costume of one piece and no dye.

import genesis_prime/platform/store/store.{type HeldCostume, HeldCostume}

/// The costume at `index` whose one piece is the chest `item2_id`, 0 for none, with no dye and
/// the mask `shown_slots`.
pub fn chest_only(
  index index: Int,
  shown_slots shown_slots: Int,
  item2_id item2_id: Int,
) -> HeldCostume {
  HeldCostume(index:, shown_slots:, pieces: [item2_id, 0, 0, 0, 0, 0, 0], dyes: [
    0,
    0,
    0,
    0,
    0,
    0,
    0,
  ])
}
