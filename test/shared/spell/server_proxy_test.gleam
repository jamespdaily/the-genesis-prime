//// The server's Proxies (`genesis_prime/shared/spell/server_proxy`): the row of the server_proxy
//// table turned into a Proxy of the ability's tree, and every way a row is refused.
//// Expected values come from these places, each named at its assertion:
//// - The client's rows: `Spell4.42148` (95337: +15 of vital 6 behind prerequisite 903),
////   Pulse Blast 42276 (gos at 0 and 1250 ms, SpellPhase 5390 and 5391; Proxy 95881 to
////   37302 at its second go), the damage spell 37302 (gos at 0, 1, 2 and 3 ms,
////   SpellPhase 2820 to 2823) and Telekinetic Strike 32893 (one go, a Proxy to 30900 aimed
////   at the area).
//// - Migration 0018's seed row (26468, go 1, 42148), a server choice.
//// - The content refusal pattern (`genesis_prime/data/content/refusal`): a table, a key and a rule.

import genesis_prime/data/content/refusal.{type Refusal, Refusal, RowName}
import genesis_prime/data/table/id.{Spell4BaseId}
import genesis_prime/data/table/loader/store
import genesis_prime/shared/spell/server_proxy.{Row}
import genesis_prime/shared/spell/spell_plan.{type Plans, type Spell}
import gleam/dict
import gleam/list
import gleam/option.{None}
import gleam/result
import gleam/string
import support/content_support
import support/database_support
import support/fixture_tables
import support/planted_table.{Integer}
import support/spell_tables
import tools/owned_test

/// The seed row.
fn seed() -> server_proxy.Row {
  spell_tables.volatility_row()
}

/// The Pulse Blast tree of these plans.
fn pulse_blast(plans: Plans) -> Spell {
  let assert Ok(spell) = spell_plan.in_plans(plans:, base: Spell4BaseId(26_468))
    as "the plans hold Pulse Blast"
  spell
}

/// The only Proxy of the Pulse Blast tree, which starts the damage spell 37302.
fn striking_proxy(plans: Plans) -> spell_plan.Proxy {
  let assert [proxy] =
    spell_plan.payloads(spell: pulse_blast(plans), as_kind: spell_plan.as_proxy)
    as "Pulse Blast has one Proxy, 95881 to 37302"
  proxy
}

/// The plans of the tables with the rows selected and planted, or the refusals.
fn planted_on(
  tables tables: store.Tables,
  rows rows: List(server_proxy.Row),
) -> Result(Plans, List(Refusal)) {
  let assert Ok(plans) = spell_plan.build(tables:)
    as "the fixture's rows build the plans"
  server_proxy.select(rows:, tables:, plans:)
  |> result.map(fn(proxies) { server_proxy.planted_into(plans:, proxies:) })
}

/// The same on the client's rows.
fn planted_by(
  rows rows: List(server_proxy.Row),
) -> Result(Plans, List(Refusal)) {
  planted_on(tables: fixture_tables.shared(), rows:)
}

// ---- 1 ----

pub fn the_seed_row_plants_42148_into_the_damage_spell_at_its_last_go_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(plans) = planted_by(rows: [seed()])
  let host = striking_proxy(plans)
  assert host.spell.spell4_id == id.Spell4Id(37_302)
    && host.phase_flags == 2
    && host.delay_ms == 0
    as "Pulse Blast's own Proxy 95881 to 37302 is as the client's rows have it (phaseFlags 2)"
  let assert [planted] =
    spell_plan.payloads(spell: host.spell, as_kind: spell_plan.as_proxy)
    as "the damage spell holds only the server's Proxy: 37302 has no Proxy of its own"
  assert planted.spell.spell4_id == id.Spell4Id(42_148)
    as "the spell the row names"
  assert planted.phase_flags == 8
    as "37302 goes four times, 1 ms apart (SpellPhase 2820 to 2823), so its last go is phase 3, bit 8"
  assert planted.delay_ms == 0 && planted.condition == spell_plan.Always
    as "a Proxy of the server's starts at once, with no gate of its own"
  assert planted.target == spell_plan.OnCaster
    as "42148 is cast on the caster: 95337 aims at it (targetFlags 1)"
  let assert [gain] =
    spell_plan.payloads(spell: planted.spell, as_kind: spell_plan.as_gain)
    as "42148's one effect 95337 is a gain"
  let assert spell_plan.Gain(
    gift: spell_plan.SlotPoints(slot: 1, points: 15),
    condition: spell_plan.GatedOnCaster(..),
    ..,
  ) = gain
    as "+15 of vital 6, which is slot 1, behind prerequisite 903 (Spell4Effects 95337)"
  Nil
}

