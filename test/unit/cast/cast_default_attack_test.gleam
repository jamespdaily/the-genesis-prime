//// The cast rule (`genesis_prime/unit/cast/cast`) for the client's 0xE3, the auto-attack
//// press, on a clock the test drives. Expected values come from these places.
//// - `opcode.0xe3`: the client's sender `0x140397850` sends one bit when the player has a
////   target, casts nothing itself, and sends no cast id; the chooser `0x140397740` gives
////   the Class row's primary attack with an item in slot 16, else the unarmed one
////   (`class_attack`, tested in `class_attack_test`). No client cast id means no 0x7fd.
//// - `cast.hold_by_method`, `cast.press_queue`, `0x14046afc0` (the global cooldown by the
////   spell's kind) and the `Spell4` and `SpellCoolDown` rows of the attacks: Medic's
////   primary 55533 is kind 2 (refused while the global cooldown runs, starts none), its
////   unarmed 26434 is kind 0 with SpellCoolDown 129 (1000 ms).
//// - The server's choice, from the client's code: one 0xE3 casts one attack whatever its
////   bit, and the server repeats and stops nothing.

import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_default_attack.{ClientDefaultAttack}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/spell4
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/faction_level.{Hostile}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/press_target
import genesis_prime/unit/cast/state.{type Caster, type Effect, type State} as cast_state
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/sight/player_address.{PlayerAddress}
import genesis_prime/unit/sight/player_state.{type PlayerState, PlayerState}
import genesis_prime/unit/spell/class_attack
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import map/map_support
import support/fixture_tables
import support/player_state_support
import tools/owned_test
import unit/cast/cast_support as support

/// The other player the attack is pressed at.
const other_player = 9

/// The caster of the shared scene as a Medic (class 4: its attacks are planned, which the
/// Warrior's primary and the Stalker's are not) with an item in slot 16, holding this target.
fn holding(target target: Option(Int)) -> Caster {
  let scene = support.caster()
  cast_state.Caster(
    ..scene,
    attack: Some(support.attack_of(class_id: 4, weapon: scene.weapon)),
    player: prerequisite.Player(..scene.player, class_id: 4),
    held_target: target,
  )
}

/// The caster holding the creature in its sight.
fn at_the_creature() -> Caster {
  holding(target: Some(support.creature_in_sight_unit_id))
}

/// The caster with no item in slot 16.
fn unarmed(caster caster: Caster) -> Caster {
  cast_state.Caster(
    ..caster,
    weapon: None,
    attack: Some(support.attack_of(class_id: 4, weapon: None)),
  )
}

/// The caster holding the other player, who is in its sight as `player` is.
fn at_the_player(player player: PlayerState) -> Caster {
  cast_state.Caster(
    ..holding(target: Some(other_player)),
    players_in_sight: dict.from_list([
      #(
        other_player,
        PlayerAddress(
          address: map_support.address(number: 3),
          unit_id: other_player,
        ),
      ),
    ]),
    other_players: dict.from_list([#(other_player, player)]),
  )
}

fn sees_the_player(unit_id: Int) -> activate.Target {
  case unit_id == other_player {
    True -> activate.AnotherPlayer
    False -> support.nothing_shown(unit_id)
  }
}

/// The 0xE3 of the bit at the time, taken by the rule.
fn taken(
  state state: State,
  caster caster: Caster,
  bit bit: Int,
  target_of target_of: fn(Int) -> activate.Target,
  at ms: Int,
) -> Result(#(State, List(Effect)), cast_state.Refusal) {
  cast.take(
    target_of:,
    cast: state,
    asked: intent_unit.DefaultAttack(attack: ClientDefaultAttack(
      button_pressed: bit,
    )),
    caster:,
    plans: support.plans(),
    now: support.at(ms:),
  )
}

/// The same, the rule's answer taken as no refusal of the connection, and its go
/// answered as a round that struck nobody.
fn pressed(
  state state: State,
  caster caster: Caster,
  bit bit: Int,
  target_of target_of: fn(Int) -> activate.Target,
  at ms: Int,
) -> #(State, List(Effect)) {
  let assert Ok(#(state, effects)) =
    taken(state:, caster:, bit:, target_of:, at: ms)
    as "a 0xE3 is taken whatever it comes to: the client's refusals are 0x7fc frames, and the connection goes on"
  support.answered_with_no_targets(state:, effects:, at: ms)
}

/// The refusals the effects write, as the client reads them: the client cast id and the
/// result's number.
fn refused_as(effects effects: List(Effect)) -> List(#(Int, Int)) {
  support.refused_in(effects:)
  |> list.map(fn(refused) {
    #(refused.client_cast_id, cast_result.to_value(refused.result))
  })
}

pub fn default_attack_casts_at_the_held_target_without_a_client_cast_id_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    pressed(
      state: cast_state.new(),
      caster: at_the_creature(),
      bit: 1,
      target_of: support.creature_in_sight,
      at: 1000,
    )
  assert support.started_spell4_ids(effects:) == [55_533]
    as "opcode.0xe3, 0x140397740: Medic with an item in slot 16 casts Class.spell4IdAttackPrimary00, 55533, at the held target"
  assert !list.contains(support.written_ids(effects:), 0x07FD)
    as "the client sends no cast id, so there is no pending cast to confirm: no 0x7fd"
  assert refused_as(effects:) == [] as "the press is not refused"
  assert list.all(support.started_in(effects:), fn(start) { start.cast_id > 0 })
    as "the server mints the cast id"
}

