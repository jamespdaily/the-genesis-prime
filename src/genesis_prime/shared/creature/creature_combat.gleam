//// What a creature brings to a fight, worked out when the content loads
//// (genesis_prime/shared/creature/spawn) from its tables: whom it fights on sight, its attack and
//// specials, its interrupt armor and its defence. The creature's life and fight rules
//// (genesis_prime/unit/creature/creature_life, creature_fight) read these types.

import genesis_prime/data/table/id.{type Spell4Id}
import genesis_prime/shared/combat/area.{type Anchor, type Inside, type Row}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit.{type Defence, type Offence}
import genesis_prime/shared/creature/field_unit.{type FieldUnit}
import genesis_prime/shared/quest/prerequisite.{type Prerequisite}
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/telegraph_entries.{type Draw}
import gleam/dict.{type Dict}
import gleam/float
import gleam/list
import gleam/option.{type Option}
import gleam/set.{type Set}

/// Whether a creature may be attacked by a player of each faction, from its
/// faction's level toward that player faction: Hostile or Neutral, 7 or less
/// (`0x1403ad540`), worked out when the content loads.
pub type Attackable {
  Attackable(exile: Bool, dominion: Bool)
}

/// Whether a creature fights a player of each faction that comes near it: its
/// faction's level toward that player faction is Hostile, 0 to 2
/// (FactionDispositionFromLevel, `world_data.creature_disposition`), worked out when
/// the content loads beside `Attackable`. A Neutral creature fights only a player
/// that strikes it, unless a Soldier event brings it as an attacker: then it goes for the
/// event's participants, and this stays the faction's.
pub type Hostile {
  Hostile(exile: Bool, dominion: Bool)
}

/// A creature's own attack, worked out when the content loads
/// (genesis_prime/shared/creature/spawn) from its kind's spell
/// (genesis_prime/shared/creature/creature_kind): the Spell4 it casts; the offence each
/// cast strikes with, whose blow is the damage effect its difficulty chooses by the
/// effect's caster prerequisite (`0x14049eeb0`: 184741 for difficulty 6 or less,
/// 184777 for 7 or more), valued by the creature formula (`0x140565600`, GameFormula
/// 712), with its critical hit chance, severity and strikethrough from its
/// properties; the speed it runs at, in units a second
/// (Creature2DisplayInfo.runLand times property 100, `0x1405b45e0`); and its reach,
/// centre to centre: the spell's `targetMaxRange` plus its hit radius (a server
/// choice, checked live); and how the spell is cast (`cast`). A creature whose `run_speed`
/// is 0 never moves.
pub type Attack {
  Attack(
    spell4_id: Spell4Id,
    offence: Offence,
    run_speed: Float,
    reach: Float,
    /// Whether the target's hit radius is added to `reach`, as the client ranges a cast on a
    /// unit from edge to edge (`0x1403b2240`: the distance less both radii is held to
    /// `targetMaxRange`). It is set for a charge on its target whose spell has a
    /// `targetMaxRange`; a charge with none takes the area row's `maxRange` as `reach`, a
    /// server choice the client's check does not cover, and an instant attack's reach is a
    /// server choice too.
    adds_target_radius: Bool,
    cast: Cast,
    /// The crowd-control states that refuse the attack's cast: the ccStateMask of the
    /// Spell4CCConditions row the attack spell's caster column names, 0 for no row; bit n
    /// is the state n (`CheckSpellCCConditions`, `0x1403b2c40`).
    caster_cc_mask: Int,
    /// The crowd-control states that stop the creature's run, as a mask: the states whose
    /// CCStates flags hold the value 2, the states under which the client drops a unit's
    /// own movement (genesis_prime/shared/spell/crowd_control `stopping_mask`).
    run_stopped_by: Int,
    /// Whether the client draws a cast bar for the cast.
    cast_bar: Bool,
    /// The Spell4s a player may not be under to be struck (`Spell4.prerequisiteIdAoeTarget`),
    /// none for a cast that leaves no one out.
    leaves_out: List(Spell4Id),
    /// How long a player a go of the cast selects stays under its spell, in milliseconds (its
    /// Fluff row's duration), 0 for none.
    holds_ms: Int,
    /// The ids of the spell's rows aimed at the area (`spell_plan.area_effects`).
    area_effects: Set(Int),
    /// The gates of the attack's damage rows that the struck player checks as the strike lands
    /// (`creature_attack.movement_gates`), by the row's Spell4Effects id: none for an attack no
    /// movement avoids.
    gates: Dict(Int, Prerequisite),
  )
}

