//// The target prerequisites of types 15, 59 and 129 on a creature, answered from its ledger of
//// casts (`genesis_prime/shared/unit/stack_ledger`, `prerequisite.of_creature`). Expected values
//// come from these places.
//// - `Prerequisite.prerequisiteTypeId.15` (`0x1404a4ec0`): the unit is the target of a live cast
////   of the Spell4 the value names; comparison 1 passes when one is found, 2 when none is, any
////   other fails; the objectId is not read, so a cast of any caster counts.
//// - `Prerequisite.prerequisiteTypeId.59` (`0x1404a4f60`): the sum of the instance counts of the
////   casts of the Spell4 the objectId names that hold a node on the unit, over every caster,
////   against the value by `0x1404a2090` (comparisons 1 to 6 as unsigned 32-bit numbers).
//// - `Prerequisite.prerequisiteTypeId.129` (`0x140561d80`): the unit is under a cast whose
////   spell is in the spell group the objectId names; group 0 matches none.
//// - The go sends instance count 1 for the node of every cast (`opcode.0x7f4.instance_count`,
////   `unit/cast/frame`), which is the count an entry lists: a marked guess until a cast makes
////   a node of a higher count.
//// - Spell4 41886 is Fissure (stack group 143, `table_rows -- Spell4 41886`); Spell4 40838 is in
////   group 313 (Spell4GroupList 845).

import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/strike_tell.{type StackTell, StackTell}
import genesis_prime/shared/quest/prerequisite.{type Verdict, Fails, Passes}
import genesis_prime/shared/spell/lasting.{
  type Held, Held, SharedByCasters, Stack, StackedCast,
}
import genesis_prime/shared/unit/stack_ledger.{type Ledger}
import genesis_prime/shared/unit/unit_casts.{EndsAt, UntilRemoved}
import gleam/list
import map/map_support
import shared/quest/prerequisite_support as support
import support/ledger_support
import tools/owned_test

const fissure_spell = 41_886

const other_spell = 40_838

fn first_caster() -> UnitAddress {
  map_support.address(number: 11)
}

fn second_caster() -> UnitAddress {
  map_support.address(number: 12)
}

/// The node of the cast `cast_id` of this spell, in a group of its own with room for ten casts
/// of any caster, so no cast pushes another off; it runs from 1000 to `ends`.
fn node(
  cast_id cast_id: Int,
  spell spell: Int,
  groups groups: List(Int),
  ends ends: unit_casts.EffectEnd,
) -> StackTell {
  StackTell(
    cast: StackedCast(
      cast_id:,
      spell4_id: Spell4Id(spell),
      stack: Stack(
        group_id: spell,
        cap: 10,
        kind: SharedByCasters,
        priority: 100,
      ),
      started_ms: 1000,
    ),
    outlives_caster: False,
    ends:,
    effect_id: 1,
    groups:,
  )
}

/// The verdict of one condition on the creature whose ledger this is at `now_ms`.
fn verdict(
  condition condition: #(Int, Int, Int, Int),
  ledger ledger: Ledger,
  now_ms now_ms: Int,
) -> Verdict {
  support.verdict(condition:, subject: subject_of(ledger:, now_ms:))
}

fn subject_of(
  ledger ledger: Ledger,
  now_ms now_ms: Int,
) -> prerequisite.Subject {
  prerequisite.of_creature(
    facts: prerequisite.CreatureFacts(
      ..support.creature_facts(),
      under: stack_ledger.held(ledger:, now_ms:),
    ),
  )
}

pub fn a_creature_under_a_cast_of_the_spell_passes_type_15_equal_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(condition: #(15, 1, 0, fissure_spell), ledger:, now_ms: 2000)
    == Passes
    as "comparison 1 finds a live cast of the spell the value names"
  assert verdict(condition: #(15, 2, 0, fissure_spell), ledger:, now_ms: 2000)
    == Fails
    as "comparison 2 wants none"
}

pub fn a_creature_under_no_cast_of_the_spell_passes_type_15_not_equal_and_fails_equal_test() -> Nil {
  use <- owned_test.run(5000)
  let other_only =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: other_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(
      condition: #(15, 2, 0, fissure_spell),
      ledger: other_only,
      now_ms: 2000,
    )
    == Passes
    as "a cast of another spell is no cast of this one: comparison 2 passes"
  assert verdict(
      condition: #(15, 1, 0, fissure_spell),
      ledger: other_only,
      now_ms: 2000,
    )
    == Fails
  let both =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: other_spell, groups: [], ends: EndsAt(9000)),
      ),
      #(
        first_caster(),
        node(cast_id: 2, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(
      condition: #(15, 1, 0, fissure_spell),
      ledger: both,
      now_ms: 2000,
    )
    == Passes
    as "the same creature under a cast of the spell passes comparison 1"
  assert verdict(
      condition: #(15, 2, 0, fissure_spell),
      ledger: both,
      now_ms: 2000,
    )
    == Fails
  assert verdict(
      condition: #(15, 1, 0, fissure_spell),
      ledger: stack_ledger.new(),
      now_ms: 2000,
    )
    == Fails
    as "a creature that holds no cast fails comparison 1"
  assert verdict(
      condition: #(15, 2, 0, fissure_spell),
      ledger: stack_ledger.new(),
      now_ms: 2000,
    )
    == Passes
}

