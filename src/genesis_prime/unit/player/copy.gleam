//// The unit's side of the character's copies on the game connection (genesis_prime/unit/player/copies):
//// a copy taken above the revision the unit holds is written as the unit writes it, in the order
//// the player's client reads it, and answered with `Applied`.
////
//// ```
//// Copy(revision, BarsChanged(bars), before)
////   ─▶ `before` (the answer of the ability builder), then, when the held AMPs changed, the
////      standing spells they start or end (`standing`)
//// Copy(revision, LevelChanged(level, gear, gear_revision, after_stat), before)
////   ─▶ `before` (0x1ac), 0x938 stat 10, `after_stat` (0x169, 0x111, 0x1a0), the news Level to
////      each viewer, then the gear's bases at the level: 0x93a and the news of the bases
//// Copy(revision, ItemsChanged(items, answered), before)
////   ─▶ `before` (the move's 0x569, a sale's frames), then the true frame of each correction
////      (`item_charge.trued`) when the copy answered a spend the unit predicted otherwise
//// Copy(revision, GearChanged(gear), before)
////   ─▶ the look 0x933 and its news, the properties 0x93a and theirs, a warning for each worn item
////      newly read as giving nothing, then the standing spells the worn items start or end (`standing`)
//// Copy(revision, PathChanged(path), before)
////   ─▶ `before` only (the path's own frames are the character's): `copies` holds the path
//// Copy(revision, TitleChanged(id), before)
////   ─▶ `before`, 0x189 for the player, the news `TitleChanged` to each viewer; the unit's record holds id
//// Copy(revision, GuildChanged(nameplate, holomark), before)
////   ─▶ `before`; for a changed name, type or ids, 0x4ae (a changed name or type) and 0x4d4 for the player and the news `GuildChanged` to
////      each viewer, and the record holds them; then the holomark's visuals that changed, as the look's
//// Copy(revision, BodyChanged(visuals, bones), before)
////   ─▶ `before`, the look 0x933 and its news for the slots that changed, then 0x931 and
////      `BonesChanged` when the bones did; the unit's record holds both
//// Copy(revision, GroupChanged(id), before)
////   ─▶ `before`, 0x936 for the player, the news `GroupChanged` to each viewer, `GroupChanged`
////      to the map; the unit's record holds id
//// Copy(revision, PvpFlagChanged(flags), before)
////   ─▶ `before`, 0x8bd for the player unless it is in a duel, the news `PvpFlags` to each
////      viewer; the unit's record holds the flags
//// Copy(revision, TradeskillsChanged(tiers), before)
////   ─▶ `before` only: `copies` holds the tiers
//// Copy(revision, AchievementsChanged(entries), before)
////   ─▶ `before` only: `copies` holds the entries, which a prerequisite of type 7 or 201 reads
//// ```
////
//// - **The standing spells follow the unit's frames**: a copy that changes them says so
////   (`Copied.standing`) and the host starts and ends them after the unit's outs, since the
////   cast module is above this one (genesis_prime/unit/spell/casting `standing_changed`).
//// - **A copy at or below the held revision crashes the connection.** One sender sends a kind in
////   revision order and a copy for a unit that left goes to its address, which the registry drops,
////   so a stale copy at a live unit is a bug; no `Applied` would come and the link would wait for
////   its `Settled` for good.
//// - **A level the bases cannot be worked out for ends the connection** with the player as it was
////   before the gain, as the experience did before the split: the caller discards the result.
//// - **The gear is the unit's own copy** (`entered.copies.gear`): a level carries the gear at the
////   new level, and a change of the worn items is a copy of its own, written as the look, the
////   properties, the warnings and the standing spells, in that order.

import genesis_prime/data/message/item_visual.{type ItemVisual}
import genesis_prime/data/message/unit_create_player.{UnitCreatePlayer}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/guild/holomark
import genesis_prime/shared/item/gear
import genesis_prime/shared/item/item_charge
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/unit/copy.{
  type Bars, type Change, AchievementsChanged, BarsChanged, BodyChanged,
  GearChanged, GroupChanged, GuildChanged, ItemsChanged, LevelChanged,
  PathChanged, PvpFlagChanged, QuestsChanged, TitleChanged, TradeskillsChanged,
}
import genesis_prime/shared/unit/player_unit
import genesis_prime/shared/unit/unit_fields
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/player/copies.{Applied, Stale}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/sight/look as connection_look
import genesis_prime/unit/sight/properties as connection_properties
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}

