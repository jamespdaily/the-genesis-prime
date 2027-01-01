//// The listed children of an ordinary creature's specials that are cast through their parents
//// (genesis_prime/shared/creature/parent_spell). Expected values are the client's rows, named
//// where they are used. The creature is the Virtual Battle Beast (Creature2 73464).

import genesis_prime/data/table/id.{Creature2Id, Spell4EffectsId}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4_effects
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_attack
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_faction
import genesis_prime/shared/creature/creature_kind.{type Kinds}
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/creature_special
import genesis_prime/shared/creature/parent_spell
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/unit/unit_properties
import gleam/dict
import gleam/list
import gleam/set
import shared/combat/rating_support
import shared/creature/spawn_support
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

const beast = 73_464

const missile_barrage = 46_152

const missile = 58_390

const tri_shot = 39_037

const tri_shot_hit = 74_369

const spore_bomb = 57_626

const spore = 57_659

const mortar_barrage = 51_960

const mortar_circle = 52_010

const mortar = 65_459

/// A child with no parent in the table: its parents draw no shape.
const plasma_barrage = 47_284

/// Each parent's Proxy row: the child, the parent it is cast through, the row, the spell that
/// holds the row and the spell the row starts.
const proxy_rows = [
  #(missile, missile_barrage, 139_878, missile_barrage, missile),
  #(tri_shot_hit, tri_shot, 112_279, tri_shot, tri_shot_hit),
  #(spore, spore_bomb, 167_036, spore_bomb, spore),
  #(mortar, mortar_barrage, 122_851, mortar_circle, mortar),
  #(mortar_circle, mortar_barrage, 122_853, mortar_barrage, mortar_circle),
]

pub fn each_parent_names_its_child_in_a_proxy_row_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each(proxy_rows, fn(row) {
    let #(child, parent, effect_id, holder, named) = row
    let assert Ok(effect) =
      spell4_effects.get(tables, Spell4EffectsId(effect_id))
      as "the fixture holds the Proxy row"
    assert effect.spell_id == holder
      && effect.effect_type == 26
      && spell_plan.proxy_named(tables:, effect:) == named
    assert parent_spell.parent_of(child) == Ok(parent)
      as "the child is cast through the top of its chain"
  })
  assert parent_spell.parent_of(plasma_barrage) == Error(Nil)
}

fn checked(
  tables tables: store.Tables,
  spell4_id spell4_id: Int,
  reading reading: creature_attack.Reading,
) -> Result(Nil, creature_attack.Unevaluated) {
  creature_attack.special_checked(
    tables:,
    sources: spell_plan.sources_of(tables:),
    spell4_id:,
    reading:,
  )
}

pub fn the_four_parents_load_as_kits_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  list.each([missile_barrage, tri_shot, spore_bomb, mortar_barrage], fn(parent) {
    assert parent_spell.reading_of(parent) != creature_attack.Ordinary
    assert checked(
        tables:,
        spell4_id: parent,
        reading: parent_spell.reading_of(parent),
      )
      == Ok(Nil)
  })
}

/// The Spell4 and cooldown of each special the Beast's kind holds.
fn held(kinds kinds: Kinds) -> List(#(Int, Int)) {
  let assert Ok(kind) = dict.get(kinds.by_creature, beast) as "the Beast's kind"
  list.map(kind.specials, fn(special) {
    #(special.spell4_id, special.cooldown_ms)
  })
}

/// The kinds `taken` makes of the same rows.
fn taken(special_rows special_rows: List(creature_special.Row)) -> Kinds {
  let assert Ok(kinds) =
    creature_kind.taken(
      rows: [spawn_support.default_kind_row],
      special_rows:,
      auto_attack_rows: [],
      boss_rows: [],
      no_strike: set.new(),
      tables: character_tables.content_tables(),
    )
    as "the default row is there"
  kinds
}

