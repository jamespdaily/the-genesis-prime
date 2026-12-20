//// The rules of a cast's lasting effects (`genesis_prime/shared/spell/lasting`): a node's
//// life, what a type 80 row takes off, and what a new cast at its stack cap pushes
//// off. Expected values come from these places:
//// - `opcode.0x7f4.effect_time`: an effect's lifetime is its delay plus its
////   durationTime, the larger of the two for a spell whose propertyFlags have bit
////   0x2000 (the record's flag 0x10000000, `FillSpellRecord 0x140568540`), never
////   ending for flags bit 2; the node takes its longest effect's.
//// - `opcode.0x811` and `opcode.0x813`: a cast that loses its whole count on a unit
////   is 0x811, one that loses a stack is 0x813.
//// - `Spell4Effects.effectType.80`: the selector (1 a spell group, 2 a Spell4, 3 a
////   Spell4Base) and the count of stacks removed; the oldest first is the server's
////   choice.
//// - The server's choice on stacking (`Spell4StackGroup.stackCap`):
////   a caster keeps at most the group's cap of its own casts of the group on a
////   unit, and a new one at the cap takes the oldest off; a cap of 0 keeps one per
////   spell.

import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Spell4BaseId, Spell4EffectsId, Spell4Id}
import genesis_prime/shared/spell/lasting.{
  type CasterCast, type Hold, Base, CasterCast, EndsAt, Group, Hold, Lands,
  LastingRow, NoLife, Node, NodeOff, OtherStackType, PerCaster, Refreshes,
  Refused, SharedByCasters, Spell, Stack, StackOff, StackedCast, UntilRemoved,
}
import genesis_prime/shared/spell/lasts
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import qcheck
import tools/owned_test

// ---- the life of a node ----

fn life(
  rows rows: List(lasting.LastingRow),
  larger larger: Bool,
) -> lasting.Life {
  lasting.life_of(
    effects: rows,
    longer_of_delay_and_duration: larger,
    go_ms: 1000,
  )
}

pub fn a_duration_is_the_life_from_the_go_test() -> Nil {
  use <- owned_test.run(5000)
  // Quick Draw's marker 99472: no delay, 990 ms (the trace's §4 row).
  assert life(
      rows: [LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 990))],
      larger: False,
    )
    == EndsAt(ms: 1990)
}

pub fn delay_and_duration_add_unless_the_spell_takes_the_larger_test() -> Nil {
  use <- owned_test.run(5000)
  let row = LastingRow(delay_ms: 500, lasts: lasts.For(duration_ms: 3000))
  assert life(rows: [row], larger: False) == EndsAt(ms: 4500)
  assert life(rows: [row], larger: True) == EndsAt(ms: 4000)
}

pub fn flags_bit_2_never_ends_whatever_else_the_node_holds_test() -> Nil {
  use <- owned_test.run(5000)
  // Power Charge's 96819 holds flags 2: it ends only when the server takes it off.
  assert life(
      rows: [LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved)],
      larger: False,
    )
    == UntilRemoved
  assert life(
      rows: [
        LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000)),
        LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
      ],
      larger: False,
    )
    == UntilRemoved
}

pub fn no_duration_and_no_flag_is_no_life_test() -> Nil {
  use <- owned_test.run(5000)
  // Mind Burst's 95008 and Pulse Blast's 159547: type 17 with neither, "nothing that lasts".
  assert life(
      rows: [LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 0))],
      larger: False,
    )
    == NoLife
  assert life(rows: [], larger: False) == NoLife
}

pub fn the_longest_effect_decides_the_life_test() -> Nil {
  use <- owned_test.run(5000)
  assert life(
      rows: [
        LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 3000)),
        LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 8000)),
        LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 0)),
      ],
      larger: False,
    )
    == EndsAt(ms: 9000)
}

// ---- the time left of an effect a unit create lists ----

pub fn the_time_left_of_an_end_is_never_less_than_1_test() -> Nil {
  use <- owned_test.run(5000)
  // opcode.0x7f4.effect_time: a lifetime of 0 in an effect info plays the row's own
  // time again, so an end that has passed is told as 1, never 0.
  [
    #("an end that has passed", 1500, 2000, 1),
    #("an end that is now", 2000, 2000, 1),
    #("an end still to come", 2750, 2000, 750),
  ]
  |> list.each(fn(row) {
    let #(reason, end_ms, now_ms, expected) = row
    assert lasting.time_left_ms(end_ms:, now_ms:) == expected as reason
  })
}

// ---- a later go on a unit the cast holds a node on ----

/// A listed effect with a timed life; its id is only carried by the node, never read.
fn timed(duration_ms duration_ms: Int) -> lasting.NodeEffect {
  lasting.Listed(
    effect_id: Spell4EffectsId(67_777),
    row: LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms:)),
  )
}

/// A listed effect of flags bit 2: Power Charge's row 96819 lasts until removed.
fn until_removed() -> lasting.NodeEffect {
  lasting.Listed(
    effect_id: Spell4EffectsId(96_819),
    row: LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
  )
}

/// The node the first go at 1000 gives the unit 7 from these effects.
fn first_node(effects effects: List(lasting.NodeEffect)) -> lasting.Node {
  let assert Ok(node) =
    lasting.given(
      held: None,
      unit_id: 7,
      count: 1,
      effects:,
      held_until_ms: [],
      longer_of_delay_and_duration: False,
      aura_ends_ms: None,
      go_ms: 1000,
    )
    as "the effects give the node a life"
  node
}

fn later_go(
  held held: lasting.Node,
  effects effects: List(lasting.NodeEffect),
  count count: Int,
) -> Result(lasting.Node, Nil) {
  lasting.given(
    held: Some(held),
    unit_id: 7,
    count:,
    effects:,
    held_until_ms: [],
    longer_of_delay_and_duration: False,
    aura_ends_ms: None,
    go_ms: 2000,
  )
}

pub fn a_first_go_gives_a_node_the_life_of_its_longest_effect_and_none_without_a_life_test() -> Nil {
  use <- owned_test.run(5000)
  assert first_node(effects: [timed(duration_ms: 3000), timed(duration_ms: 500)]).life
    == EndsAt(ms: 4000)
  assert lasting.given(
      held: None,
      unit_id: 7,
      count: 1,
      effects: [timed(duration_ms: 0)],
      held_until_ms: [],
      longer_of_delay_and_duration: False,
      aura_ends_ms: None,
      go_ms: 1000,
    )
    == Error(Nil)
    as "no effect has a life: no node"
}

