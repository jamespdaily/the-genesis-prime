//// A player's casts as a pure rule (`genesis_prime/unit/cast/cast`): what a 0x9a is
//// answered with, what the cast tells the players who see the caster, its go and
//// finish on a clock the test drives, its child casts, its cooldowns and the
//// client's 0x801. Expected values come from the client's facts, each named at the
//// assertion: `opcode.0x9a`, `opcode.0x7fc`, `opcode.0x7fd`, `opcode.0x7ff`,
//// `opcode.0x7ff.root_parent`, `opcode.0x7f4`, `opcode.0x7fe`, `opcode.0x801`,
//// `0x14039a040`, `0x1403afb10`, `0x1403b14c0`, `0x1403b0880`, `0x14046afc0`,
//// `0x14046b1e0`, `0x140561c30`, `cast.pending_table`, `Spell4CastResult.vital_cost`,
//// `Spell.CodeEnumCastMethod`, `Spell4TargetMechanics.targetType` and the `Spell4.*`
//// records of the abilities (`cast_support` names each value it sets). The rules the
//// client does not settle are the design's choices, each marked as one: the
//// 1.25 m margin of the range check, the refusals 4 and 13 for a bag index not held
//// and a second held press, 90 for a target that is no creature, and the gos of a
//// Multiphase spell at the running sums of its phase delays.

import character/world_entry_support
import connection/intent_support
import genesis_prime/data/message/cast_result.{
  CasterCannotBeDead, IllegalSpellCast, Other, SpellAlreadyCasting,
  SpellCancelled, SpellCooldown, SpellGlobalCooldown, SpellUnknown, WeaponSlot,
}
import genesis_prime/data/message/spell_cast_confirmed
import genesis_prime/data/message/spell_cast_refused.{SpellCastRefused}
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/data/table/id.{
  EldanAugmentationId, Spell4BaseId, Spell4EffectsId,
}
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/platform/store/store.{HeldItem}
import genesis_prime/shared/spell/class_resource.{Gain}
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/spend
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_news.{CastFinished, CastStarted, CastWent}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/cast/tick as cast_tick
import genesis_prime/unit/player/copies
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/string
import qcheck
import support/character_tables
import support/fixture_tables
import tools/owned_test
import unit/cast/cast_support as support

const first_server_id = 2_147_483_648

fn refusal(frame: Frame) -> spell_cast_refused.SpellCastRefused {
  assert frame.message_id == 0x07FC
  let assert Ok(refused) = spell_cast_refused.decode(frame.body)
    as "0x7fc decodes"
  refused
}

fn started_of(frame: Frame) -> SpellStarted {
  assert frame.message_id == 0x07FF
  let assert Ok(started) = spell_started.decode(frame.body) as "0x7ff decodes"
  started
}

/// The refusal a press at the time gets, from a state that has done the steps given.
fn refused_with(
  state state: cast_state.State,
  bag_index bag_index: Int,
  target target: Int,
  at ms: Int,
) -> spell_cast_refused.SpellCastRefused {
  let #(_, effects) = support.pressed(state:, bag_index:, target:, at: ms)
  let assert [frame] = support.writes(effects:)
    as "a refused press writes one 0x7fc and nothing else"
  assert support.tells(effects:) == [] && support.started_timers(effects:) == []
  refusal(frame)
}

pub fn a_0x9a_with_client_cast_id_0_ends_the_connection_and_a_press_bit_of_0_is_logged_and_ignored_test() -> Nil {
  use <- owned_test.run(5000)
  assert cast.take(
      target_of: support.nothing_shown,
      cast: cast_state.new(),
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 0,
        bag_index: 3,
        target: 0,
        press: 1,
      )),
      caster: support.caster(),
      plans: support.plans(),
      now: support.at(ms: 1000),
    )
    == Error(cast_state.NoClientCastId)
    as "opcode.0x9a: the cast id is the client's counter, never 0"
  let assert Ok(#(_, effects)) =
    cast.take(
      target_of: support.nothing_shown,
      cast: cast_state.new(),
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: 3,
        target: 0,
        press: 0,
      )),
      caster: support.caster(),
      plans: support.plans(),
      now: support.at(ms: 1000),
    )
    as "a press bit of 0 is the hold-to-cast setting, not a refusal"
  assert support.writes(effects:) == [] && support.tells(effects:) == []
    as "ignored: nothing is written or told"
  assert list.length(effects) == 1 as "and one log line says so"
}

pub fn a_bag_index_the_player_does_not_hold_is_refused_with_spell_id_0_and_result_4_test() -> Nil {
  use <- owned_test.run(5000)
  assert refused_with(
      state: cast_state.new(),
      bag_index: 99,
      target: 0,
      at: 1000,
    )
    == SpellCastRefused(client_cast_id: 9, spell4_id: 0, result: SpellUnknown)
    as "0x14039a040 gives 4 (SpellUnknown) for a bag index past the bag: the server's choice, which the client allows"
}

pub fn a_press_while_a_cast_is_live_is_refused_13_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  assert refused_with(state:, bag_index: 3, target: 0, at: 1500)
    == SpellCastRefused(
      client_cast_id: 9,
      spell4_id: 58_591,
      result: SpellAlreadyCasting,
    )
    as "0x1403afb10: 13 while the caster's current cast is live; Telekinetic Strike's 1250 ms cast is"
}

pub fn a_press_with_more_than_500_ms_of_the_global_cooldown_left_is_refused_14_for_kinds_0_and_2_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 5, target: 0, at: 1000)
  assert refused_with(state:, bag_index: 10, target: 0, at: 1100).result
    == SpellGlobalCooldown
    as "Gate (kind 1, SpellCoolDown 155: 750 ms) started the global cooldown at the accept; 650 ms is left, and a kind 2 spell is refused while it runs (0x1403b14c0)"
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 5, target: 0, at: 1000)
  assert refused_with(state:, bag_index: 0, target: 0, at: 1100).result
    == SpellGlobalCooldown
    as "kind 0 (Telekinetic Strike) is refused while it runs too"
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 3, target: 0, at: 1000)
  let #(_, effects) =
    support.pressed(state:, bag_index: 10, target: 0, at: 1100)
  assert accepted(effects:)
    as "Kick has kind 3, which starts no global cooldown (0x14046afc0)"
}

pub fn a_press_with_more_than_500_ms_of_its_own_cooldown_left_is_refused_15_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 3, target: 0, at: 1000)
  assert refused_with(state:, bag_index: 3, target: 0, at: 10_000)
    == SpellCastRefused(
      client_cast_id: 9,
      spell4_id: 58_591,
      result: SpellCooldown,
    )
    as "Spell4.58591: a cooldown of 20 s, started by the go at 1000, has 11 s left at 10000"
}