pub fn a_go_that_starts_no_spell_at_once_takes_the_proxy_itself_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [Row(spell4_base_id: 19_102, phase: 0, spell4_id: 42_148)]
  let assert Ok(plans) = planted_by(rows:)
  let assert Ok(strike) =
    spell_plan.in_plans(plans:, base: Spell4BaseId(19_102))
    as "the plans hold Telekinetic Strike"
  let assert Ok(planted) =
    list.last(spell_plan.payloads(spell: strike, as_kind: spell_plan.as_proxy))
    as "the ability holds a Proxy after its own"
  assert planted.spell.spell4_id == id.Spell4Id(42_148)
    && planted.phase_flags == 1
    as "Telekinetic Strike's only Proxy is aimed at the area, so no spell starts at once on the caster: the Proxy is the ability's own, at its go 0"
  assert list.length(spell_plan.payloads(
      spell: strike,
      as_kind: spell_plan.as_proxy,
    ))
    == 2
    as "the ability's own Proxy 62204 stays"
}

pub fn a_periodic_proxy_on_the_caster_is_never_the_host_of_a_server_proxy_test() -> Nil {
  use <- owned_test.run(60_000)
  // No planned ability holds a periodic Proxy of its own that starts at a go with no gate, so
  // the test adds one to Pulse Blast: a copy of its Proxy 95881 (go 1, to 37302) that names
  // Telekinetic Strike's child 30900 in dataBits01, ticks every 1000 ms for 5000 ms, and
  // sorts before 95881.
  use tables <- fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 95_881,
    id: 95_880,
    with: [
      #("dataBits00", Integer(0)),
      #("dataBits01", Integer(30_900)),
      #("tickTime", Integer(1000)),
      #("durationTime", Integer(5000)),
    ],
  )
  let assert Ok(plans) = planted_on(tables:, rows: [seed()])
  let proxies =
    spell_plan.payloads(spell: pulse_blast(plans), as_kind: spell_plan.as_proxy)
  let assert [periodic, striking] = proxies
    as "Pulse Blast holds the added periodic Proxy and its own 95881"
  assert periodic.spell.spell4_id == id.Spell4Id(30_900)
    && periodic.period != None
    && periodic.delay_ms == 0
    && periodic.condition == spell_plan.Always
    && periodic.target == spell_plan.OnCaster
    as "the added row reads as a periodic Proxy on the caster with no gate and no delay, which a once Proxy of that shape would host"
  assert striking.spell.spell4_id == id.Spell4Id(37_302)
  assert !list.any(
    spell_plan.payloads(spell: periodic.spell, as_kind: spell_plan.as_proxy),
    fn(proxy) { proxy.spell.spell4_id == id.Spell4Id(42_148) },
  )
    as "the periodic Proxy starts its spell at each tick, so the server's Proxy is not planted into it"
  assert list.map(
      spell_plan.payloads(spell: striking.spell, as_kind: spell_plan.as_proxy),
      fn(proxy) { proxy.spell.spell4_id },
    )
    == [id.Spell4Id(42_148)]
    as "the server's Proxy goes into 37302, the spell the go starts once"
}