pub fn an_earlier_until_removed_effect_keeps_the_node_through_a_later_go_with_no_life_test() -> Nil {
  use <- owned_test.run(5000)
  // opcode.0x7f4.instance_count: a later go keeps the node's effects and adds the go's;
  // Spell4Effects.effectType.17: the node's life is the longest of them.
  let node = first_node(effects: [until_removed()])
  let assert Ok(later) =
    later_go(held: node, effects: [timed(duration_ms: 0)], count: 1)
  assert later.life == UntilRemoved
}

pub fn a_timed_node_is_re_timed_from_the_later_go_test() -> Nil {
  use <- owned_test.run(5000)
  let node = first_node(effects: [timed(duration_ms: 3000)])
  assert node.life == EndsAt(ms: 4000)
  let assert Ok(later) =
    later_go(held: node, effects: [timed(duration_ms: 3000)], count: 1)
  assert later.life == EndsAt(ms: 5000)
    as "each effect is armed again for its first lifetime from the later go at 2000"
}

pub fn an_earlier_timed_effect_still_held_is_re_armed_and_can_outlast_the_new_ones_test() -> Nil {
  use <- owned_test.run(5000)
  let node = first_node(effects: [timed(duration_ms: 8000)])
  let assert Ok(later) =
    later_go(held: node, effects: [timed(duration_ms: 3000)], count: 1)
  assert later.life == EndsAt(ms: 10_000)
    as "the 8 s effect, held at 2000, is armed again for 8 s: 10000, beyond the new 3 s effect's 5000"
}

pub fn an_effect_whose_lifetime_ended_before_the_later_go_has_left_the_node_test() -> Nil {
  use <- owned_test.run(5000)
  // The 500 ms effect ended at 1500: its timer fired and it left the node (0x1405d6b30).
  let node = first_node(effects: [timed(duration_ms: 500)])
  let assert Ok(later) =
    later_go(held: node, effects: [timed(duration_ms: 3000)], count: 1)
  assert later.life == EndsAt(ms: 5000)
  assert later.effects == [timed(duration_ms: 3000)]
}

pub fn a_later_go_sets_the_count_outright_test() -> Nil {
  use <- owned_test.run(5000)
  let node = first_node(effects: [until_removed()])
  let assert Ok(later) = later_go(held: node, effects: [], count: 3)
  assert later.count == 3
  let assert Ok(again) = later_go(held: later, effects: [], count: 1)
  assert again.count == 1
}

// ---- what a type 80 row takes off ----

/// A hold of a cast on unit 7 with this many stacks.
fn hold(
  cast_id cast_id: Int,
  started started_ms: Int,
  count count: Int,
) -> Hold {
  Hold(
    cast_id:,
    spell4_id: Spell4Id(42_569),
    base: Spell4BaseId(20_000),
    groups: [51],
    stack: Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100),
    started_ms:,
    node: Node(
      unit_id: 7,
      count:,
      life: UntilRemoved,
      effects: [],
      armed_ms: 0,
      held_until_ms: None,
      struck: None,
    ),
  )
}

pub fn a_count_of_3_over_three_casts_of_1_takes_all_three_nodes_off_test() -> Nil {
  use <- owned_test.run(5000)
  // 80383's row 212836: Spell4 42569, 3 stacks (the third cast is the newest).
  assert lasting.removals(
      holds: [
        hold(cast_id: 30, started: 300, count: 1),
        hold(cast_id: 10, started: 100, count: 1),
        hold(cast_id: 20, started: 200, count: 1),
      ],
      selector: Spell(Spell4Id(42_569)),
      count: 3,
      unit_id: 7,
    )
    == [
      NodeOff(cast_id: 10, unit_id: 7),
      NodeOff(cast_id: 20, unit_id: 7),
      NodeOff(cast_id: 30, unit_id: 7),
    ]
}

pub fn the_oldest_cast_goes_first_whatever_its_cast_id_test() -> Nil {
  use <- owned_test.run(5000)
  // Cast ids wrap, so the age is the start time: the cast with the larger id started first.
  assert lasting.removals(
      holds: [
        hold(cast_id: 5, started: 900, count: 1),
        hold(cast_id: 90, started: 100, count: 1),
      ],
      selector: Spell(Spell4Id(42_569)),
      count: 1,
      unit_id: 7,
    )
    == [NodeOff(cast_id: 90, unit_id: 7)]
}

pub fn a_count_of_1_on_a_cast_of_2_takes_one_stack_off_test() -> Nil {
  use <- owned_test.run(5000)
  assert lasting.removals(
      holds: [hold(cast_id: 10, started: 100, count: 2)],
      selector: Spell(Spell4Id(42_569)),
      count: 1,
      unit_id: 7,
    )
    == [StackOff(cast_id: 10, unit_id: 7)]
}

pub fn a_count_ends_inside_a_cast_with_one_stack_off_for_each_stack_left_test() -> Nil {
  use <- owned_test.run(5000)
  assert lasting.removals(
      holds: [
        hold(cast_id: 10, started: 100, count: 1),
        hold(cast_id: 20, started: 200, count: 3),
      ],
      selector: Spell(Spell4Id(42_569)),
      count: 3,
      unit_id: 7,
    )
    == [
      NodeOff(cast_id: 10, unit_id: 7),
      StackOff(cast_id: 20, unit_id: 7),
      StackOff(cast_id: 20, unit_id: 7),
    ]
}

pub fn a_count_of_999_takes_every_matching_node_off_test() -> Nil {
  use <- owned_test.run(5000)
  assert lasting.removals(
      holds: [
        hold(cast_id: 10, started: 100, count: 1),
        hold(cast_id: 20, started: 200, count: 4),
      ],
      selector: Spell(Spell4Id(42_569)),
      count: 999,
      unit_id: 7,
    )
    == [NodeOff(cast_id: 10, unit_id: 7), NodeOff(cast_id: 20, unit_id: 7)]
}

pub fn a_selector_matches_by_spell_base_or_group_test() -> Nil {
  use <- owned_test.run(5000)
  let held = [hold(cast_id: 10, started: 100, count: 1)]
  let off = [NodeOff(cast_id: 10, unit_id: 7)]
  assert lasting.removals(
      holds: held,
      selector: Spell(Spell4Id(42_569)),
      count: 1,
      unit_id: 7,
    )
    == off
  assert lasting.removals(
      holds: held,
      selector: Base(Spell4BaseId(20_000)),
      count: 1,
      unit_id: 7,
    )
    == off
  assert lasting.removals(
      holds: held,
      selector: Group(51),
      count: 1,
      unit_id: 7,
    )
    == off
}