pub fn type_15_counts_a_cast_by_any_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let by_the_second =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        second_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(
      condition: #(15, 1, 0, fissure_spell),
      ledger: by_the_second,
      now_ms: 2000,
    )
    == Passes
    as "the gate's second unit is the strike's caster, the first caster, and the cast is another's: it counts"
  assert verdict(
      condition: #(15, 1, 99, fissure_spell),
      ledger: by_the_second,
      now_ms: 2000,
    )
    == Passes
    as "the objectId is not read"
}

pub fn type_59_sums_the_nodes_of_every_casters_casts_of_the_spell_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
      #(
        second_caster(),
        node(cast_id: 2, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
      #(
        second_caster(),
        node(cast_id: 3, spell: other_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(condition: #(59, 1, fissure_spell, 2), ledger:, now_ms: 2000)
    == Passes
    as "two casters' casts of the spell, one node each, sum to 2, and the other spell's cast is not counted"
  assert verdict(condition: #(59, 1, fissure_spell, 3), ledger:, now_ms: 2000)
    == Fails
  assert verdict(condition: #(59, 1, other_spell, 1), ledger:, now_ms: 2000)
    == Passes
    as "the other spell's own sum is 1"
}

pub fn type_59_compares_unsigned_for_each_of_comparisons_1_to_6_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
      #(
        second_caster(),
        node(cast_id: 2, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  let subject = subject_of(ledger:, now_ms: 2000)
  // The order is: equal, not equal, greater, at least, less, at most.
  assert support.comparisons(
      type_id: 59,
      object_id: fissure_spell,
      value: 2,
      subject:,
    )
    == [Passes, Fails, Fails, Passes, Fails, Passes]
    as "a sum of 2 against 2"
  assert support.comparisons(
      type_id: 59,
      object_id: fissure_spell,
      value: 3,
      subject:,
    )
    == [Fails, Passes, Fails, Fails, Passes, Passes]
    as "a sum of 2 against 3"
  assert support.comparisons(
      type_id: 59,
      object_id: fissure_spell,
      value: 1,
      subject:,
    )
    == [Fails, Passes, Passes, Passes, Fails, Fails]
    as "a sum of 2 against 1"
  assert support.comparisons(
      type_id: 59,
      object_id: fissure_spell,
      value: 4_294_967_295,
      subject:,
    )
    == [Fails, Passes, Fails, Fails, Passes, Passes]
    as "a value of 2^32 - 1 is read as unsigned, so it is above a sum of 2 (0x1404a2090)"
}

pub fn type_59_with_no_cast_reads_0_test() -> Nil {
  use <- owned_test.run(5000)
  let none = subject_of(ledger: stack_ledger.new(), now_ms: 2000)
  assert support.verdict(condition: #(59, 1, fissure_spell, 0), subject: none)
    == Passes
    as "the sum over no cast is 0"
  assert support.verdict(condition: #(59, 5, fissure_spell, 1), subject: none)
    == Passes
    as "0 is less than 1"
  let one =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(
      condition: #(59, 1, fissure_spell, 0),
      ledger: one,
      now_ms: 2000,
    )
    == Fails
    as "a creature under one cast reads 1, not 0"
}

pub fn type_129_matches_a_cast_whose_spell_is_in_the_group_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(
          cast_id: 1,
          spell: other_spell,
          groups: [5, 313],
          ends: EndsAt(9000),
        ),
      ),
    ])
  assert verdict(condition: #(129, 1, 313, 0), ledger:, now_ms: 2000) == Passes
    as "40838 is in group 313 (Spell4GroupList 845): comparison 1 finds it"
  assert verdict(condition: #(129, 2, 313, 0), ledger:, now_ms: 2000) == Fails
  assert verdict(condition: #(129, 1, 314, 0), ledger:, now_ms: 2000) == Fails
    as "a group the spell is not in is not matched"
}

pub fn type_129_group_0_matches_no_cast_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(
          cast_id: 1,
          spell: other_spell,
          groups: [0, 313],
          ends: EndsAt(9000),
        ),
      ),
    ])
  assert verdict(condition: #(129, 1, 313, 0), ledger:, now_ms: 2000) == Passes
    as "the group the cast lists is matched"
  assert verdict(condition: #(129, 1, 0, 0), ledger:, now_ms: 2000) == Fails
    as "group 0 matches no cast, whatever groups the cast lists"
  assert verdict(condition: #(129, 2, 0, 0), ledger:, now_ms: 2000) == Passes
}

pub fn type_129_not_equal_passes_when_no_held_spell_is_in_the_group_test() -> Nil {
  use <- owned_test.run(5000)
  let outside =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: other_spell, groups: [5, 6], ends: EndsAt(9000)),
      ),
    ])
  assert verdict(condition: #(129, 2, 313, 0), ledger: outside, now_ms: 2000)
    == Passes
    as "no cast the creature holds is in group 313"
  assert verdict(condition: #(129, 1, 313, 0), ledger: outside, now_ms: 2000)
    == Fails
  let inside =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(
          cast_id: 1,
          spell: other_spell,
          groups: [5, 313],
          ends: EndsAt(9000),
        ),
      ),
    ])
  assert verdict(condition: #(129, 2, 313, 0), ledger: inside, now_ms: 2000)
    == Fails
    as "one cast in group 313 fails comparison 2"
}