pub fn default_attack_without_a_held_target_is_refused_91_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    pressed(
      state: cast_state.new(),
      caster: holding(target: None),
      bit: 1,
      target_of: support.nothing_shown,
      at: 1000,
    )
  assert refused_as(effects:) == [#(0, 91)]
    as "0x1403ae8c0: no target is 91; the client cast id of a refusal is 0, as a held key's"
  assert support.started_spell4_ids(effects:) == [] as "nothing starts"
  assert state == cast_state.new()
    as "the refusal leaves the cast state as it was"
}

pub fn default_attack_at_an_unseen_target_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let #(_, effects) =
    pressed(
      state: cast_state.new(),
      caster: holding(target: Some(5555)),
      bit: 1,
      target_of: support.nothing_shown,
      at: 1000,
    )
  assert refused_as(effects:) == [#(0, 91)]
    as "a held target the picture does not show is 91, as a press at it is (press.at_a_unit)"
  assert support.started_spell4_ids(effects:) == [] as "nothing starts"
}

/// What the checks of the press at another player refuse the attack with, as the rule's
/// funnel makes them (`press_target.faction_precheck`, then `press_target.judge`).
fn funnel_refusal(
  caster caster: Caster,
  player player: PlayerState,
) -> Option(Int) {
  let assert Ok(spell) =
    class_attack.chosen(
      attacks: support.attacks_of(class_id: 4),
      weapon: caster.weapon,
    ).plan
    as "the class's attack is planned"
  case press_target.faction_precheck(spell:, caster:, target: player) {
    Some(cast_state.Refuse(result:)) -> Some(cast_result.to_value(result))
    Some(_) -> None
    None ->
      case press_target.judge(spell:, caster:, target: player) {
        Some(cast_state.Refuse(result:)) -> Some(cast_result.to_value(result))
        Some(_) | None -> None
      }
  }
}

pub fn default_attack_is_judged_like_a_held_key_test() -> Nil {
  use <- owned_test.run(5000)
  let rows = [
    #(
      "a dead target",
      PlayerState(
        ..player_state_support.beside_the_caster(east: 3.0, up: 0.0),
        alive: False,
        disposition: Hostile,
      ),
    ),
    #(
      "a target out of range",
      PlayerState(
        ..player_state_support.beside_the_caster(east: 200.0, up: 0.0),
        disposition: Hostile,
      ),
    ),
    #(
      "a target of the wrong faction (a friendly player)",
      player_state_support.beside_the_caster(east: 3.0, up: 0.0),
    ),
  ]
  list.each(rows, fn(row) {
    let #(why, player) = row
    let caster = at_the_player(player:)
    let assert Some(expected) = funnel_refusal(caster:, player:)
      as {
        why
        <> ": the funnel's own checks refuse the row, or the row proves nothing"
      }
    let #(_, effects) =
      pressed(
        state: cast_state.new(),
        caster:,
        bit: 1,
        target_of: sees_the_player,
        at: 1000,
      )
    assert refused_as(effects:) == [#(0, expected)]
      as {
        why
        <> ": refused as the held key's press is ("
        <> int.to_string(expected)
        <> ")"
      }
    assert support.started_spell4_ids(effects:) == []
      as { why <> ": nothing starts" }
  })
}