pub fn a_selector_that_matches_nothing_takes_nothing_off_test() -> Nil {
  use <- owned_test.run(5000)
  let held = [hold(cast_id: 10, started: 100, count: 1)]
  assert lasting.removals(
      holds: held,
      selector: Spell(Spell4Id(1)),
      count: 1,
      unit_id: 7,
    )
    == []
  assert lasting.removals(
      holds: held,
      selector: Base(Spell4BaseId(1)),
      count: 1,
      unit_id: 7,
    )
    == []
  assert lasting.removals(holds: held, selector: Group(1), count: 1, unit_id: 7)
    == []
}

pub fn a_removal_reads_only_the_holds_on_its_unit_test() -> Nil {
  use <- owned_test.run(5000)
  assert lasting.removals(
      holds: [hold(cast_id: 10, started: 100, count: 1)],
      selector: Spell(Spell4Id(42_569)),
      count: 1,
      unit_id: 8,
    )
    == []
}

// ---- what a new cast at the stack cap pushes off ----

fn stacked(
  cast_id cast_id: Int,
  started started_ms: Int,
  spell spell: Int,
  group group: Int,
  cap cap: Int,
) -> Hold {
  Hold(
    ..hold(cast_id:, started: started_ms, count: 1),
    spell4_id: Spell4Id(spell),
    stack: Stack(group_id: group, cap:, kind: PerCaster, priority: 100),
  )
}