pub fn a_ledger_entry_lists_the_groups_its_tell_carries_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(
          cast_id: 1,
          spell: other_spell,
          groups: [5, 313],
          ends: EndsAt(9000),
        ),
      ),
    ])
  assert stack_ledger.held(ledger:, now_ms: 2000)
    == [
      Held(
        spell4_id: Spell4Id(other_spell),
        caster: unit_address.number(first_caster()),
        count: 1,
        groups: [5, 313],
      ),
    ]
    as "the groups the tell lists (the Spell4GroupList join of the cast's spell) are the groups a type 129 reads"
}

pub fn a_ledger_entry_lists_as_one_node_with_count_1_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
      #(
        second_caster(),
        node(cast_id: 2, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  let held = stack_ledger.held(ledger:, now_ms: 2000)
  assert list.map(held, fn(node: Held) { #(node.caster, node.count) })
    == [
      #(unit_address.number(first_caster()), 1),
      #(unit_address.number(second_caster()), 1),
    ]
    as "one node of count 1 for each entry, oldest first, as the go sends the instance count"
}

pub fn a_lapsed_entry_no_longer_counts_test() -> Nil {
  use <- owned_test.run(5000)
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(
        first_caster(),
        node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      ),
    ])
  assert list.length(stack_ledger.held(ledger:, now_ms: 8999)) == 1
    as "an entry counts until its end time"
  assert stack_ledger.held(ledger:, now_ms: 9000) == [] as "and not at it"
  assert verdict(condition: #(15, 2, 0, fissure_spell), ledger:, now_ms: 9000)
    == Passes
    as "a gate read after the end reads the creature as under no cast"
}

pub fn a_replaced_cast_no_longer_counts_test() -> Nil {
  use <- owned_test.run(5000)
  // Group 143 holds one cast of any caster; an equal priority replaces (the ledger's marked guess).
  let group = Stack(group_id: 143, cap: 1, kind: SharedByCasters, priority: 100)
  let first =
    StackTell(
      ..node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000)),
      cast: StackedCast(
        cast_id: 1,
        spell4_id: Spell4Id(fissure_spell),
        stack: group,
        started_ms: 1000,
      ),
    )
  let second =
    StackTell(
      ..first,
      cast: StackedCast(..first.cast, cast_id: 2, started_ms: 1500),
    )
  let after_first =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first_caster(),
      stack: first,
      now_ms: 1000,
    )
  let after_second =
    stack_ledger.lodge(
      ledger: after_first.ledger,
      caster: second_caster(),
      stack: second,
      now_ms: 1500,
    )
  assert after_second.pushed != []
    as "the second cast replaces the first, so the test reads a ledger that dropped one"
  assert stack_ledger.held(ledger: after_second.ledger, now_ms: 2000)
    == [
      Held(
        spell4_id: Spell4Id(fissure_spell),
        caster: unit_address.number(second_caster()),
        count: 1,
        groups: [],
      ),
    ]
    as "only the cast that replaced it counts"
  assert verdict(
      condition: #(59, 1, fissure_spell, 1),
      ledger: after_second.ledger,
      now_ms: 2000,
    )
    == Passes
    as "the group of one holds one node, not two"
}

pub fn an_entry_of_a_gone_caster_counts_only_when_it_outlives_its_caster_test() -> Nil {
  use <- owned_test.run(5000)
  let ordinary =
    node(cast_id: 1, spell: fissure_spell, groups: [], ends: EndsAt(9000))
  let outliving =
    StackTell(
      ..node(cast_id: 2, spell: other_spell, groups: [], ends: EndsAt(9000)),
      outlives_caster: True,
    )
  let outliving_until_removed =
    StackTell(
      ..node(cast_id: 3, spell: 77_132, groups: [], ends: UntilRemoved),
      outlives_caster: True,
    )
  let ledger =
    ledger_support.lodge_all(now_ms: 1000, casts: [
      #(first_caster(), ordinary),
      #(first_caster(), outliving),
      #(first_caster(), outliving_until_removed),
    ])
  assert list.length(stack_ledger.held(ledger:, now_ms: 2000)) == 3
    as "all three count while their caster is there"
  let gone = stack_ledger.caster_gone(ledger:, caster: first_caster())
  assert list.map(stack_ledger.held(ledger: gone, now_ms: 2000), fn(node: Held) {
      node.spell4_id
    })
    == [Spell4Id(other_spell)]
    as "after the caster left only the cast that outlives it, with an end time, counts (propertyFlags 0x100)"
  assert stack_ledger.held(ledger: gone, now_ms: 9000) == []
    as "and it lapses at its end time"
}
