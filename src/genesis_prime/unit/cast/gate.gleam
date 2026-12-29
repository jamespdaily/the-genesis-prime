//// Which rolls a cast needs, and which of its effects pass their gates on the units it reaches.
////
//// - **A go's gains** (`Gain`) are the spell's own gains of the phase and, once
////   for the go and not once per unit, the gains of each Proxy of the phase aimed
////   at each struck unit when the round has a Hit and the Proxy's gate passes
////   (`spell_plan.Gain`). Each is given when its caster apply and target apply
////   prerequisites pass against the caster, the only unit a gain reaches
////   (genesis_prime/shared/quest/prerequisite): the spells of the caster's own live
////   casts whose primary target it is, whether it is in combat, its health, shield
////   and the class resource slot it holds as the vitals 1, 3 and 5 to 11, and the
////   rolls the connection drew. A prerequisite of a type or a vital not read, and a
////   ticking gain, give nothing and a debug line. A creature's cast on the player is not
////   held here, so a prerequisite cannot find one (no kit prerequisite tests a
////   creature's spell).
//// - **A go's gates read the caster as it stood before the go's own effects.** The
////   gates of its Proxies and of its gains see the live casts with this go counted,
////   but not the children the go starts and not the cast's removal at its finish: a
////   server choice, since the client applies no Proxy itself
////   (`Spell4Effects.effectType.26.dataBits06`). A gain that asks to be "not under"
////   a spell this same go starts is given (`cast_gate_test`).
//// - **A go's rolls** are one for each type 37 condition among the gates of the
////   Proxies that start a child, of the gains that may be given and of the lasting
////   effects of the phase, and, for a row behind a target apply prerequisite, one set for
////   each unit the row reaches (`rolls_needed`), except the heal rows the strike told a
////   player that answered them, or told the allies of a friendly area it selected (a row aimed
////   at the area alone): the strike drew those rolls once (`heal_told`,
////   `heal_answered`); the connection draws that many from its
////   seed before it calls `cast.went`, and none when there is no such condition, so no other
////   roll of the connection moves.

import genesis_prime/data/table/id.{type Spell4EffectsId, type Spell4Id}
import genesis_prime/platform/step/step.{LogDebug}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/lasting
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_effect
import genesis_prime/shared/spell/spell_plan.{type Proxy, type Spell}
import genesis_prime/unit/cast/state.{
  type Caster, type Effect, type GainVerdict, type GateDecision, type Live,
  type State, type Struck, type TargetVerdict, CannotTell, Deflected, Gain,
  GateFails, Given, Hit, HitCaster, HitCreature, HitOtherPlayer, Immune, Log,
  NotApplied, Starts, Withheld,
} as cast_state
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// How many rolls the go of `phase` of the live cast `cast_id` may take once its
/// round closed with `struck`: one for each type 37 condition among the gates of
/// the Proxies that start a child and of the gains that may be given
/// (`prerequisite.rolls_needed`), and, for a row behind a target apply prerequisite, one
/// for each type 37 condition of that prerequisite for each unit the row's aim names
/// (`target_rolls_needed`). The connection draws that many from its seed and no others,
/// so a go with no type 37 condition moves no roll. A cast that is not live takes none.
/// `caster` is the casting unit, which a row aimed at it and past it reaches once.
pub fn rolls_needed(
  cast cast: State,
  caster caster: Int,
  cast_id cast_id: Int,
  phase phase: Int,
  struck struck: List(Struck),
) -> Int {
  case dict.get(cast.casts, cast_id) {
    Error(Nil) -> 0
    Ok(live) ->
      spell_effect.in_phase(
        effects: live.spell.effects,
        phase:,
        spent: live.spent,
      )
      |> list.map(fn(planned) {
        effect_rolls_needed(
          kind: planned.kind,
          caster:,
          primary_target: live.primary_target,
          struck:,
        )
      })
      |> int.sum
  }
}

/// The rolls the go takes for one effect of its phase, by its kind: a Proxy that has a unit
/// to start a child on takes those of its gate and of the gains lifted onto it; a gain, those
/// of its caster-side gates; the other kinds those of `gates_checked_on_caster`, the gates
/// `control.lasting_applied` draws, and, for a row that reaches units, those of its target
/// apply prerequisite for each unit it reaches (`target_rolls_needed`).
fn effect_rolls_needed(
  kind kind: spell_plan.Kind,
  caster caster: Int,
  primary_target primary_target: Int,
  struck struck: List(Struck),
) -> Int {
  use <- bool.guard(when: !applied_by_go(kind:), return: 0)
  let reached = fn(aim) {
    units_reached(aim:, caster:, primary_target:, struck:)
  }
  let caster_rolls = case gates_checked_on_caster(kind:) {
    Ok(gates) -> gates_rolls_needed(gates)
    Error(Nil) -> 0
  }
  case kind {
    spell_plan.ProxyEffect(proxy:) ->
      case starts_a_child(proxy:, primary_target:, struck:) {
        False -> 0
        True ->
          strike_rolls_needed(
            condition: proxy.condition,
            units: case proxy.target {
              spell_plan.OnCaster | spell_plan.OnPrimaryTarget -> 1
              spell_plan.OnEachStruck -> list.length(hit_units(struck:))
              spell_plan.OnEachOtherStruck ->
                list.length(other_hit_units(struck:, primary_target:))
              spell_plan.OnEachAlly -> list.length(hit_players(struck:))
              spell_plan.OnEachAllyAndPrimaryTarget ->
                list.length(hit_players(struck:)) + 1
            },
          )
          + int.sum(list.map(lifted_gains(proxy:), gain_rolls_needed))
          + case proxy.period {
            Some(period) -> gates_rolls_needed(period.at_go)
            None -> 0
          }
      }
    spell_plan.GainEffect(gain:) -> gain_rolls_needed(gain)
    spell_plan.LastingEffect(lasting: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(row.aim),
      )
    spell_plan.RemoveEffect(remove: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(row.aim),
      )
    spell_plan.ModifierEffect(modifier: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(spell_plan.modifier_aim(modifier: row)),
      )
    spell_plan.StruckMoveEffect(struck_move: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(row.aim),
      )
    spell_plan.DespawnEffect(despawn: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(row.aim),
      )
    spell_plan.UnitStateEffect(unit_state: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(row.aim),
      )
    spell_plan.HealEffect(heal: row) ->
      case heal_told(kind:, primary_target:, struck:) {
        True -> 0
        False ->
          caster_rolls
          + target_rolls_needed(
            condition: row.condition,
            units_reached: list.length(
              list.filter(
                spell_plan.units_aimed_at(
                  aim: row.aim,
                  caster:,
                  primary_target:,
                  area: hit_units(struck:),
                ),
                fn(unit_id) { !heal_answered(kind:, struck:, unit_id:) },
              ),
            ),
          )
      }
    spell_plan.QuestAdvanceEffect(quest_advance: row) ->
      caster_rolls
      + target_rolls_needed(
        condition: row.condition,
        units_reached: reached(row.aim),
      )
    spell_plan.ForcedMoveEffect(..)
    | spell_plan.CooldownEffect(..)
    | spell_plan.ChargeGiveEffect(..)
    | spell_plan.SummonEffect(..)
    | spell_plan.MountEffect(..)
    | spell_plan.PetEffect(..)
    | spell_plan.DismountEffect(..)
    | spell_plan.StealthEffect(..)
    | spell_plan.RemoveStealthEffect(..)
    | spell_plan.ProcEffect(..)
    | spell_plan.DelayEffect(..)
    | spell_plan.ControlEffect(..)
    | // A go's spell holds none (`proxies_with_targets`).
      spell_plan.ReturnProxyEffect(..) -> caster_rolls
  }
}

