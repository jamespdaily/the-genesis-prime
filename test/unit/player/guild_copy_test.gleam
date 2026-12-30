//// The unit's copy of the player's guild (`copies.take`, `copy.applied` with `GuildChanged`).
//// Expected values come from these places.
//// - `opcode.0x262`: a unit is created with its guild's name, guild type and guild ids, which
////   the client's nameplate shows.
//// - `opcode.0x4ae` and `opcode.0x4d4`: a change while the unit is in view is the name with its
////   guild type, then the whole list of guild ids.

import character/world_entry_support
import genesis_prime/data/message/guild_standard.{GuildStandard}
import genesis_prime/data/message/guild_standard_part.{GuildStandardPart}
import genesis_prime/data/message/guild_unit_ids
import genesis_prime/data/message/guild_unit_name
import genesis_prime/data/message/unit_item_visuals_changed as visuals
import genesis_prime/platform/store/store
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import root/unit_take_support
import support/game_connection_support
import support/path_change_support as path_support
import tools/owned_test

fn told(
  unit unit: unit_state.State,
  revision revision: Int,
  nameplate nameplate: Option(copy.Nameplate),
  holomark holomark: Option(copy.Holomark),
) -> #(unit_state.State, List(unit_out.Out)) {
  path_support.told_copy(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    revision:,
    change: copy.GuildChanged(nameplate:, holomark:),
  )
}

/// What a viewer that first sees the unit now is told of its guild.
fn created(unit: unit_state.State) -> #(String, Int, List(Int)) {
  let seen =
    connection_frames.appearance_at(
      entered: unit,
      place: game_connection_support.entry_place(),
      now: world_entry_support.now(),
    )
  #(seen.guild_name, seen.guild_type, seen.guild_ids)
}

