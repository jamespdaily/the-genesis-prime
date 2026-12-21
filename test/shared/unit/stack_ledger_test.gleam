//// The creature's ledger of casts (`genesis_prime/shared/unit/stack_ledger`): the verdict on a
//// new cast of a caster, the ledger it leaves and the casters it pushes off, from the casts
//// every caster holds on the creature. The verdict is `lasting.stack_verdict`, a server rule
//// (`Spell4StackGroup.server_rule`, a marked guess); the ledger adds what only a creature
//// knows: an entry's end time (lazy expiry, no timer), a view's end, and a caster's leave, which
//// keeps an entry of a spell with propertyFlags 0x100 (`outlives_caster`) to its end time
//// (`cast.target_node_end`).

import genesis_prime/data/message/cast_result
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/shared/combat/strike_tell.{
  type StackTell, Declined, Lodged, StackTell,
}
import genesis_prime/shared/spell/lasting.{
  PerCaster, SharedByCasters, Stack, StackedCast,
}
import genesis_prime/shared/unit/stack_ledger.{PushedCast}
import genesis_prime/shared/unit/unit_casts.{EndsAt, UntilRemoved}
import gleam/list
import map/map_support
import tools/owned_test

fn first_caster() -> UnitAddress {
  map_support.address(number: 11)
}

fn second_caster() -> UnitAddress {
  map_support.address(number: 12)
}

/// Group 143 (Fissure): one instance, type 0, counted across casters.
fn fissure(priority priority: Int) -> lasting.Stack {
  Stack(group_id: 143, cap: 1, kind: SharedByCasters, priority:)
}

fn tell(
  cast_id cast_id: Int,
  spell spell: Int,
  stack stack: lasting.Stack,
  started started_ms: Int,
  ends ends: unit_casts.EffectEnd,
) -> StackTell {
  StackTell(
    cast: StackedCast(cast_id:, spell4_id: Spell4Id(spell), stack:, started_ms:),
    outlives_caster: False,
    ends:,
    effect_id: 1,
    groups: [],
  )
}

