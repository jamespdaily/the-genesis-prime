//// The holomark: the guild's banner as a member wears it, on the shoulders and the back. A pure
//// rule: the client draws it from the unit's item visuals alone, never from guild data
//// (`holomark.source`), so these are what the member's look carries
//// (`genesis_prime/shared/item/look` `marked`).
////
//// - **The visuals** (`holomark.slots`): slot 56 the model that holds every mark's mesh, slots
////   54, 55 and 52 the banner's background, foreground and scan lines (each its
////   GuildStandardPart row's display, `holomark.part_display`), and slot 62 the left mark, 63
////   the right one and 61 the back one, each with a second display for the near distance.
//// - **Which of the three slots is which** rests on the names in ItemSlot and ItemDisplay.
//// - **A banner with no part that has a display shows nothing**, as every guild founded before
////   the banner was kept has: the model would carry nothing painted on it. What its bare meshes
////   look like was not seen.
//// - **The left and the right** need reward property 28 (`0x1406f9e90`); the back needs none.
//// - **A part's colours** go into its dye (`holomark.colour`). No banner display has a dye map,
////   so the player sees no colour.

import genesis_prime/data/message/guild_standard.{type GuildStandard}
import genesis_prime/data/message/guild_standard_part.{type GuildStandardPart}
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/data/table/dye_color_ramp
import genesis_prime/data/table/guild_standard_part as part_table
import genesis_prime/data/table/id.{DyeColorRampId, GuildStandardPartId}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/platform/store/store
import genesis_prime/shared/item/worn_visual
import gleam/bool
import gleam/int
import gleam/list
import gleam/result

/// The bits of the character's flags that hold the choice (`0x1403cc480`).
const left_hidden_bit = 0x20

const right_hidden_bit = 0x40

const back_hidden_bit = 0x80

const near_bit = 0x200

/// The ItemSlot ids.
const scan_lines_slot = 52

const background_slot = 54

const foreground_slot = 55

const model_slot = 56

const back_slot = 61

const left_slot = 62

const right_slot = 63

/// ItemDisplay 'AMR_Guild_000_Top', the model the marks are meshes of.
const model_display = 5411

/// The displays of each mark, far and near (`holomark.slots`).
const back_displays = #(5580, 7163)

const left_displays = #(5581, 7164)

const right_displays = #(5582, 7165)

/// The bits of the character's flags word the choice sets.
pub fn flags(choice choice: store.HolomarkChoice) -> Int {
  [
    #(choice.left_hidden, left_hidden_bit),
    #(choice.right_hidden, right_hidden_bit),
    #(choice.back_hidden, back_hidden_bit),
    #(choice.near, near_bit),
  ]
  |> list.fold(0, fn(word, one) {
    case one.0 {
      True -> int.bitwise_or(word, one.1)
      False -> word
    }
  })
}

/// The item visuals of the holomark a member of a guild with `banner` wears, in slot order:
/// the marks it did not hide, the left and the right only when `sides`.
pub fn marks(
  tables tables: table_store.Tables,
  banner banner: GuildStandard,
  choice choice: store.HolomarkChoice,
  sides sides: Bool,
) -> List(ItemVisual) {
  let painted =
    [
      #(scan_lines_slot, banner.scan_lines),
      #(background_slot, banner.background_icon),
      #(foreground_slot, banner.foreground_icon),
    ]
    |> list.filter_map(fn(place) {
      painted_visual(tables:, slot: place.0, part: place.1)
    })
  use <- bool.guard(when: painted == [], return: [])
  let worn =
    [
      #(!choice.back_hidden, back_slot, back_displays),
      #(sides && !choice.left_hidden, left_slot, left_displays),
      #(sides && !choice.right_hidden, right_slot, right_displays),
    ]
    |> list.filter_map(fn(mark) {
      let #(shown, slot, displays) = mark
      let display = case choice.near {
        True -> displays.1
        False -> displays.0
      }
      case shown {
        True -> Ok(plain(slot:, display:))
        False -> Error(Nil)
      }
    })
  list.flatten([
    painted,
    [plain(slot: model_slot, display: model_display)],
    worn,
  ])
}

fn plain(slot slot: Int, display display: Int) -> ItemVisual {
  ItemVisual(slot:, display_id: display, item_color_set_id: 0, dye: 0)
}

/// The visual of a banner's part in its slot; none for no part, a part that is no row and a
/// part with no display.
fn painted_visual(
  tables tables: table_store.Tables,
  slot slot: Int,
  part part: GuildStandardPart,
) -> Result(ItemVisual, Nil) {
  use row <- result.try(part_table.get(
    tables:,
    id: GuildStandardPartId(part.part_id),
  ))
  use <- bool.guard(when: row.item_display_id_standard == 0, return: Error(Nil))
  let dye =
    [part.color_1, part.color_2, part.color_3]
    |> list.map(fn(colour) {
      dye_color_ramp.get(tables:, id: DyeColorRampId(colour))
      |> result.map(fn(ramp) { ramp.ramp_index })
      |> result.unwrap(0)
    })
    |> worn_visual.packed_dye
  Ok(ItemVisual(..plain(slot:, display: row.item_display_id_standard), dye:))
}