/// The heals the player `unit_id` applied to itself, as its answer to the strike tells them,
/// or `Error(Nil)` when the round holds no answer of that player.
pub fn player_answer(
  struck struck: List(Struck),
  unit_id unit_id: Int,
) -> Result(List(strike_tell.HealLanded), Nil) {
  list.find_map(struck, fn(one) {
    case one {
      Hit(unit_id: hit, unit: HitOtherPlayer(heals:), ..) if hit == unit_id ->
        Ok(heals)
      _ -> Error(Nil)
    }
  })
}

/// Whether the heal row `kind` is one the strike tells a player at the go
/// (`spell_plan.telling_of`) and `unit_id` is a player the round holds the answer of.
/// The strike gated the row once for that player, with its own rolls
/// (`genesis_prime/unit/spell/strike`), and the go lists what the answer holds, so the go
/// checks no target gate of the row for that player and draws no roll for it.
pub fn heal_answered(
  kind kind: spell_plan.Kind,
  struck struck: List(Struck),
  unit_id unit_id: Int,
) -> Bool {
  case result.map(spell_plan.as_heal(kind:), spell_plan.telling_of) {
    Ok(spell_plan.ToldAtGo) -> result.is_ok(player_answer(struck:, unit_id:))
    Ok(spell_plan.ToldAtEachTick) | Ok(spell_plan.NotTold) | Error(Nil) -> False
  }
}

/// Whether the heal row `kind` is one the strike told, so that the go keeps nothing of it but
/// what the answers list: it checks none of its caster gates and draws no roll for them
/// (`heal_answered` for the target gate). A row aimed at the primary target alone is told when
/// the round holds the primary target's answer. A row aimed at the area alone is a friendly
/// area's heal of its allies, which the strike gated once, for the caster and for each ally it
/// selected, whoever answered. The caster, when the area took it as a candidate, is added to
/// the units the row reaches (`caster_took`) with the strike's gates already passed, so the go
/// gates it no more than the others. A row aimed at the caster as well keeps its caster gate,
/// which gates the caster's part of the row.
pub fn heal_told(
  kind kind: spell_plan.Kind,
  primary_target primary_target: Int,
  struck struck: List(Struck),
) -> Bool {
  case spell_plan.as_heal(kind:) {
    Ok(spell_plan.Heal(aim: spell_plan.AimsAtPrimaryTarget, ..)) ->
      heal_answered(kind:, struck:, unit_id: primary_target)
    Ok(spell_plan.Heal(aim: spell_plan.AimsAtArea, ..) as heal) ->
      case spell_plan.telling_of(heal:) {
        spell_plan.ToldAtGo -> True
        spell_plan.ToldAtEachTick | spell_plan.NotTold -> False
      }
    Ok(spell_plan.Heal(..)) | Ok(spell_plan.TickingHeal(..)) | Error(Nil) ->
      False
  }
}

/// The rolls the target apply prerequisite of a row takes: one for each type 37 condition
/// of its check, for each of the `units_reached` its aim names, since the gate is checked
/// once for each unit in the order of the units and each test draws a roll of its own
/// (`Prerequisite.prerequisiteTypeId.37`). The count may exceed what a go takes, for a
/// modifier row left out for a unit it does not apply to takes none; the go leaves the
/// rolls it did not take.
fn target_rolls_needed(
  condition condition: spell_plan.Condition,
  units_reached units_reached: Int,
) -> Int {
  case target_gate_of(condition:) {
    Some(target) ->
      units_reached * prerequisite.rolls_needed(prerequisite: target)
    None -> 0
  }
}

/// How many units a row aimed by `aim` reaches in a round that closed with `struck`
/// (`units_aimed_at`: a caster that is its own primary target, or struck, is one unit).
fn units_reached(
  aim aim: spell_plan.Aim,
  caster caster: Int,
  primary_target primary_target: Int,
  struck struck: List(Struck),
) -> Int {
  list.length(spell_plan.units_aimed_at(
    aim:,
    caster:,
    primary_target:,
    area: area_units(struck:, caster:),
  ))
}

/// The rolls the check of these gates takes: one for each type 37 condition among them.
fn gates_rolls_needed(gates: List(prerequisite.Prerequisite)) -> Int {
  int.sum(
    list.map(gates, fn(gate) { prerequisite.rolls_needed(prerequisite: gate) }),
  )
}

/// The gains of a go, in the order `gains_given` checks them: the spell's own of
/// the phase, then those of each of these Proxies. A ticking gain of the spell's own rows
/// the rule applies is left out: the go arms it (`ticking_gains`) and each tick gives it.
fn gains_of(
  spell spell: Spell,
  phase phase: Int,
  proxies proxies: List(Proxy),
  spent spent: Option(Int),
) -> List(spell_plan.Gain) {
  list.append(
    spell_plan.in_phase(spell:, phase:, spent:, as_kind: spell_plan.as_gain)
      |> list.filter(fn(gain) { !spell_plan.ticking_gain_applied(gain:) }),
    list.flat_map(proxies, lifted_gains),
  )
}

/// The ticking gains a go of the phase arms on the caster, each a periodic row whose ticks
/// give its points (`cast_tick.gains_ticking`): those of the spell's own rows whose ticks
/// the rule applies (`spell_plan.ticking_gain_applied`), whose tag holds for the points
/// the cast spent. The other ticking gains are not applied (`gains_given`).
pub fn ticking_gains(
  spell spell: Spell,
  phase phase: Int,
  spent spent: Option(Int),
) -> List(spell_plan.Gain) {
  spell_plan.in_phase(spell:, phase:, spent:, as_kind: spell_plan.as_gain)
  |> list.filter(fn(gain) { spell_plan.ticking_gain_applied(gain:) })
}