pub fn a_third_copy_of_a_cap_2_group_takes_the_oldest_off_test() -> Nil {
  use <- owned_test.run(5000)
  // Cap 2: two stay with the new one beyond the cap's room, so one is pushed off.
  let holds = [
    stacked(cast_id: 20, started: 200, spell: 42_569, group: 1450, cap: 2),
    stacked(cast_id: 10, started: 100, spell: 42_569, group: 1450, cap: 2),
  ]
  assert lasting.pushed_off(
      holds:,
      kept: [],
      spell4_id: Spell4Id(42_569),
      stack: Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == [NodeOff(cast_id: 10, unit_id: 7)]
}

pub fn a_cast_below_the_cap_pushes_nothing_off_test() -> Nil {
  use <- owned_test.run(5000)
  let holds = [
    stacked(cast_id: 10, started: 100, spell: 42_569, group: 1450, cap: 2),
  ]
  assert lasting.pushed_off(
      holds:,
      kept: [],
      spell4_id: Spell4Id(42_569),
      stack: Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == []
}

pub fn the_group_counts_the_casts_of_its_other_spells_too_test() -> Nil {
  use <- owned_test.run(5000)
  let holds = [
    stacked(cast_id: 10, started: 100, spell: 1, group: 9, cap: 2),
    stacked(cast_id: 20, started: 200, spell: 2, group: 9, cap: 2),
  ]
  assert lasting.pushed_off(
      holds:,
      kept: [],
      spell4_id: Spell4Id(3),
      stack: Stack(group_id: 9, cap: 2, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == [NodeOff(cast_id: 10, unit_id: 7)]
}

pub fn a_cap_of_0_keeps_one_cast_per_spell_test() -> Nil {
  use <- owned_test.run(5000)
  // Charged Shot 34718 is in group 2, cap 0: its second cast takes the first off; a
  // cast of another spell of the group stays.
  let holds = [
    stacked(cast_id: 10, started: 100, spell: 34_718, group: 2, cap: 0),
    stacked(cast_id: 20, started: 200, spell: 99, group: 2, cap: 0),
  ]
  assert lasting.pushed_off(
      holds:,
      kept: [],
      spell4_id: Spell4Id(34_718),
      stack: Stack(group_id: 2, cap: 0, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == [NodeOff(cast_id: 10, unit_id: 7)]
}

pub fn another_group_is_not_pushed_off_test() -> Nil {
  use <- owned_test.run(5000)
  let holds = [
    stacked(cast_id: 10, started: 100, spell: 42_569, group: 1450, cap: 1),
    stacked(cast_id: 20, started: 200, spell: 42_569, group: 1450, cap: 1),
  ]
  assert lasting.pushed_off(
      holds:,
      kept: [],
      spell4_id: Spell4Id(5),
      stack: Stack(group_id: 77, cap: 2, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == []
}

pub fn pushing_reads_only_the_holds_on_its_unit_test() -> Nil {
  use <- owned_test.run(5000)
  let holds = [
    stacked(cast_id: 10, started: 100, spell: 42_569, group: 1450, cap: 1),
  ]
  assert lasting.pushed_off(
      holds:,
      kept: [],
      spell4_id: Spell4Id(42_569),
      stack: Stack(group_id: 1450, cap: 1, kind: PerCaster, priority: 100),
      unit_id: 8,
    )
    == []
}

pub fn the_cast_ids_listed_are_the_ones_pushed_off_in_age_order_test() -> Nil {
  use <- owned_test.run(5000)
  let holds = [
    stacked(cast_id: 30, started: 300, spell: 1, group: 4, cap: 1),
    stacked(cast_id: 10, started: 100, spell: 1, group: 4, cap: 1),
    stacked(cast_id: 20, started: 200, spell: 1, group: 4, cap: 1),
  ]
  // Cap 1 leaves room for none beside the new cast: all three come off, oldest first.
  assert list.map(
      lasting.pushed_off(
        holds:,
        kept: [],
        spell4_id: Spell4Id(1),
        stack: Stack(group_id: 4, cap: 1, kind: PerCaster, priority: 100),
        unit_id: 7,
      ),
      fn(removal) {
        case removal {
          NodeOff(cast_id:, ..) | StackOff(cast_id:, ..) -> cast_id
        }
      },
    )
    == [10, 20, 30]
}

/// A cast of the property below: its spell, stack group, cap and age.
fn drawn_cast() -> qcheck.Generator(#(Int, Int, Int, Int)) {
  qcheck.tuple4(
    qcheck.bounded_int(from: 1, to: 3),
    qcheck.bounded_int(from: 0, to: 2),
    qcheck.bounded_int(from: 0, to: 3),
    qcheck.bounded_int(from: 0, to: 5000),
  )
}

pub fn the_casts_the_stack_rule_names_are_each_taken_off_by_their_node_or_ended_by_their_kept_change_and_never_by_both_test() -> Nil {
  use <- owned_test.run(30_000)
  // The server's choice on stacking (`lasting.stack_pushed_off`): a caster's casts of one group on a
  // unit count together against the cap, whether a node or a change kept after the caster lost
  // sight of the player holds them. The two paths that end a pushed cast, the node's
  // (`lasting.pushed_off`) and the kept change's (`lasting.kept_pushed_off`), must split the
  // casts the rule names over both sets between them: each named cast by one path, none by both.
  qcheck.given(
    qcheck.tuple3(
      qcheck.list_from(drawn_cast()),
      qcheck.list_from(drawn_cast()),
      qcheck.tuple3(
        qcheck.bounded_int(from: 1, to: 3),
        qcheck.bounded_int(from: 0, to: 2),
        qcheck.bounded_int(from: 0, to: 3),
      ),
    ),
    fn(drawn) {
      let #(with_a_node, kept, new_cast) = drawn
      let #(spell, group, cap) = new_cast
      let spell4_id = Spell4Id(spell)
      let stack = Stack(group_id: group, cap:, kind: PerCaster, priority: 100)
      let holds =
        list.index_map(with_a_node, fn(cast, index) {
          stacked(
            cast_id: 10 + index,
            started: cast.3,
            spell: cast.0,
            group: cast.1,
            cap: cast.2,
          )
        })
      let kept_casts =
        list.index_map(kept, fn(cast, index) {
          lasting.StackedCast(
            cast_id: 1000 + index,
            spell4_id: Spell4Id(cast.0),
            stack: Stack(
              group_id: cast.1,
              cap: cast.2,
              kind: PerCaster,
              priority: 100,
            ),
            started_ms: cast.3,
          )
        })
      let by_node =
        list.map(
          lasting.pushed_off(
            holds:,
            kept: kept_casts,
            spell4_id:,
            stack:,
            unit_id: 7,
          ),
          fn(removal) {
            case removal {
              NodeOff(cast_id:, ..) | StackOff(cast_id:, ..) -> cast_id
            }
          },
        )
      let by_change =
        lasting.kept_pushed_off(
          holds:,
          kept: kept_casts,
          spell4_id:,
          stack:,
          unit_id: 7,
        )
      let named =
        lasting.stack_pushed_off(
          casts: list.append(
            list.map(holds, fn(hold) {
              lasting.StackedCast(
                cast_id: hold.cast_id,
                spell4_id: hold.spell4_id,
                stack: hold.stack,
                started_ms: hold.started_ms,
              )
            }),
            kept_casts,
          ),
          spell4_id:,
          stack:,
        )
      assert list.all(by_node, fn(cast_id) {
        !list.contains(by_change, cast_id)
      })
        as "no cast is taken off by its node and ended by its change"
      assert list.sort(list.append(by_node, by_change), int.compare)
        == list.sort(named, int.compare)
        as "every cast the rule names over both sets is taken off by one of the paths, and each path takes only those"
    },
  )
}

// ---- a crowd-control state's own end ----
//
// A state ends when its creature says (`cc_state.end`), so its time is kept apart from the
// effects a later go arms again from itself (`opcode.0x7f4.instance_count`).

/// The node of unit 7 at a go at `go_ms` that adds these effects and holds the states
/// until these times, from the node `held` the cast has there.
fn with_states(
  held held: Option(lasting.Node),
  effects effects: List(lasting.NodeEffect),
  until until: List(Int),
  go_ms go_ms: Int,
) -> Result(lasting.Node, Nil) {
  lasting.given(
    held:,
    unit_id: 7,
    count: 1,
    effects:,
    held_until_ms: list.map(until, fn(ms) { lasts.EndsAtMs(ms:) }),
    longer_of_delay_and_duration: False,
    aura_ends_ms: None,
    go_ms:,
  )
}

pub fn a_node_for_a_state_alone_lives_until_the_states_end_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(node) =
    with_states(held: None, effects: [], until: [4000], go_ms: 1000)
    as "a state is a reason for a node"
  assert node.life == EndsAt(ms: 4000)
  assert with_states(held: None, effects: [], until: [900], go_ms: 1000)
    == Error(Nil)
    as "a state that ended before the go gives no node"
}

pub fn a_later_go_arms_its_effects_again_but_not_the_state_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(first) =
    with_states(held: None, effects: [], until: [4000], go_ms: 1000)
    as "a node held until 4000"
  let assert Ok(second) =
    with_states(
      held: Some(first),
      effects: [timed(duration_ms: 100)],
      until: [],
      go_ms: 2000,
    )
    as "the later go adds a 100 ms effect"
  assert second.life == EndsAt(ms: 4000)
    as "the node ends at the state's 4000 and not at 2000 + 3000, which re-arming it would give"
  let assert Ok(longer) =
    with_states(
      held: Some(first),
      effects: [timed(duration_ms: 5000)],
      until: [],
      go_ms: 2000,
    )
    as "a later go with a longer effect"
  assert longer.life == EndsAt(ms: 7000)
    as "the node lasts as long as its longest effect, at least until the state"
}

pub fn a_node_with_an_until_removed_effect_outlasts_the_state_and_the_latest_state_counts_test() -> Nil {
  use <- owned_test.run(5000)
  let assert Ok(removed) =
    with_states(
      held: None,
      effects: [until_removed()],
      until: [4000],
      go_ms: 1000,
    )
    as "an effect that lasts until removed"
  assert removed.life == UntilRemoved
  let assert Ok(two) =
    with_states(held: None, effects: [], until: [3000, 4500], go_ms: 1000)
    as "two states"
  assert two.life == EndsAt(ms: 4500) as "the latest of the states held decides"
}

// ---- an aura cast's node ----
//
// A castMethod 10 spell's buff lasts to the cast's start plus its spellDuration; its node's
// longest timer extends it only for a node with no flags-2 effect, and a node that holds an
// until-removed row has one (`0x1407180c0`, `0x140718120`, `Spell4.spellDuration`). A sum
// that is not later than now is no end.

/// The node of unit 7 at a go at `go_ms` from these rows, the first of them aimed at the
/// caster, for a cast whose aura ends at `aura_ends_ms`.
fn under_aura(
  rows rows: List(lasting.LastingRow),
  larger larger: Bool,
  aura_ends_ms aura_ends_ms: Option(Int),
  go_ms go_ms: Int,
) -> Result(lasting.Node, Nil) {
  lasting.given(
    held: None,
    unit_id: 7,
    count: 1,
    effects: list.map(rows, fn(row) {
      lasting.Listed(effect_id: Spell4EffectsId(67_777), row:)
    }),
    held_until_ms: [],
    longer_of_delay_and_duration: larger,
    aura_ends_ms:,
    go_ms:,
  )
}

pub fn a_node_that_holds_an_until_removed_row_ends_at_an_aura_after_the_go_whatever_its_timed_rows_test() -> Nil {
  use <- owned_test.run(30_000)
  qcheck.given(
    qcheck.tuple4(
      qcheck.list_from(qcheck.tuple2(
        qcheck.bounded_int(from: 0, to: 5000),
        qcheck.bounded_int(from: 0, to: 5000),
      )),
      qcheck.tuple3(qcheck.bool(), qcheck.bool(), qcheck.bool()),
      qcheck.bounded_int(from: 0, to: 10_000),
      qcheck.bounded_int(from: -5000, to: 20_000),
    ),
    fn(drawn) {
      let #(
        timed,
        #(larger, until_removed, at_the_go),
        go_ms,
        drawn_after_go_ms,
      ) = drawn
      let aura_after_go_ms = case at_the_go {
        True -> 0
        False -> drawn_after_go_ms
      }
      let aura_end_ms = go_ms + aura_after_go_ms
      let timed_rows =
        list.map(timed, fn(row) {
          LastingRow(delay_ms: row.0, lasts: lasts.For(duration_ms: row.1))
        })
      let rows = case until_removed {
        True ->
          list.append(timed_rows, [
            LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved),
          ])
        False -> timed_rows
      }
      let longest =
        list.fold(timed, 0, fn(longest, row) {
          int.max(longest, case larger {
            True -> int.max(row.0, row.1)
            False -> row.0 + row.1
          })
        })
      let node =
        under_aura(rows:, larger:, aura_ends_ms: Some(aura_end_ms), go_ms:)
      let #(expected, reason) = case until_removed, aura_after_go_ms > 0 {
        True, True -> #(
          Ok(first_aura_node(rows:, life: EndsAt(ms: aura_end_ms), go_ms:)),
          "a node with an until-removed row ends at the aura's end whatever its timed rows (node 0x48 is all bits, so the client's timer branch never applies)",
        )
        True, False -> #(
          Ok(first_aura_node(rows:, life: UntilRemoved, go_ms:)),
          "an aura that ends at or before the go is no end",
        )
        False, _ -> #(
          case longest > 0 {
            True ->
              Ok(first_aura_node(
                rows:,
                life: EndsAt(ms: go_ms + longest),
                go_ms:,
              ))
            False -> Error(Nil)
          },
          "a node with no until-removed row ignores the aura",
        )
      }
      assert node == expected as reason
    },
  )
}