/// What the unit made of a copy: the unit it leaves, what it does in order, and whether the
/// standing spells follow, which the host starts and ends after those outs (the held AMPs or
/// the worn items changed).
pub type Copied {
  Copied(state: unit_state.State, outs: List(Out), standing: Bool)
}

/// The copy taken by the unit `entered`, and what it did in order; `Error` is why the unit
/// cannot take it and the connection must end.
pub fn applied(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  revision revision: Int,
  change change: Change,
  before before: List(Frame),
) -> Result(Copied, gear.HealthError) {
  case copies.take(copies: entered.copies, revision:, change:) {
    Stale(held:) ->
      panic as {
        "the unit holds revision "
        <> int.to_string(held)
        <> " and was given a copy at "
        <> int.to_string(revision)
        <> ": no sender gives a unit a copy that is not above it"
      }
    Applied(copies:, change:, corrections:) -> {
      let written = list.map(before, out.Write)
      let held = unit_state.State(..entered, copies:)
      case change {
        BarsChanged(bars:) -> Ok(barred(entered:, held:, bars:, written:))
        LevelChanged(level:, gear:, after_stat:, ..) ->
          leveled(
            entered:,
            held:,
            unit_settings:,
            now:,
            level:,
            gear:,
            after_stat:,
            written:,
          )
        // The unit writes nothing for the quests: `copies` holds them, and what it reads
        // (the view, the buttons) is read from there. It writes nothing for the path either:
        // what it reads (the spell gate) is read from `copies`, and the sight recheck that
        // follows every input (`take.settled`, `visibility_check.checked`) reads the path the
        // same way, so a creature a path gates is shown or hidden by the input that applied
        // the copy, and one an achievement gates in the same way. The tradeskill tiers are read by
        // the next press.
        QuestsChanged(..)
        | PathChanged(..)
        | TradeskillsChanged(..)
        | AchievementsChanged(..) ->
          Ok(Copied(state: held, outs: written, standing: False))
        // The title is the unit's record's own: the player's client is told 0x189, each viewer
        // is told by the news, and a viewer or ghost made later reads the record.
        TitleChanged(title_id:) -> Ok(titled(held:, title_id:, written:))
        BodyChanged(visuals:, bones:) ->
          Ok(bodied(held:, visuals:, bones:, written:))
        GuildChanged(nameplate:, holomark: worn) ->
          Ok(guilded(
            held:,
            nameplate:,
            worn:,
            tables: unit_settings.tables,
            written:,
          ))
        GroupChanged(group_id:) -> Ok(grouped(held:, group_id:, written:))
        PvpFlagChanged(pvp_flags:) -> Ok(flagged(held:, pvp_flags:, written:))
        // The unit writes nothing for the items: `copies` holds them, and what it reads (the
        // item a press names, the checks of a prerequisite) is read from there.
        ItemsChanged(..) ->
          Ok(Copied(
            state: held,
            outs: list.append(
              written,
              list.map(
                list.flat_map(corrections, fn(correction) {
                  item_charge.trued(
                    tables: unit_settings.tables,
                    predicted: correction.predicted,
                    held: correction.held,
                    now_unix_ms: step.unix_milliseconds(now:),
                  )
                }),
                out.Write,
              ),
            ),
            standing: False,
          ))
        GearChanged(gear:) ->
          geared(entered:, held:, unit_settings:, now:, gear:, written:)
      }
    }
  }
}

/// A copy of the title applied: the unit's record holds it, and 0x189 and the news tell it.
fn titled(
  held held: unit_state.State,
  title_id title_id: Int,
  written written: List(Out),
) -> Copied {
  let state =
    unit_state.State(..held, unit: UnitCreatePlayer(..held.unit, title_id:))
  seen_by_others(
    state:,
    written:,
    frame: connection_frames.unit_title_frame(unit_id: held.unit_id, title_id:),
    news: unit_news.TitleChanged(title_id:),
    also: [],
  )
}

/// A copy of the PvP flags applied: as `titled`, with 0x8bd. In a duel the player's own client
/// holds the duel's flag, so it is told the record's flags at the duel's end
/// (genesis_prime/unit/player/duel).
fn flagged(
  held held: unit_state.State,
  pvp_flags pvp_flags: Int,
  written written: List(Out),
) -> Copied {
  let state =
    unit_state.State(..held, unit: UnitCreatePlayer(..held.unit, pvp_flags:))
  let news = unit_news.PvpFlags(pvp_flags:)
  case held.duel_opponent {
    Some(_) ->
      Copied(
        state:,
        outs: list.append(written, [unit_tell.broadcast(entered: state, news:)]),
        standing: False,
      )
    None ->
      seen_by_others(
        state:,
        written:,
        frame: connection_frames.unit_pvp_flags_frame(
          unit_id: held.unit_id,
          pvp_flags:,
        ),
        news:,
        also: [],
      )
  }
}

