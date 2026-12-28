//// The unit's copy of the player's guild (`copies.take`, `copy.applied` with `GuildChanged`).
//// Expected values come from these places.
//// - `opcode.0x262`: a unit is created with its guild's name, guild type and guild ids, which
////   the client's nameplate shows.
//// - `opcode.0x4ae` and `opcode.0x4d4`: a change while the unit is in view is the name with its
////   guild type, then the whole list of guild ids.

import character/world_entry_support
import genesis_prime/data/message/guild_unit_ids
import genesis_prime/data/message/guild_unit_name
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import gleam/option.{type Option, None, Some}
import root/unit_take_support
import support/game_connection_support
import support/path_change_support as path_support
import tools/owned_test

fn told(
  unit unit: unit_state.State,
  revision revision: Int,
  nameplate nameplate: Option(copy.Nameplate),
) -> #(unit_state.State, List(unit_out.Out)) {
  path_support.told_copy(
    unit:,
    unit_settings: unit_take_support.the_unit_settings(),
    revision:,
    change: copy.GuildChanged(nameplate:, holomark: None),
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
      nameplate: Some(copy.Nameplate(guild_id: 7, name: "Moon")),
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
      news: unit_news.GuildChanged(
        guild_name: "Moon",
        guild_type: 1,
        guild_ids: [7],
      ),
    )
  let #(left, _) = told(unit: guilded, revision: 2, nameplate: None)
  assert created(left) == #("", 0, [])
}