pub fn a_rows_life_is_its_own_and_an_until_removed_row_takes_the_end_of_an_aura_after_the_go_test() -> Nil {
  use <- owned_test.run(5000)
  let timed = LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 5000))
  let until_removed = LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved)
  let none = LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms: 0))
  // Each row: why, the row, the aura's end, the life at a go at 1500 (`0x1407180c0`: a buff is
  // timed from the cast's start by spellDuration; a sum not later than now is no end).
  list.each(
    [
      #(
        "a timed row ends at the go plus its duration, whatever the aura",
        timed,
        Some(2000),
        EndsAt(ms: 6500),
      ),
      #(
        "an until-removed row ends at the aura's end when it is after the go",
        until_removed,
        Some(4000),
        EndsAt(ms: 4000),
      ),
      #(
        "an until-removed row stays until removed when the aura ends at the go",
        until_removed,
        Some(1500),
        UntilRemoved,
      ),
      #(
        "an until-removed row stays until removed when the aura ended before the go",
        until_removed,
        Some(1000),
        UntilRemoved,
      ),
      #(
        "an until-removed row stays until removed in a spell that is no aura",
        until_removed,
        None,
        UntilRemoved,
      ),
      #(
        "a row with no duration and no flag has no life under any aura",
        none,
        Some(4000),
        NoLife,
      ),
    ],
    fn(row) {
      assert lasting.row_life(
          row: row.1,
          longer_of_delay_and_duration: False,
          aura_ends_ms: row.2,
          go_ms: 1500,
        )
        == row.3
        as row.0
    },
  )
}

/// The node `under_aura` gives: unit 7, one count, each row listed, armed at the go.
fn first_aura_node(
  rows rows: List(lasting.LastingRow),
  life life: lasting.Life,
  go_ms go_ms: Int,
) -> lasting.Node {
  Node(
    unit_id: 7,
    count: 1,
    life:,
    effects: list.map(rows, fn(row) {
      lasting.Listed(effect_id: Spell4EffectsId(67_777), row:)
    }),
    armed_ms: go_ms,
    held_until_ms: None,
    struck: None,
  )
}

pub fn an_aura_gives_the_node_the_cases_the_client_reads_from_its_buff_timing_test() -> Nil {
  use <- owned_test.run(5000)
  let flagged = LastingRow(delay_ms: 0, lasts: lasts.UntilRemoved)
  let timed_for = fn(duration_ms) {
    LastingRow(delay_ms: 0, lasts: lasts.For(duration_ms:))
  }
  [
    #(
      "an until-removed row and an aura after the go: the node ends with the aura (Nullifier's field 58868, started at 1000 with 6000)",
      [flagged],
      Some(7000),
      1000,
      Ok(EndsAt(ms: 7000)),
    ),
    #(
      "a timed row that ends later than the aura does not extend it: the flags-2 row 69832 makes node 0x48 all bits, so the client's buff of Spell4 34959 runs out at its start plus 10000 and not at its Fluff 69834's 12000",
      [flagged, timed_for(12_000)],
      Some(10_000),
      1000,
      Ok(EndsAt(ms: 10_000)),
    ),
    #(
      "a timed row that ends before the aura leaves the aura's end too",
      [flagged, timed_for(2000)],
      Some(7000),
      1000,
      Ok(EndsAt(ms: 7000)),
    ),
    #(
      "no aura (castMethod 0, or spellDuration -1): until removed",
      [flagged],
      None,
      1000,
      Ok(UntilRemoved),
    ),
    #(
      "an aura that ends before the go (Spell4 71983: castTime 10000 over spellDuration 2000, started at 1000, goes at 11000): until removed",
      [flagged],
      Some(3000),
      11_000,
      Ok(UntilRemoved),
    ),
    #(
      "an aura that ends at the go (Spell4 66923: castTime 3000 and spellDuration 3000, started at 1000, goes at 4000): until removed",
      [flagged],
      Some(4000),
      4000,
      Ok(UntilRemoved),
    ),
    #(
      "an aura with no effect that has a life holds no node",
      [timed_for(0)],
      Some(7000),
      1000,
      Error(Nil),
    ),
  ]
  |> list.each(fn(row) {
    let #(reason, rows, aura_ends_ms, go_ms, expected) = row
    assert result.map(
        under_aura(rows:, larger: False, aura_ends_ms:, go_ms:),
        fn(node) { node.life },
      )
      == expected
      as reason
  })
  // A second go of the same cast on the unit counts the aura from the cast's start, so its end
  // is the same time.
  let assert Ok(first) =
    under_aura(
      rows: [flagged],
      larger: False,
      aura_ends_ms: Some(7000),
      go_ms: 1000,
    )
  let assert Ok(later) =
    lasting.given(
      held: Some(first),
      unit_id: 7,
      count: 1,
      effects: [],
      held_until_ms: [],
      longer_of_delay_and_duration: False,
      aura_ends_ms: Some(7000),
      go_ms: 3000,
    )
  assert later.life == EndsAt(ms: 7000)
    as "a second go of the same cast keeps the aura's end"
}