/// The rolls the check of a gain's prerequisites takes; a ticking gain is not
/// checked.
fn gain_rolls_needed(gain: spell_plan.Gain) -> Int {
  case gain {
    spell_plan.TickingGain(..) -> 0
    spell_plan.Gain(condition:, ..) ->
      gates_rolls_needed(only_on_caster_gates(condition:))
  }
}

/// The Proxies of the phase that the cast's n chooses and that have a unit to start a
/// child on: one aimed at the caster always, a periodic one aimed at each struck unit
/// always (`starts_a_child`), any other aimed at each struck unit, each other struck unit or
/// each ally when the round has such a unit. A go's spell holds no return Proxy: each is closed over
/// its holder before the child starts (`spell_plan.closed_over`).
pub fn proxies_with_targets(
  spell spell: Spell,
  phase phase: Int,
  primary_target primary_target: Int,
  struck struck: List(Struck),
  spent spent: Option(Int),
) -> List(Proxy) {
  case spell_plan.payloads(spell:, as_kind: spell_plan.as_return_proxy) {
    [] ->
      list.filter(
        spell_plan.in_phase(
          spell:,
          phase:,
          spent:,
          as_kind: spell_plan.as_proxy,
        ),
        fn(proxy) { starts_a_child(proxy:, primary_target:, struck:) },
      )
    [_, ..] ->
      panic as "a return Proxy is closed over its holder before its spell goes"
  }
}

/// Whether a Proxy has a unit to start a child on: one aimed at the caster always has, one
/// aimed at each struck unit when the round has a Hit unit, one aimed at each other struck
/// unit when `other_hit_units` names one, one aimed at each ally when it has a Hit player or
/// counts the caster, one aimed at each ally and the primary target always, and
/// a periodic one is armed whether or not the round hit anything, since its
/// units are found at each tick (a field's own go strikes nobody).
fn starts_a_child(
  proxy proxy: Proxy,
  primary_target primary_target: Int,
  struck struck: List(Struck),
) -> Bool {
  case proxy.target, proxy.period {
    spell_plan.OnCaster, _
    | spell_plan.OnPrimaryTarget, _
    | spell_plan.OnEachAllyAndPrimaryTarget, _
    -> True
    spell_plan.OnEachStruck, Some(_) | spell_plan.OnEachOtherStruck, Some(_) ->
      True
    spell_plan.OnEachStruck, None -> hit_units(struck:) != []
    spell_plan.OnEachOtherStruck, None ->
      other_hit_units(struck:, primary_target:) != []
    spell_plan.OnEachAlly, Some(_) -> True
    spell_plan.OnEachAlly, None ->
      hit_players(struck:) != [] || caster_counted(struck:)
  }
}

/// The gains of a Proxy's child that the go of its parent gives once (the gains the
/// plan lifted onto the Proxy); none for a Proxy that is never started.
fn lifted_gains(proxy proxy: Proxy) -> List(spell_plan.Gain) {
  case proxy.condition {
    spell_plan.Always | spell_plan.GatedOnCaster(..) -> proxy.gains
    spell_plan.GatedOnTarget(..) | spell_plan.GatedOnCasterAndTarget(..) -> []
  }
}

/// The units an effect aims at (`Spell4Effects.targetFlags`): each unit the aim's bits name
/// (the caster, the primary target, the units of the area), once each, in that order
/// (`spell_plan.units_aimed_at`).
fn units_aimed_at(
  aim aim: spell_plan.Aim,
  caster caster: Caster,
  primary_target primary_target: Int,
  struck struck: List(Struck),
) -> List(Int) {
  spell_plan.units_aimed_at(
    aim:,
    caster: caster.unit_id,
    primary_target:,
    area: area_units(struck:, caster: caster.unit_id),
  )
}