/// How a creature's attack spell is cast: by the spell's `castTime` for an auto-attack, and
/// as a charge whatever the time for a special.
pub type Cast {
  /// An auto-attack with a cast time of 0: it strikes its target at once.
  Instant
  /// An auto-attack with a cast time of 0 that strikes at once every fighter inside its drawn
  /// cone, along the facing toward its target.
  InCone(area: Row, inside: Inside)
  /// A special, or an auto-attack with a cast time above 0: a charge, which strikes each
  /// fighter inside the area of each of its strike gos (`Go.strike`). `area` is the row that chooses the fighters, `inside` the union
  /// of the cast's shapes the reach is read from, and `anchor` where the area is centred
  /// (genesis_prime/shared/spell/spell_area `area_of_spell`); a spell with a cast time and no area it
  /// can read fails the load. `draws` are the spell's telegraph rows the client makes, from
  /// which the cast's 0x7ff names the positions the picture is drawn at
  /// (genesis_prime/shared/spell/telegraph_entries). `aims_at_target` is the spell's
  /// `Spell4.propertyFlags` bit 0x2: a creature that cannot move keeps turning its aim
  /// toward its 0x908 target through a cast of such a spell, and holds the aim it had at
  /// the cast's start through any other (`0x14046cdc0.turret_cast_aim`). `gos` is the
  /// cast's timeline (`Go`): never empty, each `at_ms` above the one before; a go strikes
  /// when damage rows name it, they apply to the creature's difficulty and a hit row is drawn
  /// then (a spell with no hit row strikes at every go it names, inside its area row).
  /// `hold_ms` is how long the creature then stands still before it attacks again:
  /// the summed `delay_ms + duration_ms` of the NpcExecutionDelay rows (Spell4Effects type
  /// 35) whose phase flags name the cast's last go, 0 for none; the load refuses a delay row
  /// that names another go. The hold counts from the cast's close, after the last go and
  /// every round of its strikes. An attack that is not a special has one go, at `cast_ms`,
  /// that strikes, and no hold. A special's `cast_ms` is its spell's castTime, which may be 0,
  /// and its `gos` are its plan's whatever that time is; the first go may be at 0.
  Charged(
    cast_ms: Int,
    area: Row,
    inside: Inside,
    anchor: Anchor,
    draws: List(Draw),
    aims_at_target: Bool,
    gos: List(Go),
    hold_ms: Int,
    /// The field the cast leaves (`Field`), none for any other charge.
    field: Option(Field),
  )
  /// A special with no area row whose rows aim at the cast's own target (`targetFlags` 2) and
  /// whose targeting kind is 1: each strike go strikes the cast's target alone, when it is in
  /// reach (the spell's `targetMaxRange` and the target's radius). `gos` and `hold_ms` are
  /// those of `Charged`, and a go's `GoStrike.inside` is `InsideRow` and not read. A marked
  /// guess: the client's tables give no rule for a spell with no area row, and this project
  /// reads targetFlags 2 with kind 1 as "the cast's own target".
  TargetAlone(cast_ms: Int, gos: List(Go), hold_ms: Int)
}

