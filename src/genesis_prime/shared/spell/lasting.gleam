//// A cast's lasting effects: what a Fluff (17) effect leaves on a unit, how long
//// it stays, and what a SpellForceRemove (80) effect takes off. The cast rule
//// (genesis_prime/unit/cast/cast) keeps each cast's nodes and sends the messages;
//// this module holds the rules that stand alone: a node's life and what a
//// removal takes off. The rules are pure.
////
//// ```
//// caster's connection               viewer's connection     clients
////  go (round closed)
////    0x7f4 lists 17/80/damage  ──▶ CastWent ─────────────▶ 0x7f4
////    last go, node with life:
////      lingering, timer at end
////  ... timer NodesEnd fires
////    some nodes left           ──▶ CastTargetsRemoved ───▶ 0x811
////    none left                 ──▶ CastFinished ─────────▶ 0x7fe
////  type 80 go on the caster
////    whole count               ──▶ CastTargetsRemoved ───▶ 0x811
////    part                      ──▶ CastStackRemoved ─────▶ 0x813
//// ```
////
//// - **A buff belongs to a cast**, as a target node of the cast on a unit: one
////   buff for each spell and caster, its stacks the sum of the instance counts of
////   its casts on the unit (`Unit.GetBuffs`, `Spell4Effects.effectType.17`,
////   `opcode.0x7f4.instance_count`).
//// - **A node's life** is its longest effect's: delay plus durationTime, the
////   larger of the two for the spells whose record flag 0x10000000 is set, never
////   ending for Spell4Effects flags bit 2 (`opcode.0x7f4.effect_time`).
//// - **A later go of the same cast on a unit** keeps the node's effects, arms each again
////   for its first lifetime from that go, adds the go's effects and sets the count
////   outright: the node's life is the longest of them, so an earlier effect that lasts
////   until removed keeps the node and a go whose effects have no life never drops or
////   shortens it (`given`, `opcode.0x7f4.instance_count`).
//// - **The client ends no buff on time**: only 0x7fe, 0x811 and 0x813 end one, so
////   the server holds a cast's 0x7fe while a node has life left and sends the end
////   itself (`cast.target_node_end`).
//// - **A cast that lingers** holds its nodes after its last go and ends them when
////   their time runs out: 0x811 for the units whose node ends, or the finish 0x7fe
////   when no node is left. A node of flags bit 2 never ends by time. Every other
////   step of the finish runs when the cast starts to linger (the current cast
////   cleared, a Channeled or Multiphase cooldown started, a stage's threshold
////   closed, a held repeat ended); only the 0x7fe waits.
//// - **A removal** takes the first `count` stacks of the matching casts on the
////   unit, oldest cast first: a cast that loses its whole count is 0x811 for the
////   unit, one that keeps some is one 0x813 for each stack lost (`opcode.0x811`,
////   `opcode.0x813`, `Spell4Effects.effectType.80`). The oldest first and the
////   choice of 0x813 for a stack are the server's: no client code reads a type 80
////   row.
//// - **Stacking is the server's rule** (a server choice, `Spell4StackGroup.server_rule`): a
////   stack group holds at most its cap of instances on a unit. A type 0 group holds one set
////   for all casters, a type 1 group one set for each caster; a new cast at the cap takes
////   the oldest off the unit with 0x811, as a removal does, and a cast of lower
////   `Spell4.stackPriority` than a cast of its group on the unit is refused with the cast
////   result 148 or 149. A cap of 0 keeps one cast per spell and caster, a guess (the fact says
////   a cap of 0 sets no limit): so group 2124, of type 0 with cap 0, counts for each caster.
////   A creature's ledger applies it to a creature's casts (`genesis_prime/shared/unit/stack_ledger`);
////   a player target, and the unit an activate cast uses, are served by `own_pushed_off`, which
////   counts only the caster's own casts for every type and takes a refusal as a landing. The client reads the
////   group only at load and in tooltips, and the rows give the cap but no rule for a cast at
////   it (`Spell4.spell4StackGroupId`, `Spell4StackGroup.stackCap`, `.stackTypeEnum`).
////   Guesses: a cast of equal priority replaces; a tie between the caster's own and another
////   caster's strongest cast names the caster's own. Gaps: the types 2 to 6 count for
////   each caster like type 1, their meaning being open, and the cast result 147 of a
////   replaced cast is not sent to the player.
//// - **A cast left with no node** gets the finish 0x7fe after its 0x811 when its
////   cast method is 1, 3, 8 or 10, since the client keeps such a cast
////   (`opcode.0x811`).
//// - **A prerequisite reads the nodes** a cast holds on the unit as `Held`: type
////   15 any held of the spell, type 50 a held of the spell by the second unit, type
////   59 the sum of the counts (`Prerequisite.prerequisiteTypeId.50`, `.59`).
////
//// What happens at each failure point of a lasting effect:
////
//// | Step | Killed there | Twice at once | Late |
//// |---|---|---|---|
//// | A go lists a lasting effect | the connection restarts from storage and the socket closes, so the client drops every cast | two casts of one spell: two nodes, the stacks add | n/a |
//// | The last go, the cast lingers | as above | a new press of the same spell starts a new cast id; the lingering one stays | n/a |
//// | The `NodesEnd` timer fires | as above | two nodes ending at the same millisecond: one 0x811 naming both | fires after a type 80 took the cast off: no cast, no frame |
//// | A type 80 removes a cast | as above | a removal and the timer in one step: the removal first, the timer finds nothing | n/a |
//// | The caster dies | its live and lingering casts finish with a 0x7fe each (the server's choice: the client has no death path, `cast.target_node_end`) | | |
//// | The caster leaves | nothing is written: the viewers' 0x355 of the caster finishes its casts on their clients (`0x1404550d0`) | | |
//// | A viewer leaves sight | the 0x7fe of each cast it wrote comes before the 0x355 | | |