/// Each row with each unit its aim names.
pub fn rows_with_units(
  rows rows: List(row),
  aim aim: fn(row) -> spell_plan.Aim,
  caster caster: Caster,
  primary_target primary_target: Int,
  struck struck: List(Struck),
) -> List(#(row, Int)) {
  list.flat_map(rows, fn(row) {
    units_aimed_at(aim: aim(row), caster:, primary_target:, struck:)
    |> list.map(fn(unit_id) { #(row, unit_id) })
  })
}

/// Whether a modifier row takes effect on `unit_id`, one of the units its aim names.
/// - A property or look change lands on the caster alone: the server gives no other unit a
///   property or a look. A part of the aim past the caster is left out here with no log line;
///   the plan refuses the row where that part would be the unit a Proxy's child is started on
///   (`spell_plan.not_on_a_struck_unit`).
/// - An absorb lands on the caster, and a property modifier aimed at struck units
///   (`StruckChange`) on a creature the go hit, and on the caster when the aim names it
///   through the primary target, which a press at oneself makes the caster (Phantasmal
///   Armor's modifier rows, Spell4Effects 130474 and 203798 to 203801), as does a child truly
///   started on it (Decimate's row 113225), or through the area
///   of a spell that counts it (Defense Grid's row 129039).
/// - An absorb, an Interrupt Armor row (a `PropertyChange` with `armor` set) or a
///   `StruckChange` row whose aim names the primary target also lands on the player the press
///   named when that is another player in the caster's sight, at once and with an end of its
///   own (`player_row`): the row's duration, or for a row that lasts until removed the end of
///   the aura the cast is, when that is after the go (`aura_ends_ms`, `lasting.row_life`); in
///   a spell that ends what it gave (`ends_with_holder`) it is held until taken off.
///   `press_target` is the player the cast is truly aimed at: for a bag press its primary
///   target, for a child the player it is truly started on (the caster included), and none for
///   a child that borrows the caster as a stand-in and for a cast at a creature. A
///   `StruckChange` row aimed at the area also lands on each other player the round hit that
///   the caster sees, the allies a friendly area selected (Barrier's row 92788: "yourself and
///   N allies in the targeted area"); an absorb or an Interrupt Armor row aimed at the area
///   does not. A player the round hit that the press did not name is left out of every other
///   row.
pub fn modifier_applies(
  row row: spell_plan.PropertyModifier,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  ends_with_holder ends_with_holder: Bool,
  go_ms go_ms: Int,
) -> Bool {
  let on_the_player =
    player_row(
      row:,
      unit_id:,
      caster:,
      struck:,
      press_target:,
      aura_ends_ms:,
      ends_with_holder:,
      go_ms:,
    )
    == Lands
  let on_the_caster =
    unit_id == caster.unit_id
    && {
      press_target == Some(caster.unit_id)
      || {
        spell_plan.reaches_area(aim: spell_plan.modifier_aim(modifier: row))
        && caster_counted(struck:)
      }
    }
  case row.change {
    spell_plan.StruckChange(..) ->
      result.is_ok(creature_hit(struck:, unit_id:))
      || on_the_player
      || on_the_caster
    spell_plan.AbsorbChange(..) -> unit_id == caster.unit_id || on_the_player
    spell_plan.PropertyChange(..) -> unit_id == caster.unit_id || on_the_player
    spell_plan.LookChange(..) -> unit_id == caster.unit_id
  }
}

/// What a modifier row does on a unit that is the player the press named or a player the round hit.
type PlayerRow {
  /// The row lands on the player.
  Lands
  /// The row names the player but does not land, for the reason given.
  Refused(why: String)
  /// The unit is neither the press target a primary-target row names nor a player the round hit
  /// that a `StruckChange` row aimed at the area names, or the row is a change only the caster
  /// takes.
  NotPlayerRow
}

/// What decides whether a row held on another player lands: the unit set its aim names, whether
/// the row takes the players the round hit, whether the row is one another player can hold at
/// all, and the columns that give it a life.
type HeldShape {
  HeldShape(
    aim: spell_plan.Aim,
    area_holds: Bool,
    changes_a_player: Bool,
    life_row: lasting.LastingRow,
  )
}

fn player_row(
  row row: spell_plan.PropertyModifier,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  ends_with_holder ends_with_holder: Bool,
  go_ms go_ms: Int,
) -> PlayerRow {
  player_hold(
    shape: HeldShape(
      aim: spell_plan.modifier_aim(modifier: row),
      area_holds: case row.change {
        spell_plan.StruckChange(..) -> True
        spell_plan.PropertyChange(..)
        | spell_plan.AbsorbChange(..)
        | spell_plan.LookChange(..) -> False
      },
      changes_a_player: case row.change {
        spell_plan.StruckChange(..) | spell_plan.AbsorbChange(..) -> True
        spell_plan.PropertyChange(..) -> option.is_some(row.armor)
        spell_plan.LookChange(..) -> False
      },
      life_row: row.row,
    ),
    unit_id:,
    caster:,
    struck:,
    press_target:,
    aura_ends_ms:,
    ends_with_holder:,
    go_ms:,
  )
}

/// The one rule that decides whether a row held on another player lands on `unit_id`, the
/// player the press named (a row aimed at the primary target) or a player the round hit (a row
/// aimed at the area): the player is in the caster's sight, the row has no delay and its life
/// is an end after the go, its own or the aura's, or it lasts until removed in a spell that
/// ends what it gave (`spell_plan.ends_with_holder`). Nothing is held on the caster's duel
/// opponent, pressed or struck (`opponent_refusal`).
fn player_hold(
  shape shape: HeldShape,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  ends_with_holder ends_with_holder: Bool,
  go_ms go_ms: Int,
) -> PlayerRow {
  let named_by_the_press =
    press_target == Some(unit_id)
    && unit_id != caster.unit_id
    && spell_plan.reaches_primary_target(aim: shape.aim)
  let found_by_the_area =
    unit_id != caster.unit_id
    && spell_plan.reaches_area(aim: shape.aim)
    && {
      list.contains(hit_players(struck:), unit_id)
      || caster.duel_opponent == Some(unit_id)
      && list.contains(hit_units(struck:), unit_id)
    }
    && shape.area_holds
  let names_the_player = named_by_the_press || found_by_the_area
  use <- bool.guard(
    when: !names_the_player || !shape.changes_a_player,
    return: NotPlayerRow,
  )
  // A row with a delay is refused whatever its life, and for one with none the larger of
  // delay and duration is its duration, so the spell's choice between them changes nothing here.
  let life =
    lasting.row_life(
      row: shape.life_row,
      longer_of_delay_and_duration: False,
      aura_ends_ms:,
      go_ms:,
    )
  use <- bool.guard(
    when: caster.duel_opponent == Some(unit_id),
    return: Refused(why: opponent_refusal),
  )
  case
    dict.has_key(caster.players_in_sight, unit_id),
    shape.life_row.delay_ms > 0,
    life
  {
    False, _, _ -> Refused(why: "the player is not in the caster's sight")
    True, True, _ ->
      Refused(
        why: "the row has a delay, which a change on another player does not take",
      )
    True, False, lasting.UntilRemoved if ends_with_holder -> Lands
    True, False, lasting.UntilRemoved ->
      Refused(
        why: "the row lasts until removed, which a change on another player does not take",
      )
    True, False, lasting.NoLife ->
      Refused(
        why: "the row has no life, which a change on another player needs",
      )
    True, False, lasting.EndsAt(..) -> Lands
  }
}

/// Why nothing is held on the caster's duel opponent: no change, lasting row or proc is left
/// on it, so that nothing of a duel outlasts it.
pub const opponent_refusal =
  "the player is the caster's duel opponent, on which nothing lasts"

/// Whether a row that keeps a state until removed is listed on another player, as a change
/// that alters nothing it has (`player_change.Shows`): the gate of every row held on a player.
pub fn state_shows(
  row row: spell_plan.Lasting,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  ends_with_holder ends_with_holder: Bool,
  go_ms go_ms: Int,
) -> Bool {
  lasts.is_until_removed(row.row.lasts)
  && player_hold(
    shape: HeldShape(
      aim: row.aim,
      area_holds: True,
      changes_a_player: True,
      life_row: row.row,
    ),
    unit_id:,
    caster:,
    struck:,
    press_target:,
    aura_ends_ms:,
    ends_with_holder:,
    go_ms:,
  )
  == Lands
}

/// What a Proc row does on `unit_id`: held, refused or not the row's to hold.
fn proc_hold(
  row row: spell_plan.ProcRow,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> PlayerRow {
  player_hold(
    shape: HeldShape(
      aim: spell_plan.proc_aim(proc: row),
      area_holds: True,
      changes_a_player: True,
      life_row: row.row,
    ),
    unit_id:,
    caster:,
    struck:,
    press_target:,
    aura_ends_ms:,
    // No Proc row an ally could hold until removed is in a spell a player casts that ends
    // what it gave, so no Proc takes that end.
    ends_with_holder: False,
    go_ms:,
  )
}

/// Whether a Proc row is held by `unit_id`, one of the units its holder names (`proc_aim`):
/// the caster for its own row, and for a row held by the primary target the player the cast is
/// truly aimed at (`press_target`), the caster included; for a row held by the area's allies
/// each player the round hit, and the caster when the area counted it. Another player is held
/// only when the caster sees it and the row has an end after the go (`player_hold`). No
/// creature holds a proc.
pub fn proc_applies(
  row row: spell_plan.ProcRow,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> Bool {
  let lands = fn() {
    proc_hold(
      row:,
      unit_id:,
      caster:,
      struck:,
      press_target:,
      aura_ends_ms:,
      go_ms:,
    )
    == Lands
  }
  case row.holder {
    spell_plan.HeldByCaster -> unit_id == caster.unit_id
    spell_plan.HeldByPrimaryTarget ->
      lands()
      || { unit_id == caster.unit_id && press_target == Some(caster.unit_id) }
    spell_plan.HeldByAreaAllies ->
      lands() || { unit_id == caster.unit_id && caster_counted(struck:) }
  }
}

/// Why a Proc row that names a player is not held by it, or none: the player is out of the
/// caster's sight, the row has a delay or no end after the go, or, for a row held by the primary
/// target, the press named no player.
pub fn proc_refusal(
  row row: spell_plan.ProcRow,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> Option(String) {
  case
    row.holder,
    proc_hold(
      row:,
      unit_id:,
      caster:,
      struck:,
      press_target:,
      aura_ends_ms:,
      go_ms:,
    )
  {
    spell_plan.HeldByCaster, _ -> None
    _, Refused(why:) -> Some(why)
    _, Lands -> None
    spell_plan.HeldByAreaAllies, NotPlayerRow -> None
    spell_plan.HeldByPrimaryTarget, NotPlayerRow ->
      case press_target == Some(caster.unit_id) && unit_id == caster.unit_id {
        True -> None
        False ->
          Some(
            "the cast's primary target is no player the press named, so nobody holds the row",
          )
      }
  }
}

/// Why a modifier row that names the player the press named, or a player the round hit that
/// its area aim names, is not applied to it: none when the row lands or does not name that
/// player.
pub fn modifier_refusal(
  row row: spell_plan.PropertyModifier,
  unit_id unit_id: Int,
  caster caster: Caster,
  struck struck: List(Struck),
  press_target press_target: Option(Int),
  aura_ends_ms aura_ends_ms: Option(Int),
  ends_with_holder ends_with_holder: Bool,
  go_ms go_ms: Int,
) -> Option(String) {
  case
    player_row(
      row:,
      unit_id:,
      caster:,
      struck:,
      press_target:,
      aura_ends_ms:,
      ends_with_holder:,
      go_ms:,
    )
  {
    Refused(why:) -> Some(why)
    _ -> None
  }
}

/// The life of the creature `unit_id` the round hit.
pub fn creature_hit(
  struck struck: List(Struck),
  unit_id unit_id: Int,
) -> Result(Int, Nil) {
  list.find_map(struck, fn(one) {
    case one {
      Hit(unit_id: hit, unit: HitCreature(life:), ..) if hit == unit_id ->
        Ok(life)
      Immune(unit_id: hit, unit: HitCreature(life:), ..) if hit == unit_id ->
        Ok(life)
      Hit(..) | Immune(..) | Deflected(..) -> Error(Nil)
    }
  })
}

/// The target apply prerequisite of a condition.
pub fn target_gate_of(
  condition condition: spell_plan.Condition,
) -> Option(prerequisite.Prerequisite) {
  case condition {
    spell_plan.GatedOnTarget(prerequisite: target)
    | spell_plan.GatedOnCasterAndTarget(target:, ..) -> Some(target)
    spell_plan.Always | spell_plan.GatedOnCaster(..) -> None
  }
}

/// What a target apply prerequisite gives for the unit `unit_id` its row would reach, as
/// the decision of a gate: a unit that fails it is left alone, and one the server cannot
/// tell is left alone with a line saying so. `what` names the row and `outcome` what
/// follows. The check takes the rolls of its type 37 conditions off the front of `rolls`,
/// and the rolls left follow it.
pub fn unit_gate(
  target target: prerequisite.Prerequisite,
  unit_id unit_id: Int,
  target_verdict target_verdict: TargetVerdict,
  what what: String,
  outcome outcome: String,
  rolls rolls: List(Int),
) -> #(GateDecision, List(Int)) {
  let #(verdict, rolls) = target_verdict(target, unit_id, rolls)
  #(
    case verdict {
      prerequisite.Passes -> Starts
      prerequisite.Fails -> GateFails
      prerequisite.NotRead(prerequisite_type:) ->
        CannotTell(
          why: what
          <> " on unit "
          <> int.to_string(unit_id)
          <> " is behind target prerequisite "
          <> int.to_string(prerequisite.id(prerequisite: target).value)
          <> " of type "
          <> int.to_string(prerequisite_type)
          <> ", which is not read, "
          <> outcome,
        )
    },
    rolls,
  )
}

/// The rolls a go's strike takes for a row behind `condition` that reaches at most `units`
/// units: one for each type 37 condition of its caster apply prerequisites, taken once, and
/// one for each type 37 condition of its target apply prerequisite for each unit, since each
/// test draws a roll of its own (`Prerequisite.prerequisiteTypeId.37`).
pub fn strike_rolls_needed(
  condition condition: spell_plan.Condition,
  units units: Int,
) -> Int {
  gates_rolls_needed(caster_gates(condition:))
  + target_rolls_needed(condition:, units_reached: units)
}

/// The rows with units that pass their row's target apply prerequisite for that unit,
/// and a debug line for each the server cannot tell, and the rolls left. A row with no
/// target gate reaches every unit its aim names; the others are checked in the order of
/// the entries, each taking the rolls its gate needs.
pub fn reaching(
  entries entries: List(#(row, Int)),
  condition condition: fn(row) -> spell_plan.Condition,
  what what: fn(row) -> String,
  target_verdict target_verdict: TargetVerdict,
  rolls rolls: List(Int),
) -> #(List(#(row, Int)), List(Effect), List(Int)) {
  let #(reached, logs, rolls) =
    list.fold(entries, #([], [], rolls), fn(so_far, entry) {
      let #(reached, logs, rolls) = so_far
      case target_gate_of(condition: condition(entry.0)) {
        None -> #([entry, ..reached], logs, rolls)
        Some(target) -> {
          let #(gate, rolls) =
            unit_gate(
              target:,
              unit_id: entry.1,
              target_verdict:,
              what: what(entry.0),
              outcome: "so it is not applied",
              rolls:,
            )
          case gate {
            Starts -> #([entry, ..reached], logs, rolls)
            GateFails -> #(reached, logs, rolls)
            CannotTell(why:) -> #(
              reached,
              [Log(level: LogDebug, text: why), ..logs],
              rolls,
            )
          }
        }
      }
    })
  #(list.reverse(reached), list.reverse(logs), rolls)
}

/// The entries of rows whose gate on the struck creature the unit passed: a row with no
/// gate (`Spell.struck_gates`) reaches every unit its aim names, and one with a gate
/// reaches a unit only when that unit's answer lists the row's effect id. The gate is the
/// struck creatures' alone, so the entry of a row aimed at the caster as well as past it
/// that stands on the caster passes it (its caster prerequisite is read by `reaching`).
pub fn passing_struck_gates(
  entries entries: List(#(row, Int)),
  effect_id effect_id: fn(row) -> Spell4EffectsId,
  spell spell: Spell,
  caster_unit_id caster_unit_id: Int,
  gates_passed gates_passed: Dict(Int, List(Int)),
) -> List(#(row, Int)) {
  list.filter(entries, fn(entry) {
    entry.1 == caster_unit_id
    || gate_passed(
      effect_id: effect_id(entry.0),
      unit_id: entry.1,
      spell:,
      gates_passed:,
    )
  })
}

/// Whether the row `effect_id` stands on `unit_id`: it has no gate on the struck creature,
/// or the unit's answer lists it as passed.
fn gate_passed(
  effect_id effect_id: Spell4EffectsId,
  unit_id unit_id: Int,
  spell spell: Spell,
  gates_passed gates_passed: Dict(Int, List(Int)),
) -> Bool {
  use <- bool.guard(
    when: !list.any(spell.struck_gates, fn(gate) { gate.effect_id == effect_id }),
    return: True,
  )
  dict.get(gates_passed, unit_id)
  |> result.unwrap([])
  |> list.contains(effect_id.value)
}

/// The units the round hit or found immune, less the periodic rows that have a gate on the
/// struck creature which that unit did not pass.
pub fn struck_gates_applied(
  struck struck: List(Struck),
  spell spell: Spell,
  gates_passed gates_passed: Dict(Int, List(Int)),
) -> List(Struck) {
  let standing = fn(unit_id, rows: List(spell_area.TickingDamage)) {
    list.filter(rows, fn(row) {
      gate_passed(
        effect_id: row.damage.effect_id,
        unit_id:,
        spell:,
        gates_passed:,
      )
    })
  }
  list.map(struck, fn(one) {
    case one {
      Hit(unit_id:, ticking:, ..) ->
        Hit(..one, ticking: standing(unit_id, ticking))
      Immune(unit_id:, ticking:, ..) ->
        Immune(..one, ticking: standing(unit_id, ticking))
      Deflected(..) -> one
    }
  })
}

/// The prerequisite checked against the subject with the rolls its type 37
/// conditions take off the front of `rolls`, and the rolls left.
pub fn checked(
  prerequisite gate: prerequisite.Prerequisite,
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
) -> #(prerequisite.Verdict, List(Int)) {
  let #(taken, left) =
    list.split(rolls, prerequisite.rolls_needed(prerequisite: gate))
  #(
    prerequisite.check(
      prerequisite: gate,
      subject: prerequisite.Subject(..subject, rolls: taken),
    ),
    left,
  )
}