pub fn a_kept_cast_counts_against_the_cap_but_is_not_taken_off_by_its_node_test() -> Nil {
  use <- owned_test.run(5000)
  // Cap 2, one cast with a node (20, started at 200) and one kept with no node: the new cast
  // is over the cap's room by one, so the oldest of the two is pushed off. When that is the
  // kept cast, the change it holds ends (`cast_control`) and the node path takes no node off;
  // when it is the cast with the node, the node is taken off.
  let holds = [
    stacked(cast_id: 20, started: 200, spell: 42_569, group: 1450, cap: 2),
  ]
  let kept_at = fn(started_ms) {
    [
      lasting.StackedCast(
        cast_id: 10,
        spell4_id: Spell4Id(42_569),
        stack: Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100),
        started_ms:,
      ),
    ]
  }
  assert lasting.pushed_off(
      holds:,
      kept: kept_at(100),
      spell4_id: Spell4Id(42_569),
      stack: Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == []
    as "the kept cast is the oldest: it is the one pushed off, and it holds no node to take off"
  assert lasting.pushed_off(
      holds:,
      kept: kept_at(300),
      spell4_id: Spell4Id(42_569),
      stack: Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100),
      unit_id: 7,
    )
    == [NodeOff(cast_id: 20, unit_id: 7)]
    as "a kept cast started after the cast with the node leaves that cast the oldest: its node is taken off"
}

// ---- what a new cast does to the casts of its stack group across casters ----

fn caster_cast(
  caster caster: Int,
  cast_id cast_id: Int,
  started started_ms: Int,
  spell spell: Int,
  stack stack: lasting.Stack,
) -> CasterCast {
  CasterCast(
    caster:,
    cast: StackedCast(cast_id:, spell4_id: Spell4Id(spell), stack:, started_ms:),
  )
}

fn verdict(
  casts casts: List(CasterCast),
  caster caster: Int,
  spell spell: Int,
  stack stack: lasting.Stack,
) -> lasting.StackVerdict {
  lasting.stack_verdict(casts:, caster:, spell4_id: Spell4Id(spell), stack:)
}

pub fn type_0_group_counts_two_casters_together_test() -> Nil {
  use <- owned_test.run(5000)
  // Group 143 holds one instance (cap 1, type 0): Spell4 41886 of one caster stands, and
  // the same spell cast by a second caster takes it off. Type 0 is one set of instances on
  // the unit, whoever cast them (`Spell4StackGroup.server_rule`).
  let fissure =
    Stack(group_id: 143, cap: 1, kind: SharedByCasters, priority: 100)
  let first_casters =
    caster_cast(
      caster: 1,
      cast_id: 10,
      started: 100,
      spell: 41_886,
      stack: fissure,
    )
  assert verdict(
      casts: [first_casters],
      caster: 2,
      spell: 41_886,
      stack: fissure,
    )
    == Refreshes(pushed_off: [first_casters])
    as "a second caster's Fissure replaces the first caster's: the group holds one instance"
  // Group 431 holds three (cap 3, type 0): two casters' casts count together.
  let three = Stack(group_id: 431, cap: 3, kind: SharedByCasters, priority: 100)
  let by_one =
    caster_cast(
      caster: 1,
      cast_id: 10,
      started: 100,
      spell: 32_855,
      stack: three,
    )
  let by_two =
    caster_cast(
      caster: 2,
      cast_id: 11,
      started: 200,
      spell: 32_855,
      stack: three,
    )
  let by_one_again =
    caster_cast(
      caster: 1,
      cast_id: 12,
      started: 300,
      spell: 32_855,
      stack: three,
    )
  assert verdict(
      casts: [by_one, by_two, by_one_again],
      caster: 3,
      spell: 32_855,
      stack: three,
    )
    == Refreshes(pushed_off: [by_one])
    as "a third caster's cast finds three casts of two other casters: the oldest is taken off"
  assert verdict(
      casts: [by_one, by_two],
      caster: 3,
      spell: 32_855,
      stack: three,
    )
    == Lands
    as "two casts of two casters leave room for a third: nothing is pushed off"
  assert verdict(
      casts: [by_one, by_two, by_one_again],
      caster: 2,
      spell: 32_855,
      stack: three,
    )
    == Refreshes(pushed_off: [by_one])
    as "a caster that holds one of the three counts the others' casts too: the oldest, another caster's, is taken off"
  let other_group =
    caster_cast(
      caster: 1,
      cast_id: 13,
      started: 50,
      spell: 41_886,
      stack: fissure,
    )
  assert verdict(
      casts: [other_group, by_one, by_two],
      caster: 3,
      spell: 32_855,
      stack: three,
    )
    == Lands
    as "a cast of another group does not count toward the cap"
}

pub fn type_1_group_counts_each_caster_apart_test() -> Nil {
  use <- owned_test.run(5000)
  // Groups 799 and 1779 hold one instance for each caster (cap 1, type 1): a second caster's
  // cast lands beside the first's, and a caster's own recast replaces its own.
  list.each([#(799, 41_334), #(1779, 77_175)], fn(group) {
    let #(group_id, spell) = group
    let stack = Stack(group_id:, cap: 1, kind: PerCaster, priority: 100)
    let first =
      caster_cast(caster: 1, cast_id: 10, started: 100, spell:, stack:)
    let second =
      caster_cast(caster: 2, cast_id: 11, started: 200, spell:, stack:)
    assert verdict(casts: [first], caster: 2, spell:, stack:) == Lands
      as {
        "group "
        <> int.to_string(group_id)
        <> ": a second caster's cast lands beside the first's"
      }
    assert verdict(casts: [first, second], caster: 1, spell:, stack:)
      == Refreshes(pushed_off: [first])
      as {
        "group "
        <> int.to_string(group_id)
        <> ": a caster's recast takes off its own cast and not the other caster's"
      }
    assert verdict(casts: [first, second], caster: 2, spell:, stack:)
      == Refreshes(pushed_off: [second])
      as {
        "group "
        <> int.to_string(group_id)
        <> ": the second caster's recast takes off the second caster's cast"
      }
  })
}