import genesis_prime/data/message/cast_result.{type CastResult}
import genesis_prime/data/table/id.{
  type Spell4BaseId, type Spell4EffectsId, type Spell4Id,
}
import genesis_prime/shared/spell/lasts.{type Lasts}
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
import gleam/result

/// How long a node stays on its unit.
pub type Life {
  /// No effect of the node has a lifetime: the spell is no buff there.
  NoLife
  /// The node ends at this monotonic time in milliseconds.
  EndsAt(ms: Int)
  /// The node ends only when the server takes it off (flags bit 2).
  UntilRemoved
}

/// A cast's hold on one unit: the node the client keeps for it, with the stacks
/// the cast gave there, the life of its effects, the effects it holds and the time
/// they were last armed from (the cast's latest go on the unit), and the latest time
/// a crowd-control state of the cast lasts to there. A state's end is the creature's
/// own time, so it is kept apart from the effects a later go arms again. `struck` is
/// the life of the creature that the last round struck the unit as, which the creature is
/// told the node for; a node on the caster or on a unit no round hit as a creature holds `None`.
pub type Node {
  Node(
    unit_id: Int,
    count: Int,
    life: Life,
    effects: List(NodeEffect),
    armed_ms: Int,
    held_until_ms: Option(lasts.Ends),
    struck: Option(StruckCreature),
  )
}

/// The life of a creature a go struck: the life `creature_view` tells its view to.
pub type StruckCreature {
  StruckCreature(life: Int)
}

/// One effect a node holds. A `Listed` effect is one a unit create tells a viewer that
/// comes into sight; a `LifeOnly` effect gives the node its life and is told no
/// one (an ability restriction, whose state is the 0x87f's, and a heal applied at once,
/// whose value is the go's: `opcode.0x262.casts`).
pub type NodeEffect {
  /// A Spell4Effects row the entry lists, with its id.
  Listed(effect_id: Spell4EffectsId, row: LastingRow)
  /// A row that only gives the node its life.
  LifeOnly(row: LastingRow)
}

/// The columns of a node effect that give a node its life.
fn row_of(effect effect: NodeEffect) -> LastingRow {
  case effect {
    Listed(row:, ..) | LifeOnly(row:) -> row
  }
}

/// The columns of one Fluff row that give a node its life: the effect's delay in
/// milliseconds, and how long it lasts: until removed when its flags have bit 2, else its
/// durationTime (`Spell4Effects.effectType.17`).
pub type LastingRow {
  LastingRow(delay_ms: Int, lasts: Lasts)
}

/// Whether the row has a life: a durationTime, or flags bit 2 (until removed). A
/// property modifier or disguise with none is no time to be changed for, and no go
/// applies it.
pub fn has_life(row row: LastingRow) -> Bool {
  case row.lasts {
    lasts.UntilRemoved -> True
    lasts.For(duration_ms:) -> duration_ms > 0
  }
}