pub fn a_base_with_no_row_keeps_its_tree_test() -> Nil {
  use <- owned_test.run(60_000)
  let assert Ok(planted) = planted_by(rows: [seed()])
  let assert Ok(untouched) = planted_by(rows: [])
  assert dict.get(planted, 19_102) == dict.get(untouched, 19_102)
    as "a base no row names is the client's tree"
  assert dict.get(planted, 26_468) != dict.get(untouched, 26_468)
    as "the base the row names holds the Proxy"
}

// ---- an added cast on an ability learned after level 1 ----

/// Ricochet's row: base 25626, go 0, the gain 35741.
fn ricochet_row() -> server_proxy.Row {
  Row(spell4_base_id: 25_626, phase: 0, spell4_id: 35_741)
}

/// Ricochet's plan of the tier with the server's Proxies of these plans' rows planted.
fn ricochet_at(tier tier: Int) -> Spell {
  let tables = fixture_tables.shared()
  let assert Ok(proxies) =
    server_proxy.select(
      rows: [seed(), ricochet_row()],
      tables:,
      plans: spell_plan.plans_with_later(tables:),
    )
    as "both rows select"
  let plans =
    server_proxy.planted_into(
      plans: spell_tables.plans_held(tables:, held: [#(25_626, tier)]),
      proxies:,
    )
  let assert Ok(spell) = spell_plan.in_plans(plans:, base: Spell4BaseId(25_626))
    as "the plans hold Ricochet"
  spell
}

/// The spells the Proxies of the spell start.
fn started(spell spell: Spell) -> List(Int) {
  spell_plan.payloads(spell:, as_kind: spell_plan.as_proxy)
  |> list.map(fn(proxy) { proxy.spell.spell4_id.value })
}

pub fn the_host_of_an_added_cast_is_a_spell_that_strikes_test() -> Nil {
  use <- owned_test.run(60_000)
  let tier_9 = ricochet_at(tier: 9)
  assert started(tier_9) == [54_848, 78_138, 35_741]
    as "Ricochet tier 9 takes the cast itself, after its bounce (130644) and its buff (134600)"
  let assert Ok(buff) =
    list.find(
      spell_plan.payloads(spell: tier_9, as_kind: spell_plan.as_proxy),
      fn(proxy) { proxy.spell.spell4_id.value == 78_138 },
    )
    as "tier 9 starts its buff"
  assert started(buff.spell) == []
    as "78138 strikes nobody (its rows 204774 to 204776 name no damage), so it hosts no added cast"
  let tables = fixture_tables.shared()
  let assert Ok(proxies) =
    server_proxy.select(
      rows: [seed(), ricochet_row()],
      tables:,
      plans: spell_plan.plans_with_later(tables:),
    )
    as "both rows select"
  let pulse =
    server_proxy.planted_into(
      plans: spell_plan.plans_with_later(tables:),
      proxies:,
    )
  assert started(striking_proxy(pulse).spell) == [42_148]
    as "Pulse Blast's added cast stays in the damage spell 37302, which strikes"
}

pub fn an_ability_learned_after_level_1_takes_an_added_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  // Ricochet is learned at level 20 (SpellLevel 1201).
  list.each([1, 2, 3, 4, 5, 6, 7, 8, 9], fn(tier) {
    let spell = ricochet_at(tier:)
    assert list.last(started(spell)) == Ok(35_741)
      as "every tier's cast starts the gain"
  })
  // The content load checks the row against the same plans.
  let database = database_support.new_database(on: database_support.shared())
  content_support.change(
    database:,
    sql: "insert into server_proxy (spell4_base_id, phase, spell4_id, source) values (25626, 0, 35741, 'server_choice') on conflict do nothing",
  )
  let #(loaded, _) = content_support.load(database:)
  assert loaded == Ok(Nil)
    as "the load takes a row on an ability learned after level 1"
}

// ---- 10, 11, 12 ----

fn refused_on(
  tables tables: store.Tables,
  rows rows: List(server_proxy.Row),
) -> List(Refusal) {
  let assert Error(refusals) = planted_on(tables:, rows:)
    as "the rows are refused"
  refusals
}

fn refused_by(rows rows: List(server_proxy.Row)) -> List(Refusal) {
  refused_on(tables: fixture_tables.shared(), rows:)
}

fn keys_of(refusals: List(Refusal)) -> List(String) {
  list.map(refusals, fn(refused) {
    let assert Refusal(table: "server_proxy", row: RowName(name), ..) = refused
      as "a server_proxy row is refused by its key"
    name
  })
}

pub fn a_row_whose_base_has_no_plan_is_refused_naming_the_table_and_the_key_test() -> Nil {
  use <- owned_test.run(60_000)
  let refusals =
    refused_by(rows: [Row(spell4_base_id: 99_999, phase: 0, spell4_id: 42_148)])
  assert keys_of(refusals) == ["99999 0 42148"]
  let assert [Refusal(rule:, ..)] = refusals
  assert string.contains(rule, "no plan")
    as "a base that is not a level-1 ability or an innate has no plan (spell_plan `Plans`)"
}

pub fn a_row_whose_phase_is_not_a_go_of_the_plan_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let refusals =
    refused_by(rows: [
      Row(spell4_base_id: 26_468, phase: 2, spell4_id: 42_148),
      Row(spell4_base_id: 26_468, phase: -1, spell4_id: 42_148),
    ])
  assert keys_of(refusals) == ["26468 2 42148", "26468 -1 42148"]
    as "Pulse Blast goes at 0 and 1250 ms (SpellPhase 5390 and 5391): phase 2 and phase -1 are no go"
  let assert [Refusal(rule:, ..), ..] = refusals
  assert string.contains(rule, "which goes 2 times")
}