pub fn stack_ledger_table_test() -> Nil {
  use <- owned_test.run(5000)
  let first = first_caster()
  let second = second_caster()
  let fissure_100 =
    tell(
      cast_id: 10,
      spell: 41_886,
      stack: fissure(priority: 100),
      started: 1000,
      ends: EndsAt(9000),
    )

  // A first cast lands.
  let first_lodged =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: fissure_100,
      now_ms: 1000,
    )
  assert first_lodged.answer == Lodged as "a first cast is lodged"
  assert first_lodged.pushed == [] as "a first cast pushes nothing off"

  // A second caster's cast of a type 0 group at its cap refreshes and names the first's cast.
  let second_cast =
    tell(
      cast_id: 20,
      spell: 41_886,
      stack: fissure(priority: 100),
      started: 2000,
      ends: EndsAt(10_000),
    )
  let refreshed =
    stack_ledger.lodge(
      ledger: first_lodged.ledger,
      caster: second,
      stack: second_cast,
      now_ms: 2000,
    )
  assert refreshed.answer == Lodged as "a refreshing cast is lodged"
  assert refreshed.pushed == [PushedCast(caster: first, cast_ids: [10])]
    as "a second caster's cast of a full type 0 group names the first caster's cast"
  assert refreshed.ledger
    == stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: second,
      stack: second_cast,
      now_ms: 2000,
    ).ledger
    as "the pushed cast's entry is gone and the new one stands"

  // A stronger holder refuses with 148 and the ledger stays.
  let strong =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: tell(
        cast_id: 10,
        spell: 41_886,
        stack: fissure(priority: 200),
        started: 1000,
        ends: EndsAt(9000),
      ),
      now_ms: 1000,
    )
  let weak =
    stack_ledger.lodge(
      ledger: strong.ledger,
      caster: second,
      stack: second_cast,
      now_ms: 2000,
    )
  assert weak.answer
    == Declined(result: cast_result.StackingTargetHasMorePowerfulSpells)
    as "a cast weaker than another caster's holder is refused with 148"
  assert weak.pushed == [] as "a refused cast pushes nothing off"
  assert weak.ledger == strong.ledger as "a refused cast is not lodged"

  // A tie with the caster's own cast refuses with 149.
  let roomy = Stack(group_id: 143, cap: 2, kind: SharedByCasters, priority: 200)
  let both =
    stack_ledger.lodge(
      ledger: stack_ledger.lodge(
        ledger: stack_ledger.new(),
        caster: first,
        stack: tell(
          cast_id: 10,
          spell: 41_886,
          stack: roomy,
          started: 1000,
          ends: EndsAt(9000),
        ),
        now_ms: 1000,
      ).ledger,
      caster: second,
      stack: tell(
        cast_id: 20,
        spell: 41_886,
        stack: roomy,
        started: 1500,
        ends: EndsAt(9000),
      ),
      now_ms: 1500,
    )
  assert both.answer == Lodged as "two casts of equal priority fit a cap of 2"
  let own_tie =
    stack_ledger.lodge(
      ledger: both.ledger,
      caster: first,
      stack: tell(
        cast_id: 30,
        spell: 41_886,
        stack: Stack(..roomy, priority: 100),
        started: 2000,
        ends: EndsAt(9000),
      ),
      now_ms: 2000,
    )
  assert own_tie.answer
    == Declined(result: cast_result.StackingCasterHasMorePowerfulSpells)
    as "a tie between the caster's own and another's strongest cast refuses with 149"

  // The same cast lodged twice (a later go of one cast) takes the later end, keeps its start,
  // and changes no verdict.
  let later_go =
    stack_ledger.lodge(
      ledger: first_lodged.ledger,
      caster: first,
      stack: StackTell(
        ..fissure_100,
        cast: StackedCast(..fissure_100.cast, started_ms: 3000),
        ends: EndsAt(12_000),
      ),
      now_ms: 3000,
    )
  assert later_go.answer == Lodged as "a later go of one cast answers Lodged"
  assert later_go.pushed == [] as "a later go of one cast pushes nothing off"
  assert later_go.ledger
    == stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: StackTell(..fissure_100, ends: EndsAt(12_000)),
      now_ms: 1000,
    ).ledger
    as "the entry takes the later end and keeps its start"
  assert stack_ledger.lodge(
      ledger: later_go.ledger,
      caster: second,
      stack: second_cast,
      now_ms: 4000,
    ).pushed
    == [PushedCast(caster: first, cast_ids: [10])]
    as "the cast lodged twice counts once against the group"

  // A type 1 group counts per caster: two casters both land, a caster's second pushes its first.
  let per_caster = Stack(group_id: 7, cap: 1, kind: PerCaster, priority: 100)
  let held =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: tell(
        cast_id: 10,
        spell: 5,
        stack: per_caster,
        started: 1000,
        ends: EndsAt(9000),
      ),
      now_ms: 1000,
    )
  let other_caster =
    stack_ledger.lodge(
      ledger: held.ledger,
      caster: second,
      stack: tell(
        cast_id: 20,
        spell: 5,
        stack: per_caster,
        started: 1500,
        ends: EndsAt(9000),
      ),
      now_ms: 1500,
    )
  assert other_caster.answer == Lodged
    as "another caster's cast of a type 1 group lands"
  assert other_caster.pushed == []
    as "a type 1 group counts per caster, so it pushes nothing off"
  assert stack_ledger.lodge(
      ledger: other_caster.ledger,
      caster: first,
      stack: tell(
        cast_id: 30,
        spell: 5,
        stack: per_caster,
        started: 2000,
        ends: EndsAt(9000),
      ),
      now_ms: 2000,
    ).pushed
    == [PushedCast(caster: first, cast_ids: [10])]
    as "a caster's own second cast of a type 1 group pushes its first off"

  // A cap of 0 keeps one cast per spell and caster.
  let no_cap = Stack(group_id: 2, cap: 0, kind: PerCaster, priority: 100)
  let charged =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: tell(
        cast_id: 10,
        spell: 34_718,
        stack: no_cap,
        started: 1000,
        ends: EndsAt(9000),
      ),
      now_ms: 1000,
    )
  assert stack_ledger.lodge(
      ledger: charged.ledger,
      caster: first,
      stack: tell(
        cast_id: 11,
        spell: 34_718,
        stack: no_cap,
        started: 2000,
        ends: EndsAt(9000),
      ),
      now_ms: 2000,
    ).pushed
    == [PushedCast(caster: first, cast_ids: [10])]
    as "a cap of 0 keeps one cast of a spell per caster"
  assert stack_ledger.lodge(
      ledger: charged.ledger,
      caster: first,
      stack: tell(
        cast_id: 12,
        spell: 99,
        stack: no_cap,
        started: 2000,
        ends: EndsAt(9000),
      ),
      now_ms: 2000,
    ).pushed
    == []
    as "a cap of 0 lets another spell of the group stand"

  // An entry past its end time is not counted, and is dropped from the ledger.
  let short =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: StackTell(..fissure_100, ends: EndsAt(2000)),
      now_ms: 1000,
    )
  let at_its_end =
    stack_ledger.lodge(
      ledger: short.ledger,
      caster: second,
      stack: second_cast,
      now_ms: 2000,
    )
  assert at_its_end.pushed == []
    as "an entry whose end time has come is not counted"
  assert at_its_end.ledger
    == stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: second,
      stack: second_cast,
      now_ms: 2000,
    ).ledger
    as "an entry past its end time is dropped"
  assert stack_ledger.lodge(
      ledger: short.ledger,
      caster: second,
      stack: second_cast,
      now_ms: 1999,
    ).pushed
    == [PushedCast(caster: first, cast_ids: [10])]
    as "an entry before its end time is counted"

  // A view end drops its entry, and one for a cast with no entry changes nothing.
  let ended =
    stack_ledger.view_ended(
      ledger: first_lodged.ledger,
      caster: first,
      cast_id: 10,
    )
  assert stack_ledger.lodge(
      ledger: ended,
      caster: second,
      stack: second_cast,
      now_ms: 2000,
    ).pushed
    == []
    as "a cast whose view ended is no longer counted"
  assert stack_ledger.view_ended(
      ledger: first_lodged.ledger,
      caster: first,
      cast_id: 99,
    )
    == first_lodged.ledger
    as "a view end for a cast with no entry changes nothing"
  assert stack_ledger.view_ended(
      ledger: first_lodged.ledger,
      caster: second,
      cast_id: 10,
    )
    == first_lodged.ledger
    as "a view end names its caster: another caster's cast of that id is not dropped"

  // A caster's leave drops its entries except one that outlives its caster and has an end time.
  let roomy_group = Stack(group_id: 9, cap: 5, kind: PerCaster, priority: 100)
  let ordinary =
    tell(
      cast_id: 1,
      spell: 1,
      stack: roomy_group,
      started: 100,
      ends: EndsAt(9000),
    )
  let outliving =
    StackTell(
      ..tell(
        cast_id: 2,
        spell: 2,
        stack: roomy_group,
        started: 200,
        ends: EndsAt(9000),
      ),
      outlives_caster: True,
    )
  let outliving_until_removed =
    StackTell(
      ..tell(
        cast_id: 3,
        spell: 3,
        stack: roomy_group,
        started: 300,
        ends: UntilRemoved,
      ),
      outlives_caster: True,
    )
  let others =
    tell(
      cast_id: 4,
      spell: 4,
      stack: roomy_group,
      started: 400,
      ends: EndsAt(9000),
    )
  let crowded =
    lodge_all([
      #(first, ordinary),
      #(first, outliving),
      #(first, outliving_until_removed),
      #(second, others),
    ])
  let left = stack_ledger.caster_gone(ledger: crowded, caster: first)
  assert left == lodge_all([#(first, outliving), #(second, others)])
    as "a leave keeps the spell that outlives its caster to its end time and the other casters' casts, and drops the rest"

  // An until-removed entry stays until the caster's leave.
  let until_removed =
    stack_ledger.lodge(
      ledger: stack_ledger.new(),
      caster: first,
      stack: StackTell(..fissure_100, ends: UntilRemoved),
      now_ms: 1000,
    )
  assert stack_ledger.lodge(
      ledger: until_removed.ledger,
      caster: second,
      stack: second_cast,
      now_ms: 1_000_000_000,
    ).pushed
    == [PushedCast(caster: first, cast_ids: [10])]
    as "an entry with no end time counts however late"
  assert stack_ledger.lodge(
      ledger: stack_ledger.caster_gone(
        ledger: until_removed.ledger,
        caster: first,
      ),
      caster: second,
      stack: second_cast,
      now_ms: 1_000_000_000,
    ).pushed
    == []
    as "an until-removed entry is dropped at its caster's leave"
}

/// A ledger holding these casts, lodged in order at the time 0.
fn lodge_all(casts: List(#(UnitAddress, StackTell))) -> stack_ledger.Ledger {
  list.fold(casts, stack_ledger.new(), fn(ledger, cast) {
    stack_ledger.lodge(ledger:, caster: cast.0, stack: cast.1, now_ms: 0).ledger
  })
}