/// The gates a go checks against the caster's own unit for a row that may reach other
/// units: its caster apply prerequisites. The row's target apply prerequisite is checked
/// for each unit the row reaches, whose first unit is that unit and whose second the
/// caster (`target_verdict`, `Spell4Effects.prerequisiteIdTargetApply`).
pub fn caster_gates(
  condition condition: spell_plan.Condition,
) -> List(prerequisite.Prerequisite) {
  case condition {
    spell_plan.Always | spell_plan.GatedOnTarget(..) -> []
    spell_plan.GatedOnCaster(gates:)
    | spell_plan.GatedOnCasterAndTarget(caster: gates, ..) -> gates
  }
}

/// The gates a go checks against the caster's own unit for a row that reaches only the
/// caster: its caster apply prerequisites, then its target apply prerequisite, whose first
/// unit is that unit, the caster's whole unit (`cast_tick.subject_of`).
fn only_on_caster_gates(
  condition condition: spell_plan.Condition,
) -> List(prerequisite.Prerequisite) {
  case condition {
    spell_plan.Always -> []
    spell_plan.GatedOnTarget(prerequisite: target) -> [target]
    spell_plan.GatedOnCaster(gates:) -> gates
    spell_plan.GatedOnCasterAndTarget(caster:, target:) ->
      list.append(caster, [target])
  }
}