pub fn cast_at_cap_replaces_oldest_and_refreshes_test() -> Nil {
  use <- owned_test.run(5000)
  // The oldest is by start time, then by cast id: the lowest cast id is not always the oldest.
  let three = Stack(group_id: 431, cap: 3, kind: SharedByCasters, priority: 100)
  let at = fn(cast_id, started) {
    caster_cast(caster: 1, cast_id:, started:, spell: 32_855, stack: three)
  }
  assert verdict(
      casts: [at(5, 300), at(30, 100), at(20, 200)],
      caster: 1,
      spell: 32_855,
      stack: three,
    )
    == Refreshes(pushed_off: [at(30, 100)])
    as "a cast at the cap of 3 takes off the one started first, though its cast id is the highest"
  assert verdict(
      casts: [at(8, 100), at(7, 100), at(9, 200)],
      caster: 1,
      spell: 32_855,
      stack: three,
    )
    == Refreshes(pushed_off: [at(7, 100)])
    as "two casts started together: the lower cast id goes"
  // A caster that holds more than the cap leaves (held - cap + 1) to take off, oldest first.
  let two = Stack(group_id: 1450, cap: 2, kind: PerCaster, priority: 100)
  let held = fn(cast_id, started) {
    caster_cast(caster: 1, cast_id:, started:, spell: 42_569, stack: two)
  }
  assert verdict(
      casts: [held(3, 300), held(1, 100), held(2, 200)],
      caster: 1,
      spell: 42_569,
      stack: two,
    )
    == Refreshes(pushed_off: [held(1, 100), held(2, 200)])
    as "three casts under a cap of 2 leave room for one: the two oldest are taken off, oldest first"
  // The rows of the per-caster rule this table replaced, kept as verdict rows: a copy at a cap
  // of 2 takes the oldest of two off; a copy under the cap takes none; the group's other
  // spells count with it; a cast of another group takes nothing.
  let pair = fn(cast_id, started, spell) {
    caster_cast(caster: 1, cast_id:, started:, spell:, stack: two)
  }
  assert verdict(
      casts: [pair(20, 200, 42_569), pair(10, 100, 42_569)],
      caster: 1,
      spell: 42_569,
      stack: two,
    )
    == Refreshes(pushed_off: [pair(10, 100, 42_569)])
    as "a third copy of a cap 2 group takes the oldest off"
  assert verdict(
      casts: [pair(10, 100, 42_569)],
      caster: 1,
      spell: 42_569,
      stack: two,
    )
    == Lands
    as "a cast below the cap pushes nothing off"
  assert verdict(
      casts: [pair(10, 100, 1), pair(20, 200, 2)],
      caster: 1,
      spell: 3,
      stack: two,
    )
    == Refreshes(pushed_off: [pair(10, 100, 1)])
    as "the group counts the casts of its other spells too"
  assert verdict(
      casts: [pair(10, 100, 42_569), pair(20, 200, 42_569)],
      caster: 1,
      spell: 5,
      stack: Stack(group_id: 77, cap: 2, kind: PerCaster, priority: 100),
    )
    == Lands
    as "another group's casts are not pushed off"
}

pub fn lower_priority_is_refused_with_148_test() -> Nil {
  use <- owned_test.run(5000)
  // Group 549 (cap 1, type 0): Spell4 72427 has stackPriority 1000, 36676 and 39004 have 100.
  let rank = fn(priority) {
    Stack(group_id: 549, cap: 1, kind: SharedByCasters, priority:)
  }
  let strong =
    caster_cast(
      caster: 2,
      cast_id: 10,
      started: 100,
      spell: 72_427,
      stack: rank(1000),
    )
  assert verdict(casts: [strong], caster: 1, spell: 36_676, stack: rank(100))
    == Refused(result: cast_result.from_value(148))
    as "another caster's stronger spell stays: the weaker cast is refused with 148, Target has more powerful spells"
  assert verdict(casts: [strong], caster: 1, spell: 39_004, stack: rank(100))
    == Refused(result: cast_result.from_value(148))
    as "the same for the other weak spell of the group"
  // A group with room: the stronger cast is not displaced either.
  let three = fn(priority) {
    Stack(group_id: 431, cap: 3, kind: SharedByCasters, priority:)
  }
  let room_left =
    caster_cast(
      caster: 2,
      cast_id: 11,
      started: 100,
      spell: 32_855,
      stack: three(300),
    )
  assert verdict(
      casts: [room_left],
      caster: 1,
      spell: 32_855,
      stack: three(100),
    )
    == Refused(result: cast_result.from_value(148))
    as "a weaker cast is refused when the group has room: `Spell4StackGroup.server_rule` ranks a spell below a stronger one of its group on the unit, at or under the cap"
  // The stronger spell takes the weaker one's place.
  let weak =
    caster_cast(
      caster: 2,
      cast_id: 12,
      started: 100,
      spell: 36_676,
      stack: rank(100),
    )
  assert verdict(casts: [weak], caster: 1, spell: 72_427, stack: rank(1000))
    == Refreshes(pushed_off: [weak])
    as "a stronger cast replaces the weaker one at the cap"
}

pub fn lower_priority_than_the_casters_own_is_refused_with_149_test() -> Nil {
  use <- owned_test.run(5000)
  // Group 799 (cap 1, type 1): Spell4 60177 has stackPriority 900, 60173 has 500.
  let rank = fn(priority) {
    Stack(group_id: 799, cap: 1, kind: PerCaster, priority:)
  }
  let own_strong =
    caster_cast(
      caster: 1,
      cast_id: 10,
      started: 100,
      spell: 60_177,
      stack: rank(900),
    )
  assert verdict(
      casts: [own_strong],
      caster: 1,
      spell: 60_173,
      stack: rank(500),
    )
    == Refused(result: cast_result.from_value(149))
    as "the caster's own stronger spell stays: the weaker cast is refused with 149, Caster has more powerful spells"
  let other_strong =
    caster_cast(
      caster: 2,
      cast_id: 11,
      started: 100,
      spell: 60_177,
      stack: rank(900),
    )
  assert verdict(
      casts: [other_strong],
      caster: 1,
      spell: 60_173,
      stack: rank(500),
    )
    == Lands
    as "a stronger spell of another caster does not count in a per-caster group"
  // Group 549 (type 0): the strongest cast on the unit decides whose result it is. Where the
  // caster's own and another caster's are equally strong, the own is named: a marked guess,
  // the client giving no rule for it.
  let shared = fn(priority) {
    Stack(group_id: 549, cap: 1, kind: SharedByCasters, priority:)
  }
  let mine =
    caster_cast(
      caster: 1,
      cast_id: 12,
      started: 100,
      spell: 72_427,
      stack: shared(1000),
    )
  let theirs =
    caster_cast(
      caster: 2,
      cast_id: 13,
      started: 100,
      spell: 72_427,
      stack: shared(1000),
    )
  assert verdict(
      casts: [theirs, mine],
      caster: 1,
      spell: 36_676,
      stack: shared(100),
    )
    == Refused(result: cast_result.from_value(149))
    as "the caster's own stack ties with another's: the result names the caster's own (marked guess)"
  let theirs_stronger =
    caster_cast(
      caster: 2,
      cast_id: 14,
      started: 100,
      spell: 72_427,
      stack: shared(1000),
    )
  let mine_weaker =
    caster_cast(
      caster: 1,
      cast_id: 15,
      started: 100,
      spell: 39_004,
      stack: shared(500),
    )
  assert verdict(
      casts: [mine_weaker, theirs_stronger],
      caster: 1,
      spell: 36_676,
      stack: shared(100),
    )
    == Refused(result: cast_result.from_value(148))
    as "another caster's cast is the strongest: the result names the target"
}