/// The life of a node from the effects a go lists for its unit: each effect's
/// delay plus durationTime, counted from `go_ms`, the larger of the two instead of
/// their sum when `longer_of_delay_and_duration` (a spell whose propertyFlags have
/// bit 0x2000, the spell record's flag 0x10000000, `0x140568540`);
/// `UntilRemoved` when any effect has flags bit 2; the longest effect decides;
/// `NoLife` when none has a lifetime (`opcode.0x7f4.effect_time`).
pub fn life_of(
  effects effects: List(LastingRow),
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
  go_ms go_ms: Int,
) -> Life {
  use <- bool.guard(
    when: list.any(effects, fn(row) { lasts.is_until_removed(row.lasts) }),
    return: UntilRemoved,
  )
  let longest =
    list.fold(effects, 0, fn(longest, row) {
      case lifetime_of(row:, longer_of_delay_and_duration:) {
        Some(lifetime_ms) -> int.max(longest, lifetime_ms)
        None -> longest
      }
    })
  use <- bool.guard(when: longest <= 0, return: NoLife)
  EndsAt(ms: go_ms + longest)
}

/// The time left of an effect that ends at `end_ms`, as an effect info tells it: a unit
/// create counts it from `now_ms` on the monotonic clock, and a creature's guard counts a
/// relative lifetime from the time elapsed since its go. Never less than 1, since a
/// lifetime of 0 in an effect info plays the row's own time again
/// (`opcode.0x7f4.effect_time`), and an effect that a node outlives (an open tick round
/// holds it) is still listed.
pub fn time_left_ms(end_ms end_ms: Int, now_ms now_ms: Int) -> Int {
  int.max(1, end_ms - now_ms)
}

/// One effect's lifetime from the go: its delay plus durationTime, or the larger of
/// the two (`opcode.0x7f4.effect_time`); `None` for a row that lasts until removed.
pub fn lifetime_of(
  row row: LastingRow,
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
) -> Option(Int) {
  case row.lasts, longer_of_delay_and_duration {
    lasts.UntilRemoved, _ -> None
    lasts.For(duration_ms:), True -> Some(int.max(row.delay_ms, duration_ms))
    lasts.For(duration_ms:), False -> Some(row.delay_ms + duration_ms)
  }
}