pub fn guild_nameplate_shows_to_a_new_viewer_test() -> Nil {
  use <- owned_test.run(60_000)
  let unit = unit_take_support.entered()
  assert created(unit) == #("", 0, [])
  let #(guilded, outs) =
    told(
      unit:,
      revision: 1,
      nameplate: Some(
        copy.Nameplate(name: "Moon", guild_type: 1, guild_ids: [7]),
      ),
      holomark: None,
    )
  assert created(guilded) == #("Moon", 1, [7])
  let assert [
    unit_out.Write(name),
    unit_out.Write(ids),
    broadcast,
    unit_out.ToCharacter(..),
  ] = outs
  assert guild_unit_name.decode(name.body)
    == Ok(guild_unit_name.GuildUnitName(
      unit_id: unit.unit_id,
      guild_name: "Moon",
      guild_type: 1,
    ))
  assert guild_unit_ids.decode(ids.body)
    == Ok(guild_unit_ids.GuildUnitIds(unit_id: unit.unit_id, guild_ids: [7]))
  assert broadcast
    == unit_tell.broadcast(
      entered: guilded,
      news: unit_news.GuildChanged(named: Some(#("Moon", 1)), guild_ids: [7]),
    )
  let #(left, _) =
    told(unit: guilded, revision: 2, nameplate: None, holomark: None)
  assert created(left) == #("", 0, [])

  // A circle's name over the head comes with the type 2 and every id of the player.
  let #(circled, outs) =
    told(
      unit:,
      revision: 1,
      nameplate: Some(
        copy.Nameplate(name: "Moon", guild_type: 2, guild_ids: [7, 100]),
      ),
      holomark: None,
    )
  assert created(circled) == #("Moon", 2, [7, 100])
  let assert [unit_out.Write(name), unit_out.Write(ids), ..] = outs
  assert guild_unit_name.decode(name.body)
    == Ok(guild_unit_name.GuildUnitName(
      unit_id: unit.unit_id,
      guild_name: "Moon",
      guild_type: 2,
    ))
  assert guild_unit_ids.decode(ids.body)
    == Ok(
      guild_unit_ids.GuildUnitIds(unit_id: unit.unit_id, guild_ids: [7, 100]),
    )
  // A guild and a circle of one name differ in their type, which is a change.
  let #(typed, outs) =
    told(
      unit: circled,
      revision: 2,
      nameplate: Some(
        copy.Nameplate(name: "Moon", guild_type: 1, guild_ids: [7, 100]),
      ),
      holomark: None,
    )
  assert created(typed) == #("Moon", 1, [7, 100])
  let assert [unit_out.Write(name), ..] = outs
  assert guild_unit_name.decode(name.body)
    == Ok(guild_unit_name.GuildUnitName(
      unit_id: unit.unit_id,
      guild_name: "Moon",
      guild_type: 1,
    ))
  // Another circle joined changes the ids alone: no viewer is sent the name again.
  let #(joined, outs) =
    told(
      unit: typed,
      revision: 3,
      nameplate: Some(
        copy.Nameplate(name: "Moon", guild_type: 1, guild_ids: [7, 100, 101]),
      ),
      holomark: None,
    )
  assert created(joined) == #("Moon", 1, [7, 100, 101])
  let assert [unit_out.Write(ids), broadcast, ..] = outs
  assert ids.message_id == guild_unit_ids.message_id
  assert broadcast
    == unit_tell.broadcast(
      entered: joined,
      news: unit_news.GuildChanged(named: None, guild_ids: [7, 100, 101]),
    )
}

/// The slot and display of each visual of the one 0x933 the unit writes, which its viewers are
/// told too.
fn redrawn(
  unit unit: unit_state.State,
  outs outs: List(unit_out.Out),
) -> List(#(Int, Int)) {
  let assert [changed] =
    list.filter_map(outs, fn(out) {
      case out {
        unit_out.Write(frame) if frame.message_id == visuals.message_id ->
          visuals.decode(frame.body) |> result.replace_error(Nil)
        _ -> Error(Nil)
      }
    })
    as "one 0x933"
  assert list.contains(
    outs,
    unit_tell.broadcast(
      entered: unit,
      news: unit_news.LookChanged(item_visuals: changed.item_visuals),
    ),
  )
    as "the viewers are told the same visuals"
  list.map(changed.item_visuals, fn(visual) {
    #(visual.slot, visual.display_id)
  })
}

pub fn guild_holomark_is_drawn_and_only_a_changed_mark_is_told_test() -> Nil {
  use <- owned_test.run(60_000)
  let nameplate =
    Some(copy.Nameplate(name: "Moon", guild_type: 1, guild_ids: [7]))
  let banner =
    GuildStandard(
      ..store.no_banner,
      background_icon: GuildStandardPart(
        part_id: 4,
        color_1: 0,
        color_2: 0,
        color_3: 0,
      ),
    )
  let choice = store.no_holomark_choice
  let #(marked, outs) =
    told(
      unit: unit_take_support.entered(),
      revision: 1,
      nameplate:,
      holomark: Some(copy.Holomark(banner:, choice:)),
    )
  // GuildStandardPart 4's display 2634, the model and the three marks (`holomark.slots`).
  assert redrawn(unit: marked, outs:)
    == [#(54, 2634), #(56, 5411), #(61, 5580), #(62, 5581), #(63, 5582)]

  let #(_, outs) =
    told(
      unit: marked,
      revision: 2,
      nameplate:,
      holomark: Some(copy.Holomark(
        banner:,
        choice: store.HolomarkChoice(..choice, back_hidden: True),
      )),
    )
  assert redrawn(unit: marked, outs:) == [#(61, 0)]
    as "the hidden back alone empties"

  let #(_, outs) =
    told(unit: marked, revision: 2, nameplate: None, holomark: None)
  assert redrawn(unit: marked, outs:)
    == [#(54, 0), #(56, 0), #(61, 0), #(62, 0), #(63, 0)]
    as "one who leaves shows no mark"
}