pub fn the_medic_attacks_have_the_cooldown_kinds_the_press_relies_on_test() -> Nil {
  use <- owned_test.run(5000)
  let tables = fixture_tables.shared()
  let assert Ok(armed) = spell4.get(tables:, id: Spell4Id(55_533))
    as "the Spell4 row of the armed Medic attack"
  let assert Ok(bare) = spell4.get(tables:, id: Spell4Id(26_434))
    as "the Spell4 row of the unarmed Medic attack"
  assert armed.global_cooldown_enum == 2
    as "55533 has globalCooldownEnum 2: refused while the global cooldown runs, and starts none"
  assert armed.spell_cool_down == 0 as "55533 has no cooldown of its own"
  assert bare.global_cooldown_enum == 0
    as "26434 has globalCooldownEnum 0: it starts the global cooldown"
  assert bare.spell_cool_down_id_global == 129
    as "26434 reads SpellCoolDown 129, the 1000 ms global cooldown"
}

pub fn an_armed_warrior_or_stalker_default_attack_starts_its_parent_and_no_child_test() -> Nil {
  use <- owned_test.run(5000)
  list.each([#(1, 55_543), #(5, 55_198)], fn(class_and_spell) {
    let #(class_id, spell4_id) = class_and_spell
    let scene = at_the_creature()
    let caster =
      cast_state.Caster(
        ..scene,
        attack: Some(support.attack_of(class_id:, weapon: scene.weapon)),
        player: prerequisite.Player(..scene.player, class_id:),
      )
    assert { support.attack_of(class_id:, weapon: scene.weapon) }.spell4_id.value
      == spell4_id
      as "the armed primary attack of the class is the one the Class row names"
    let #(_, effects) =
      pressed(
        state: cast_state.new(),
        caster:,
        bit: 0,
        target_of: support.creature_in_sight,
        at: 1000,
      )
    assert refused_as(effects:) == []
      as "the attack plans, so it is not refused with the result 285 of an unbuilt spell"
    assert support.started_spell4_ids(effects:) == [spell4_id]
      as "it starts the parent and no child, as the cast does not yet read the type 221 gate of its Proxies"
  })
}

pub fn two_quick_armed_default_attacks_both_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = at_the_creature()
  let #(state, effects) =
    pressed(
      state: cast_state.new(),
      caster:,
      bit: 0,
      target_of: support.creature_in_sight,
      at: 1000,
    )
  assert support.started_spell4_ids(effects:) == [55_533]
    as "the first armed press casts 55533"
  let #(_, effects) =
    pressed(
      state:,
      caster:,
      bit: 0,
      target_of: support.creature_in_sight,
      at: 1200,
    )
  assert support.started_spell4_ids(effects:) == [55_533]
    as "a second armed press 0.2 s later casts too: 55533 is kind 2 and starts no global cooldown, so nothing is running"
  assert refused_as(effects:) == [] as "and nothing is refused"
}