pub fn a_press_during_staggers_child_with_no_cast_bar_is_accepted_and_one_during_a_cast_bar_is_refused_13_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    support.pressed(state: cast_state.new(), bag_index: 4, target: 0, at: 1000)
  let assert [_, ..] = support.started_timers(effects:)
    as "Stagger's child 38780 is a Multiphase spell with phases to come, so it is live for 700 ms"
  let #(_, effects) = support.pressed(state:, bag_index: 3, target: 0, at: 1100)
  assert accepted(effects:)
    as "0x14053dd00: only a spell with a cast bar is the unit's current cast, and Spell4Base 23162 has castBarType 0 and no cast time, so 13 is not given while it is live (0x1403afb10)"
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  assert refused_with(state:, bag_index: 3, target: 0, at: 1100).result
    == SpellAlreadyCasting
    as "a press during Telekinetic Strike's cast bar is refused 13"
  assert refused_with(state:, bag_index: 3, target: 0, at: 1700).result
    == SpellAlreadyCasting
    as "with 550 ms of the cast left, more than the queue window of 500: refused 13, the server's choice (cast.press_queue: the client never refuses an ability press with 13)"
}

pub fn a_press_with_exactly_the_queue_window_left_is_held_for_the_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let #(held, effects) =
    support.pressed(state:, bag_index: 3, target: 0, at: 1750)
  assert support.writes(effects:) == []
    && support.started_timers(effects:) == []
    as "0x1403b14c0 sends the press with up to 500 ms left: Telekinetic Strike's 1250 ms cast started at 1000 has exactly cast_state.queue_window_ms left at 1750, so the server answers nothing yet"
  assert case held.held {
    option.Some(cast_state.Held(until: cast_state.CastClears, ..)) -> True
    option.Some(cast_state.Held(until: cast_state.CooldownEnds, ..))
    | option.None -> False
  }
    as "the press is held until the cast clears, not refused 13 (the server's choice)"
  assert cast_state.queue_window_ms == 500
    as "the window the rows are written against"
}

pub fn a_0x801_clears_the_current_cast_whatever_cast_it_names_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let assert Ok(#(state, _)) =
    cast.take(
      target_of: support.nothing_shown,
      cast: state,
      asked: intent_support.cancelled(body: support.cancel_body(
        cast_id: 2_147_483_648,
        reason: SpellCancelled,
        bit: 1,
      )),
      caster: support.caster(),
      plans: support.plans(),
      now: support.at(ms: 1100),
    )
    as "a cancel of an id that is no live cast of the caster is accepted"
  let #(_, effects) = support.pressed(state:, bag_index: 3, target: 0, at: 1200)
  assert accepted(effects:)
    as "cast.current_cast: the client clears the player's current cast before every 0x801 it sends, whatever cast that is, so Telekinetic Strike no longer counts as casting"
}

pub fn a_live_cast_whose_spell_lets_a_press_through_does_not_block_it_and_the_go_of_a_normal_cast_frees_the_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 8, target: 0, at: 1000)
  let #(_, effects) = support.pressed(state:, bag_index: 3, target: 0, at: 1100)
  assert accepted(effects:)
    as "0x1403afb10: a live cast with the spell flags 0x20, 8 or 4 gives no 13 (a planted spell with a cast bar and the flag)"
  let #(state, effects) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let #(state, _) = support.run_timers(state:, effects:, from_ms: 1000)
  let #(_, effects) = support.pressed(state:, bag_index: 3, target: 0, at: 2300)
  assert accepted(effects:)
    as "0x14053e5a0: the go of a Normal cast clears the current cast, and its finish follows at once"
}

fn refusal_result(frame: Frame) -> cast_result.CastResult {
  refusal(frame).result
}

pub fn a_spell_that_needs_the_weapon_is_refused_169_when_slot_16_holds_none_test() -> Nil {
  use <- owned_test.run(5000)
  let unarmed = cast_state.Caster(..support.caster(), weapon: None)
  let #(_, effects) =
    support.pressed_by(
      state: cast_state.new(),
      caster: unarmed,
      bag_index: 9,
      target: 0,
      at: 1000,
    )
  assert list.map(support.writes(effects:), refusal_result) == [WeaponSlot]
    as "0x1403afb10: weapon slot 1 (Zap) needs an item in slot 16"
  let #(_, effects) =
    support.pressed_by(
      state: cast_state.new(),
      caster: unarmed,
      bag_index: 3,
      target: 0,
      at: 1000,
    )
  assert accepted(effects:)
    as "Kick needs no weapon (Spell4Base 38017: weaponSlot 0)"
}

pub fn a_spell_that_needs_the_weapon_is_refused_with_169_after_the_weapon_is_unequipped_test() -> Nil {
  use <- owned_test.run(10_000)
  let character =
    world_entry_support.character(class: 2, faction: 166, level: 1)
  let worn = world_entry_support.novice_items(character:)
  // The items the store holds once the weapon's move to the first slot of the bag
  // has been saved.
  let unequipped =
    list.map(worn, fn(item) {
      case item.location == 0 && item.bag_index == 16 {
        True -> HeldItem(..item, location: 1, bag_index: 0)
        False -> item
      }
    })
  let caster_holding = fn(items) {
    let #(_, entered) =
      world_entry_support.entry_holding(
        tables: character_tables.shared(),
        character:,
        items:,
      )
    casting.caster_of(tables: character_tables.shared(), entered:)
  }
  // The Engineer's third ability, bag index 2, is Zap: weapon slot 1, a spell that
  // needs an item in slot 16 (`0x1403afb10`).
  let #(_, effects) =
    support.pressed_by(
      state: cast_state.new(),
      caster: caster_holding(worn),
      bag_index: 2,
      target: 0,
      at: 1000,
    )
  assert !list.contains(support.refusals(effects:), WeaponSlot)
    as "0x1403afb10: with the weapon held at location 0, index 16, Zap is not refused for the weapon slot"
  let #(_, effects) =
    support.pressed_by(
      state: cast_state.new(),
      caster: caster_holding(unequipped),
      bag_index: 2,
      target: 0,
      at: 1000,
    )
  assert list.map(support.writes(effects:), refusal_result) == [WeaponSlot]
    as "0x1403afb10: weapon slot 1 needs an item in slot 16, and the weapon is in a bag now: refused with 169, as the cast rule does"
  assert cast_result.to_value(WeaponSlot) == 169
    as "Spell.CodeEnumCastResult: the weapon slot refusal is 169"
}

