//// The player's properties on the game connection (genesis_prime/connection/connection):
//// its rule (genesis_prime/shared/unit/unit_properties) is kept in the player's `unit/state.State`
//// beside its life and its cast, and this module turns what the cast rule decides
//// into the rule's inputs and carries out what changed.
////
//// ```
//// the cast rule's CasterChangeStarts ─▶ unit_properties.apply  ─┐
//// the cast rule's CasterChangeEnds   ─▶ unit_properties.remove ─┤ changed entries
////                                                           ├─▶ 0x93a to the player's client
////                                                           ├─▶ PropertiesChanged to each viewer
////                                                           ├─▶ player_life.properties_changed:
////                                                           │   maxima, armor, regeneration, 0x92f, 0x938
////                                                           └─▶ class_resource.properties_followed:
////                                                               Focus's pool, shares and cost modifier, the dash energy's maximum
////                                                               and refill factor, 0x935
//// ```
////
//// - **The player and its viewers are told the same entries**, the base and the value
////   of each property whose value changed, in one 0x93a each (`opcode.0x93a`); a
////   viewer's client shows the unit when its news arrives and drops it otherwise
////   (genesis_prime/unit/sight/viewers). A viewer that arrives later is created
////   with the current values in its 0x262 (`frames.appearance_at`).
//// - **A change of the worn items or of the level sets bases** (`rebased`): the
////   gear's base values (7, 35, 36, 42 and a shield's four) are put in as the
////   properties' bases, told in the same one 0x93a as any other change, and a base
////   that comes out as it was is not told.
//// - **The armor follows property 44** (`player_life.armor_followed`): a start tells the
////   maximum, then the armor (0x938 of stat 21 to the player and the news to each viewer);
////   an end tells the armor first and the maximum after (`ended`), since the client keeps
////   an armor above a lowered maximum until the next 0x938
////   (`opcode.0x938.interrupt_armor`).
//// - **A change that moves nothing** is not told: a modifier that leaves a value as it
////   was, a source already held, and an end of a source that is not held: the cast rule's
////   end is told by source to the life's absorb pools as well
////   (genesis_prime/unit/life/absorption), so an end for a pool's source reaches this
////   rule and changes nothing.
//// - **The life follows the properties**: BaseHealth and ShieldCapacityMax are the
////   maxima, HealthRegenMultiplier and ShieldTickTime the regeneration's numbers; the
////   health and shield are kept and capped at a lowered maximum, which the player's
////   client and its viewers are told (`player_life.properties_changed`).
//// - **Focus and the dash energy follow the properties**: BaseFocusPool is its maximum, the recovery
////   shares and rating, the cost modifier and intensity and the level are the numbers its
////   tick and its cost read, and properties 38 and 39 are the dash energy's maximum and
////   refill factor; a pool is kept and capped at a lowered maximum, which the player's
////   client is told, and a raised maximum starts the timer that fills it
////   (`class_resource.properties_followed`).
//// - **A player not held in the world** (a save, a leave) takes no change: the host runs the
////   rule on the unit it holds (the host's `unit_taken`).

import genesis_prime/data/table/id.{type UnitProperty2Id}
import genesis_prime/platform/step/step.{type Now}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/unit/unit_news
import genesis_prime/shared/unit/unit_properties
import genesis_prime/unit/life/life_effect
import genesis_prime/unit/life/player_life
import genesis_prime/unit/life/resource as connection_resource
import genesis_prime/unit/out.{type Out}
import genesis_prime/unit/sight/frames as connection_frames
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/tell as unit_tell
import genesis_prime/unit/unit_settings.{type UnitSettings}
import gleam/list
import gleam/option.{type Option}

/// A modifier of the player's own spell starts (genesis_prime/unit/cast/cast
/// `CasterChangeStarts`).
pub fn started(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  source source: unit_properties.Source,
  modifier modifier: unit_properties.Modifier,
) -> #(unit_state.State, List(Out)) {
  changed(
    entered:,
    unit_settings:,
    now:,
    change: unit_properties.apply(properties: _, source:, modifier:),
    follow: player_life.properties_changed,
  )
}