pub fn a_row_whose_spell_has_no_row_or_whose_tree_fails_is_refused_with_the_plans_reason_test() -> Nil {
  use <- owned_test.run(60_000)
  let missing =
    refused_by(rows: [Row(spell4_base_id: 26_468, phase: 1, spell4_id: 99_999)])
  let assert [Refusal(rule: missing_rule, ..)] = missing
  assert string.contains(missing_rule, "the table Spell4 has no row 99999")
    as "the plan's own reason for a Spell4 the tables lack (spell_plan `NoRow`)"
  // Edge cases no client row holds: a gain of 42148 aimed at another unit, and a
  // spell of 42148 that leads back to Pulse Blast. Each is a copy of 42148's own
  // effect 95337 with the cells that make the case.
  fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 95_337,
    id: 95_338,
    with: [#("targetFlags", Integer(4))],
    body: fn(tables) {
      let failed = refused_on(tables:, rows: [seed()])
      let assert [Refusal(rule: failed_rule, ..)] = failed
      assert string.contains(failed_rule, "VitalModifier effect 95338")
        && string.contains(failed_rule, "only one aimed at the caster is read")
        as "a gain aimed at another unit is not read, for the plan's own reason (spell_plan `GainAimNotRead`)"
    },
  )
  fixture_tables.added(
    table: "Spell4Effects",
    copy_of: 95_337,
    id: 95_339,
    with: [
      #("effectType", Integer(26)),
      #("dataBits00", Integer(42_276)),
    ],
    body: fn(tables) {
      let cycle = refused_on(tables:, rows: [seed()])
      let assert [Refusal(rule: cycle_rule, ..)] = cycle
      assert string.contains(cycle_rule, "42276 -> 37302 -> 42148 -> 42276")
        as "a spell that leads back to the ability fails as a cycle, the chain running through the spell that strikes"
    },
  )
}

pub fn every_refused_row_is_named_together_test() -> Nil {
  use <- owned_test.run(60_000)
  let refusals =
    refused_by(rows: [
      Row(spell4_base_id: 99_999, phase: 0, spell4_id: 42_148),
      seed(),
      Row(spell4_base_id: 26_468, phase: 7, spell4_id: 42_148),
    ])
  assert keys_of(refusals) == ["99999 0 42148", "26468 7 42148"]
    as "the good row is not named; both bad rows are, in the order of the rows"
}