pub fn a_press_that_lacks_the_weapon_and_meets_a_live_cast_is_refused_13_not_169_test() -> Nil {
  use <- owned_test.run(5000)
  let unarmed = cast_state.Caster(..support.caster(), weapon: None)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let #(_, effects) =
    support.pressed_by(
      state:,
      caster: unarmed,
      bag_index: 7,
      target: 0,
      at: 1100,
    )
  assert list.map(support.writes(effects:), refusal_result)
    == [SpellAlreadyCasting]
    as "0x1403afb10 checks the current cast (line 87) before the weapon (line 689), so Electrocute (weapon slot 1, propertyFlags 0x4000042: no casting exemption) is refused 13 during Telekinetic Strike's cast"
}

pub fn with_500_ms_or_less_of_a_cooldown_left_the_press_is_held_and_starts_when_it_ends_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 5, target: 0, at: 1000)
  let #(state, effects) =
    support.pressed(state:, bag_index: 10, target: 0, at: 1300)
  assert support.writes(effects:) == [] && support.tells(effects:) == []
    as "0x1403b14c0: 450 ms of the global cooldown is within the queue window, so the client sent the press and the server answers nothing yet"
  let assert [#(timer, after_ms)] = support.started_timers(effects:)
  assert after_ms == 450
    as "the held press starts when the cooldown ends: 1000 + 750 - 1300"
  assert refused_with(state:, bag_index: 3, target: 0, at: 1400).result
    == SpellAlreadyCasting
    as "a second press while one is held is refused 13 (the design's choice)"
  let #(_, effects) = support.fired(state:, timer:, at: 1750)
  assert accepted(effects:) as "the held press is accepted when its timer fires"
}

pub fn an_accepted_press_answers_0x7fd_to_the_caster_and_tells_0x7ff_with_root_own_id_and_parent_0_to_each_viewer_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    support.pressed(state: cast_state.new(), bag_index: 8, target: 40, at: 1000)
  let assert [frame] = support.writes(effects:)
  assert frame.message_id == 0x07FD
  let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
    as "0x7fd decodes"
  assert confirmed.client_cast_id == 9
    as "opcode.0x7fd: the client's id comes back"
  assert confirmed.primary_target_unit_id == 7
    as "Spell4TargetMechanics.targetType: the caster is the target of a spell that needs none, whatever the press names (target 40)"
  assert confirmed.initial_positions == []
    && confirmed.telegraph_positions == []
    as "spell.empty_lists"
  assert confirmed.server_cast_id >= first_server_id
    && cast_state.caster_of(cast_id: confirmed.server_cast_id) == 7
    as "the id is the caster's own mint: 2^31 and the unit's number above it"
  let assert [CastStarted(start: first)] = support.tells(effects:)
    as "the map is told the start once"
  assert first.cast_id == confirmed.server_cast_id
  assert first.spell4_id == 1
    && first.root_spell4_id == 1
    && first.parent_spell4_id == 0
    as "opcode.0x7ff.root_parent: the pressed spell is its own root and has no parent"
  assert first.caster_unit_id == 7 && first.primary_target_unit_id == 7
  assert first.caster_item_level == 0
    && first.own_cast == 1
    && first.creature_activate == 0
    as "opcode.0x7ff.caster_item_level, opcode.0x7ff.own_cast and opcode.0x7ff.activate: 0, 1 and 0"
  assert first.initial_positions == [] && first.telegraph_positions == []
}

/// What the client is sent and each viewer told of each cast, by the cast's id:
/// the messages in order.
fn per_cast(effects: List(cast_state.Effect)) -> List(#(Int, List(Int))) {
  let frames =
    list.map(support.writes(effects:), fn(frame) {
      #(cast_id_of(frame), frame.message_id)
    })
  let ids = list.unique(list.map(frames, fn(pair) { pair.0 }))
  list.map(ids, fn(id) {
    #(
      id,
      list.filter_map(frames, fn(pair) {
        case pair.0 == id {
          True -> Ok(pair.1)
          False -> Error(Nil)
        }
      }),
    )
  })
}

fn cast_id_of(frame: Frame) -> Int {
  case frame.message_id {
    0x07FF -> started_of(frame).cast_id
    0x07FD -> {
      let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
      confirmed.server_cast_id
    }
    0x07F4 -> {
      let assert Ok(go) = spell_go.decode(frame.body)
      go.cast_id
    }
    _ -> support.finished_cast_id(frame)
  }
}

pub fn each_start_gets_one_go_then_one_finish_to_the_caster_and_the_map_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, pressed) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let #(_, fired) = support.run_timers(state:, effects: pressed, from_ms: 1000)
  let effects = list.append(pressed, list.flat_map(fired, fn(step) { step.1 }))
  list.each(per_cast(effects), fn(sent) {
    assert list.filter(sent.1, fn(id) { id == 0x07F4 }) |> list.length == 1
      as "opcode.0x7f4: one go for each cast of a spell that is not Multiphase"
    assert list.last(sent.1) == Ok(0x07FE)
      as "opcode.0x7fe: the finish comes after the go"
  })
  let told = support.tells(effects:)
  let kinds =
    list.map(told, fn(news) {
      case news {
        CastStarted(..) -> "start"
        CastWent(..) -> "go"
        CastFinished(..) -> "finish"
        unit_news.CastInterrupted(..) -> "interrupt"
        _ -> "other"
      }
    })
  assert list.filter(kinds, fn(kind) { kind == "go" }) |> list.length
    == list.filter(kinds, fn(kind) { kind == "start" }) |> list.length
    && list.filter(kinds, fn(kind) { kind == "finish" }) |> list.length
    == list.filter(kinds, fn(kind) { kind == "start" }) |> list.length
    as "the map is told one go and one finish for each start (opcode.0x7fe, 0x140561c30)"
}

