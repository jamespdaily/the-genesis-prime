//// The unit's side of the character's copies on the game connection (genesis_prime/game/copies):
//// a copy taken above the revision the unit holds is written as the unit writes it, in the order
//// the player's client reads it, and answered with `Applied`.
////
//// ```
//// Copy(revision, BarsChanged(bars), before)
////   ─▶ `before` (the answer of the ability builder), then, when the held AMPs changed, the
////      standing spells they start or end (`casting.standing_changed`)
//// Copy(revision, LevelChanged(level, after_stat), before)
////   ─▶ `before` (0x1ac), 0x938 stat 10, `after_stat` (0x169, 0x111, 0x1a0), the news Level to
////      each viewer, then the gear's bases at the level: 0x93a and the news of the bases
//// ```
////
//// - **A copy at or below the held revision crashes the connection.** One sender sends a kind in
////   revision order and a copy for a unit that left goes to its address, which the registry drops,
////   so a stale copy at a live unit is a bug; no `Applied` would come and the link would wait for
////   its `Settled` for good.
//// - **A level the bases cannot be worked out for ends the connection** with the player as it was
////   before the gain, as the experience did before the split: the caller discards the result.
//// - **The gear is the character's** (`entered.character.gear`, which it stored at the new level
////   before it sent the copy) until the gear is a copy of its own.

import genesis_prime/client_connection.{type Request}
import genesis_prime/connection/frame.{type Frame}
import genesis_prime/game/connection/frames as connection_frames
import genesis_prime/game/connection/properties as connection_properties
import genesis_prime/game/connection/state.{type Session} as connection_state
import genesis_prime/game/copies.{Applied, Stale}
import genesis_prime/game/gear
import genesis_prime/game/world_entry
import genesis_prime/shared/class_resource
import genesis_prime/shared/copy.{
  type Bars, type Change, BarsChanged, GearChanged, ItemsChanged, LevelChanged,
  QuestsChanged,
}
import genesis_prime/shared/player_unit
import genesis_prime/shared/unit_fields
import genesis_prime/shared/unit_news
import genesis_prime/shared/unit_properties
import genesis_prime/step.{type ConnectionEffect, type Effect, type Now}
import gleam/bool
import gleam/int
import gleam/list

/// The copy taken by the unit of `session`, and the effects it wrote in order; `Error` is why
/// the unit cannot take it and the connection must end.
pub fn applied(
  session session: Session,
  now now: Now,
  entered entered: world_entry.Entered,
  revision revision: Int,
  change change: Change,
  before before: List(Frame),
) -> Result(
  #(Session, List(Effect(ConnectionEffect(Request)))),
  gear.HealthError,
) {
  case copies.take(copies: entered.copies, revision:, change:) {
    Stale(held:) ->
      panic as {
        "the unit holds revision "
        <> int.to_string(held)
        <> " and was given a copy at "
        <> int.to_string(revision)
        <> ": no sender gives a unit a copy that is not above it"
      }
    Applied(copies:, change:) -> {
      let written = list.map(before, connection_state.to_client(session, _))
      let session =
        connection_state.with_entered(session:, change: fn(entered) {
          world_entry.Entered(..entered, copies:)
        })
      case change {
        BarsChanged(bars:) ->
          Ok(barred(session:, now:, entered:, bars:, written:))
        LevelChanged(level:, gear:, after_stat:, ..) ->
          leveled(
            session:,
            now:,
            entered:,
            level:,
            gear:,
            after_stat:,
            written:,
          )
        // The unit writes nothing for the quests: `copies` holds them, and what it reads
        // (the view, the buttons) is read from there.
        QuestsChanged(..) -> Ok(#(session, written))
        ItemsChanged(..) | GearChanged(..) -> panic as "not built"
      }
    }
  }
}

/// A copy of the bars applied: the held AMPs decide the standing spells, which start after
/// `written`; the tiers a press reads are already in the unit's copies.
fn barred(
  session session: Session,
  now now: Now,
  entered entered: world_entry.Entered,
  bars bars: Bars,
  written written: List(Effect(ConnectionEffect(Request))),
) -> #(Session, List(Effect(ConnectionEffect(Request)))) {
  use <- bool.guard(
    when: bars.held_amps == entered.copies.bars.held_amps,
    return: #(session, written),
  )
  let #(session, standing) = session.standing(session, now)
  #(session, list.append(written, standing))
}

/// A level applied: the unit's stat 10 and properties, the gear's bases at it, and the frames
/// in the order the client reads them (0x938 before the points and abilities, which re-read the
/// level; `opcode.0x111.ability_level_up`).
fn leveled(
  session session: Session,
  now now: Now,
  entered entered: world_entry.Entered,
  level level: Int,
  gear worn: gear.Gear,
  after_stat after_stat: List(Frame),
  written written: List(Effect(ConnectionEffect(Request))),
) -> Result(
  #(Session, List(Effect(ConnectionEffect(Request)))),
  gear.HealthError,
) {
  let tables = session.settings.tables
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
      let session =
        connection_state.with_entered(session:, change: fn(entered) {
          world_entry.Entered(
            ..entered,
            unit: player_unit.with_gear(
              record: player_unit.with_integer_stat(
                record: entered.unit,
                stat_id: unit_fields.level_stat,
                value: level,
              ),
              replacing: entered.copies.gear.visuals,
              item_visuals: worn.visuals,
              bases:,
              defaults: unit_properties.defaults(tables:),
              shield: gear.shield_capacity(gear: worn),
            ),
            properties: unit_properties.at_level(
              properties: entered.properties,
              level:,
            ),
          )
        })
      let told =
        list.flatten([
          written,
          [
            connection_state.to_client(
              session,
              connection_frames.level_frame(unit_id: entered.unit_id, level:),
            ),
          ],
          list.map(after_stat, connection_state.to_client(session, _)),
          [connection_state.broadcast(entered:, news: unit_news.Level(level:))],
        ])
      let #(session, followed) =
        connection_properties.rebased(
          session:,
          now:,
          bases:,
          shield: worn.properties.shield,
        )
      Ok(#(session, list.append(told, followed)))
    }
  }
}