/// A field a creature leaves on the ground (a ChanneledField, castMethod 3): a cast it
/// makes beside its other casts, which holds it for the cast time alone and whose gos are the
/// field's pulses. `finish_after_ms` is when the cast ends, counted from its start, when
/// that is after the last pulse (`spell_plan.finish_after_ms`); none ends it with the last go.
/// `unit` is the unit it is cast on at its spot (genesis_prime/shared/creature/field_unit),
/// none for a field whose Spell4Base names no creature, which is cast on its target.
pub type Field {
  Field(finish_after_ms: Option(Int), unit: Option(FieldUnit))
}

/// The gos of a cast: none for a cast with no timeline (`Instant`, `InCone`).
pub fn gos_of(cast cast: Cast) -> List(Go) {
  case cast {
    Charged(gos:, ..) | TargetAlone(gos:, ..) -> gos
    Instant | InCone(..) -> []
  }
}

/// The attack with each child its gos start, and each child of those, replaced by what
/// `change` makes of it.
pub fn map_children(
  attack attack: Attack,
  change change: fn(Attack) -> Attack,
) -> Attack {
  let gos = fn(gos) {
    list.map(gos, fn(go: Go) {
      Go(
        ..go,
        starts: list.map(go.starts, fn(child) {
          Child(..child, attack: map_children(change(child.attack), change:))
        }),
      )
    })
  }
  case attack.cast {
    Charged(..) as cast ->
      Attack(..attack, cast: Charged(..cast, gos: gos(cast.gos)))
    TargetAlone(..) as cast ->
      Attack(..attack, cast: TargetAlone(..cast, gos: gos(cast.gos)))
    Instant | InCone(..) -> attack
  }
}

/// One go of a cast (0x7f4), by the Spell4's phases (genesis_prime/shared/spell/spell_plan
/// `go_times_ms`): when it goes, counted from the cast's start, and what it strikes. Its 0x7f4
/// carries `phase`: a go made of an earlier go's delayed states has that go's phase, so the
/// phase is not always the go's index in `gos`. `move` is the forced move of the go on the
/// creature itself: a type 3 row of the spell aimed at the caster alone (targetFlags 1) that
/// names the go. A go with no `strike`, `move`, `turn` or child is a go of the cast bar only.
pub type Go {
  Go(
    at_ms: Int,
    /// The phase the go's 0x7f4 carries.
    phase: Int,
    strike: Option(GoStrike),
    move: Option(forced_move.Move),
    /// The turn the creature makes on itself from this go.
    turn: Option(Turn),
    /// The child casts the go starts.
    starts: List(Child),
  )
}

/// A turn of the creature on itself: how many times round, and over how long.
pub type Turn {
  Turn(turns: Float, duration_ms: Int)
}

/// A cast a go of another cast starts, of the same creature: how long after the go, on whom,
/// and the cast.
pub type Child {
  Child(after_ms: Int, on: ChildOn, attack: Attack)
}

/// On whom a child is cast.
pub type ChildOn {
  /// One cast, on the creature.
  OnBoss
  /// One cast for each unit the go selects that passes `faced`.
  OnEachStruck(faced: Option(Prerequisite))
  /// One cast at the parent's target, whoever was struck: where the parent's picture lies
  /// when its area is fixed at its target, else on the target wherever it is by then.
  OnTarget
}

/// What a go strikes: the Spell4Effects ids of the damage rows that name the go, whose
/// blows of the attack's offence it strikes with (`offence_of_go`), the crowd-control state
/// rows that name the go (`states`), and the shapes the fighters must stand inside at the go.
/// A go whose only rows are state rows has a strike with no damage ids.
pub type GoStrike {
  GoStrike(
    spell4_effects_ids: List(Int),
    states: List(GoState),
    inside: Inside,
    /// The prerequisite a struck unit must pass, judged for each at the go: a facing gate.
    faced: Option(Prerequisite),
  )
}