pub fn default_attack_starts_the_global_cooldown_by_kind_test() -> Nil {
  use <- owned_test.run(5000)
  let #(state, effects) =
    pressed(
      state: cast_state.new(),
      caster: at_the_creature(),
      bit: 1,
      target_of: support.creature_in_sight,
      at: 1000,
    )
  assert support.started_spell4_ids(effects:) == [55_533]
    as "the armed Medic casts 55533"
  assert state.global_cooldown_ends_ms == None
    as "Spell4 55533 is kind 2: refused while the global cooldown runs, and starts none (0x14046afc0)"
  let #(state, effects) =
    pressed(
      state: cast_state.new(),
      caster: unarmed(at_the_creature()),
      bit: 1,
      target_of: support.creature_in_sight,
      at: 1000,
    )
  assert support.started_spell4_ids(effects:) == [26_434]
    as "the unarmed Medic casts 26434"
  assert state.global_cooldown_ends_ms == Some(2000)
    as "Spell4 26434 is kind 0 with SpellCoolDown 129: it starts the global cooldown of 1000 ms"
}

pub fn default_attack_while_casting_goes_through_the_press_funnel_test() -> Nil {
  use <- owned_test.run(5000)
  // The unarmed attack, 26434, is stopped by a cast under way; the armed Medic's, 55533,
  // ignores casting (`Spell.ignores_casting`) and meets only the cooldowns.
  let #(state, _) =
    support.pressed(state: cast_state.new(), bag_index: 0, target: 0, at: 1000)
  let assert Ok(#(held, effects)) =
    taken(
      state:,
      caster: unarmed(at_the_creature()),
      bit: 1,
      target_of: support.creature_in_sight,
      at: 1750,
    )
    as "a 0xE3 while casting is taken"
  assert support.writes(effects:) == []
    && support.started_timers(effects:) == []
    as "cast.press_queue: with 500 ms of Telekinetic Strike's cast left (started at 1000, 1250 ms) the press is queued, as a 0x9a is, and answers nothing yet"
  assert case held.held {
    Some(cast_state.Held(until: cast_state.CastClears, ..)) -> True
    Some(cast_state.Held(until: cast_state.CooldownEnds, ..)) | None -> False
  }
    as "the press waits for the cast to clear: deferred action 7 of the client's queue"
  let #(_, effects) =
    pressed(
      state:,
      caster: unarmed(at_the_creature()),
      bit: 1,
      target_of: support.creature_in_sight,
      at: 1700,
    )
  assert refused_as(effects:) == [#(0, 13)]
    as "with 550 ms left, more than the queue window, the press is refused 13 (the server's choice), with the client cast id 0"
}

pub fn default_attack_bit_is_ignored_test() -> Nil {
  use <- owned_test.run(5000)
  let run = fn(bit) {
    let #(state, effects) =
      pressed(
        state: cast_state.new(),
        caster: at_the_creature(),
        bit:,
        target_of: support.creature_in_sight,
        at: 1000,
      )
    #(
      support.started_spell4_ids(effects:),
      support.written_ids(effects:),
      refused_as(effects:),
      state.global_cooldown_ends_ms,
    )
  }
  assert run(0) == run(1)
    as "opcode.0xe3: the client usually writes 0 and writes 1 while its hold setting is on (32 of the 33 recorded sends are 0), with no release message; the server ignores the bit and reads one 0xE3 as one attack"
  let #(started, _, _, _) = run(0)
  assert started == [55_533] as "and the bit 0 attack casts"
}

pub fn a_second_default_attack_inside_the_global_cooldown_is_refused_test() -> Nil {
  use <- owned_test.run(5000)
  let caster = unarmed(at_the_creature())
  let #(state, effects) =
    pressed(
      state: cast_state.new(),
      caster:,
      bit: 1,
      target_of: support.creature_in_sight,
      at: 1000,
    )
  assert support.started_spell4_ids(effects:) == [26_434]
    as "the first attack casts 26434, kind 0 with a global cooldown of 1000 ms"
  list.each([200, 400], fn(after_ms) {
    let #(_, effects) =
      pressed(
        state:,
        caster:,
        bit: 1,
        target_of: support.creature_in_sight,
        at: 1000 + after_ms,
      )
    assert refused_as(effects:) == [#(0, 14)]
      as {
        "recorded bursts come 0.2 s apart: a second attack "
        <> int.to_string(after_ms)
        <> " ms after the first, with more than the queue window of the 1000 ms left, is refused 14"
      }
    assert support.started_spell4_ids(effects:) == [] as "and starts nothing"
  })
}