pub fn a_listed_child_is_cast_through_its_parent_test() -> Nil {
  use <- owned_test.run(60_000)
  let rows = [
    #([missile], [missile_barrage], "the child alone"),
    #([missile, missile_barrage], [missile_barrage], "child and parent"),
    #([mortar_circle, mortar], [mortar_barrage], "both children of one chain"),
    #([missile_barrage], [missile_barrage], "a parent listed alone"),
    #(
      [mortar, plasma_barrage, mortar_circle],
      [mortar_barrage, plasma_barrage],
      "the one special stands at the first one's place",
    ),
    #([plasma_barrage], [plasma_barrage], "a child with no pair"),
  ]
  list.each(rows, fn(row) {
    let #(listed, cast, why) = row
    let special_rows =
      spawn_support.stored_specials(creature_id: beast, spell4_ids: listed)
    let loaded = spawn_support.loaded_kinds(special_rows:)
    list.each([loaded, taken(special_rows:)], fn(kinds) {
      assert list.map(held(kinds:), fn(special) { special.0 }) == cast as why
      let assert Ok(kind) = dict.get(kinds.by_creature, beast)
      list.each(kind.specials, fn(special) {
        assert { special.reading == creature_attack.Ordinary }
          == { special.spell4_id == plasma_barrage }
          as why
      })
    })
  })
}

pub fn an_exchanged_special_waits_its_parents_cooldown_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 51960 `spellCoolDown` 5000; 46152's is 0, so the row's value is kept.
  let rows = [
    #(mortar, 10_000, #(mortar_barrage, 5000)),
    #(missile, 10_000, #(missile_barrage, 10_000)),
    #(missile, 12_000, #(missile_barrage, 12_000)),
  ]
  list.each(rows, fn(row) {
    let #(child, cooldown_ms, cast) = row
    let kinds =
      spawn_support.loaded_kinds(special_rows: [
        creature_special.Row(
          creature_id: beast,
          spell4_id: child,
          order_index: 0,
          cooldown_ms:,
        ),
      ])
    assert held(kinds:) == [cast]
  })
}

/// The Beast as the load builds it from the one stored special `spell4_id`.
fn beast_with(spell4_id spell4_id: Int) -> Spawn {
  spawn_support.summoned_with(
    number: 1,
    creature_id: beast,
    kinds: spawn_support.loaded_kinds(
      special_rows: spawn_support.stored_specials(
        creature_id: beast,
        spell4_ids: [spell4_id],
      ),
    ),
  )
}

/// The attack of the Beast's one special.
fn special_of(spawn spawn: Spawn) -> creature_combat.Attack {
  let assert [special] = spawn.combat.specials as "one special"
  special.attack
}

