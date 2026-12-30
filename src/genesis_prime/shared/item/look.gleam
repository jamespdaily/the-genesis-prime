//// A player's look: the item visuals its model shows, its guild's marks over them, and the
//// disguises of its own spells that change them for their time. The connection keeps one `Look` for its
//// player (genesis_prime/unit/state `State`), starts and ends a disguise when
//// the cast rule says so (genesis_prime/unit/cast/cast `CasterChangeStarts` with a `Look`
//// change, `CasterChangeEnds`), writes the slots that changed to the player's client and
//// tells its viewers (genesis_prime/unit/sight/look), and hands a viewer that
//// first sees the player the list its 0x262 carries (`visuals`). The module is pure.
////
//// ```
//// cast rule                connection                           clients
////  go + delay
////    CasterChangeStarts ─────▶ start(source, disguise) ─────────▶ 0x933 to the player,
////      (Look)                  slots whose display changed        LookChanged to viewers
////  go + delay + duration, a node taken off, the caster dies
////    CasterChangeEnds ───────────▶ end(source) ─────────────────────▶ 0x933, LookChanged
////
//// a viewer that first sees the player ◀── visuals(look): the 0x262's item visuals
//// ```
////
//// - **A disguise is a DisguiseOutfit row's displays** (`Spell4Effects.effectType.112`):
////   one or two (slot, display) pairs, the slot an ItemSlot id. The client has no class
////   for the effect, and a look changes only by 0x933 or 0x905 (`opcode.0x933`).
//// - **The base** is the item visuals of the player's own 0x262, the body's and the worn
////   set's (`opcode.0x262.worn_visuals`).
//// - **The guild's marks** are the holomark's visuals (genesis_prime/shared/guild/holomark),
////   held apart from the base, so a worn item's move, a costume and a disguise's end leave
////   them.
//// - **What shows in a slot** is the newest live disguise that names the slot, else the
////   guild's mark in it, else the base's visual for it, else display 0. This is the server's choice: no client code
////   reads a type 112 row, and the rows give no order.
//// - **A display 0 empties the slot** (`opcode.0x933.empty_display`), so the end of a
////   disguise over a slot the base holds nothing in sends the slot with display 0. A
////   slot the base holds an item in is sent that item's visual, colour set and dye
////   included.
//// - **A start or an end reports the visuals whose shown visual changed** (display,
////   colour set or dye, since the client draws all three), in slot order, so one 0x933
////   carries them. A start that changes nothing, because the slot already shows that
////   visual, reports nothing.
//// - **A rebase reports the visuals whose shown visual changed** when the base changes,
////   after a worn item moves: a slot the new base holds an item in shows it, and a slot
////   it empties shows display 0. A slot a disguise holds reports nothing, and shows the
////   new base when the disguise ends.
//// - **The same source started twice is held once**, as for properties, and ending a
////   source that is not held reports nothing.
//// - **The 0x262's list** is the base with each disguised or marked slot's entry replaced, or
////   added when the base has none. The 0x262 and a 0x933 reach one model through the
////   same `SetUnitItemVisual` (`0x140466d20`), so a viewer created with the overlay and
////   a viewer sent the 0x933 draw the same unit. The overlay is one message and needs
////   no ordering.
//// - **dataBits03 of a DisguiseOutfit row** is 1 on both ExoSuit rows and on 17
////   others, and no client code reads a type 112 row, so the plan reads it as nothing
////   (genesis_prime/shared/spell/spell_plan `disguise_of`).
////
//// What happens at each failure point:
////
//// | Step | Killed there | Twice at once | Late |
//// |---|---|---|---|
//// | A disguise starts | the connection restarts from storage with the base look, and the client is created again | the same source held once, nothing reported the second time | n/a |
//// | A disguise ends | as above | the same source ended twice reports nothing the second time | ending a source not held reports nothing |
//// | Two disguises on one slot | | the newest shows; its end shows the older; the older's end first reports nothing | |
//// | The caster dies | the cast rule's `CasterChangeEnds` ends each disguise of its casts, each reported | | |
//// | The caster leaves | `unit/state.State` goes with its look; the next entry starts from the base | | |

import genesis_prime/data/gap
import genesis_prime/data/message/item_visual.{type ItemVisual, ItemVisual}
import genesis_prime/shared/item/worn_visual.{type WornVisual}
import genesis_prime/shared/unit/unit_properties
import gleam/bool
import gleam/int
import gleam/list

/// A DisguiseOutfit row's look change: what it shows, one slot and display for a
/// dataBits02 row and one for a dataBits01 row, in the order the row gives them. A shown
/// item is a worn item's (genesis_prime/shared/item/worn_visual): the ItemSlot id of its
/// display's item type and the display.
pub type Disguise {
  Disguise(shown: List(WornVisual))
}