/// A modifier of the player's own spell ends (genesis_prime/unit/cast/cast
/// `CasterChangeEnds`). The armor follows the maximum down first, and the maximum's 0x93a
/// comes after: the client clamps the armor it is sent to the maximum it holds, and keeps
/// an armor above a lowered maximum until the next 0x938
/// (`opcode.0x938.interrupt_armor`).
pub fn ended(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  source source: unit_properties.Source,
) -> #(unit_state.State, List(Out)) {
  let #(properties, entries) =
    unit_properties.remove(properties: entered.properties, source:)
  let #(entered, armor) =
    life_effect.life_changed(
      entered:,
      unit_settings:,
      now:,
      change: fn(entered) {
        player_life.armor_followed(life: entered.life, properties:)
      },
    )
  let #(entered, lowered) =
    changed_to(
      entered:,
      unit_settings:,
      now:,
      properties:,
      entries:,
      follow: player_life.properties_changed,
    )
  #(entered, list.append(armor, lowered))
}

/// The gear of the player's worn items changes the bases of its properties (an equip, an
/// unequip, a swap, a delete or a level-up): the same told entries and life changes as a
/// modifier's.
pub fn rebased(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  bases bases: List(#(UnitProperty2Id, Float)),
  shield shield: Option(item_property.Shield),
) -> #(unit_state.State, List(Out)) {
  changed(
    entered:,
    unit_settings:,
    now:,
    change: unit_properties.rebased(properties: _, bases:),
    follow: fn(life, properties) {
      player_life.gear_changed(life:, properties:, shield:)
    },
  )
}

/// The unit with the properties changed by `change`, and for the entries it reports: the life
/// taken to the new values by `follow`, 0x93a to the player's client and the news to each
/// viewer, then what the life writes.
fn changed(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  change change: fn(unit_properties.Properties) ->
    #(unit_properties.Properties, List(unit_properties.Changed)),
  follow follow: fn(player_life.Life, unit_properties.Properties) ->
    #(player_life.Life, List(player_life.Effect)),
) -> #(unit_state.State, List(Out)) {
  let #(properties, entries) = change(entered.properties)
  changed_to(entered:, unit_settings:, now:, properties:, entries:, follow:)
}

/// The unit `entered` with its properties now `properties`, which changed the `entries`: held
/// as they are when none changed, else the life taken to the new values by `follow` and
/// everything told.
fn changed_to(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  properties properties: unit_properties.Properties,
  entries entries: List(unit_properties.Changed),
  follow follow: fn(player_life.Life, unit_properties.Properties) ->
    #(player_life.Life, List(player_life.Effect)),
) -> #(unit_state.State, List(Out)) {
  case entries {
    [] -> #(unit_state.State(..entered, properties:), [])
    [_, ..] -> {
      let #(life, life_effects) = follow(entered.life, properties)
      let updated = unit_state.State(..entered, properties:, life:)
      let #(followed, focus) =
        connection_resource.properties_followed(entered: updated)
      #(
        followed,
        list.append(
          told(entered: updated, unit_settings:, now:, entries:, life_effects:),
          focus,
        ),
      )
    }
  }
}

/// 0x93a to the player's client and the news to the map, the same entries, then what
/// the life writes for its new maxima and regeneration.
fn told(
  entered entered: unit_state.State,
  unit_settings unit_settings: UnitSettings,
  now now: Now,
  entries entries: List(unit_properties.Changed),
  life_effects life_effects: List(player_life.Effect),
) -> List(Out) {
  let sent = unit_properties.entries(changed: entries)
  list.flatten([
    [
      out.Write(connection_frames.properties_changed_frame(
        unit_id: entered.unit_id,
        properties: sent,
      )),
    ],
    [
      out.TellMap(unit_tell.broadcast(
        entered:,
        news: unit_news.PropertiesChanged(properties: sent),
      )),
    ],
    life_effect.life_effects(
      entered:,
      unit_settings:,
      now:,
      effects: life_effects,
    ),
  ])
}