/// Each child the attack starts: the time of the go that starts it and its attack.
fn children_of(
  attack attack: creature_combat.Attack,
) -> List(#(Int, creature_combat.Attack)) {
  list.flat_map(creature_combat.gos_of(cast: attack.cast), fn(go) {
    list.map(go.starts, fn(child) { #(go.at_ms, child.attack) })
  })
}

fn starts_of(attack attack: creature_combat.Attack) -> List(#(Int, Int)) {
  list.map(children_of(attack:), fn(child) {
    #(child.0, { child.1 }.spell4_id.value)
  })
}

pub fn each_parent_starts_its_child_at_the_go_its_row_names_test() -> Nil {
  use <- owned_test.run(60_000)
  // The Proxy rows' phaseFlags over the parents' summed SpellPhase delays.
  let rows = [
    #(missile, missile_barrage, [#(1100, missile)]),
    #(tri_shot_hit, tri_shot, [#(1733, tri_shot_hit)]),
    #(spore, spore_bomb, [#(2000, spore)]),
    #(mortar, mortar_barrage, [#(700, mortar_circle), #(1500, mortar_circle)]),
  ]
  list.each(rows, fn(row) {
    let #(child, parent, starts) = row
    let attack = special_of(beast_with(child))
    assert attack.spell4_id.value == parent
    assert starts_of(attack:) == starts
  })
  let assert [#(_, circle), ..] =
    children_of(attack: special_of(beast_with(mortar)))
    as "the parent starts the circle"
  assert starts_of(attack: circle) == [#(500, mortar)]
    as "the circle starts the mortar"
}

pub fn a_chain_deeper_than_two_or_in_a_circle_is_refused_test() -> Nil {
  use <- owned_test.run(60_000)
  let reading = parent_spell.reading_of(mortar_barrage)
  let refused = fn(named: Int) {
    use tables <- fixture_tables.changed(
      table: "Spell4Effects",
      id: 122_851,
      with: [#("dataBits00", Integer(named))],
    )
    checked(tables:, spell4_id: mortar_barrage, reading:)
  }
  // 122853 (51960) starts 52010, whose row 122851 is changed to start another spell.
  let through_the_circle = fn(too_deep: Int) {
    Error(creature_attack.ProxyNotCast(
      spell4_effects_id: 122_853,
      why: creature_attack.ChildNotTaken(
        spell4_id: mortar_circle,
        error: creature_attack.ProxyNotCast(
          spell4_effects_id: 122_851,
          why: creature_attack.ChildStartsChild(spell4_effects_id: too_deep),
        ),
      ),
    ))
  }
  assert refused(mortar_circle) == through_the_circle(122_851)
    as "52010 names itself"
  assert refused(mortar_barrage) == through_the_circle(122_853)
    as "52010 names its parent"
  assert refused(spore_bomb) == through_the_circle(167_036)
    as "51960, 52010, 57626, 57659 is a chain of three levels"
}

pub fn a_child_with_no_plan_fails_the_load_by_name_test() -> Nil {
  use <- owned_test.run(60_000)
  let checks =
    spawn.summon_checks(
      kills: set.new(),
      tables: character_tables.content_tables(),
      formulas: rating_support.formulas(),
      kinds: spawn_support.loaded_kinds(
        special_rows: spawn_support.stored_specials(
          creature_id: beast,
          spell4_ids: [mortar],
        ),
      ),
      factions: creature_faction.none(),
      vendor_creatures: set.new(),
    )
  let creature_id = Creature2Id(beast)
  let planned = fn(spell4_id) {
    spawn.planned_special(
      checks:,
      creature_id:,
      spell4_id:,
      reading: parent_spell.reading_of(mortar_barrage),
    )
  }
  list.each([mortar_barrage, mortar_circle, mortar], fn(spell4_id) {
    assert planned(spell4_id) == Ok(Nil)
  })
  let missing = spawn.SpecialWithNoPlan(creature_id:, spell4_id: plasma_barrage)
  assert planned(plasma_barrage) == Error(missing)
  assert spawn.describe(missing)
    == "the special Spell4 47284 of Creature2 73464, or a child of one, has no plan"
}

/// The blows of the mortar, two levels below the Beast's one special.
fn mortar_blows(attack attack: creature_combat.Attack) -> List(hit.Blow) {
  let assert [#(_, circle), ..] = children_of(attack:) as "the circle"
  let assert [#(_, child)] = children_of(attack: circle) as "the mortar"
  child.offence.blows
}

pub fn changed_properties_reach_the_second_childs_damage_test() -> Nil {
  use <- owned_test.run(60_000)
  let spawn = beast_with(mortar)
  // Spell4Effects 163632 is damage type 2, whose DamageDealtMultiplier is UnitProperty2 142.
  let properties =
    unit_properties.of_creature(bases: spawn.bases, level: spawn.level)
  let #(doubled, _) =
    unit_properties.apply(
      properties:,
      source: unit_properties.Source(cast_id: 1, effect_id: Spell4EffectsId(1)),
      modifier: unit_properties.Change(
        property: id.UnitProperty2Id(142),
        mode: 1,
        multiplier: 2.0,
        flat: 0.0,
        per_level: 0.0,
      ),
    )
  let blows = fn(properties) {
    let assert [special] = spawn.values_of(spawn:, properties:).combat.specials
      as "one special"
    mortar_blows(attack: special.attack)
  }
  assert blows(doubled) != blows(properties)
}