/// The node a go gives a unit, from the node the cast already holds there (`held`) and
/// the effects the go lists for the unit. A later go of the same cast keeps the node's
/// effects, re-arms each for its first lifetime from this go, adds the go's effects and
/// sets the count outright; the node's life is the longest of them, so an earlier
/// effect that lasts until removed keeps the node and a go whose effects have no life
/// never drops or shortens it. An effect whose lifetime ended before this go has left
/// the node and is not re-armed. A unit that is left with no effect that has a life
/// holds no node (`opcode.0x7f4.instance_count`, `Spell4Effects.effectType.17`). The
/// crowd-control states the go landed (`held_until_ms`, absolute times) are not armed
/// again by a later go: the node lasts at least until the latest of them that is still
/// to come, and at least as long as the effects do. The node keeps the creature life the
/// unit was struck as before (`struck`); the caller sets the go's own. An aura cast's node that
/// holds an effect until removed ends at `aura_ends_ms` (`life_under_aura`).
pub fn given(
  held held: Option(Node),
  unit_id unit_id: Int,
  count count: Int,
  effects effects: List(NodeEffect),
  held_until_ms held_until_ms: List(lasts.Ends),
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> Result(Node, Nil) {
  let earlier = case held {
    Some(node) ->
      list.filter(node.effects, fn(effect) {
        let row = row_of(effect:)
        case lifetime_of(row:, longer_of_delay_and_duration:) {
          None -> True
          Some(lifetime_ms) -> node.armed_ms + lifetime_ms > go_ms
        }
      })
    None -> []
  }
  let all = list.append(earlier, effects)
  let held_ends =
    list.append(
      case held {
        Some(Node(held_until_ms: Some(ends), ..)) -> [ends]
        Some(Node(held_until_ms: None, ..)) | None -> []
      },
      held_until_ms,
    )
    |> list.filter(fn(ends) {
      case ends {
        lasts.EndsAtMs(ms:) -> ms > go_ms
        lasts.EndsUntilRemoved -> True
      }
    })
  // A state with no timer is held until its node ends, like an effect row with flags bit 2.
  let held_until_removed = list.contains(held_ends, lasts.EndsUntilRemoved)
  let held_until =
    list.filter_map(held_ends, fn(ends) {
      case ends {
        lasts.EndsAtMs(ms:) -> Ok(ms)
        lasts.EndsUntilRemoved -> Error(Nil)
      }
    })
    |> list.reduce(int.max)
    |> option.from_result
  let held_ends = case held_until_removed, held_until {
    True, _ -> Some(lasts.EndsUntilRemoved)
    False, Some(ms) -> Some(lasts.EndsAtMs(ms:))
    False, None -> None
  }
  let rows = list.map(all, fn(effect) { row_of(effect:) })
  let life = case
    life_under_aura(
      life: case held_until_removed {
        True -> UntilRemoved
        False -> life_of(effects: rows, longer_of_delay_and_duration:, go_ms:)
      },
      aura_ends_ms:,
      go_ms:,
    ),
    held_until
  {
    UntilRemoved, _ -> Ok(UntilRemoved)
    EndsAt(ms:), Some(until) -> Ok(EndsAt(ms: int.max(ms, until)))
    EndsAt(..) as life, None -> Ok(life)
    NoLife, Some(until) -> Ok(EndsAt(ms: until))
    NoLife, None -> Error(Nil)
  }
  case life {
    Ok(life) ->
      Ok(
        Node(
          unit_id:,
          count:,
          life:,
          effects: all,
          armed_ms: go_ms,
          held_until_ms: held_ends,
          struck: case held {
            Some(Node(struck:, ..)) -> struck
            None -> None
          },
        ),
      )
    Error(Nil) -> Error(Nil)
  }
}

/// The life of one row's effect on a unit: its own life (`life_of`), or the aura's end when
/// it lasts until removed under an aura that ends after the go (`life_under_aura`). A row
/// given to another player's change takes its end from this one function, as the cast's node
/// does.
pub fn row_life(
  row row: LastingRow,
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> Life {
  life_under_aura(
    life: life_of(effects: [row], longer_of_delay_and_duration:, go_ms:),
    aura_ends_ms:,
    go_ms:,
  )
}

/// The life of a node whose cast is an aura: a node that holds an effect until removed
/// ends at the aura's end, whatever its timed effects, as the client's buff runs out at
/// the cast's start plus spellDuration: its timer branch (the node's longest timer when
/// larger) never applies to a node holding an effect with flags bit 2, whose timer is all
/// bits (`0x1407180c0`, `0x140718120`). An aura that ends at or before the go gives no
/// end, since the client reads a sum that is not later than now as none. Any other node
/// keeps its `life`.
fn life_under_aura(
  life life: Life,
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> Life {
  case life, aura_ends_ms {
    UntilRemoved, Some(aura_end_ms) if aura_end_ms > go_ms ->
      EndsAt(ms: aura_end_ms)
    UntilRemoved, _ | NoLife, _ | EndsAt(..), _ -> life
  }
}

/// The node with the rows `effect_ids` taken out: it lives as long as what is left of it, from
/// the go that armed it, and has no life when nothing left has one.
pub fn without(
  node node: Node,
  effect_ids effect_ids: List(Spell4EffectsId),
  longer_of_delay_and_duration longer_of_delay_and_duration: Bool,
  aura_ends_ms aura_ends_ms: Option(Int),
) -> Node {
  let effects =
    list.filter(node.effects, fn(effect) {
      case effect {
        Listed(effect_id:, ..) -> !list.contains(effect_ids, effect_id)
        LifeOnly(..) -> True
      }
    })
  given(
    held: Some(Node(..node, effects:)),
    unit_id: node.unit_id,
    count: node.count,
    effects: [],
    held_until_ms: [],
    longer_of_delay_and_duration:,
    aura_ends_ms:,
    go_ms: node.armed_ms,
  )
  |> result.unwrap(Node(..node, effects:, life: NoLife))
}

/// What a cast holds on a unit as a prerequisite reads it: the Spell4 it casts,
/// its caster's unit id, the spell groups of the spell (a type 129 prerequisite
/// tests them) and the stacks the cast gave there. A live cast whose primary target
/// is the unit holds a node with count 0 (the same test type 15 has always made).
pub type Held {
  Held(spell4_id: Spell4Id, caster: Int, count: Int, groups: List(Int))
}

/// Which casts a type 80 row takes off (`Spell4Effects.effectType.80`, dataBits00
/// 1, 2 or 3 with dataBits01).
pub type Selector {
  /// The spells of a spell group: Spell4GroupList's spellGroupId values.
  Group(spell_group_id: Int)
  /// The Spell4 itself.
  Spell(spell4_id: Spell4Id)
  /// Every Spell4 of the Spell4Base.
  Base(spell4_base_id: Spell4BaseId)
}

/// Whose casts a stack group counts together on a unit (`Spell4StackGroup.stackTypeEnum`).
/// The client names no type and reads none: the meaning is the server's rule
/// (`Spell4StackGroup.server_rule`).
pub type StackType {
  /// Type 0: the group holds one set of instances on a unit, whoever cast them.
  SharedByCasters
  /// Type 1: the group holds one set of instances for each caster.
  PerCaster
  /// Types 2 to 6: counted for each caster like type 1; what they mean is open, a gap the
  /// coverage measure lists.
  OtherStackType(type_enum: Int)
}

/// A spell's stack group on a unit: the group, the most instances it holds (a set of them,
/// by its type), whose casts it counts together and the spell's rank in it
/// (`Spell4.spell4StackGroupId`, `Spell4StackGroup.stackCap`, `.stackTypeEnum`,
/// `Spell4.stackPriority`). A spell with no group has group 0, cap 0 and `PerCaster`. A cap of 0
/// keeps one cast per spell and caster, a guess (the fact says a cap of 0 sets no limit),
/// whatever the type: group 2124, of type 0 with cap 0, counts for each caster.
pub type Stack {
  Stack(group_id: Int, cap: Int, kind: StackType, priority: Int)
}

/// The stack of a spell from its group's row: the group's number, cap and type and the
/// spell's `stackPriority`.
pub fn stack_of_group(
  group_id group_id: Int,
  cap cap: Int,
  type_enum type_enum: Int,
  priority priority: Int,
) -> Stack {
  let kind = case type_enum {
    0 -> SharedByCasters
    1 -> PerCaster
    other -> OtherStackType(type_enum: other)
  }
  Stack(group_id:, cap:, kind:, priority:)
}

/// A cast's node on one unit as removals and stacking read it: the cast, the spell
/// it casts with the Spell4Base, spell groups and stack the rules test, when it
/// started (its age: cast ids wrap, so they do not give it), and the node.
pub type Hold {
  Hold(
    cast_id: Int,
    spell4_id: Spell4Id,
    base: Spell4BaseId,
    groups: List(Int),
    stack: Stack,
    started_ms: Int,
    node: Node,
  )
}

/// What a removal does on one unit.
pub type Removal {
  /// The cast loses its whole node: 0x811.
  NodeOff(cast_id: Int, unit_id: Int)
  /// The cast loses one stack: 0x813.
  StackOff(cast_id: Int, unit_id: Int)
}

/// What a type 80 row with `selector` and `count` takes off the unit `unit_id`,
/// from `holds`, oldest `started_ms` first: each matching hold on the unit loses its
/// whole count while `count` stacks remain to take (`NodeOff`), and the cast that
/// `count` ends inside loses one `StackOff` for each stack left to take. Oldest
/// first is the server's choice.
pub fn removals(
  holds holds: List(Hold),
  selector selector: Selector,
  count count: Int,
  unit_id unit_id: Int,
) -> List(Removal) {
  oldest_first(holds:, unit_id:, matching: fn(hold) {
    case selector {
      Group(spell_group_id:) -> list.contains(hold.groups, spell_group_id)
      Spell(spell4_id:) -> hold.spell4_id == spell4_id
      Base(spell4_base_id:) -> hold.base == spell4_base_id
    }
  })
  |> list.fold(#([], count), fn(so_far, hold) {
    let #(removals, remaining) = so_far
    case remaining <= 0 {
      True -> so_far
      False ->
        case hold.node.count <= remaining {
          True -> #(
            [NodeOff(cast_id: hold.cast_id, unit_id:), ..removals],
            remaining - hold.node.count,
          )
          False -> #(
            list.append(
              list.repeat(StackOff(cast_id: hold.cast_id, unit_id:), remaining),
              removals,
            ),
            0,
          )
        }
    }
  })
  |> pair.first
  |> list.reverse
}