/// A copy of a new body applied: the unit's record holds the body's visuals under the worn
/// items' and the bone values, so a viewer or ghost made later is created with them; the slots
/// that changed are 0x933 to the player and the news to each viewer (a disguise's and the
/// guild's marks' slots stay), then, for changed bones, 0x931 and its news.
fn bodied(
  held held: unit_state.State,
  visuals visuals: List(ItemVisual),
  bones bones: List(Int),
  written written: List(Out),
) -> Copied {
  let unit =
    player_unit.with_body(
      record: held.unit,
      body: visuals,
      worn: held.copies.gear.visuals,
      bones:,
    )
  let #(state, drawn) =
    connection_look.rebased(
      entered: unit_state.State(..held, unit:),
      base: unit.tail.item_visuals,
    )
  let written = list.append(written, drawn)
  case bones == held.unit.bone_values {
    True -> Copied(state:, outs: written, standing: False)
    False ->
      seen_by_others(
        state:,
        written:,
        frame: connection_frames.unit_bones_frame(
          unit_id: state.unit_id,
          bones:,
        ),
        news: unit_news.BonesChanged(bones:),
        also: [],
      )
  }
}

/// A copy of the guild applied: the name and the ids as `renamed` tells them, then the
/// holomark's visuals that changed, 0x933 to the player and the news to each viewer.
fn guilded(
  held held: unit_state.State,
  nameplate nameplate: Option(copy.Nameplate),
  worn worn: Option(copy.Holomark),
  tables tables: table_store.Tables,
  written written: List(Out),
) -> Copied {
  let named = renamed(held:, nameplate:, written:)
  let marks = case worn {
    Some(copy.Holomark(banner:, choice:)) ->
      holomark.marks(
        tables:,
        banner:,
        choice:,
        sides: reward_property.holomark_sides(
          tables:,
          system: reward_property.hybrid_system,
          tier: reward_property.signature_tier,
        ),
      )
    None -> []
  }
  let #(state, drawn) = connection_look.marked(entered: named.state, marks:)
  Copied(..named, state:, outs: list.append(named.outs, drawn))
}

/// The name and type over the head and the guild ids, when any changed: as `titled`, with
/// 0x4d4, and 0x4ae ahead of it when the name or the type changed.
fn renamed(
  held held: unit_state.State,
  nameplate nameplate: Option(copy.Nameplate),
  written written: List(Out),
) -> Copied {
  let #(guild_name, guild_type, guild_ids) = case nameplate {
    Some(nameplate) -> #(
      nameplate.name,
      nameplate.guild_type,
      nameplate.guild_ids,
    )
    None -> #("", 0, [])
  }
  let named = case
    held.unit.guild_name == guild_name && held.unit.guild_type == guild_type
  {
    True -> None
    False -> Some(#(guild_name, guild_type))
  }
  use <- bool.guard(
    when: named == None && held.unit.guild_ids == guild_ids,
    return: Copied(state: held, outs: written, standing: False),
  )
  let state =
    unit_state.State(
      ..held,
      unit: UnitCreatePlayer(..held.unit, guild_name:, guild_type:, guild_ids:),
    )
  let frames =
    connection_frames.unit_guild_frames(
      unit_id: held.unit_id,
      named:,
      guild_ids:,
    )
  Copied(
    state:,
    outs: list.flatten([
      written,
      list.map(frames, out.Write),
      [
        unit_tell.broadcast(
          entered: state,
          news: unit_news.GuildChanged(named:, guild_ids:),
        ),
      ],
    ]),
    standing: False,
  )
}

/// A copy of the group applied: as `titled`, with 0x936, and the map told the id its player is
/// in.
fn grouped(
  held held: unit_state.State,
  group_id group_id: Int,
  written written: List(Out),
) -> Copied {
  let state =
    unit_state.State(..held, unit: UnitCreatePlayer(..held.unit, group_id:))
  seen_by_others(
    state:,
    written:,
    frame: connection_frames.unit_group_frame(unit_id: held.unit_id, group_id:),
    news: unit_news.GroupChanged(group_id:),
    also: [
      unit_tell.to_the_map(told: map_message.GroupChanged(
        unit: held.address,
        group_id:,
      )),
    ],
  )
}