/// A player's look: its base item visuals, its guild's marks and the disguises held over
/// them, newest first. Built by `new`, changed by `start`, `end`, `rebased` and `marked`.
pub opaque type Look {
  Look(
    base: List(ItemVisual),
    marks: List(ItemVisual),
    held: List(#(unit_properties.Source, Disguise)),
  )
}

/// The look of a player whose 0x262 lists `base`, with no disguise.
pub fn new(base base: List(ItemVisual)) -> Look {
  Look(base:, marks: [], held: [])
}

/// The look with the disguise of `source` started, and the visuals whose shown display
/// changed, in slot order.
pub fn start(
  look look: Look,
  source source: unit_properties.Source,
  disguise disguise: Disguise,
) -> #(Look, List(ItemVisual)) {
  let held = list.any(look.held, fn(held) { held.0 == source })
  use <- bool.guard(when: held, return: #(look, []))
  changed_by(
    look:,
    slots: slots_of(disguise:),
    after: Look(..look, held: [#(source, disguise), ..look.held]),
  )
}

/// The look with the disguise of `source` ended, and the visuals whose shown display
/// changed, in slot order; none for a source that is not held.
pub fn end(
  look look: Look,
  source source: unit_properties.Source,
) -> #(Look, List(ItemVisual)) {
  case list.find(look.held, fn(held) { held.0 == source }) {
    Error(Nil) -> #(look, [])
    Ok(#(_, disguise)) ->
      changed_by(
        look:,
        slots: slots_of(disguise:),
        after: Look(
          ..look,
          held: list.filter(look.held, fn(held) { held.0 != source }),
        ),
      )
  }
}

/// The look with its base now `base`, and the visuals whose shown visual changed, in slot
/// order: the visual of a slot the new base holds an item in, and display 0 for a slot it
/// empties (`opcode.0x933.empty_display`). A slot a disguise holds reports nothing, and
/// shows the new base when the disguise ends.
pub fn rebased(
  look look: Look,
  base base: List(ItemVisual),
) -> #(Look, List(ItemVisual)) {
  changed_by(
    look:,
    slots: list.map(list.append(look.base, base), fn(visual) { visual.slot }),
    after: Look(..look, base:),
  )
}

/// The look with the guild's marks now `marks`, none for a player that shows no holomark, and
/// the visuals whose shown visual changed, in slot order.
pub fn marked(
  look look: Look,
  marks marks: List(ItemVisual),
) -> #(Look, List(ItemVisual)) {
  changed_by(
    look:,
    slots: list.map(list.append(look.marks, marks), fn(visual) { visual.slot }),
    after: Look(..look, marks:),
  )
}

/// The item visuals a 0x262 of the player lists: the base with each disguised or marked
/// slot's entry replaced by what shows there, or added.
pub fn visuals(look look: Look) -> List(ItemVisual) {
  let over =
    look.held
    |> list.flat_map(fn(held) { slots_of(disguise: held.1) })
    |> list.append(list.map(look.marks, fn(visual) { visual.slot }))
    |> list.unique
    |> list.sort(by: int.compare)
  let replaced =
    list.map(look.base, fn(visual) {
      case list.contains(over, visual.slot) {
        True -> shown(look:, slot: visual.slot)
        False -> visual
      }
    })
  let added =
    list.filter(over, fn(slot) {
      !list.any(look.base, fn(visual) { visual.slot == slot })
    })
  list.append(replaced, list.map(added, fn(slot) { shown(look:, slot:) }))
}

/// The slots a disguise names, as the 0x933 and the 0x262 carry them.
fn slots_of(disguise disguise: Disguise) -> List(Int) {
  list.map(disguise.shown, fn(shown) { shown.slot.value })
}

/// What `look` shows in `slot`: the newest disguise that names the slot, else the guild's
/// mark in it, else the base's visual for it, else display 0 (`opcode.0x933.empty_display`).
fn shown(look look: Look, slot slot: Int) -> ItemVisual {
  let disguised =
    list.find_map(look.held, fn(held) {
      list.find(held.1.shown, fn(shown) { shown.slot.value == slot })
    })
  case disguised {
    Ok(shown) -> worn_visual.item_visual(worn: shown)
    Error(Nil) ->
      case
        list.append(look.marks, look.base)
        |> list.find(fn(visual) { visual.slot == slot })
      {
        Ok(visual) -> visual
        Error(Nil) ->
          ItemVisual(slot:, display_id: 0, item_color_set_id: 0, dye: 0)
      }
  }
}

/// `after`, and the visuals of `slots` whose shown visual differs between `look` and
/// `after`, in slot order.
fn changed_by(
  look look: Look,
  slots slots: List(Int),
  after after: Look,
) -> #(Look, List(ItemVisual)) {
  let changed =
    slots
    |> list.unique
    |> list.sort(by: int.compare)
    |> list.filter_map(fn(slot) {
      let now = shown(look: after, slot:)
      case now == shown(look:, slot:) {
        True -> Error(Nil)
        False -> Ok(now)
      }
    })
  #(after, changed)
}

/// What a disguise does not do that the client's does.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Disguises",
      missing: "what dataBits03 of a DisguiseOutfit row does: it is 1 on both ExoSuit rows and on 17 others, and no client code reads a type 112 row, so the plan reads it as nothing",
    ),
  ]
}