/// The holds on the unit that `matching` accepts, oldest first (the start, then the
/// cast id).
fn oldest_first(
  holds holds: List(Hold),
  unit_id unit_id: Int,
  matching matching: fn(Hold) -> Bool,
) -> List(Hold) {
  list.filter(holds, fn(hold) { hold.node.unit_id == unit_id && matching(hold) })
  |> list.sort(fn(first, second) {
    older(first: #(first.started_ms, first.cast_id), second: #(
      second.started_ms,
      second.cast_id,
    ))
  })
}

/// The order of two casts by age: the start, then the cast id. Cast ids wrap, so the start
/// comes first.
fn older(first first: #(Int, Int), second second: #(Int, Int)) -> order.Order {
  int.compare(first.0, second.0)
  |> order.break_tie(int.compare(first.1, second.1))
}

/// A cast of one caster on one unit as the stack rule reads it: the cast, its spell, its
/// stack and when it started (its age: cast ids wrap, so they do not give it).
pub type StackedCast {
  StackedCast(cast_id: Int, spell4_id: Spell4Id, stack: Stack, started_ms: Int)
}

/// The hold as the stack rule counts it.
pub fn stacked(hold hold: Hold) -> StackedCast {
  StackedCast(
    cast_id: hold.cast_id,
    spell4_id: hold.spell4_id,
    stack: hold.stack,
    started_ms: hold.started_ms,
  )
}