/// A copy of what others see of the player, which the unit's record in `state` holds: after
/// `written`, the player's own client is told by `frame` (it names the unit's own id, which a
/// body shows too), then the map relays `news` to each viewer, then `also`.
fn seen_by_others(
  state state: unit_state.State,
  written written: List(Out),
  frame frame: Frame,
  news news: unit_news.News,
  also also: List(Out),
) -> Copied {
  Copied(
    state:,
    outs: list.flatten([
      written,
      [out.Write(frame), unit_tell.broadcast(entered: state, news:)],
      also,
    ]),
    standing: False,
  )
}

/// A copy of the bars applied: the held AMPs decide the standing spells, which start after
/// `written`; the tiers a press reads are already in the unit's copies.
fn barred(
  entered entered: unit_state.State,
  held held: unit_state.State,
  bars bars: Bars,
  written written: List(Out),
) -> Copied {
  Copied(
    state: held,
    outs: written,
    standing: bars.held_amps != entered.copies.bars.held_amps,
  )
}

/// A level applied: the unit's stat 10 and properties, the gear's bases at it, and the frames
/// in the order the client reads them (0x938 before the points and abilities, which re-read the
/// level; `opcode.0x111.ability_level_up`). `held` is the unit with the copy applied, `entered`
/// the unit before it.
fn leveled(
  entered entered: unit_state.State,
  held held: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  level level: Int,
  gear worn: gear.Gear,
  after_stat after_stat: List(Frame),
  written written: List(Out),
) -> Result(Copied, gear.HealthError) {
  let tables = unit_settings.tables
  case
    gear.bases(
      tables:,
      gear: worn,
      level:,
      focus_pool: class_resource.base_focus_pool(resources: entered.resources),
    )
  {
    Error(error) -> Error(error)
    Ok(bases) -> {
      let updated =
        unit_state.State(
          ..held,
          unit: player_unit.with_gear(
            record: player_unit.with_integer_stat(
              record: held.unit,
              stat_id: unit_fields.level_stat,
              value: level,
            ),
            replacing: held.copies.gear.visuals,
            item_visuals: worn.visuals,
            bases:,
            defaults: unit_properties.defaults(tables:),
            shield: gear.shield_capacity(gear: worn),
          ),
          properties: unit_properties.at_level(
            properties: held.properties,
            level:,
          ),
        )
      let told =
        list.flatten([
          written,
          [
            out.Write(connection_frames.level_frame(
              unit_id: entered.unit_id,
              level:,
            )),
          ],
          list.map(after_stat, out.Write),
          [
            unit_tell.broadcast(entered:, news: unit_news.Level(level:)),
          ],
        ])
      let #(updated, followed) =
        connection_properties.rebased(
          entered: updated,
          unit_settings:,
          now:,
          bases:,
          shield: worn.properties.shield,
        )
      Ok(Copied(
        state: updated,
        outs: list.append(told, followed),
        standing: False,
      ))
    }
  }
}

/// A copy of the gear applied: the look, the properties, the warnings for the worn items newly read
/// as giving nothing and the standing spells follow `written`, in the order the client reads
/// them (0x933, then 0x93a, the server's order for the spells since no client fact needs the
/// other). `entered` holds the gear the unit had before the copy.
fn geared(
  entered entered: unit_state.State,
  held held: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  gear worn: gear.Gear,
  written written: List(Out),
) -> Result(Copied, gear.HealthError) {
  let tables = unit_settings.tables
  case
    gear.bases(
      tables:,
      gear: worn,
      level: unit_state.level_of(entered:),
      focus_pool: class_resource.base_focus_pool(resources: entered.resources),
    )
  {
    Error(error) -> Error(error)
    Ok(bases) -> {
      let unit =
        player_unit.with_gear(
          record: entered.unit,
          replacing: entered.copies.gear.visuals,
          item_visuals: worn.visuals,
          bases:,
          defaults: unit_properties.defaults(tables:),
          shield: gear.shield_capacity(gear: worn),
        )
      let warnings =
        list.map(
          gear.warnings(gear: worn, known: Some(entered.copies.gear)),
          fn(text) { out.Log(level: step.LogWarning, text:) },
        )
      let #(updated, look_told) =
        connection_look.rebased(
          entered: unit_state.State(..held, unit:),
          base: unit.tail.item_visuals,
        )
      let #(updated, properties_told) =
        connection_properties.rebased(
          entered: updated,
          unit_settings:,
          now:,
          bases:,
          shield: worn.properties.shield,
        )
      Ok(Copied(
        state: updated,
        outs: list.flatten([written, look_told, properties_told, warnings]),
        standing: True,
      ))
    }
  }
}
