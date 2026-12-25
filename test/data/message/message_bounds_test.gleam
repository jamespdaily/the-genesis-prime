//// The largest case the client's tables allow of each message that play or a table
//// could push past one frame, built with the generated codec and wrapped: the codec
//// writes any length, and `encrypted_frame.wrap` refuses an inner body over
//// `largest_inner_body` (131,058 bytes), which ends the player's connection.

import genesis_prime/character/item/supply_satchel
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/held_item
import genesis_prime/data/message/item_added
import genesis_prime/data/message/player_character_state.{PlayerCharacterState}
import genesis_prime/data/message/quest_active.{QuestActive}
import genesis_prime/data/message/quest_known.{QuestKnown}
import genesis_prime/data/message/quest_log.{QuestLog}
import genesis_prime/data/message/reputation_list.{ReputationList}
import genesis_prime/data/message/spell_damage_description.{
  type SpellDamageDescription, SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_damage.{SpellEffectDamage}
import genesis_prime/data/message/spell_effect_info.{SpellEffectInfo}
import genesis_prime/data/message/spell_effect_result
import genesis_prime/data/message/spell_effect_tick.{SpellEffectTick}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_initial_position.{SpellInitialPosition}
import genesis_prime/data/message/spell_missile_info.{SpellMissileInfo}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_target_info.{SpellTargetInfo}
import genesis_prime/data/message/spell_telegraph_position.{
  SpellTelegraphPosition,
}
import genesis_prime/data/table/game_formula
import genesis_prime/data/table/id.{GameFormulaId, Spell4AoeTargetConstraintsId}
import genesis_prime/data/table/item2
import genesis_prime/data/table/quest2
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell4_aoe_target_constraints
import genesis_prime/data/table/spell4_effects
import genesis_prime/platform/socket/encrypted_frame
import genesis_prime/platform/socket/frame.{type Frame, Frame}
import genesis_prime/platform/store/store
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_frame
import genesis_prime/shared/item/item_property
import genesis_prime/shared/quest/quest_row
import genesis_prime/unit/cast/frame as cast_frame
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import support/client_tables
import support/game_connection_support as connection_support
import support/number_support
import tools/owned_test
import unitest

/// Whether the frame goes in a wrapper.
fn wraps(inner inner: Frame) -> Bool {
  result.is_ok(encrypted_frame.wrap(
    wrapper: encrypted_frame.GameWrapper,
    inner:,
    cipher: connection_support.keyed(),
  ))
}

/// A damage description with no hits, which is what the server sends (`opcode.0x7f8`).
fn damage() -> SpellDamageDescription {
  SpellDamageDescription(
    raw_damage: 1,
    scaled_raw_damage: 1,
    absorbed: 0,
    shield_absorbed: 0,
    health_damage_with_overkill: 1,
    overkill: 0,
    glance: 0,
    killed: 0,
    combat_result: combat_result.Hit,
    damage_type: damage_type.Physical,
    hits: [],
  )
}

/// A go of `targets` targets, each with `effects` effects of the widest result, a
/// damage description, and every position and missile list at its 8-bit count.
fn go_of(targets targets: Int, effects effects: Int) -> Frame {
  let effect =
    SpellEffectInfo(
      spell4_effects_id: 1,
      instance_id: 1,
      delay_ms: 0,
      lifetime_ms: 0,
      result: spell_effect_result.Damage(SpellEffectDamage(damage())),
    )
  let place = SpellPosition(x: 0, y: 0, z: 0)
  let each = number_support.counting(from: 1, count: 255)
  cast_frame.went_frame(SpellGo(
    cast_id: 1,
    ignore_cooldown: 0,
    destination: place,
    targets: list.map(
      number_support.counting(from: 0, count: targets),
      fn(index) {
        SpellTargetInfo(
          unit_id: index + 1,
          index:,
          flags: 0,
          instance_count: 1,
          combat_result: combat_result.Hit,
          effects: list.repeat(effect, times: effects),
        )
      },
    ),
    initial_positions: list.map(each, fn(unit_id) {
      SpellInitialPosition(
        unit_id:,
        target_flags: 0,
        position: place,
        yaw: 0,
        anchor_unit_id: 0,
      )
    }),
    telegraph_positions: list.map(each, fn(unit_id) {
      SpellTelegraphPosition(
        telegraph_damage_id: 1,
        unit_id:,
        target_flags: 0,
        position: place,
        yaw: 0,
        anchor_unit_id: 0,
      )
    }),
    missiles: list.map(each, fn(target_unit_id) {
      SpellMissileInfo(
        start_position: place,
        delay_ms: 0,
        target_unit_id:,
        end_position: place,
        force_launch: 0,
      )
    }),
    phase: 0,
  ))
}

pub fn the_widest_go_of_any_spell_in_the_client_tables_fits_one_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let effects_of =
    list.fold(spell4_effects.all(tables), dict.new(), fn(counts, effect) {
      dict.upsert(counts, effect.spell_id, fn(held) {
        option.unwrap(held, 0) + 1
      })
    })
  // Each spell with an area row and effects: the row's targetCount and two more, the
  // primary target and the caster, and the spell's effect rows.
  let goes =
    list.filter_map(spell4.all(tables), fn(spell) {
      case
        spell.spell4_aoe_target_constraints_id,
        dict.get(effects_of, spell.id)
      {
        0, _ | _, Error(Nil) -> Error(Nil)
        constraints_id, Ok(effects) -> {
          let assert Ok(area) =
            spell4_aoe_target_constraints.get(
              tables:,
              id: Spell4AoeTargetConstraintsId(constraints_id),
            )
            as "a spell's area row is a row of the table"
          Ok(#(area.target_count + 2, effects))
        }
      }
    })
  // A target is 76 bits and an effect with a damage description 357.
  let bits = fn(go: #(Int, Int)) { go.0 * { 76 + 357 * go.1 } }
  let assert Ok(#(targets, effects)) =
    list.max(goes, fn(left, right) { int.compare(bits(left), bits(right)) })
    as "the client's tables hold area spells with effects"
  assert #(targets, effects) == #(82, 23)
    as "Spell4 83147: area row 595's 80 targets and two, and 23 effect rows"
  assert wraps(go_of(targets:, effects:))
}

pub fn the_largest_effect_tick_fits_one_frame_test() -> Nil {
  use <- owned_test.run(10_000)
  // `opcode.0x7f8`: an 8-bit count of descriptions, so 255 at most.
  let tick =
    SpellEffectTick(
      cast_id: 1,
      spell4_effects_id: 1,
      unit_id: 1,
      descriptions: list.repeat(damage(), times: 255),
    )
  assert wraps(cast_frame.ticked_frame(tick))
}

/// The held item of the frame the server writes for one item at a place.
fn held_at(
  location location: Int,
  bag_index bag_index: Int,
) -> held_item.HeldItem {
  let added =
    item_frame.item_added_frame(
      item_guid: bag_index + 1,
      item_id: 1,
      location:,
      bag_index:,
      stack_count: 1,
      random_stats: 0,
      rune_slots: 0,
      charges: 0,
      item_flags: 0,
      time_left_ms: 0,
      refund: None,
      reason: 0,
    )
  let assert Ok(decoded) = item_added.decode(added.body)
    as "the server's own 0x111 reads back"
  decoded.held_item
}

pub fn the_held_items_of_a_character_with_every_slot_filled_fit_one_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let largest_bag =
    list.fold(item2.all(tables), 0, fn(largest, item) {
      item_property.bag_size(tables:, item2_id: item.id)
      |> result.unwrap(None)
      |> option.unwrap(0)
      |> int.max(largest)
    })
  assert largest_bag == 18 as "the largest bag of the client's Item2"
  // The inventory's slot array (0x1403ad100), 31 worn places (indices 0 to 30, the
  // bags among them), the bank's 32 and ten bags (0x1403aecd0), and the realm bank's
  // most (`player.realm_bank_capacity`).
  let places = [
    #(1, 96),
    #(0, 31),
    #(bank_place.bank_location, 32 + 10 * largest_bag),
    #(store.realm_bank_location, bank_place.realm_bank_slots(extra: 1000)),
  ]
  let held_items =
    list.flat_map(places, fn(place) {
      let #(location, slots) = place
      list.map(number_support.counting(from: 0, count: slots), fn(bag_index) {
        held_at(location:, bag_index:)
      })
    })
  assert list.length(held_items) == 589
  let state =
    PlayerCharacterState(
      held_items:,
      currencies: <<0:size(960)>>,
      money_trade_limit: 0,
      experience: 0,
      rest_experience: 0,
      item_proficiencies: 0,
      elder_points: 0,
      periodic_elder_points: 0,
      active_action_set: 0,
      bonus_amp_power: 0,
      bonus_ability_tier_points: 0,
      reputations: ReputationList(unread_1: 0, reputations: []),
      pets: [],
      input_key_set: 0,
      bind_point: 0,
      costume_index: 0,
      attribute_points: 0,
      pvp_flag_time_left_ms: 0,
      unlocked_amps: [],
      supply_satchel_counts: supply_satchel.counts_bytes(held: []),
      gear_score: 0,
      is_pvp_server: 0,
      matching_map_mask: 0,
      character_entitlements: [],
    )
  let assert Ok(body) = player_character_state.encode(state)
  assert wraps(Frame(message_id: player_character_state.message_id, body:))
}

pub fn the_widest_quest_log_the_tables_allow_fits_one_frame_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let quests = quest2.all(tables)
  let #(contracts, others) =
    list.partition(quests, fn(quest) { quest_row.is_contract(quest:) })
  let assert Ok(limit) = game_formula.get(tables:, id: GameFormulaId(655))
    as "GameFormula 655 holds the active quest limit"
  assert #(limit.dataint0, list.length(contracts)) == #(40, 55)
  let #(active, listed) = list.split(others, limit.dataint0)
  // A quest has 6 objective columns, and a known entry is wider than a completed one.
  let log =
    QuestLog(
      completed: [],
      known: list.map(listed, fn(quest) {
        QuestKnown(quest_id: quest.id, state: 1)
      }),
      active: list.map(list.append(active, contracts), fn(quest) {
        QuestActive(
          quest_id: quest.id,
          state: 1,
          placeholder_objective_id: 0,
          flags: 0,
          progress: list.repeat(1, times: 6),
          quest_ms_left: 0,
          objective_ms_left: list.repeat(0, times: 6),
        )
      }),
      reset_time: 0,
    )
  assert list.length(log.known) + list.length(log.active) == list.length(quests)
  let assert Ok(body) = quest_log.encode(log)
  assert wraps(Frame(message_id: quest_log.message_id, body:))
}