pub fn equal_priority_replaces_test() -> Nil {
  use <- owned_test.run(5000)
  // Marked guess: the rows give no rule for equal stackPriority; a cast of equal rank takes
  // the place of the old one, like a recast.
  let fissure =
    Stack(group_id: 143, cap: 1, kind: SharedByCasters, priority: 100)
  let held =
    caster_cast(
      caster: 1,
      cast_id: 10,
      started: 100,
      spell: 41_886,
      stack: fissure,
    )
  assert verdict(casts: [held], caster: 2, spell: 41_886, stack: fissure)
    == Refreshes(pushed_off: [held])
    as "an equal priority replaces"
  let tar = Stack(group_id: 549, cap: 1, kind: SharedByCasters, priority: 100)
  let weak =
    caster_cast(caster: 1, cast_id: 11, started: 100, spell: 36_676, stack: tar)
  assert verdict(casts: [weak], caster: 2, spell: 39_004, stack: tar)
    == Refreshes(pushed_off: [weak])
    as "two spells of one group at equal priority: the new one replaces the old"
}

pub fn cap_zero_keeps_one_cast_per_spell_and_caster_test() -> Nil {
  use <- owned_test.run(5000)
  // Group 2 (type 4, cap 0) is the default group of 26,698 spells; a cap of 0 keeps one cast
  // of a spell for each caster, and the group's other spells and other casters' casts stay.
  let group_2 =
    Stack(
      group_id: 2,
      cap: 0,
      kind: OtherStackType(type_enum: 4),
      priority: 100,
    )
  let charged =
    caster_cast(
      caster: 1,
      cast_id: 10,
      started: 100,
      spell: 34_718,
      stack: group_2,
    )
  let discharge =
    caster_cast(
      caster: 1,
      cast_id: 11,
      started: 200,
      spell: 80_383,
      stack: group_2,
    )
  let others =
    caster_cast(
      caster: 2,
      cast_id: 12,
      started: 50,
      spell: 34_718,
      stack: group_2,
    )
  let held = [charged, discharge, others]
  assert verdict(casts: held, caster: 1, spell: 34_718, stack: group_2)
    == Refreshes(pushed_off: [charged])
    as "a caster's recast of a spell takes off that cast only"
  assert verdict(casts: held, caster: 1, spell: 80_383, stack: group_2)
    == Refreshes(pushed_off: [discharge])
    as "the other spell of the group is replaced by its own recast"
  assert verdict(casts: held, caster: 3, spell: 34_718, stack: group_2) == Lands
    as "a third caster's cast lands beside the others'"
  assert verdict(
      casts: [charged, discharge],
      caster: 1,
      spell: 41_886,
      stack: group_2,
    )
    == Lands
    as "a spell of the group the caster does not hold lands"
  // A spell with no group (group 0, cap 0) and group 544 (type 5, cap 0) keep the same.
  let none = Stack(group_id: 0, cap: 0, kind: PerCaster, priority: 100)
  let strike =
    caster_cast(
      caster: 1,
      cast_id: 20,
      started: 100,
      spell: 41_886,
      stack: none,
    )
  assert verdict(casts: [strike], caster: 1, spell: 41_886, stack: none)
    == Refreshes(pushed_off: [strike])
    as "a spell with no group is replaced by its own recast"
  assert verdict(casts: [strike], caster: 2, spell: 41_886, stack: none)
    == Lands
    as "and lands beside another caster's"
  let tar =
    lasting.stack_of_group(group_id: 544, cap: 0, type_enum: 5, priority: 100)
  let thick =
    caster_cast(caster: 1, cast_id: 21, started: 100, spell: 23_229, stack: tar)
  assert verdict(casts: [thick], caster: 1, spell: 23_229, stack: tar)
    == Refreshes(pushed_off: [thick])
    as "group 544 of type 5 and cap 0 keeps one cast per spell"
}

pub fn types_2_3_5_6_count_per_caster_test() -> Nil {
  use <- owned_test.run(5000)
  // Gap: the rows name no meaning for types 2, 3, 5 and 6; each counts for each caster like
  // type 1 (`Spell4StackGroup.server_rule`). Real groups: 4 (type 2, cap 1), 44 (type 3,
  // cap 1), 397 (type 2, cap 3), 212 (type 3, cap 10), 2474 (type 6, cap 3) and 544 (type 5,
  // cap 0).
  list.each(
    [
      #(4, 1, 2, 1452),
      #(44, 1, 3, 6312),
      #(397, 3, 2, 31_321),
      #(212, 10, 3, 30_303),
      #(2474, 3, 6, 88_405),
      #(544, 0, 5, 23_229),
    ],
    fn(row) {
      let #(group_id, cap, type_enum, spell) = row
      let stack =
        lasting.stack_of_group(group_id:, cap:, type_enum:, priority: 100)
      let name =
        "group "
        <> int.to_string(group_id)
        <> " of type "
        <> int.to_string(type_enum)
      assert stack.kind == OtherStackType(type_enum:)
        as { name <> " is a type the rule counts per caster, not 0 or 1" }
      let held_by = fn(caster) {
        list.repeat(Nil, int.max(cap, 1))
        |> list.index_map(fn(_, index) {
          let number = index + 1
          caster_cast(
            caster:,
            cast_id: caster * 1000 + number,
            started: number * 100,
            spell:,
            stack:,
          )
        })
      }
      assert verdict(casts: held_by(2), caster: 1, spell:, stack:) == Lands
        as { name <> ": another caster's casts do not count" }
      assert verdict(casts: held_by(1), caster: 1, spell:, stack:)
        == Refreshes(pushed_off: list.take(held_by(1), 1))
        as { name <> ": the caster's own casts at the cap give up the oldest" }
    },
  )
}