/// One state row a go puts on each unit it strikes: the row's Spell4Effects id and the row as
/// the load read it (genesis_prime/shared/spell/crowd_control `Row`). The creature makes a
/// `ControlTell` of it for each struck unit, with an instance id of its own
/// (genesis_prime/unit/creature/creature_fight `controls_of`). `keeps_full_length` is the
/// row's dataBits02 flag 2, which `ControlTell` carries to the struck player.
pub type GoState {
  GoState(effect_id: Int, row: crowd_control.Row, keeps_full_length: Bool)
}

/// A spell a creature casts besides its attack, chosen by its kind's list
/// (genesis_prime/shared/creature/creature_kind `specials`): the spell as an `Attack` (always
/// `Charged`), and the time from the cast's start until it may be cast again, a server
/// choice.
pub type Special {
  Special(
    attack: Attack,
    cooldown_ms: Int,
    first_ms: Int,
    health_above: Int,
    health_at_most: Int,
  )
}

/// A creature's Interrupt Armor maximum, unit property 44
/// (`UnitProperty2.InterruptArmor_Threshold`): its Creature2OverrideProperties value
/// when one is listed (-1 is infinite), else its level's value times its archetype's,
/// difficulty's and tier's multipliers, 0 for most ordinary difficulties. The client
/// decides nothing with it; the server's rule for a state landing on armor is
/// genesis_prime/unit/creature/creature_control's.
pub type InterruptArmor {
  /// A maximum of 0: the creature takes every crowd-control state.
  NoArmor
  /// A maximum above 0, in points.
  Armor(points: Int)
  /// A maximum of -1: no state wears it down.
  InfiniteArmor
}

/// What a creature brings to a fight, worked out when the content loads
/// (genesis_prime/shared/creature/spawn): the hit radius of its display
/// (Creature2DisplayInfo.hitRadius), whom it may be attacked by, whom it fights on
/// sight, its defence, its own attack, the auto-attacks it strikes with after it in turn,
/// its specials and its Interrupt Armor. `fights` is False for a creature that takes no part in
/// combat (genesis_prime/data/world/combatant): a creature the client refuses as a target
/// (`Creature2.uiFlags` 0x4000), a lying body (`Creature2.uiFlags.bit8`), or one a
/// player cannot target (`Creature2.flags.bit0`) or that gives or receives a quest, with no
/// attack row of its own, that no kill objective counts, or a prop, Jabbit or Splorg no retail
/// page gives an attack (the kill-named ones too). It aggroes no one, and no approach or strike
/// starts a fight with it; a player may still attack and kill it. An attacker that a Soldier
/// event brings fights in spite of uiFlags 0x4000 (`combatant.attacker_fights`).
/// `area_pickable` is False for a lying body no kill objective counts: no player's area picks
/// it. `attackable` and `hostile_to` stay the faction's, which a click and a quest offer read.
pub type Combat {
  Combat(
    hit_radius: Float,
    attackable: Attackable,
    hostile_to: Hostile,
    fights: Bool,
    area_pickable: Bool,
    defence: Defence,
    attack: Attack,
    alternates: List(Attack),
    specials: List(Special),
    interrupt_armor: InterruptArmor,
  )
}

/// The combat of a creature that is struck and never fights back: `fights` is False and it
/// holds no auto-attack after its own and no special. A destructible and a harvest node
/// start from it.
pub fn without_fight(combat combat: Combat) -> Combat {
  Combat(..combat, fights: False, alternates: [], specials: [])
}

/// The property-44 value an armor stands for: -1 is infinite, 0 none, else its points.
pub fn interrupt_armor_points(armor armor: InterruptArmor) -> Int {
  case armor {
    Armor(points:) -> points
    InfiniteArmor -> -1
    NoArmor -> 0
  }
}

/// The armor a property-44 value of a creature means: below 0 is infinite, 0 none,
/// else its points rounded.
pub fn interrupt_armor_of(maximum maximum: Float) -> InterruptArmor {
  case maximum <. 0.0, float.round(maximum) {
    True, _ -> InfiniteArmor
    False, 0 -> NoArmor
    False, points -> Armor(points:)
  }
}