pub fn cast_ids_are_above_2_pow_31_hold_the_unit_and_never_repeat_among_one_units_numbers_test() -> Nil {
  use <- owned_test.run(10_000)
  assert cast_state.cast_id(unit_id: 7, number: 0) == 2_147_497_984
    as "2^31 + 7 x 2^11 + 0 (the design's mint)"
  assert cast_state.cast_id(unit_id: 7, number: 2049) == 2_147_497_985
    as "the number counts mod 2^11"
  assert cast_state.caster_of(cast_id: 2_147_483_648 + 7 * 2048 + 5) == 7
    as "2^31 + 7 x 2^11 + n names unit 7 for every n below 2^11"
  assert cast_state.caster_of(cast_id: 2_147_483_648 + 1_048_575 * 2048 + 2047)
    == 1_048_575
    as "the highest unit and number: the id is still below 2^32"
  assert cast_state.mint(unit_id: 7, number: 0, live: [
      cast_state.cast_id(unit_id: 7, number: 0),
    ])
    == 2_147_497_985
    as "a live id is skipped: the next number's"
  assert cast_state.mint(unit_id: 7, number: 2048, live: [
      cast_state.cast_id(unit_id: 7, number: 0),
    ])
    == 2_147_497_985
    as "number 2048 is 0 mod 2^11, which a live cast holds, so the mint skips to 1"
  use #(unit_id, number, live_numbers) <- qcheck.given(qcheck.tuple3(
    qcheck.bounded_int(from: 1, to: 1_048_575),
    qcheck.bounded_int(from: 0, to: 100_000),
    qcheck.generic_list(
      qcheck.bounded_int(from: 0, to: 4096),
      qcheck.bounded_int(from: 0, to: 6),
    ),
  ))
  let live =
    list.map(live_numbers, fn(live_number) {
      cast_state.cast_id(unit_id:, number: live_number)
    })
  let minted = cast_state.mint(unit_id:, number:, live:)
  assert !list.contains(live, minted)
    as "the id of a new cast is none a live cast of the caster holds (0x140561c30: the client's table of casts keys by id)"
  assert cast_state.caster_of(cast_id: minted) == unit_id
  let id = cast_state.cast_id(unit_id:, number:)
  assert id >= first_server_id && id < 4_294_967_296
    as "never 0 and 32 bits (opcode.0x7ff: the cast id is 32 bits, 0 makes only a stray pending cast)"
  assert cast_state.caster_of(cast_id: id) == unit_id
    as "the id names its caster, so no two units' casts share one (0x140561c30: one table for every unit)"
  assert cast_state.cast_id(unit_id:, number: number + 1) != id
    as "the next number is another id"
}