/// What a new cast of `spell4_id` with `stack` pushes off the unit `unit_id` from the caster's
/// own casts there, the rule of a player target and of the unit an activate cast uses: the node of each cast of `holds` (the caster's
/// live and lingering holds on that unit) it names is taken off (`NodeOff`), and each cast of
/// `kept` (casts that hold a change on the unit and no node there) it names is listed apart, since
/// the change it holds ends it (`cast_control`), not a node. Both sets count against the cap
/// together, and each cast the rule names is in one list, never both. The rule is `stack_verdict`
/// over those casts as one caster's; a `Refused` verdict is taken as `Lands` here (a guess of this
/// server: the refusal is shown only for a creature's ledger, until the player step), so a cast of
/// lower `stackPriority` is not refused and pushes nothing off.
pub fn own_pushed_off(
  holds holds: List(Hold),
  kept kept: List(StackedCast),
  spell4_id spell4_id: Spell4Id,
  stack stack: Stack,
  unit_id unit_id: Int,
) -> #(List(Removal), List(Int)) {
  let on_the_unit =
    list.filter(holds, fn(hold) { hold.node.unit_id == unit_id })
  let own = list.append(list.map(on_the_unit, stacked), kept)
  let named = case
    stack_verdict(
      casts: list.map(own, CasterCast(caster: 0, cast: _)),
      caster: 0,
      spell4_id:,
      stack:,
    )
  {
    Refreshes(pushed_off:) ->
      list.map(pushed_off, fn(pushed) { pushed.cast.cast_id })
    Lands | Refused(..) -> []
  }
  #(
    list.filter(named, fn(cast_id) {
      list.any(on_the_unit, fn(hold) { hold.cast_id == cast_id })
    })
      |> list.map(fn(cast_id) { NodeOff(cast_id:, unit_id:) }),
    list.filter(named, fn(cast_id) {
      list.any(kept, fn(held) { held.cast_id == cast_id })
    }),
  )
}

/// Whether the casts of `casts` leave `mine` no place on their unit: as many of its stack as
/// the group's cap rank above it, with a higher `stackPriority`, or an equal one and a later
/// start. The order is a server guess, as `own_pushed_off`'s refusal is.
pub fn outranked(
  casts casts: List(StackedCast),
  mine mine: StackedCast,
) -> Bool {
  list.count(casts, fn(other) {
    counts_with(other, spell4_id: mine.spell4_id, stack: mine.stack)
    && {
      other.stack.priority > mine.stack.priority
      || {
        other.stack.priority == mine.stack.priority
        && older(first: #(mine.started_ms, mine.cast_id), second: #(
          other.started_ms,
          other.cast_id,
        ))
        == order.Lt
      }
    }
  })
  > room_of(mine.stack)
}