/// Whether a go applies an effect of this kind at all: a property modifier with no life
/// (`lasting.has_life`) is applied by none, so the go checks no gate of it, caster or
/// target, and draws no roll for it. The roll count (`effect_rolls_needed`) and the check
/// (`gates_checked_on_caster`, which leaves such a row out of the rows the go reaches) both
/// ask it.
fn applied_by_go(kind kind: spell_plan.Kind) -> Bool {
  case spell_plan.as_modifier(kind:) {
    Ok(row) -> lasting.has_life(row: row.row)
    Error(Nil) -> True
  }
}

/// The gates a go checks against the caster's own unit for an effect of this kind, the one
/// choice between `caster_gates` (a row that may reach other units) and `only_on_caster_gates`
/// (a row that reaches only the caster) for each kind: the roll count (`effect_rolls_needed`)
/// and the check (`control.lasting_applied`) both ask it, so they cannot differ. A Proxy's and
/// a gain's gates are checked apart (`proxy_gates`, `gains_given`), a crowd-control state
/// that does not reach the caster is the strike's, and a property modifier with no life is
/// applied by no go (`applied_by_go`), so those have none.
pub fn gates_checked_on_caster(
  kind kind: spell_plan.Kind,
) -> Result(List(prerequisite.Prerequisite), Nil) {
  use <- bool.guard(when: !applied_by_go(kind:), return: Error(Nil))
  case kind {
    spell_plan.ProxyEffect(..)
    | spell_plan.ReturnProxyEffect(..)
    | spell_plan.GainEffect(..)
    | spell_plan.DelayEffect(..) -> Error(Nil)
    spell_plan.LastingEffect(lasting: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.RemoveEffect(remove: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.ModifierEffect(modifier: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.StruckMoveEffect(struck_move: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.DespawnEffect(despawn: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.UnitStateEffect(unit_state: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.HealEffect(heal: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.QuestAdvanceEffect(quest_advance: row) ->
      Ok(caster_gates(condition: row.condition))
    spell_plan.ForcedMoveEffect(forced_move: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.CooldownEffect(modifier: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.ChargeGiveEffect(charge_give: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.SummonEffect(summon: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.MountEffect(mount: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.PetEffect(pet: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.DismountEffect(dismount: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.StealthEffect(stealth: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.RemoveStealthEffect(remove: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.ProcEffect(proc: row) ->
      Ok(only_on_caster_gates(condition: row.condition))
    spell_plan.ControlEffect(control: row) ->
      case spell_plan.reaches_caster(aim: row.aim) {
        True -> Ok(only_on_caster_gates(condition: row.condition))
        False -> Error(Nil)
      }
  }
}

/// Which of the Proxies of a go start a child, with a debug line for each that
/// cannot be decided, and the rolls left (`gated`).
pub fn proxy_gates(
  proxies proxies: List(Proxy),
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
) -> #(List(Proxy), List(Effect), List(Int)) {
  proxies_gated(
    proxies:,
    gates: fn(proxy: Proxy) { caster_gates(condition: proxy.condition) },
    subject:,
    rolls:,
  )
}

/// What the go asks of each Proxy: a ticking one what it asks at the go alone
/// (`Periodic.at_go`), any other its caster gates.
pub fn go_gates(
  proxies proxies: List(Proxy),
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
) -> #(List(Proxy), List(Effect), List(Int)) {
  proxies_gated(
    proxies:,
    gates: fn(proxy: Proxy) {
      case proxy.period {
        Some(period) -> period.at_go
        None -> caster_gates(condition: proxy.condition)
      }
    },
    subject:,
    rolls:,
  )
}

fn proxies_gated(
  proxies proxies: List(Proxy),
  gates gates: fn(Proxy) -> List(prerequisite.Prerequisite),
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
) -> #(List(Proxy), List(Effect), List(Int)) {
  gated(
    rows: proxies,
    gates:,
    what: fn(proxy: Proxy) {
      "the Proxy to Spell4 " <> int.to_string(proxy.spell.spell4_id.value)
    },
    outcome: "so it is not started",
    subject:,
    rolls:,
  )
}

/// The debug line that says the spell a row of `kind` ("Proc", "periodic Proxy") names, held
/// by the spell `holder_spell4_id`, is not cast because the spell's caster condition refuses a
/// caster of the life the caster has, or none.
pub fn life_refusal(
  kind kind: String,
  effect_id effect_id: Spell4EffectsId,
  holder_spell4_id holder_spell4_id: Spell4Id,
  spell spell: Spell,
  caster caster: Caster,
) -> Option(Effect) {
  case spell_plan.refused_life(spell:, dead: caster.dead) {
    None -> None
    Some(_) ->
      Some(Log(
        level: LogDebug,
        text: "the "
          <> kind
          <> " effect "
          <> int.to_string(effect_id.value)
          <> " of Spell4 "
          <> int.to_string(holder_spell4_id.value)
          <> " does not cast Spell4 "
          <> int.to_string(spell.spell4_id.value)
          <> ", whose caster condition refuses a caster that is "
          <> case caster.dead {
          True -> "dead"
          False -> "alive"
        },
      ))
  }
}

/// The rows whose gates let them apply, in order, with a debug line for each the
/// server cannot decide, and the rolls left: a row with no gate applies, one with gates
/// applies when every gate passes against the caster (`gates_gate`).
pub fn gated(
  rows rows: List(row),
  gates gates: fn(row) -> List(prerequisite.Prerequisite),
  what what: fn(row) -> String,
  outcome outcome: String,
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
) -> #(List(row), List(Effect), List(Int)) {
  let #(applying, logs, rolls) =
    list.fold(rows, #([], [], rolls), fn(so_far, row) {
      let #(applying, logs, rolls) = so_far
      let #(gate, rolls) =
        gates_gate(
          gates: gates(row),
          subject:,
          rolls:,
          what: what(row),
          outcome:,
        )
      case gate {
        Starts -> #([row, ..applying], logs, rolls)
        GateFails -> #(applying, logs, rolls)
        CannotTell(why:) -> #(
          applying,
          [Log(level: LogDebug, text: why), ..logs],
          rolls,
        )
      }
    })
  #(list.reverse(applying), list.reverse(logs), rolls)
}

/// What gates give at a go: `what` names the effect in a debug line and `outcome` says
/// what follows when the server cannot decide. No gate lets the row apply.
pub fn gates_gate(
  gates gates: List(prerequisite.Prerequisite),
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
  what what: String,
  outcome outcome: String,
) -> #(GateDecision, List(Int)) {
  let #(left, verdicts) =
    list.map_fold(gates, rolls, fn(rolls, gate) {
      let #(verdict, left) = checked(prerequisite: gate, subject:, rolls:)
      #(left, #(gate, verdict))
    })
  let not_read =
    list.find_map(verdicts, fn(decided) {
      case decided.1 {
        prerequisite.NotRead(prerequisite_type:) ->
          Ok(#(decided.0, prerequisite_type))
        prerequisite.Passes | prerequisite.Fails -> Error(Nil)
      }
    })
  let failed =
    list.any(verdicts, fn(decided) { decided.1 == prerequisite.Fails })
  case failed, not_read {
    True, _ -> #(GateFails, left)
    False, Error(Nil) -> #(Starts, left)
    False, Ok(#(gate, prerequisite_type)) -> #(
      CannotTell(
        why: what
        <> " is behind prerequisite "
        <> int.to_string(prerequisite.id(prerequisite: gate).value)
        <> " of type "
        <> int.to_string(prerequisite_type)
        <> ", which is not read, "
        <> outcome,
      ),
      left,
    )
  }
}

/// The gains a go gives (`Gain`), and a debug line for each it cannot: the spell's
/// own of the phase, then once each of the Proxies that start a child aimed at each
/// struck unit, which `starting` holds only when one unit was Hit. `fired` is the go's cast's
/// (`Live.fired`), which the gain carries to the resource it moves.
pub fn gains_given(
  spell spell: Spell,
  phase phase: Int,
  starting starting: List(Proxy),
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
  spent spent: Option(Int),
  fired fired: Bool,
) -> #(List(Effect), List(Int)) {
  let #(rolls, given, logs) =
    list.fold(
      gains_of(spell:, phase:, proxies: starting, spent:),
      #(rolls, [], []),
      fn(so_far, gain) {
        let #(rolls, given, logs) = so_far
        let #(verdict, rolls) = gain_verdict(gain:, subject:, rolls:)
        case verdict {
          Given(gain: gift) -> #(rolls, [gift, ..given], logs)
          Withheld -> #(rolls, given, logs)
          NotApplied(why:) -> #(rolls, given, [
            Log(level: LogDebug, text: why),
            ..logs
          ])
        }
      },
    )
  let gains = case given {
    [] -> []
    [_, ..] -> [Gain(gains: list.reverse(given), fired:)]
  }
  #(list.append(list.reverse(logs), gains), rolls)
}

/// The gain given, withheld for a prerequisite that fails, or not applied, and the
/// rolls left after its prerequisite's check.
fn gain_verdict(
  gain gain: spell_plan.Gain,
  subject subject: prerequisite.Subject,
  rolls rolls: List(Int),
) -> #(GainVerdict, List(Int)) {
  let effect = int.to_string(gain.effect_id.value)
  case gain {
    spell_plan.TickingGain(..) -> #(
      NotApplied(
        why: "the ticking gain of Spell4Effects " <> effect <> " is not applied",
      ),
      rolls,
    )
    spell_plan.Gain(condition:, gift:, ..) -> {
      let #(gate, rolls) =
        gates_gate(
          gates: only_on_caster_gates(condition:),
          subject:,
          rolls:,
          what: "the gain of Spell4Effects " <> effect,
          outcome: "so it is not given",
        )
      #(
        case gate {
          Starts -> Given(gain: gift_of(gift:))
          GateFails -> Withheld
          CannotTell(why:) -> NotApplied(why:)
        },
        rolls,
      )
    }
  }
}

/// What the class resource rule is asked to give for a gain's gift: the resource slot's
/// points, a class vital's points, or Focus as points (`class_resource.focus_slot`) or as a
/// share of its maximum.
pub fn gift_of(gift gift: spell_plan.Gift) -> class_resource.Gain {
  case gift {
    spell_plan.SlotPoints(slot:, points:) ->
      class_resource.Gain(slot:, amount: points)
    spell_plan.ClassVitalPoints(vital:, points:) ->
      class_resource.ClassVitalGain(vital:, amount: points)
    spell_plan.FocusPoints(points:) ->
      class_resource.Gain(slot: class_resource.focus_slot, amount: points)
    spell_plan.FocusShare(share:) -> class_resource.FocusShare(share:)
  }
}

/// Whether a go clears the caster's current cast (`cast.current_cast`): a cast with
/// a cast bar, a cast time and no parent clears whichever cast is current, unless
/// its method is Channeled, PressHold, ChanneledField, ChargeRelease or
/// Multiphase; any other cast clears it only when it is the current cast, has no
/// channel and is not PressHold, ChargeRelease or Multiphase.
pub fn clears_current(
  cast cast: State,
  live live: Live,
  cast_id cast_id: Int,
) -> Bool {
  use <- bool.guard(
    when: cast_state.is_standing(cast:, cast_id:),
    return: False,
  )
  let spell = live.spell
  let clears_whichever = case spell.method {
    spell_plan.Normal
    | spell_plan.ClientSideInteraction
    | spell_plan.RapidTap
    | spell_plan.Transactional
    | spell_plan.OtherMethod(..) ->
      spell.cast_time_ms != 0
      && live.parent == None
      && spell_plan.shows_cast_bar(
        spell:,
        pressed: live.root == spell.spell4_id,
      )
    spell_plan.Channeled
    | spell_plan.PressHold
    | spell_plan.ChanneledField
    | spell_plan.ChargeRelease
    | spell_plan.Multiphase -> False
  }
  let clears_itself = case spell.method {
    spell_plan.Normal
    | spell_plan.Channeled
    | spell_plan.ChanneledField
    | spell_plan.ClientSideInteraction
    | spell_plan.RapidTap
    | spell_plan.Transactional
    | spell_plan.OtherMethod(..) ->
      cast.current == Some(cast_id) && option.is_none(spell.channel)
    spell_plan.PressHold | spell_plan.ChargeRelease | spell_plan.Multiphase ->
      False
  }
  clears_whichever || clears_itself
}

/// The units a round Hit, in the round's order; a deflect is none of them, and neither is the
/// caster the area counted (`caster_counted`), which is no unit struck.
pub fn hit_units(struck struck: List(Struck)) -> List(Int) {
  list.filter_map(struck, fn(one) {
    case one {
      Hit(unit: HitCaster(..), ..) | Immune(unit: HitCaster(..), ..) ->
        Error(Nil)
      Hit(unit_id:, ..) | Immune(unit_id:, ..) -> Ok(unit_id)
      Deflected(..) -> Error(Nil)
    }
  })
}

/// Whether the go's area counted the caster among its units (`spell_area.counts_caster`):
/// the round holds its place (`cast_state.HitCaster`).
pub fn caster_counted(struck struck: List(Struck)) -> Bool {
  list.any(struck, fn(one) {
    case one {
      Hit(unit: HitCaster(..), ..) -> True
      Hit(..) | Immune(..) | Deflected(..) -> False
    }
  })
}

/// The round without the caster's place in it.
pub fn without_the_caster(struck struck: List(Struck)) -> List(Struck) {
  list.filter(struck, fn(one) {
    case one {
      Hit(unit: HitCaster(..), ..) -> False
      Hit(..) | Immune(..) | Deflected(..) -> True
    }
  })
}

/// The units of the go's area that a row aimed at the area reaches: the units the round hit,
/// then the caster when the area counted it. A heal row takes the caster from the strike
/// instead (`caster_took`).
fn area_units(struck struck: List(Struck), caster caster: Int) -> List(Int) {
  case caster_counted(struck:) {
    True -> list.append(hit_units(struck:), [caster])
    False -> hit_units(struck:)
  }
}

/// The units a go passes a bolt that bounces on to (`spell_plan.OnEachOtherStruck`): each
/// unit the round Hit but the go's primary target, and none when the round did not Hit the
/// primary target, since a foe that deflects the bolt, or is gone, passes it to nobody.
pub fn other_hit_units(
  struck struck: List(Struck),
  primary_target primary_target: Int,
) -> List(Int) {
  let #(primary, others) =
    list.partition(hit_units(struck:), fn(unit_id) { unit_id == primary_target })
  case primary {
    [] -> []
    [_, ..] -> others
  }
}

/// The players a round Hit, in the round's order: the units the strike answered as another
/// player (`HitOtherPlayer`), which a heal reached or a Proxy selected.
pub fn hit_players(struck struck: List(Struck)) -> List(Int) {
  list.filter_map(struck, fn(one) {
    case one {
      Hit(unit_id:, unit: HitOtherPlayer(..), ..) -> Ok(unit_id)
      _ -> Error(Nil)
    }
  })
}

/// Whether the round holds the caster as a candidate the strike let the heal row `effect_id`
/// through for: the row's caster gates and the caster's own target gate passed at the strike,
/// so the go checks neither again (`heal_told`).
pub fn caster_took(
  struck struck: List(Struck),
  effect_id effect_id: Spell4EffectsId,
) -> Bool {
  list.any(struck, fn(one) {
    case one {
      Hit(unit: HitCaster(heals:), ..) -> list.contains(heals, effect_id)
      Hit(..) | Immune(..) | Deflected(..) -> False
    }
  })
}