pub fn telekinetic_strike_goes_1250_ms_after_the_accept_then_finishes_and_its_child_starts_on_each_struck_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let foe = [
    cast_state.Hit(
      unit_id: 10,
      unit: cast_state.HitCreature(life: 1),
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
  ]
  let #(state, effects) =
    support.pressed_striking(
      state: cast_state.new(),
      bag_index: 0,
      struck: foe,
      at: 1000,
    )
  let assert [#(_, 1250)] = support.started_timers(effects:)
    as "Spell4.32893: castTime 1250, the go's timer"
  let #(_, fired) =
    support.run_timers_striking(state:, effects:, from_ms: 1000, struck: foe)
  let assert [#(2250, step)] = fired
    as "the go, its child and the finish come from the one timer, 1250 ms after the accept"
  assert support.written_ids(effects: step)
    == [0x07F4, 0x07FF, 0x07F4, 0x07FE, 0x07FE]
    as "the go of 32893, the start, go and finish of the child 30900 (Spell4Effects.effectType.26: a Proxy starts its spell as its own cast), then the finish of 32893"
  let assert [go_frame, child_frame, ..] = support.writes(effects: step)
  let assert Ok(go) = spell_go.decode(go_frame.body)
  assert list.map(go.targets, fn(target) { #(target.unit_id, target.flags) })
    == [#(10, 0)]
    && go.phase == 0
    && go.ignore_cooldown == 0
    as "opcode.0x7f4: the go names the one struck unit, target flags 0"
  let child = started_of(child_frame)
  assert child.spell4_id == 30_900
    && child.root_spell4_id == 32_893
    && child.parent_spell4_id == 32_893
    as "opcode.0x7ff.root_parent: root the pressed spell, parent the spell whose Proxy fired"
  assert child.caster_unit_id == 7 && child.primary_target_unit_id == 10
    as "Spell4Effects 62204 has targetFlags 4 in the client's table, so its Proxy starts 30900 on each struck unit (an earlier decode read 1: the tooltip says the caster gains the Psi Point, which the live sitting checks)"
  assert child.cast_id != go.cast_id
    && cast_state.caster_of(cast_id: child.cast_id) == 7
}

pub fn crush_starts_42297_100_ms_after_its_go_with_root_crush_and_parent_crush_test() -> Nil {
  use <- owned_test.run(5000)
  let foe = [
    cast_state.Hit(
      unit_id: 10,
      unit: cast_state.HitCreature(life: 1),
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
  ]
  let #(state, effects) =
    support.pressed_striking(
      state: cast_state.new(),
      bag_index: 1,
      struck: foe,
      at: 1000,
    )
  assert support.written_ids(effects:) == [0x07FD, 0x07F4, 0x07FE]
    as "Spell4.32812: instant, so the go and finish come at the accept"
  let assert [#(100, _)] =
    list.map(support.started_timers(effects:), fn(t) { #(t.1, t.0) })
    as "Spell4.32812: the Proxy's delayTime is 100, and its one foe is struck"
  let #(_, fired) =
    support.run_timers_striking(state:, effects:, from_ms: 1000, struck: foe)
  let assert [#(1100, step)] = fired
  let assert [child_frame, ..] = support.writes(effects: step)
  let child = started_of(child_frame)
  assert child.spell4_id == 42_297
    && child.root_spell4_id == 32_812
    && child.parent_spell4_id == 32_812
  assert support.written_ids(effects: step) == [0x07FF, 0x07F4, 0x07FE]
    as "the child's start (to the caster too), go and finish"
}

pub fn stagger_starts_38780_whose_four_phase_gos_each_start_38781_with_root_38791_and_parent_38780_test() -> Nil {
  use <- owned_test.run(5000)
  let foe = [
    cast_state.Hit(
      unit_id: 10,
      unit: cast_state.HitCreature(life: 1),
      descriptions: [],
      controls: [],
      armor_removed: 0,
      ticking: [],
    ),
  ]
  let #(state, effects) =
    support.pressed_striking(
      state: cast_state.new(),
      bag_index: 4,
      struck: foe,
      at: 1000,
    )
  let assert [multiphase_frame, fluff_frame] =
    list.filter(support.writes(effects:), fn(frame) {
      frame.message_id == 0x07FF
    })
    as "Stagger's go is followed by two starts: Spell4Effects 83853 and 114677 are the two Proxies of Spell4 38791, to 38780 and 48585"
  let multiphase = started_of(multiphase_frame)
  assert started_of(fluff_frame).spell4_id == 48_585
    as "Spell4Effects 114677: the second Proxy of 38791 starts 48585"
  assert multiphase.spell4_id == 38_780
    && multiphase.root_spell4_id == 38_791
    && multiphase.parent_spell4_id == 38_791
    as "Spell4.38791: the Proxy starts the Multiphase spell 38780"
  let #(_, fired) =
    support.run_timers_striking(state:, effects:, from_ms: 1000, struck: foe)
  let phase_gos =
    list.flat_map(fired, fn(step) {
      list.filter_map(support.writes(effects: step.1), fn(frame) {
        phase_of(frame:, cast_id: multiphase.cast_id, at_ms: step.0 - 1000)
      })
    })
  assert phase_gos == [#(166, 0), #(366, 1), #(533, 2), #(700, 3)]
    as "SpellPhase 3717 to 3720: delays of 166, 200, 167 and 167 ms, each the gap after the phase before: the client sums the delays into a cast's duration when its castTime is 0 (0x14053d1f0) and schedules no phase itself, so the go times are the server's choice"
  let children =
    list.flat_map(fired, fn(step) {
      list.filter_map(support.writes(effects: step.1), fn(frame) {
        case frame.message_id == 0x07FF {
          True -> Ok(started_of(frame))
          False -> Error(Nil)
        }
      })
    })
  assert list.length(children) == 4
    as "one 38781 for each phase (Spell4Effects 83823 to 83826: phaseFlags 1, 2, 4, 8)"
  list.each(children, fn(child) {
    assert child.spell4_id == 38_781
      && child.root_spell4_id == 38_791
      && child.parent_spell4_id == 38_780
      as "opcode.0x7ff.root_parent: root 38791, parent 38780"
  })
  let assert Ok(last) = list.last(fired)
  assert list.last(support.written_ids(effects: last.1)) == Ok(0x07FE)
    as "38780's finish comes after its last phase"
  let every_start =
    list.append(
      list.filter_map(support.writes(effects:), fn(frame) {
        case frame.message_id == 0x07FF {
          True -> Ok(started_of(frame).cast_id)
          False -> Error(Nil)
        }
      }),
      list.map(children, fn(child) { child.cast_id }),
    )
  assert list.length(list.unique([support.pressed_id(effects:), ..every_start]))
    == 7
    as "Stagger, 38780, 48585 and the four 38781 are seven casts of one caster, each with an id of its own (0x140561c30: one table for every unit)"
}

pub fn a_stalker_standing_under_amp_863s_spell_casts_stagger_with_the_two_proxies_prerequisite_37037_gates_and_without_it_with_neither_test() -> Nil {
  use <- owned_test.run(10_000)
  let tables = fixture_tables.shared()
  let amp_plans = spell_plan.amp_plans(tables)
  let caster = support.caster()
  // The state of a player whose standing casts are the AMP spells (Spell4 ids) with their go answered.
  let standing_under = fn(spell4_ids: List(Int)) {
    let spells =
      list.map(spell4_ids, fn(spell4_id) {
        let assert Ok(spell) = dict.get(amp_plans, spell4_id)
          as "the plans hold the AMP's spell"
        spell
      })
    let #(state, effects) =
      cast.standing_changed(
        cast: cast_state.new(),
        caster:,
        wanted: support.without_item(spells:),
        now: support.at(ms: 1000),
      )
    let #(state, _) =
      support.answered_as(
        caster:,
        state:,
        effects:,
        at: 1000,
        struck: [],
        rolls: [],
      )
    state
  }
  let foe = support.hits([10])
  // Spell4 ids started by the press of Stagger after the AMP spell stands: the press's own
  // two starts, then each timer's, with the time they started at.
  let starts_of_stagger = fn(state: cast_state.State) {
    let #(state, effects) =
      support.pressed_striking(state:, bag_index: 4, struck: foe, at: 2000)
    let #(_, fired) =
      support.run_timers_striking(state:, effects:, from_ms: 2000, struck: foe)
    list.flat_map(fired, fn(step) {
      list.filter_map(support.writes(effects: step.1), fn(frame) {
        case frame.message_id == 0x07FF {
          True -> Ok(#(step.0 - 2000, started_of(frame).spell4_id))
          False -> Error(Nil)
        }
      })
    })
  }
  let without = starts_of_stagger(cast_state.new())
  assert list.map(without, fn(start) { start.1 })
    == [38_781, 38_781, 38_781, 38_781]
    as "Spell4Effects 208128 and 208198 sit behind Prerequisite 37037, a type 15 condition on Spell4 59436, which no cast of the caster is: only the four 38781 start"
  let with = starts_of_stagger(standing_under([59_436]))
  assert list.sort(list.map(with, fn(start) { start.1 }), int.compare)
    == [38_781, 38_781, 38_781, 38_781, 79_220, 79_229]
    as "with 59436 standing (AMP 863's spell), Spell4Effects 208128 starts 79220 and 208198 starts 79229, once each, beside the four 38781"
  assert list.filter(with, fn(start) { start.1 == 79_220 || start.1 == 79_229 })
    == [#(700, 79_220), #(700, 79_229)]
    as "both are phase 8 effects: they start at the fourth phase's go, 700 ms after the press"
  // Relentless Strikes: Spell4Effects 147972 (+200 of slot 1, Spell4 53865) is behind Prerequisite
  // 24582, which needs the caster under 59208 (AMP 102's spell); 127603 (+180) is not gated by it.
  let gains_of = fn(state: cast_state.State) {
    let #(state, raw) =
      support.pressed_raw_in(
        plans: support.plans(),
        state:,
        caster:,
        bag_index: support.relentless_strikes,
        target: 0,
        at: 2000,
      )
    let #(state, effects) =
      support.answered_by(state:, effects: raw, at: 2000, struck: foe)
    let #(_, fired) =
      support.run_timers_striking(state:, effects:, from_ms: 2000, struck: foe)
    list.flatten(
      support.gains(effects: list.append(
        effects,
        list.flat_map(fired, fn(step) { step.1 }),
      )),
    )
  }
  assert gains_of(cast_state.new()) == [Gain(slot: 1, amount: 180)]
    as "without 59208 standing, 24582 fails and only 127603's +180 is given"
  let with_amp = gains_of(standing_under([59_208]))
  assert list.length(with_amp) == 2
    && list.contains(with_amp, Gain(slot: 1, amount: 180))
    && list.contains(with_amp, Gain(slot: 1, amount: 200))
    as "with 59208 standing 24582 passes and 147972's +200 is given too"
}

pub fn a_spellslinger_under_desperation_fires_61166_at_15_percent_focus_not_at_16_and_61168_blocks_the_next_fall_test() -> Nil {
  use <- owned_test.run(10_000)
  // EldanAugmentation 459 (class 7) gives Spell4 56703, whose Spell4Effects 148806 is a
  // Proc of kind 152 ('its focus drops below a value', `.fairly_sure`) that casts 61166 at
  // the holder. Its holder gate, Prerequisite 39625, is Vital 15 (Focus) at most 15 percent
  // (type 71, comparison 6) and its event gate, 30998, is 'not under 61168' (type 15,
  // comparison 2). 61166 starts 61167 (Focus +150 every 2 s for 8 s) and 61168 (120 s). The
  // limit is one fire in 500 ms (dataBits04 and 05). Every fall is an event and the gates
  // decide (a guess, `Spell4Effects.effectType.14.dataBits00.152`, as for kinds 87 and 105);
  // a Focus pool of 1000 is the server's choice.
  let desperation = {
    let assert Ok(spell) =
      dict.get(spell_plan.amp_plans(fixture_tables.shared()), 56_703)
      as "the plans hold the AMP's spell"
    spell
  }
  let pool = 1000.0
  let focus_at = fn(focus: Float) {
    support.caster_holding(resources: support.focus_after_fall(
      class_id: 7,
      from: pool,
      to: focus,
    ))
  }
  let standing = focus_at(pool)
  let #(state, effects) =
    cast.standing_changed(
      cast: cast_state.new(),
      caster: standing,
      wanted: support.without_item(spells: [desperation]),
      now: support.at(ms: 1000),
    )
  let #(state, _) =
    support.answered_as(
      caster: standing,
      state:,
      effects:,
      at: 1000,
      struck: [],
      rolls: [],
    )
  // The Focus falls from `from` to `to` at the time, and the pass that matches the procs
  // follows: the state and the effects.
  let falls = fn(state: cast_state.State, from: Float, to: Float, ms: Int) {
    support.then_procs(
      step: #(
        cast.raised(cast: state, facts: [
          cast_state.ResourceMoved(
            slot: class_resource.focus_slot,
            from:,
            to:,
            fired: False,
          ),
        ]),
        [],
      ),
      caster: focus_at(to),
      at: ms,
    )
  }
  let casts_61166 = fn(effects: List(cast_state.Effect)) {
    list.count(support.started_in(effects:), fn(start) {
      start.spell4_id == 61_166
    })
  }
  let #(state, at_16) = falls(state, pool, 160.0, 2000)
  assert casts_61166(at_16) == 0
    as "Prerequisite 39625 fails at 16 percent: nothing is cast"
  let #(state, at_15) = falls(state, 160.0, 150.0, 3000)
  assert casts_61166(at_15) == 1
    as "at 15 percent the holder gate passes, and 61166 is cast"
  let #(state, again) = falls(state, 150.0, 100.0, 3100)
  assert casts_61166(again) == 0
    as "a second fall 100 ms later is inside the 500 ms window of the limit, which allows one"
  let #(state, answered) =
    support.answered_as(
      caster: focus_at(100.0),
      state:,
      effects: at_15,
      at: 3100,
      struck: [],
      rolls: [],
    )
  let #(held, steps) =
    support.run_timers_until_as(
      caster: focus_at(100.0),
      state:,
      effects: answered,
      from_ms: 3100,
      until_ms: 20_000,
    )
  let every_step = [#(3100, answered), ..steps]
  assert list.length(support.starts_of(steps: every_step, spell4_id: 61_167))
    == 1
    && list.length(support.starts_of(steps: every_step, spell4_id: 61_168)) == 1
    as "61166's go starts both its children: the Focus gain and the 120 s guard"
  // A rise a fired cast makes raises no event. 61167's own +150 is not applied yet (its
  // row 148808 is not read), so a hand-built fired rise stands in for it.
  assert cast.raised(cast: held, facts: [
      cast_state.ResourceMoved(
        slot: class_resource.focus_slot,
        from: 100.0,
        to: 250.0,
        fired: True,
      ),
    ]).pending
    == []
    as "a fired rise of Focus raises no event"
  let #(_, blocked) = falls(held, 300.0, 120.0, 20_000)
  assert casts_61166(blocked) == 0
    as "the caster is under 61168, so the event gate 30998 fails and nothing is cast"
  let #(later, steps) =
    support.run_timers_until_as(
      caster: focus_at(100.0),
      state:,
      effects: answered,
      from_ms: 3100,
      until_ms: 125_000,
    )
  assert steps != []
  let #(_, free) = falls(later, 300.0, 120.0, 125_000)
  assert casts_61166(free) == 1
    as "61168 has ended after its 120 s, so a fall to 12 percent fires again"
}

pub fn gate_casts_starts_its_cooldown_and_names_only_the_caster_in_its_go_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    support.pressed(state: cast_state.new(), bag_index: 5, target: 0, at: 1000)
  let gos =
    list.filter_map(support.writes(effects:), fn(frame) {
      case frame.message_id == 0x07F4 {
        True -> {
          let assert Ok(go) = spell_go.decode(frame.body)
          Ok(go.targets)
        }
        False -> Error(Nil)
      }
    })
  assert list.map(gos, fn(targets) {
      list.map(targets, fn(target) {
        #(
          target.unit_id,
          list.sort(
            list.map(target.effects, fn(effect) { effect.spell4_effects_id }),
            int.compare,
          ),
        )
      })
    })
    == [[#(7, [67_776, 67_777])]]
    as "Spell4.34355: Gate deals no damage and this step strikes nothing: its rows 67776 and 67777 (targetFlags 1) are the caster's own, so the go names the caster alone, with those two effects"
  assert list.sort(
      list.map(support.started_timers(effects:), fn(started) { started.1 }),
      int.compare,
    )
    == [140, 180, 200, 580, 580]
    as "Spell4Effects 67778 and 67779: the Proxies to 25190 and 30436 start 200 and 140 ms after the go; 67777 is the caster's property modifier (type 11, delay 180, durationTime 400), which starts at 180 and ends at 580, and its node ends at 580"
  let #(_, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  let children =
    list.flat_map(fired, fn(step) {
      list.filter_map(support.writes(effects: step.1), fn(frame) {
        case frame.message_id == 0x07FF {
          True -> Ok(started_of(frame).spell4_id)
          False -> Error(Nil)
        }
      })
    })
  assert children == [30_436, 25_190]
    as "the 140 ms Proxy (30436) starts before the 200 ms one (25190)"
  assert refused_with(state:, bag_index: 5, target: 0, at: 10_000).result
    == SpellCooldown
    as "Spell4.34355: a cooldown of 30 s from the go"
}

pub fn the_spells_own_cooldown_runs_from_its_first_go_not_from_the_accept_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    support.pressed(state: cast_state.new(), bag_index: 11, target: 0, at: 1000)
  let #(state, fired) = support.run_timers(state:, effects:, from_ms: 1000)
  let assert [#(2000, _)] = fired
    as "the planted slow spell's go is 1000 ms after the accept"
  assert refused_with(state:, bag_index: 11, target: 0, at: 6000).result
    == SpellCooldown
    as "5000 ms from the go at 2000 ends at 7000; from the accept it would have ended at 6000 (0x14046b1e0: cooldowns start at a Normal cast's first go)"
  let #(_, held) = support.pressed(state:, bag_index: 11, target: 0, at: 6600)
  assert support.writes(effects: held) == []
    && list.map(support.started_timers(effects: held), fn(t) { t.1 }) == [400]
    as "400 ms left is within the queue window: held until 7000"
}

pub fn a_non_normal_ability_is_refused_285_and_logged_once_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, first) =
    support.pressed(
      state: cast_state.new(),
      bag_index: support.unbuilt_bag_index,
      target: 0,
      at: 1000,
    )
  assert list.map(support.writes(effects: first), refusal_result)
    == [IllegalSpellCast]
    as "Spell.CodeEnumCastMethod: a PressHold spell is not cast by a method the rule builds, and 285 is what the design gives it"
  let logs = fn(effects) {
    list.filter(effects, fn(effect) {
      case effect {
        cast_state.Log(..) -> True
        _ -> False
      }
    })
  }
  assert list.length(logs(first)) == 1 as "logged for the coverage measure"
  let assert [cast_state.Log(text:, ..)] = logs(first)
  assert string.ends_with(
      text,
      " is not cast by a method that is built: it is refused with 285",
    )
    && string.starts_with(text, "the ability with Spell4 ")
    && !string.contains(text, "#")
    as "the log says what is missing and names no issue"
  let #(_, second) =
    support.pressed(
      state:,
      bag_index: support.unbuilt_bag_index,
      target: 0,
      at: 2000,
    )
  assert logs(second) == [] as "once on the connection, not for each press"
}

pub fn a_press_at_a_negative_monotonic_time_meets_no_cooldown_that_never_started_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: -5000)
  assert accepted(effects:)
    as "the monotonic clock can be negative (step.Now), so no cooldown is running for a spell never cast"
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 5, target: 0, at: -5000)
  assert refused_with(state:, bag_index: 10, target: 0, at: -4900).result
    == SpellGlobalCooldown
    as "and one that started is still counted from its start: 650 ms of Gate's 750 ms are left"
}

pub fn a_0x801_ends_that_cast_with_its_timers_cancelled_and_0x7fe_to_all_and_no_go_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, pressed) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let assert [#(go_timer, _)] = support.started_timers(effects: pressed)
  let assert [frame, ..] = support.writes(effects: pressed)
  let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
  let id = confirmed.server_cast_id
  let cancel = fn(state, reason, bit) {
    cast.take(
      target_of: support.nothing_shown,
      cast: state,
      asked: intent_support.cancelled(body: support.cancel_body(
        cast_id: id,
        reason:,
        bit:,
      )),
      caster: support.caster(),
      plans: support.plans(),
      now: support.at(ms: 1500),
    )
  }
  let assert Ok(#(after, effects)) = cancel(state, SpellCancelled, 1)
    as "opcode.0x801: the client sends 6 and the bit 1 when the player's cast ends"
  assert support.cancelled_timers(effects:) == [go_timer]
  assert support.written_ids(effects:) == [0x07FE]
  assert support.tells(effects:) == [CastFinished(cast_id: id)]
    as "the map is told the finish; no go and no strike"
  let #(_, again) =
    support.pressed(state: after, bag_index: 3, target: 0, at: 1600)
  assert accepted(effects: again)
    as "the cast is over, so the caster no longer counts as casting"
  let assert Ok(#(_, same)) = cancel(after, SpellCancelled, 1)
    as "a cast that is not live is no change"
  assert support.writes(effects: same) == []
    && support.tells(effects: same) == []
  assert is_one_debug_line(same) as "and a debug line"
  let assert Ok(#(_, threshold)) = cancel(state, Other(0), 0)
    as "(0, 0) is the ChargeRelease threshold's cancel, which the client sends with the threshold's value (opcode.0x801)"
  assert support.writes(effects: threshold) == []
    && support.cancelled_timers(effects: threshold) == []
  assert is_one_debug_line(threshold)
    as "(0, 0) names a threshold that is not open (the cast is Telekinetic Strike's), so the cancel is no change and a debug line"
  assert cancel(state, Other(11), 1) |> result.is_ok
    as "reason 11 (SpellInterrupted) with the bit 1 is sent by the input mode change"
  assert cancel(state, SpellAlreadyCasting, 1)
    == Error(cast_state.UnknownCancel(reason: 13, bit: 1))
    as "any other reason ends the connection"
  assert cancel(state, SpellCancelled, 0)
    == Error(cast_state.UnknownCancel(reason: 6, bit: 0))
    as "reason 6 is sent with the bit 1 only"
}

/// Whether the press was taken: its first write is the 0x7fd.
fn accepted(effects effects: List(cast_state.Effect)) -> Bool {
  list.first(support.written_ids(effects:)) == Ok(0x07FD)
}

fn is_one_debug_line(effects: List(cast_state.Effect)) -> Bool {
  case effects {
    [cast_state.Log(level: LogDebug, ..)] -> True
    _ -> False
  }
}

/// The time and phase of a go of the cast, from a frame of its step.
fn phase_of(
  frame frame: Frame,
  cast_id cast_id: Int,
  at_ms at_ms: Int,
) -> Result(#(Int, Int), Nil) {
  use <- bool.guard(when: frame.message_id != 0x07F4, return: Error(Nil))
  let assert Ok(go) = spell_go.decode(frame.body) as "0x7f4 decodes"
  case go.cast_id == cast_id {
    True -> Ok(#(at_ms, go.phase))
    False -> Error(Nil)
  }
}

pub fn the_player_leaving_the_world_cancels_every_timer_and_writes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, pressed) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let assert [#(go_timer, _)] = support.started_timers(effects: pressed)
  let #(_, effects) = cast_tick.left(cast: state)
  assert support.cancelled_timers(effects:) == [go_timer]
  assert support.writes(effects:) == [] && support.tells(effects:) == []
    as "the viewers' connections write each cast's 0x7fe before the unit's 0x355 (genesis_prime/connection/connection)"
}

// ------------------------------------------- a dead caster
//
// Expected values come from the design of step G and its shape review: the
// client checks a press against the spell's caster condition row
// (`Spell4.spell4ConditionsIdCaster`, Spell4Conditions bit 0) and refuses a dead
// caster's press of a spell whose row has the dead bit with 57
// Caster_CannotBeDead; a living caster's press of one that must be cast dead is
// refused 58 Caster_MustBeDead; any other press is cast as for the living
// (`cast.dead_player`). Telekinetic Strike's row is caster condition 43 (mask
// 1249, value 0: the dead bit). A player that dies ends its own casts with 0x7fe
// to every player told their start (the Design's sequence, "A player dies" 3).

/// The tests' caster, dead.
fn dead_caster() -> cast_state.Caster {
  cast_state.Caster(..support.caster(), dead: True)
}

pub fn a_dead_casters_casts_end_with_their_timers_cancelled_and_0x7fe_to_the_caster_and_the_map_test() -> Nil {
  use <- owned_test.run(5000)
  // Telekinetic Strike goes 1250 ms after the accept, so its go waits on a timer.
  let #(state, pressed) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let assert [#(go_timer, _)] = support.started_timers(effects: pressed)
  let assert [frame, ..] = support.writes(effects: pressed)
  let assert Ok(confirmed) = spell_cast_confirmed.decode(frame.body)
  let id = confirmed.server_cast_id
  let #(after, effects) =
    cast.died(
      cast: state,
      caster: support.dead_caster(),
      now: support.at(ms: 1500),
    )
  assert support.cancelled_timers(effects:) == [go_timer]
    as "the waiting go is cancelled: no go and no strike"
  assert support.written_ids(effects:) == [0x07FE]
    as "0x7fe to the caster's own client"
  assert support.tells(effects:) == [CastFinished(cast_id: id)]
    as "and to every viewer told the cast's start"
  let #(_, again) =
    support.pressed(state: after, bag_index: 3, target: 0, at: 1600)
  assert accepted(effects: again) as "no cast is live after the death"
}

pub fn a_dead_casters_press_of_a_spell_that_cannot_be_cast_dead_is_refused_57_and_changes_nothing_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(#(after, effects)) =
    cast.take(
      target_of: support.nothing_shown,
      cast: cast_state.new(),
      asked: intent_support.pressed(body: support.press_body(
        client_cast_id: 9,
        bag_index: 0,
        target: 0,
        press: 1,
      )),
      caster: dead_caster(),
      plans: support.plans(),
      now: support.at(ms: 1000),
    )
  let assert [frame] = support.writes(effects:)
    as "a refused press writes one 0x7fc and nothing else"
  assert refusal(frame).result == CasterCannotBeDead
    as "57 Caster_CannotBeDead: Telekinetic Strike's caster row has the dead bit"
  assert support.tells(effects:) == []
    && support.started_timers(effects:) == []
    && after == cast_state.new()
    as "the state is unchanged"
}

pub fn a_dead_casters_press_of_a_spell_without_the_dead_bit_is_cast_as_for_the_living_test() -> Nil {
  use <- owned_test.run(5000)
  // Caster condition 4 (mask 0) has no dead bit: the client sends such a press
  // while dead, and the server judges it as for the living.
  let plans =
    support.with_spells(plans: support.plans(), spells: [
      spell_plan.Spell(
        ..support.ability(base: 19_102),
        caster_death: spell_plan.AliveOrDead,
        caster_bits: spell_plan.ConditionBits(mask: 0, value: 0),
        target_death: spell_plan.AliveOrDead,
      ),
    ])
  let dead =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster: dead_caster(),
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  let living =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  assert accepted(effects: dead.1) && dead == living
    as "the press is cast, step for step as the living's"
}

pub fn a_living_casters_press_of_a_spell_that_must_be_cast_dead_is_refused_58_test() -> Nil {
  use <- owned_test.run(5000)
  // The value bit 1 of the dead bit asks the caster to be dead, as for Spell4
  // 2643 and 39624 (`Spell4.spell4ConditionsIdCaster`).
  let plans =
    support.with_spells(plans: support.plans(), spells: [
      spell_plan.Spell(
        ..support.ability(base: 19_102),
        caster_death: spell_plan.MustBeDead,
        caster_bits: spell_plan.ConditionBits(mask: 0, value: 0),
        target_death: spell_plan.AliveOrDead,
      ),
    ])
  let #(after, effects) =
    support.pressed_in(
      plans:,
      state: cast_state.new(),
      caster: support.caster(),
      bag_index: 0,
      target: 0,
      at: 1000,
    )
  let assert [frame] = support.writes(effects:)
  assert refusal(frame).result == Other(58) as "58 Caster_MustBeDead"
  assert after == cast_state.new()
}

/// The effects the press of a spell aimed at no unit, and its go at 1000 ms, give, in order.
fn effects_of_a_press_and_its_go(
  spell spell: spell_plan.Spell,
) -> List(cast_state.Effect) {
  let #(state, effects) =
    support.pressed_raw_in(
      plans: support.plans_with(spell:),
      state: cast_state.new(),
      caster: support.caster(),
      bag_index: 11,
      target: 0,
      at: 1000,
    )
  let #(_, answered) =
    support.answered_by(state:, effects:, at: 1000, struck: [])
  list.append(effects, answered)
}

pub fn a_delay_row_in_a_players_spell_is_ignored_test() -> Nil {
  use <- owned_test.run(5000)
  // A type 35 row is in no spell a player's route holds (`spell_plan.Delay`); a planted one
  // changes nothing the cast does: no frame lists it, no effect holds the caster.
  let plain = support.child(spell4_id: 32_683, base: 3)
  let held =
    support.with_effects(spell: plain, kinds: [
      spell_plan.DelayEffect(delay: spell_plan.Delay(
        effect_id: Spell4EffectsId(99_035),
        phase_flags: 1,
        delay_ms: 0,
        duration_ms: 1000,
        tag: spend.always,
      )),
    ])
  assert list.length(held.effects) == 1
    as "the planted spell holds the delay row"
  assert effects_of_a_press_and_its_go(spell: held)
    == effects_of_a_press_and_its_go(spell: plain)
    as "the press and the go are those of the spell without the row"
}

pub fn the_caster_of_a_level_50_spellslinger_locks_its_gated_ability_until_its_amp_is_held_test() -> Nil {
  use <- owned_test.run(30_000)
  let tables = character_tables.shared()
  let character =
    world_entry_support.character(class: 7, faction: 166, level: 50)
  let #(_, entered) =
    world_entry_support.entry_holding(tables:, character:, items: [])
  let base = Spell4BaseId(23_274)
  let without = casting.caster_of(tables:, entered:)
  assert list.contains(without.abilities, base)
    as "the level 50 Spellslinger's bag holds its AMP-gated ability (Spell4Base 23274, AMP 196)"
  assert list.contains(without.locked, base)
    as "with no AMP held the ability is locked"
  let bars = entered.copies.bars
  let holding =
    unit_state.State(
      ..entered,
      copies: copies.Copies(
        ..entered.copies,
        bars: copy.Bars(..bars, held_amps: [EldanAugmentationId(196)]),
      ),
    )
  assert !list.contains(
    casting.caster_of(tables:, entered: holding).locked,
    base,
  )
    as "with AMP 196 held the ability is not locked"
}