/// Whether the stack is a group's cap: a group and a cap of 1 or more. Any other stack keeps
/// one cast per spell.
fn is_capped_group(stack: Stack) -> Bool {
  stack.cap >= 1 && stack.group_id != 0
}

/// The casts a new cast leaves beside it: the cap less one for a capped group, else none.
fn room_of(stack: Stack) -> Int {
  use <- bool.guard(when: !is_capped_group(stack), return: 0)
  stack.cap - 1
}

/// Whether `cast` is of the set the new cast competes with: the same group for a capped
/// group, else the same spell.
fn counts_with(
  cast: StackedCast,
  spell4_id spell4_id: Spell4Id,
  stack stack: Stack,
) -> Bool {
  case is_capped_group(stack) {
    True -> cast.stack.group_id == stack.group_id
    False -> cast.spell4_id == spell4_id
  }
}

/// Older first: by `started_ms`, then by cast id.
fn by_age(first: StackedCast, second: StackedCast) -> order.Order {
  older(first: #(first.started_ms, first.cast_id), second: #(
    second.started_ms,
    second.cast_id,
  ))
}

/// A cast of one caster on a unit as the stack rule reads it across casters: the caster's
/// unit id and the cast.
pub type CasterCast {
  CasterCast(caster: Int, cast: StackedCast)
}

/// What a new lasting effect does on a unit that holds `casts`.
pub type StackVerdict {
  /// The group has room: the cast adds an instance and nothing is pushed off.
  Lands
  /// The group is at its cap: the cast replaces these casts, oldest first.
  Refreshes(pushed_off: List(CasterCast))
  /// A cast of higher `stackPriority` stays: the new cast is refused with this result.
  Refused(result: CastResult)
}

/// The verdict on a new cast of `spell4_id` with `stack` by `caster`, from `casts`, every
/// cast on the unit that holds the lasting effects of its group or spell. The rule is the
/// server's, a server choice (`Spell4StackGroup.server_rule`): the client reads none of it.
/// - The casts compared are those of the new cast's stack (the group for a capped group,
///   else the spell), of every caster for a type 0 group and of the casting caster only for
///   any other stack.
/// - A compared cast of higher `stackPriority` than the new cast's refuses it, at the cap or
///   under it: result 149 when the caster's own cast is among the strongest, else 148.
/// - Otherwise a cast beyond the cap's room takes off the oldest casts, one more than the
///   room leaves; under the cap it lands.
/// A cast of equal priority replaces (a guess, marked: the rows give no rule for a tie; the lead is
/// bezgelor's `auras.ex` `add_application`, where a stronger cast on the unit refuses the new one and
/// an equal one is replaced), and a
/// tie between the caster's own and another's strongest cast names the caster's own (a guess).
/// A cap of 0 keeps one cast per spell and caster, also for a type 0 group (group 2124), a
/// guess. Gaps: the types 2 to 6 count for each caster like type 1, their meaning being
/// open; and the replaced cast's result 147 is not sent to the player.
pub fn stack_verdict(
  casts casts: List(CasterCast),
  caster caster: Int,
  spell4_id spell4_id: Spell4Id,
  stack stack: Stack,
) -> StackVerdict {
  let across_casters = is_capped_group(stack) && stack.kind == SharedByCasters
  let counted =
    list.filter(casts, fn(held) {
      counts_with(held.cast, spell4_id:, stack:)
      && { across_casters || held.caster == caster }
    })
  let strongest =
    list.fold(counted, stack.priority, fn(strongest, held) {
      int.max(strongest, held.cast.stack.priority)
    })
  case strongest > stack.priority {
    True ->
      case
        list.any(counted, fn(held) {
          held.caster == caster && held.cast.stack.priority == strongest
        })
      {
        True -> Refused(result: cast_result.StackingCasterHasMorePowerfulSpells)
        False ->
          Refused(result: cast_result.StackingTargetHasMorePowerfulSpells)
      }
    False ->
      case list.length(counted) - room_of(stack) {
        beyond if beyond > 0 ->
          Refreshes(
            pushed_off: counted
            |> list.sort(fn(first, second) { by_age(first.cast, second.cast) })
            |> list.take(beyond),
          )
        _ -> Lands
      }
  }
}
