//// The child casts of Kel Voreth's and Skullcano's bosses (Proxy rows, effect type 26), as the
//// load takes them and the creature's fight casts them. Expected values are the client's rows, named where they
//// are used; the times a boss first casts a spell are set by each test, so that the first attack
//// tick, at 1500 ms, casts it.
////
//// - **The fight** is driven by its rule alone (`creature_fight.step`): the test fires each timer
////   when it is due and answers each strike at once, unless it says otherwise.
//// - **Directions.** The boss stands at the origin and turns to its target, player 1, 4 m away
////   toward -z, so its yaw is 0 as a cast starts. A yaw's direction is (-sin yaw, -cos yaw).

import genesis_prime/data/message/float32
import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/data/table/id.{Spell4Id}
import genesis_prime/data/table/loader/store
import genesis_prime/data/table/spell4
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/boss_ability.{type Row}
import genesis_prime/shared/creature/creature_attack.{BossKit, Ordinary}
import genesis_prime/shared/creature/creature_combat
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_turn
import genesis_prime/shared/spell/lasts
import genesis_prime/shared/spell/spell_plan
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/creature/creature_fight
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam_community/maths
import shared/creature/spawn_support
import support/boss_fight_support.{type Fight, Fight}
import support/character_tables
import support/fixture_tables
import support/planted_table.{Integer}
import tools/owned_test

const trogun = 32_531

const grond = 32_534

const drokk = 32_536

const gurka = 33_049

const mutilate = 37_223

const thrash = 37_315

const bellow = 37_585

const spin = 40_109

const sand_blast = 48_829

const subdue = 50_232

const wave = 59_041

const rings = 51_563

const volcanic_strike = 51_970

const forgemasters_call = 52_512

const blinding_flash = 44_315

const blind = 51_974

const octog = 24_486

const thunderfoot = 24_475

const mordechai = 24_489

const tugga = 24_493

const gruhar = 24_490

const pulverize = 36_283

const tremor = 36_437

const harpoon = 31_283

const scab_stab = 41_443

const pin = 39_481

const big_bang = 39_491

const barrage = 38_465

const barrage_child = 38_461

const molten_rain = 41_016

const stormtalon = 17_163

const ondu = 28_721

/// Ondu's Plague Splatter as his kit casts it, the burst that leaves the field.
const plague_burst = 42_424

/// The field the burst starts.
const splatter = 43_316

/// Stormtalon's storm, and the field it starts.
const storm_starter = 39_825

const storm = 39_826

/// Octog's Ink Bomb, and the field it starts.
const ink_bomb = 36_613

const noxious_ink = 36_614

/// The spell of effect 158929, which Molten Rain's area gate asks for.
const area_gate_spell = 63_304

const debilitating_barrage = 70_217

/// The attack of a boss's kit with no auto-attack row.
const punch = 5649

// ---------------------------------------------------------------- the load

/// The attack of the boss's one special, the spell `spell4_id`.
fn special_attack(
  creature_id creature_id: Int,
  spell4_id spell4_id: Int,
) -> creature_combat.Attack {
  special_of(
    rows: [boss_fight_support.kit_special(creature_id, spell4_id, 0)],
    spell4_id:,
  )
}

/// The attack of the special `spell4_id` of the boss of these rows.
fn special_of(
  rows rows: List(Row),
  spell4_id spell4_id: Int,
) -> creature_combat.Attack {
  let assert Ok(special) =
    list.find(boss_fight_support.boss_of(rows:).combat.specials, fn(special) {
      special.attack.spell4_id == Spell4Id(spell4_id)
    })
    as "the kit holds the special"
  special.attack
}

/// Each child the attack starts: the go's time, the time after it, whether it is cast on the
/// boss, and its Spell4.
fn starts_of(
  attack attack: creature_combat.Attack,
) -> List(#(Int, Int, Bool, Int)) {
  list.flat_map(creature_combat.gos_of(cast: attack.cast), fn(go) {
    list.map(go.starts, fn(child) {
      #(
        go.at_ms,
        child.after_ms,
        child.on == creature_combat.OnBoss,
        child.attack.spell4_id.value,
      )
    })
  })
}

/// The first child the attack starts that casts `spell4_id`.
fn child_of(
  attack attack: creature_combat.Attack,
  spell4_id spell4_id: Int,
) -> creature_combat.Attack {
  let assert Ok(child) =
    list.find(children_of(attack), fn(child) {
      child.attack.spell4_id == Spell4Id(spell4_id)
    })
    as "the attack starts the child"
  child.attack
}

pub fn a_boss_kit_spell_starts_each_child_its_proxy_rows_name_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 119505 (targetFlags 4: each struck unit): 37585 starts 50232 at its go.
  assert starts_of(special_attack(grond, bellow)) == [#(2000, 0, False, subdue)]
    as "Bellow casts Subdue on each unit its go strikes"
  // Spell4Effects 141686 (targetFlags 1, delayTime 300).
  assert starts_of(special_attack(drokk, wave)) == [#(3000, 300, True, rings)]
    as "the wave casts its rings on the boss 300 ms after its go"
  // Spell4Effects 88831 (phaseFlags 2: go 1) and 121036 (phaseFlags 510: gos 1 to 8).
  let thrashing = special_attack(grond, thrash)
  assert starts_of(thrashing)
    == [
      #(2000, 0, True, spin),
      #(2000, 0, True, sand_blast),
      #(3100, 0, True, sand_blast),
      #(4000, 0, True, sand_blast),
      #(4600, 0, True, sand_blast),
      #(5400, 0, True, sand_blast),
      #(6000, 0, True, sand_blast),
      #(6700, 0, True, sand_blast),
      #(7500, 0, True, sand_blast),
    ]
    as "Thrash casts the spin once and a sand blast eight times"
  // Spell4 37315: no row of its own strikes, targetMaxRange 10; Grond's hit radius is 4.75.
  let assert creature_combat.TargetAlone(gos:, ..) = thrashing.cast
    as "a spell whose own rows strike nobody has no area of its own"
  assert list.all(gos, fn(go) { go.strike == None }) as "and no striking go"
  assert thrashing.reach == 14.75 && thrashing.adds_target_radius
    as "its targetMaxRange and both radii start it"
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

pub fn a_proxy_row_a_boss_cannot_cast_is_left_out_and_any_other_refuses_the_start_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 129443 starts 52507, which holds a Fluff row alone, and 143775 asks for a
  // cast of 60501 or 73000 on the boss, which no spell of Trogun's makes. 141180 starts 58751,
  // which holds a RavelSignal alone, and 143633 starts a child behind a gate that fails.
  assert starts_of(special_attack(trogun, volcanic_strike)) == []
    as "Volcanic Strike is taken and starts no child"
  assert starts_of(special_attack(trogun, forgemasters_call)) == []
    as "Forgemaster's Call is taken and starts no child"
  // 119505 is Bellow's Proxy row; 50232's rows are 119503 (a state) and 119504.
  let refused = fn(tables, spell4_id) {
    checked(tables:, spell4_id:, reading: BossKit(casts: [spell4_id]))
  }
  let tables = fixture_tables.shared()
  assert refused(tables, bellow) == Ok(Nil) as "the rows as they are load"
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 119_505,
    with: [#("tickTime", Integer(500))],
  )
  assert refused(tables, bellow)
    == Error(creature_attack.ProxyNotCast(
      spell4_effects_id: 119_505,
      why: creature_attack.ProxyRepeats(tick_ms: 500),
    ))
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 119_505,
    with: [#("targetFlags", Integer(8))],
  )
  assert refused(tables, bellow)
    == Error(creature_attack.ProxyNotCast(
      spell4_effects_id: 119_505,
      why: creature_attack.ProxyTargetsNotRead(target_flags: 8),
    ))
  // A chain of three levels: 50232 starts Blind (51974), whose row 122772 starts the spin.
  let three_levels = {
    use tables <- fixture_tables.changes(edits: [
      #("Spell4Effects", 119_504, [
        #("effectType", Integer(26)),
        #("dataBits00", Integer(blind)),
      ]),
      #("Spell4Effects", 122_772, [
        #("effectType", Integer(26)),
        #("dataBits00", Integer(spin)),
      ]),
    ])
    refused(tables, bellow)
  }
  assert three_levels
    == Error(creature_attack.ProxyNotCast(
      spell4_effects_id: 119_505,
      why: creature_attack.ChildNotTaken(
        spell4_id: subdue,
        error: creature_attack.ProxyNotCast(
          spell4_effects_id: 119_504,
          why: creature_attack.ChildStartsChild(spell4_effects_id: 122_772),
        ),
      ),
    ))
  // State 19 (Tether) is one the load reads no client rule for.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 119_503,
    with: [#("dataBits00", Integer(19))],
  )
  assert refused(tables, bellow)
    == Error(creature_attack.ProxyNotCast(
      spell4_effects_id: 119_505,
      why: creature_attack.ChildNotTaken(
        spell4_id: subdue,
        error: creature_attack.StateRowRefused(
          spell4_effects_id: 119_503,
          why: creature_attack.StateNotRead(state: 19),
        ),
      ),
    ))
  // A child's Proxy row names no go for an ordinary creature, and the wave has no damage row.
  assert checked(
      tables: fixture_tables.shared(),
      spell4_id: wave,
      reading: Ordinary,
    )
    == Error(creature_attack.NoStrikePhase(spell4_id: wave))
    as "an ordinary creature's special starts no child"
  // 141686 is the wave's one Proxy row; 63270 is a child left out by name, so the wave then
  // strikes nobody and starts nothing.
  use tables <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 141_686,
    with: [#("dataBits00", Integer(63_270))],
  )
  assert checked(tables:, spell4_id: wave, reading: BossKit(casts: [wave]))
    == Error(creature_attack.NoStrikePhase(spell4_id: wave))
    as "a spell whose every child is left out does nothing"
}

pub fn a_boss_reading_takes_fluff_the_mask_a_move_on_a_player_and_the_area_gate_as_stated_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  let boss = fn(tables, spell4_id) {
    checked(tables:, spell4_id:, reading: BossKit(casts: [spell4_id]))
  }
  // Spell4 40109: Fluff 181868 (1000 ms) and a forced move 181755 on each struck unit.
  let spinning = child_of(special_attack(grond, thrash), spin)
  assert spinning.holds_ms == 1000 as "the Fluff row's duration is kept"
  assert list.all(creature_combat.gos_of(cast: spinning.cast), fn(go) {
    go.move == None
    && case go.strike {
      Some(strike) -> strike.states == []
      None -> True
    }
  })
    as "the move on a struck player is left out"
  // Spell4 48829: prerequisiteIdAoeTarget 30153, under no cast of 40109, 63123 or 48829.
  let blast = child_of(special_attack(grond, thrash), sand_blast)
  assert blast.leaves_out
    == [Spell4Id(spin), Spell4Id(63_123), Spell4Id(sand_blast)]
    && blast.holds_ms == 1000
    as "the sand blast leaves out a unit under these"
  // Spell4 37315's spell4CCConditionsIdTarget is 1; its targeting kind is 0, the caster.
  assert boss(tables, thrash) == Ok(Nil)
    as "a mask is not read for a kind that needs no unit"
  let assert Error(creature_attack.TargetStatesNotRead(..)) =
    checked(tables:, spell4_id: thrash, reading: Ordinary)
    as "an ordinary creature's mask is read as before"
  // Spell4 50232: the same mask, targeting kind 1.
  let assert Error(creature_attack.TargetStatesNotRead(spell4_id: 50_232, ..)) =
    boss(tables, subdue)
    as "a boss's own cast of a kind that needs a unit reads its mask"
  // Spell4 44315's two damage rows name go 1 (phaseFlags bit 1): 102003 behind a facing gate, and 186645, the
  // Veteran one, here with no gate, which the go's one gate would hold back too.
  assert boss(tables, blinding_flash) == Ok(Nil)
  use mixed <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 186_645,
    with: [#("prerequisiteIdTargetApply", Integer(0))],
  )
  assert boss(mixed, blinding_flash)
    == Error(creature_attack.GoOfSeveralGates(spell4_id: blinding_flash, go: 1))
  // An area gate of another condition: 14409 asks for a world difficulty.
  use tables <- fixture_tables.changed(table: "Spell4", id: sand_blast, with: [
    #("prerequisiteIdAoeTarget", Integer(14_409)),
  ])
  assert boss(tables, sand_blast)
    == Error(creature_attack.AreaGateNotRead(
      spell4_id: sand_blast,
      prerequisite_id: 14_409,
    ))
}

// ---------------------------------------------------------------- the three starters

/// The children the attack's gos start, in go order.
fn children_of(
  attack attack: creature_combat.Attack,
) -> List(creature_combat.Child) {
  list.flat_map(creature_combat.gos_of(cast: attack.cast), fn(go) { go.starts })
}

/// A field's gos, or 0 for a child that is no field.
fn field_gos(attack attack: creature_combat.Attack) -> Int {
  case attack.cast {
    creature_combat.Charged(field: Some(_), gos:, ..) -> list.length(gos)
    _ -> 0
  }
}

pub fn a_proxy_at_the_casts_target_starts_one_child_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 99050 (targetFlags 2: the cast's own target) is 42424's Proxy row at go 1
  // (phaseFlags 2).
  let burst = special_attack(ondu, plague_burst)
  assert starts_of(burst) == [#(1500, 0, False, splatter)]
  assert list.all(children_of(burst), fn(child) {
    child.on == creature_combat.OnTarget
  })
    as "one child, whoever was struck"
  // The row moved to go 2 (phaseFlags 4), which no damage row names: the child asks for no
  // unit to be selected, so the go gains no strike.
  use changed <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 99_050,
    with: [#("phaseFlags", Integer(4))],
  )
  let spawn =
    spawn_support.boss_started(
      tables: character_tables.content_over(tables: changed),
      rows: [boss_fight_support.kit_special(ondu, plague_burst, 0)],
    )
  let assert [special] = spawn.combat.specials as "the kit holds the burst"
  let assert [_, _, third] = creature_combat.gos_of(cast: special.attack.cast)
    as "three gos"
  assert third.strike == None && list.length(third.starts) == 1
    as "a child at the target asks for no strike"
  // One for two units struck, one for none. The burst strikes at 3000 ms, 1500 ms into its
  // cast, and both players stand inside its circle at the first's spot.
  let cast = fn() {
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(ondu, plague_burst, 0),
    ])
    |> boss_fight_support.joined(2, boss_fight_support.at(1.0, -4.0))
    |> boss_fight_support.run(1500)
  }
  let two = boss_fight_support.run(cast(), 3100)
  assert list.map(boss_fight_support.struck(two, plague_burst), fn(strike) {
      strike.1
    })
    == [boss_fight_support.unit_of(1), boss_fight_support.unit_of(2)]
  assert boss_fight_support.cast_times(two, splatter) == [3000]
    as "one field for two struck"
  let none =
    cast()
    |> boss_fight_support.moved(1, boss_fight_support.at(0.0, -30.0))
    |> boss_fight_support.moved(2, boss_fight_support.at(0.0, -30.0))
    |> boss_fight_support.run(3100)
  assert boss_fight_support.struck(none, plague_burst) == []
  assert boss_fight_support.cast_times(none, splatter) == [3000]
    as "one field for none struck"
}

pub fn each_go_of_the_storm_picks_its_own_two_players_test() -> Nil {
  use <- owned_test.run(60_000)
  // 39825's area row takes two units at random, and each of its nine gos selects anew: a field
  // lies where each picked player stands, and the four stand apart.
  let picked = fn() {
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(stormtalon, storm_starter, 0),
    ])
    |> boss_fight_support.joined(2, boss_fight_support.at(2.0, -4.0))
    |> boss_fight_support.joined(3, boss_fight_support.at(-2.0, -4.0))
    |> boss_fight_support.joined(4, boss_fight_support.at(0.0, 4.0))
    |> boss_fight_support.run(20_000)
    |> boss_fight_support.casts(storm)
    |> list.map(fn(cast) {
      let assert [first, ..] = { cast.1 }.initial_positions as "a drawn field"
      #(cast.0, first.position)
    })
  }
  let fields = picked()
  assert list.length(list.unique(fields)) == 18
    as "nine gos of two players each"
  assert list.length(list.unique(list.map(fields, fn(field) { field.1 }))) == 4
    as "over the storm each of the four is picked"
  assert picked() == fields as "the same go of the same cast picks the same two"
}

pub fn a_repeating_proxy_at_the_target_is_a_row_of_children_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4Effects 76740 (targetFlags 2, tickTime 500, durationTime 10000) starts 36614 at each
  // tick from 500 ms.
  let bomb = special_attack(octog, ink_bomb)
  assert starts_of(bomb)
    == list.map(boss_fight_support.steps(from: 1, to: 20, step: 500), fn(after) {
      #(0, after, False, noxious_ink)
    })
    as "twenty children, one each tick"
  assert list.all(children_of(bomb), fn(child) {
    child.on == creature_combat.OnTarget
  })
  let assert [go] = creature_combat.gos_of(cast: bomb.cast) as "one go"
  assert go.strike == None as "and it strikes nobody"
  // A tick is read only at the cast's target, and only for a time.
  list.each(
    [#("targetFlags", 4), #("targetFlags", 1), #("durationTime", 0)],
    fn(case_) {
      use tables <- fixture_tables.changed(
        table: "Spell4Effects",
        id: 76_740,
        with: [#(case_.0, Integer(case_.1))],
      )
      assert checked(
          tables:,
          spell4_id: ink_bomb,
          reading: BossKit(casts: [ink_bomb]),
        )
        == Error(creature_attack.ProxyNotCast(
          spell4_effects_id: 76_740,
          why: creature_attack.ProxyRepeats(tick_ms: 500),
        ))
    },
  )
}

pub fn the_three_starters_load_with_their_fields_test() -> Nil {
  use <- owned_test.run(60_000)
  let gos = fn(attack: creature_combat.Attack) {
    list.map(creature_combat.gos_of(cast: attack.cast), fn(go) { go.at_ms })
  }
  // Each child the attack starts: its go's time, its delay, its Spell4 and its pulses.
  let children = fn(attack: creature_combat.Attack) {
    list.flat_map(creature_combat.gos_of(cast: attack.cast), fn(go) {
      list.map(go.starts, fn(child) {
        #(
          go.at_ms,
          child.after_ms,
          child.attack.spell4_id.value,
          field_gos(child.attack),
        )
      })
    })
  }
  let burst = special_attack(ondu, plague_burst)
  assert gos(burst) == [0, 1500, 1833] as "42424: three gos"
  assert children(burst) == [#(1500, 0, splatter, 20)]
    as "and one field of twenty pulses"
  let storm_cast = special_attack(stormtalon, storm_starter)
  assert gos(storm_cast) == boss_fight_support.steps(from: 0, to: 8, step: 750)
    as "39825: nine gos"
  assert children(storm_cast)
    == list.map(boss_fight_support.steps(from: 0, to: 8, step: 750), fn(at) {
      #(at, 0, storm, 9)
    })
    as "each with its field"
  let bomb = special_attack(octog, ink_bomb)
  assert gos(bomb) == [0] as "36613: one go"
  assert children(bomb)
    == list.map(boss_fight_support.steps(from: 1, to: 20, step: 500), fn(after) {
      #(0, after, noxious_ink, 20)
    })
    as "and twenty fields"
}

pub fn a_field_that_starts_a_child_at_its_target_refuses_the_start_test() -> Nil {
  use <- owned_test.run(60_000)
  // 39825 with its base made a ChanneledField (castMethod 3) and its Proxy row 87646 aimed at
  // the cast's target (targetFlags 2): the child would lie on the field's own unit.
  let tables = fixture_tables.shared()
  let assert Ok(row) = spell4.get(tables:, id: Spell4Id(storm_starter))
    as "39825 has its row"
  let refused = fn(tables) {
    checked(
      tables:,
      spell4_id: storm_starter,
      reading: BossKit(casts: [storm_starter]),
    )
  }
  let a_field = #("Spell4Base", spell4.spell4_base_id_base_spell(row).value, [
    #("castMethod", Integer(3)),
  ])
  let at_target = #("Spell4Effects", 87_646, [#("targetFlags", Integer(2))])
  use tables <- fixture_tables.changes(edits: [a_field])
  assert refused(tables) == Ok(Nil)
    as "a field with a child on each struck unit"
  use tables <- fixture_tables.changes(edits: [at_target])
  assert refused(tables) == Ok(Nil) as "a channel with a child at its target"
  use tables <- fixture_tables.changes(edits: [a_field, at_target])
  assert refused(tables)
    == Error(creature_attack.FieldStartsAtTarget(
      spell4_id: storm_starter,
      child_id: storm,
    ))
}

// ---------------------------------------------------------------- the fight

/// The place (x, z) facing `degrees` away from the boss at the origin.
fn facing_off(x x: Float, z z: Float, degrees degrees: Float) -> Place {
  let to_boss =
    creature_turn.toward(
      from: boss_fight_support.at(x:, z:),
      target: boss_fight_support.at(x: 0.0, z: 0.0),
      kept: start_place.unturned,
    )
  start_place.turned(
    place: boss_fight_support.at(x:, z:),
    facing: start_place.Facing(
      ..to_boss,
      yaw: to_boss.yaw +. degrees *. maths.pi() /. 180.0,
    ),
  )
}

// ---------------------------------------------------------------- what the fight said

fn yaw_of(start: SpellStarted) -> Float {
  let assert Ok(yaw) = float32.of_column(number: start.yaw) as "a yaw's bits"
  yaw
}

/// The place `metres` from the origin along `yaw`.
fn along(yaw yaw: Float, metres metres: Float) -> Place {
  boss_fight_support.at(
    x: 0.0 -. maths.sin(yaw) *. metres,
    z: 0.0 -. maths.cos(yaw) *. metres,
  )
}

/// The content tables where row 4606 is the only Spell4Telegraph row of Spell4 37223: its two
/// others name no spell.
fn mutilate_tables(body: fn(store.Tables) -> a) -> a {
  let no_spell = [#("spell4Id", Integer(0))]
  use tables <- fixture_tables.changes(edits: [
    #("Spell4Telegraph", 21_225, no_spell),
    #("Spell4Telegraph", 21_270, no_spell),
  ])
  assert telegraph_entries.links_of(tables:, spell4_id: mutilate)
    |> list.map(fn(link) { link.id })
    == [4606]
  body(character_tables.content_over(tables:))
}

pub fn a_delayed_state_row_lands_in_a_later_go_of_the_same_cast_before_it_finishes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 37223's gos are at 0, 450, 900, 1800, 2250, 3150 and 4250 ms; its Knockdown row
  // 78845 names go 2 with delayTime 200. Player 3 dies between the go and the delay. The load
  // refuses the spell as the client's tables hold it, its telegraphs standing on two units, so
  // no kit holds it: it is loaded here with its first Spell4Telegraph row alone (4606, the
  // circle 1469 on its target).
  use tables <- mutilate_tables
  let fight =
    boss_fight_support.fought_by(
      spawn: spawn_support.boss_started(tables:, rows: [
        boss_fight_support.kit_special(grond, mutilate, 0),
      ]),
    )
    |> boss_fight_support.joined(2, boss_fight_support.at(2.0, -4.0))
    |> boss_fight_support.joined(3, boss_fight_support.at(-2.0, -4.0))
    |> boss_fight_support.run(2500)
  let assert Ok(dies) = dict.get(fight.players, 3) as "player 3"
  let fight =
    boss_fight_support.told(fight:, input: creature_fight.PlayerDied(by: dies))
    |> boss_fight_support.run(6000)
  let start = boss_fight_support.one_cast(fight, mutilate)
  let later =
    list.filter(boss_fight_support.strikes(fight, mutilate), fn(strike) {
      list.contains(strike.3, 78_845)
    })
  assert later
    == [
      #(2600, boss_fight_support.unit_of(1), [], [78_845]),
      #(2600, boss_fight_support.unit_of(2), [], [78_845]),
    ]
    as "200 ms after go 2 the state lands on the units that go selected, less the one that died"
  assert list.filter(
      boss_fight_support.went_phases(fight, start.cast_id),
      fn(go) { go.1 == 2 },
    )
    == [#(2400, 2), #(2600, 2)]
    as "the later go carries the phase of the go that names the row"
  assert boss_fight_support.finished(fight, start.cast_id) == [5750]
    as "the cast finishes after its last go"
}

pub fn a_go_with_a_child_on_each_struck_unit_opens_one_child_cast_for_each_test() -> Nil {
  use <- owned_test.run(60_000)
  let opened =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(grond, bellow, 0),
    ])
    |> boss_fight_support.joined(2, boss_fight_support.at(3.0, -4.0))
  let fight = boss_fight_support.run(opened, 3500)
  let children = boss_fight_support.casts(fight, subdue)
  assert list.map(children, fn(child) {
      #(
        child.0,
        { child.1 }.root_spell4_id,
        { child.1 }.parent_spell4_id,
        { child.1 }.primary_target_unit_id,
      )
    })
    == [
      #(3500, bellow, bellow, boss_fight_support.unit_of(1)),
      #(3500, bellow, bellow, boss_fight_support.unit_of(2)),
    ]
    as "one child for each unit the go strikes, each naming the parent"
  let ids = list.map(children, fn(child) { { child.1 }.cast_id })
  let parent = boss_fight_support.one_cast(fight, bellow)
  assert list.unique([parent.cast_id, ..ids]) == [parent.cast_id, ..ids]
    as "each cast has its own id"
  assert boss_fight_support.strikes(fight, subdue)
    == [
      #(3500, boss_fight_support.unit_of(1), [], [119_503]),
      #(3500, boss_fight_support.unit_of(2), [], [119_503]),
    ]
    as "Subdue puts its state on its own unit"
  list.each(ids, fn(cast_id) {
    assert boss_fight_support.went_phases(fight, cast_id) == [#(3500, 0)]
    assert boss_fight_support.finished(fight, cast_id) == [3500]
  })
  // Player 2 is 25 m from player 1 at the go: the 20 m circle lies on the cast's target.
  let away =
    boss_fight_support.run(opened, 3000)
    |> boss_fight_support.moved(2, boss_fight_support.at(0.0, 21.0))
    |> boss_fight_support.run(5000)
  assert list.map(boss_fight_support.casts(away, subdue), fn(child) {
      { child.1 }.primary_target_unit_id
    })
    == [boss_fight_support.unit_of(1)]
    as "a player the go does not strike has no child"
  // The cast's target leaves the world before the go: the circle on it strikes nobody.
  let assert Ok(target) = dict.get(opened.players, 1) as "player 1"
  let gone =
    boss_fight_support.run(opened, 3000)
    |> boss_fight_support.told(input: creature_fight.Unseen(by: target))
  // The harness takes the viewers from its players.
  let nobody =
    Fight(..gone, players: dict.delete(gone.players, 1))
    |> boss_fight_support.run(5000)
  assert list.map(
      boss_fight_support.went(
        nobody,
        boss_fight_support.one_cast(nobody, bellow).cast_id,
      ),
      fn(go) { { go.1 }.targets },
    )
    == [[]]
    as "the parent goes and names no one"
  assert boss_fight_support.casts(nobody, subdue) == []
    as "nobody struck: no child"
}

pub fn a_delayed_child_opens_after_its_delay_and_outlives_its_parents_close_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
    ])
    |> boss_fight_support.run(13_000)
  let parent = boss_fight_support.one_cast(fight, wave)
  assert boss_fight_support.finished(fight, parent.cast_id) == [4500]
    as "the parent closes at its go"
  let assert [#(4800, child)] = boss_fight_support.casts(fight, rings)
    as "the rings open 300 ms after the go"
  assert #(child.root_spell4_id, child.parent_spell4_id) == #(wave, wave)
  assert boss_fight_support.went_phases(fight, child.cast_id)
    == [
      #(4800, 0),
      #(6300, 1),
      #(7800, 2),
      #(9300, 3),
      #(10_800, 4),
      #(12_300, 5),
    ]
  assert boss_fight_support.finished(fight, child.cast_id) == [12_300]
}

pub fn children_open_at_once_each_keep_their_own_timers_and_answers_test() -> Nil {
  use <- owned_test.run(60_000)
  // Player 2 stands 20 m behind, inside the first sand blast and outside the spin: the
  // blast's box has a negative z offset.
  let opened =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(grond, thrash, 0),
    ])
  let opened =
    boss_fight_support.joined(opened, 2, boss_fight_support.at(0.0, 20.0))
  let opened =
    Fight(..opened, silent: [#(boss_fight_support.unit_of(2), sand_blast)])
  let fight = boss_fight_support.run(opened, 12_000)
  assert boss_fight_support.cast_times(fight, spin) == [3500]
  assert boss_fight_support.cast_times(fight, sand_blast)
    == [3500, 4600, 5500, 6100, 6900, 7500, 8200, 9000]
  let ids =
    list.map(
      list.flat_map([thrash, spin, sand_blast], boss_fight_support.casts(
        fight,
        _,
      )),
      fn(cast) { { cast.1 }.cast_id },
    )
  assert list.length(ids) == 10 && list.unique(ids) == ids
    as "ten casts, ten ids"
  let assert [#(_, first), ..] = boss_fight_support.casts(fight, sand_blast)
    as "a first blast"
  let assert [#(4900, go)] = boss_fight_support.went(fight, first.cast_id)
    as "a strike never answered is left out of its go a second later"
  assert go.targets == []
  assert boss_fight_support.finished(fight, first.cast_id) == [4900]
  let assert [#(_, strike)] =
    list.filter_map(fight.log, fn(logged) {
      case logged {
        #(
          3900,
          creature_fight.ToPlayer(told: strike_tell.Attacks(tell: strike), ..),
        )
          if strike.key.cast_id == first.cast_id
        -> Ok(#(3900, strike))
        _ -> Error(Nil)
      }
    })
    as "the first blast struck player 2"
  let before = list.length(fight.log)
  let late =
    boss_fight_support.told(
      fight:,
      input: creature_fight.StrikeAnswered(strike_tell.Answered(
        key: strike.key,
        outcome: strike_tell.Refused(why: strike_tell.Dead),
      )),
    )
  assert list.length(late.log) == before as "a late answer does nothing"
  let assert Ok(timer) =
    list.find_map(fight.log, fn(logged) {
      case logged.1 {
        creature_fight.StartTimer(
          timer: creature_fight.CastEnds(..) as timer,
          after_ms: 400,
        ) -> Ok(timer)
        _ -> Error(Nil)
      }
    })
    as "a sand blast's timer"
  let stale =
    boss_fight_support.told(fight:, input: creature_fight.TimerFired(timer:))
  assert list.length(stale.log) == before
    as "the timer of an ended child does nothing"
  list.each(ids, fn(cast_id) {
    assert list.length(boss_fight_support.finished(fight, cast_id)) == 1
  })
}

/// Grond's Thrash at 4800 ms: the parent, the spin and the second sand blast are open.
fn mid_thrash() -> #(Fight, List(Int)) {
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(grond, thrash, 0),
    ])
    |> boss_fight_support.run(4800)
  let assert [_, #(_, second)] = boss_fight_support.casts(fight, sand_blast)
    as "two blasts so far"
  #(fight, [
    boss_fight_support.one_cast(fight, thrash).cast_id,
    boss_fight_support.one_cast(fight, spin).cast_id,
    second.cast_id,
  ])
}

fn strikes_after(fight: Fight, ms: Int) -> List(#(Int, Int)) {
  list.flat_map([spin, sand_blast, rings], boss_fight_support.struck(fight, _))
  |> list.filter(fn(strike) { strike.0 > ms })
}

fn casts_after(fight: Fight, ms: Int) -> List(Int) {
  list.flat_map([spin, sand_blast, rings], boss_fight_support.cast_times(
    fight,
    _,
  ))
  |> list.filter(fn(at_ms) { at_ms > ms })
}

pub fn a_boss_that_dies_or_leashes_ends_every_child_and_starts_no_waiting_one_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(fight, open) = mid_thrash()
  let died =
    boss_fight_support.told(fight:, input: creature_fight.Killed)
    |> boss_fight_support.run(20_000)
  list.each(open, fn(cast_id) {
    assert boss_fight_support.finished(died, cast_id) == [4800]
      as "the death finishes each cast"
  })
  assert casts_after(died, 4800) == [] && strikes_after(died, 4800) == []
    as "no late cast and no late hit"
  // The only player's answer to a strike of the spin says it is dead.
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(grond, thrash, 0),
    ])
    |> boss_fight_support.run(4800)
  let leashed =
    boss_fight_support.run(
      Fight(..fight, dead: [#(boss_fight_support.unit_of(1), spin)]),
      20_000,
    )
  let assert [_, #(_, second)] = boss_fight_support.casts(leashed, sand_blast)
    as "two blasts before the spin's next go"
  list.each(
    [
      boss_fight_support.one_cast(leashed, thrash).cast_id,
      boss_fight_support.one_cast(leashed, spin).cast_id,
      second.cast_id,
    ],
    fn(cast_id) {
      assert list.length(boss_fight_support.finished(leashed, cast_id)) == 1
        as "the leash closes every open cast"
    },
  )
  assert !creature_fight.in_combat(leashed.state)
  assert casts_after(leashed, 5000) == []
  // The wave's parent has closed and its rings are waiting.
  let waiting =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
    ])
    |> boss_fight_support.run(4600)
  let died =
    boss_fight_support.told(fight: waiting, input: creature_fight.Killed)
    |> boss_fight_support.run(20_000)
  assert boss_fight_support.casts(died, rings) == []
    as "a waiting child of a dead boss is dropped"
}

pub fn a_state_on_the_boss_breaks_its_charging_casts_and_drops_every_waiting_child_test() -> Nil {
  use <- owned_test.run(60_000)
  let #(fight, open) = mid_thrash()
  let broken =
    boss_fight_support.controlled(fight) |> boss_fight_support.run(20_000)
  // An interrupt's one news writes 0x7f9 and the cast's 0x7fe (`unit_news.CastInterrupted`).
  list.each(open, fn(cast_id) {
    assert boss_fight_support.interrupted(broken, cast_id) == [4800]
    assert boss_fight_support.finished(broken, cast_id) == []
  })
  assert casts_after(broken, 4800) == [] && strikes_after(broken, 4800) == []
    as "the spin and every sand blast end"
  assert list.any(boss_fight_support.news(broken), fn(said) {
    case said {
      #(4800, unit_news.CreatureFaces(face: creature_turn.Fixed(..), ..)) ->
        True
      _ -> False
    }
  })
    as "the turn stops where it is"
  // A state that does not hold his facing breaks the cast too: the turn ends with it.
  let fighter = creature_fight.Fighter(..fight.fighter, holds_a_state: True)
  let turned_back =
    boss_fight_support.told(
      fight: Fight(..fight, fighter:),
      input: creature_fight.Controlled,
    )
  assert list.filter_map(boss_fight_support.news(turned_back), fn(said) {
      case said {
        #(4800, unit_news.CreatureFaces(face:, ..)) -> Ok(face)
        _ -> Error(Nil)
      }
    })
    |> list.last
    == Ok(creature_turn.Unit(unit_id: boss_fight_support.unit_of(1)))
    as "he faces his target again at once"
  // The rings have no cast bar, and their parent has closed: they run on.
  let released =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
    ])
    |> boss_fight_support.run(5000)
    |> boss_fight_support.controlled
    |> boss_fight_support.run(13_000)
  let child = boss_fight_support.one_cast(released, rings)
  assert boss_fight_support.finished(released, child.cast_id) == [12_300]
  assert boss_fight_support.interrupted(released, child.cast_id) == []
  // His next attack is charging as the state takes hold: it breaks, and the rings of the wave
  // that closed before it run on.
  let homing_barrage = 39_342
  let charging =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
      boss_fight_support.kit_special(drokk, homing_barrage, 1),
    ])
    |> boss_fight_support.run(12_000)
  let assert [#(homing_ms, homing)] =
    boss_fight_support.casts(charging, homing_barrage)
    as "one Homing Barrage"
  let child = boss_fight_support.one_cast(charging, rings)
  let broken =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
      boss_fight_support.kit_special(drokk, homing_barrage, 1),
    ])
    |> boss_fight_support.run(homing_ms + 100)
    |> boss_fight_support.controlled
    |> boss_fight_support.run(13_000)
  assert boss_fight_support.interrupted(broken, homing.cast_id)
    == [homing_ms + 100]
  assert boss_fight_support.interrupted(broken, child.cast_id) == []
  assert boss_fight_support.finished(broken, child.cast_id) == [12_300]
  // The boss holds a state as the rings fall due.
  let held =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
    ])
    |> boss_fight_support.run(4600)
  let fighter = creature_fight.Fighter(..held.fighter, holds_a_state: True)
  let held = boss_fight_support.run(Fight(..held, fighter:), 13_000)
  assert boss_fight_support.casts(held, rings) == []
    as "a child that falls due then is never cast"
}

pub fn a_viewer_that_arrives_during_a_child_cast_or_a_turn_is_sent_it_test() -> Nil {
  use <- owned_test.run(60_000)
  let arrives = fn(fight: Fight) {
    creature_fight.arrival_news(
      state: fight.state,
      fighter: fight.fighter,
      now_ms: fight.now_ms,
    )
  }
  let started = fn(sent) {
    list.filter_map(sent, fn(news) {
      case news {
        unit_news.CastStarted(start:) -> Ok(start.cast_id)
        _ -> Error(Nil)
      }
    })
  }
  let #(fight, open) = mid_thrash()
  let sent = arrives(fight)
  assert started(sent) == open
    as "the parent and each open child are sent again"
  assert list.any(sent, fn(news) {
    case news {
      unit_news.CreatureFaces(
        face: creature_turn.Spinning(
          turns: 1.0,
          duration_ms: 5500,
          started_ms: 3500,
          ..,
        ),
        at_ms: 4800,
      ) -> True
      _ -> False
    }
  })
    as "the turn under way is sent with its start"
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
    ])
    |> boss_fight_support.run(5000)
  assert started(arrives(fight))
    == [boss_fight_support.one_cast(fight, rings).cast_id]
    as "a child open after its parent closed is sent"
}

pub fn a_turning_boss_opens_two_sand_blasts_in_two_directions_test() -> Nil {
  use <- owned_test.run(60_000)
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(grond, thrash, 0),
    ])
  let fighter = creature_fight.Fighter(..fight.fighter, still: False)
  let fight = boss_fight_support.run(Fight(..fight, fighter:), 9000)
  let assert [#(3500, first), #(4600, second), ..] =
    boss_fight_support.casts(fight, sand_blast)
    as "two blasts"
  // Spell4Effects 88833: once round in 5500 ms from go 1, at 3500 ms.
  let turned = float.absolute_value(yaw_of(second) -. yaw_of(first))
  let turned =
    float.min(turned, 2.0 *. maths.pi() -. turned) *. 180.0 /. maths.pi()
  assert float.loosely_equals(turned, with: 72.0, tolerating: 0.1)
    as "1100 ms of the turn apart"
  // A cast's turn to its target is a path of one point; a walk has more.
  assert list.all(boss_fight_support.news(fight), fn(said) {
    case said.1 {
      unit_news.CreatureMoved(path: creature_path.Timed(rest: [], ..)) -> True
      unit_news.CreatureMoved(..) -> False
      _ -> True
    }
  })
    as "the move of no distance walks nowhere"
}

pub fn a_player_the_spin_struck_is_not_struck_by_a_sand_blast_for_a_second_test() -> Nil {
  use <- owned_test.run(60_000)
  // Player 2 is struck by the spin at 3500 ms and moves out of it, into the first blast's
  // path; player 3 stands in that path and was never in the spin.
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(grond, thrash, 0),
    ])
    |> boss_fight_support.joined(2, boss_fight_support.at(0.0, -4.5))
    |> boss_fight_support.joined(3, boss_fight_support.at(0.0, 25.0))
    |> boss_fight_support.run(3600)
    |> boss_fight_support.moved(2, boss_fight_support.at(0.0, 20.0))
    |> boss_fight_support.run(3900)
  assert boss_fight_support.struck(fight, sand_blast)
    == [#(3900, boss_fight_support.unit_of(3))]
    as "the first blast passes over the two the spin holds"
  // Its hold ended at 4500 ms: the second blast, going at 5000 ms, strikes it.
  let fight = boss_fight_support.run(fight, 4700)
  let assert [_, #(_, second)] = boss_fight_support.casts(fight, sand_blast)
    as "a second blast"
  let fight =
    boss_fight_support.moved(fight, 2, along(yaw_of(second), -20.0))
    |> boss_fight_support.run(5000)
  assert list.contains(boss_fight_support.struck(fight, sand_blast), #(
    5000,
    boss_fight_support.unit_of(2),
  ))
}

pub fn blinding_flash_strikes_and_blinds_only_a_player_who_faces_gurka_test() -> Nil {
  use <- owned_test.run(60_000)
  // PositionalRequirement 1: centre 0, range 90, the struck player turning: 45 degrees to
  // each side of the way to the boss. Player 1 faces it, 2 away, 3 and 4 a degree inside and
  // outside the arc.
  let opened =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(gurka, blinding_flash, 0),
    ])
    |> boss_fight_support.moved(1, facing_off(0.0, -4.0, 0.0))
    |> boss_fight_support.joined(2, facing_off(3.0, -4.0, 180.0))
    |> boss_fight_support.joined(3, facing_off(-3.0, -4.0, 44.0))
    |> boss_fight_support.joined(4, facing_off(5.0, -4.0, -46.0))
  let fight = boss_fight_support.run(opened, 8000)
  assert boss_fight_support.struck(fight, blinding_flash)
    == [
      #(5500, boss_fight_support.unit_of(1)),
      #(5500, boss_fight_support.unit_of(3)),
    ]
    as "damage row 102003 strikes a player who faces the boss"
  assert list.map(boss_fight_support.casts(fight, blind), fn(cast) {
      #(cast.0, { cast.1 }.primary_target_unit_id)
    })
    == [
      #(5800, boss_fight_support.unit_of(1)),
      #(5800, boss_fight_support.unit_of(3)),
    ]
    as "and Proxy row 102002 blinds the same, 300 ms after the go"
  assert boss_fight_support.strikes(fight, blind)
    == [
      #(5800, boss_fight_support.unit_of(1), [], [122_772]),
      #(5800, boss_fight_support.unit_of(3), [], [122_772]),
    ]
  // Player 3 leaves the world between the go and the blind's delay.
  let gone = boss_fight_support.run(opened, 5600)
  let assert Ok(left) = dict.get(gone.players, 3) as "player 3"
  let gone =
    boss_fight_support.told(fight: gone, input: creature_fight.Unseen(by: left))
  let gone =
    Fight(..gone, players: dict.delete(gone.players, 3))
    |> boss_fight_support.run(8000)
  assert list.map(boss_fight_support.casts(gone, blind), fn(cast) {
      { cast.1 }.primary_target_unit_id
    })
    == [boss_fight_support.unit_of(1)]
    as "a delayed child of a player who left is never cast"
}

pub fn gronds_bite_strikes_everyone_in_its_cone_and_still_alternates_test() -> Nil {
  use <- owned_test.run(60_000)
  // TelegraphDamage 1406: a cone from 8 to 18 m, 40 degrees across. Player 1, the target, is
  // nearer than 8 m; player 2 is in the cone and player 3 beside it.
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_auto(grond, 37_281, 0),
      boss_fight_support.kit_auto(grond, 37_282, 1),
    ])
    |> boss_fight_support.joined(2, boss_fight_support.at(0.0, -12.0))
    |> boss_fight_support.joined(3, boss_fight_support.at(12.0, 0.0))
    |> boss_fight_support.run(3000)
  assert boss_fight_support.struck(fight, 37_281)
    == [
      #(1500, boss_fight_support.unit_of(1)),
      #(1500, boss_fight_support.unit_of(2)),
    ]
    as "the bite strikes its target and everyone in the cone"
  assert boss_fight_support.struck(fight, 37_282)
    == [
      #(3000, boss_fight_support.unit_of(1)),
      #(3000, boss_fight_support.unit_of(2)),
    ]
    as "the second auto follows"
  let refused =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_auto(grond, 37_281, 0),
    ])
  let fighter = creature_fight.Fighter(..refused.fighter, attack_refused: True)
  let refused = boss_fight_support.run(Fight(..refused, fighter:), 6000)
  assert boss_fight_support.struck(refused, 37_281) == []
    as "a refused attack bites no one"
}

pub fn drokks_wave_strikes_ring_by_ring_around_where_it_began_test() -> Nil {
  use <- owned_test.run(60_000)
  // TelegraphDamage 2066 (a 10 m circle, go 0), 2067, 2068, 2069, 2108 and 2154 (rings 12 to
  // 17, 19 to 24, 26 to 31, 33 to 38 and 40 to 45 m, gos 1 to 5).
  let fight =
    boss_fight_support.fought(rows: [
      boss_fight_support.kit_special(drokk, wave, 0),
    ])
    |> boss_fight_support.joined(2, boss_fight_support.at(14.0, 0.0))
    |> boss_fight_support.joined(3, boss_fight_support.at(0.0, 21.0))
    |> boss_fight_support.joined(4, boss_fight_support.at(-28.0, 0.0))
    |> boss_fight_support.joined(5, boss_fight_support.at(0.0, -35.0))
    |> boss_fight_support.joined(6, boss_fight_support.at(42.0, 0.0))
  let fighter = creature_fight.Fighter(..fight.fighter, still: False)
  // The target runs off after the rings open, and the boss after it.
  let fight =
    boss_fight_support.run(Fight(..fight, fighter:), 4900)
    |> boss_fight_support.moved(1, boss_fight_support.at(0.0, 50.0))
    |> boss_fight_support.run(13_000)
  assert boss_fight_support.struck(fight, rings)
    == [
      #(4800, boss_fight_support.unit_of(1)),
      #(6300, boss_fight_support.unit_of(2)),
      #(7800, boss_fight_support.unit_of(3)),
      #(9300, boss_fight_support.unit_of(4)),
      #(10_800, boss_fight_support.unit_of(5)),
      #(12_300, boss_fight_support.unit_of(6)),
    ]
    as "each ring strikes at its go, around where the wave began"
}

// ---------------------------------------------------------------- Skullcano

/// The damage rows and the state rows the attack's gos strike with.
fn struck_rows(
  attack attack: creature_combat.Attack,
) -> #(List(Int), List(Int)) {
  let strikes =
    list.filter_map(creature_combat.gos_of(cast: attack.cast), fn(go) {
      option.to_result(go.strike, Nil)
    })
  #(
    list.flat_map(strikes, fn(strike) { strike.spell4_effects_ids })
      |> list.unique,
    list.flat_map(strikes, fn(strike) {
      list.map(strike.states, fn(state) { state.effect_id })
    }),
  )
}

pub fn a_delay_row_that_names_an_earlier_go_is_left_out_of_a_boss_cast_test() -> Nil {
  use <- owned_test.run(60_000)
  // NpcExecutionDelay rows: 159276 names go 1 of Pulverize's five, 107977 gos 0 to 2 of
  // Vicious Barrage's five and 212741 go 1 of Molten Rain's six.
  list.each([pulverize, barrage, molten_rain], fn(spell4_id) {
    assert checked(
        tables: fixture_tables.shared(),
        spell4_id:,
        reading: BossKit(casts: [spell4_id]),
      )
      == Ok(Nil)
  })
  let stomp = special_attack(thunderfoot, pulverize)
  let assert creature_combat.Charged(hold_ms: 0, ..) = stomp.cast
    as "the row left out holds the boss for nothing"
  assert starts_of(stomp) == [#(2250, 0, True, tremor)]
    as "and its tremor is cast at go 3 (Spell4Effects 75905)"
  // Pulverize without the rows an ordinary creature is refused for before its delays:
  // RavelSignal 75644, the move of a struck player 75657 and the Proxy 75905.
  use tables <- fixture_tables.changes(
    edits: list.map([75_644, 75_657, 75_905], fn(id) {
      #("Spell4Effects", id, [#("spellId", Integer(0))])
    }),
  )
  assert checked(tables:, spell4_id: pulverize, reading: Ordinary)
    == Error(creature_attack.DelayNamesAnotherGo(
      spell4_effects_id: 159_276,
      gos: [1],
      last_go: 4,
    ))
    as "an ordinary creature still refuses it"
}

pub fn a_gate_on_a_spell_no_normal_cast_puts_is_decided_at_load_test() -> Nil {
  use <- owned_test.run(60_000)
  let tables = fixture_tables.shared()
  // Prerequisite 26536, "not under Harpoon Stun (63298)": the one Proxy row that names it,
  // Harpoon's 158852, asks for a Veteran world.
  let octogs = BossKit(casts: [harpoon, scab_stab])
  assert checked(tables:, spell4_id: scab_stab, reading: octogs) == Ok(Nil)
  let stab =
    special_of(
      rows: [
        boss_fight_support.kit_special(octog, harpoon, 0),
        boss_fight_support.kit_special(octog, scab_stab, 1),
      ],
      spell4_id: scab_stab,
    )
  assert struck_rows(stab) == #([93_024], [93_025])
    as "Scab Stab damages and knocks down"
  // Prerequisite 30034, "holds no effect 158929", of Spell4 63304, which Tugga never casts.
  let rain = special_attack(tugga, molten_rain)
  assert rain.leaves_out == [] as "Molten Rain's area leaves no one out"
  assert struck_rows(rain) == #([91_707], []) as "and Molten Rain strikes"
  assert checked(
      tables:,
      spell4_id: molten_rain,
      reading: BossKit(casts: [molten_rain, area_gate_spell]),
    )
    == Error(creature_attack.AreaGateNotRead(
      spell4_id: molten_rain,
      prerequisite_id: 30_034,
    ))
    as "a boss that casts the effect's spell is not decided"
  use lacking <- fixture_tables.changed(
    table: "Prerequisite",
    id: 30_034,
    with: [#("objectId0", Integer(999_999_999))],
  )
  assert checked(
      tables: lacking,
      spell4_id: molten_rain,
      reading: BossKit(casts: [molten_rain]),
    )
    == Error(creature_attack.NoHeldEffectRow(
      spell4_id: molten_rain,
      prerequisite_id: 30_034,
      effect_id: 999_999_999,
    ))
    as "a gate on an effect the table lacks is not decided"
  use normal <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 158_852,
    with: [#("prerequisiteIdCasterApply", Integer(0))],
  )
  assert checked(tables: normal, spell4_id: scab_stab, reading: octogs)
    == Error(creature_attack.StateRowRefused(
      spell4_effects_id: 93_025,
      why: creature_attack.StateBehindPrerequisite(prerequisite_id: 26_536),
    ))
    as "a spell that a Normal cast puts refuses"
}

pub fn a_child_the_kit_names_is_left_out_of_its_parent_test() -> Nil {
  use <- owned_test.run(60_000)
  // 177813 names 41853 (property modifiers) and 91712 names 63270 (periodic damage), both
  // left out by name; 212731 names 39283, which holds a SpellForceRemove alone.
  list.each(
    [
      #(gruhar, debilitating_barrage, [177_813]),
      #(tugga, molten_rain, [212_731, 91_712]),
    ],
    fn(case_) {
      let #(creature_id, spell4_id, left) = case_
      let tables = fixture_tables.shared()
      assert creature_attack.proxies(
          tables:,
          sources: spell_plan.sources_of(tables:),
          spell4_id:,
          reading: BossKit(casts: [spell4_id]),
        )
        == Ok(#([], left))
      assert starts_of(special_attack(creature_id, spell4_id)) == []
    },
  )
}

/// Mordechai's Pin and Vicious Barrage, both due as the fight starts, Pin first.
fn mordechais_kit() -> List(Row) {
  [
    boss_fight_support.kit_special(mordechai, pin, 0),
    boss_fight_support.kit_special(mordechai, barrage, 1),
  ]
}

/// Each state `spell4_id` put on a player: its time, the unit, the row and how long it lasts.
fn states_put(
  fight: Fight,
  spell4_id: Int,
) -> List(#(Int, Int, Int, lasts.Lasts)) {
  list.flat_map(fight.log, fn(logged) {
    case logged.1 {
      creature_fight.ToPlayer(told: strike_tell.Attacks(tell: strike), ..) ->
        case strike.striker {
          strike_tell.CreatureStriker(spell4_id: of, ..)
            if of.value == spell4_id
          ->
            list.map(strike.controls, fn(control) {
              #(
                logged.0,
                strike.key.unit_id,
                control.effect_id,
                control.row.lasts,
              )
            })
          _ -> []
        }
      _ -> []
    }
  })
}

pub fn pins_stun_holds_until_big_bang_strikes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Pin (39481) is cast at 1500 ms. Its stun 159089 has delayTime 666 and durationTime 4000;
  // Proxy 86533 casts Big Bang (castTime 3000) 1500 ms after its go.
  let opened =
    boss_fight_support.fought(rows: mordechais_kit())
    |> boss_fight_support.joined(2, boss_fight_support.at(3.0, -4.0))
  let fight = boss_fight_support.run(opened, 6500)
  assert boss_fight_support.cast_times(fight, pin) == [1500]
  assert boss_fight_support.cast_times(fight, big_bang) == [3000]
  let stun = lasts.of_row(until_removed: False, duration_ms: 4000)
  assert list.filter(states_put(fight, pin), fn(state) { state.2 == 159_089 })
    == [#(2166, boss_fight_support.unit_of(1), 159_089, stun)]
    as "the stun lands 666 ms after the go and holds to 6166 ms"
  assert boss_fight_support.struck(fight, big_bang)
    == [
      #(6000, boss_fight_support.unit_of(1)),
      #(6000, boss_fight_support.unit_of(2)),
    ]
    as "Big Bang strikes while the pinned player is still stunned"
  // The pinned player dies before Big Bang is cast.
  let dying = boss_fight_support.run(opened, 2500)
  let assert Ok(pinned) = dict.get(dying.players, 1) as "player 1"
  let fight =
    boss_fight_support.told(
      fight: dying,
      input: creature_fight.PlayerDied(by: pinned),
    )
    |> boss_fight_support.run(6500)
  assert boss_fight_support.cast_times(fight, big_bang) == [3000]
  assert boss_fight_support.struck(fight, big_bang)
    == [#(6000, boss_fight_support.unit_of(2))]
    as "Big Bang strikes who is inside"
}

/// The times the boss set off along a path: a turn to face someone is a path of one point.
fn walks(fight: Fight) -> List(Int) {
  list.filter_map(boss_fight_support.news(fight), fn(said) {
    case said.1 {
      unit_news.CreatureMoved(path: creature_path.Timed(rest: [], ..)) ->
        Error(Nil)
      unit_news.CreatureMoved(..) -> Ok(said.0)
      _ -> Error(Nil)
    }
  })
}

pub fn mordechai_holds_still_from_pin_until_big_bang_goes_off_test() -> Nil {
  use <- owned_test.run(60_000)
  // Big Bang opens at 3000 ms and goes off at 6000 ms. Pin's own delay row 86662 (6500 ms)
  // holds him too, so the second case names no go with it: Big Bang alone holds him.
  use without_delay <- fixture_tables.changed(
    table: "Spell4Effects",
    id: 86_662,
    with: [#("phaseFlags", Integer(0))],
  )
  list.each(
    [
      character_tables.content_tables(),
      character_tables.content_over(tables: without_delay),
    ],
    fn(tables) {
      let started = fn(rows) {
        boss_fight_support.fought_by(spawn: spawn_support.boss_started(
          tables:,
          rows:,
        ))
      }
      let near = started(mordechais_kit()) |> boss_fight_support.run(5999)
      assert boss_fight_support.strikes(near, punch) == [] as "no punch"
      assert boss_fight_support.cast_times(near, barrage) == []
        as "and no other cast"
      let opened = started([boss_fight_support.kit_special(mordechai, pin, 0)])
      let opened =
        Fight(
          ..opened,
          fighter: creature_fight.Fighter(..opened.fighter, still: False),
        )
      let away =
        boss_fight_support.run(opened, 3500)
        |> boss_fight_support.moved(1, boss_fight_support.at(0.0, -40.0))
        |> boss_fight_support.run(5999)
      assert walks(away) == [1500]
        as "his one path is Pin's leap: no walk after a player who runs off"
      assert walks(boss_fight_support.run(away, 12_000)) != [1500]
        as "he follows once it went off"
    },
  )
}

pub fn mordechai_does_not_turn_while_big_bang_is_to_come_test() -> Nil {
  use <- owned_test.run(60_000)
  // Big Bang waits from 2166 to 3000 ms and charges to 6000 ms. TelegraphDamage 2224 is a box
  // 6 m wide and 65 m long along his facing. Player 1, the target, stands in it with player 3;
  // player 2 stands aside and is the next target once player 1 dies.
  let opened =
    boss_fight_support.fought(rows: mordechais_kit())
    |> boss_fight_support.joined(2, boss_fight_support.at(12.0, 0.0))
    |> boss_fight_support.joined(3, boss_fight_support.at(0.0, -9.0))
  let big_bang_strikes = fn(fight) {
    boss_fight_support.struck(boss_fight_support.run(fight, 6500), big_bang)
  }
  let steps_aside = fn(ms) {
    boss_fight_support.run(opened, ms)
    |> boss_fight_support.moved(1, boss_fight_support.at(-12.0, 0.0))
    |> big_bang_strikes
  }
  let dies = {
    let charging = boss_fight_support.run(opened, 3500)
    let assert Ok(target) = dict.get(charging.players, 1) as "player 1"
    boss_fight_support.told(
      fight: charging,
      input: creature_fight.PlayerDied(by: target),
    )
    |> big_bang_strikes
  }
  assert [steps_aside(2500), steps_aside(3500), dies]
    == list.repeat([#(6000, boss_fight_support.unit_of(3))], 3)
    as "the player left in the box is struck, and the one who moved is not"
}

/// The state that held the boss ends.
fn let_go(fight: Fight) -> Fight {
  let fighter =
    creature_fight.Fighter(
      ..fight.fighter,
      holds_a_state: False,
      attack_refused: False,
      turn_held: False,
    )
  boss_fight_support.told(
    fight: Fight(..fight, fighter:),
    input: creature_fight.ControlEnded,
  )
}

pub fn a_stun_after_pin_closed_drops_or_breaks_big_bang_test() -> Nil {
  use <- owned_test.run(60_000)
  // Pin closed at 2166 ms; Big Bang waits until 3000 ms, then charges until 6000 ms.
  list.each([2500, 3500], fn(stun_ms) {
    let stunned =
      boss_fight_support.fought(rows: mordechais_kit())
      |> boss_fight_support.run(stun_ms)
      |> boss_fight_support.controlled
    let fight =
      boss_fight_support.run(stunned, stun_ms + 1000)
      |> let_go
      |> boss_fight_support.run(7000)
    assert boss_fight_support.strikes(fight, big_bang) == []
      as "no Big Bang lands"
    case stun_ms < 3000 {
      True -> {
        assert boss_fight_support.casts(fight, big_bang) == []
          as "the waiting Big Bang is dropped"
      }
      False -> {
        let cast = boss_fight_support.one_cast(fight, big_bang)
        assert boss_fight_support.interrupted(fight, cast.cast_id) == [stun_ms]
          as "the charging Big Bang is broken"
      }
    }
    assert boss_fight_support.cast_times(fight, barrage) == [stun_ms + 1500]
      as "the boss acts again at his first tick after the stun"
  })
}

pub fn a_stun_while_pins_answer_is_out_ends_the_hold_after_pin_test() -> Nil {
  use <- owned_test.run(60_000)
  // Pin's last go is at 2166 ms; player 1 never answers, so it closes at its deadline, 1000 ms
  // later. Pin's delay row 86662 would then hold him for 6500 ms.
  let opened = boss_fight_support.fought(rows: mordechais_kit())
  let opened = Fight(..opened, silent: [#(boss_fight_support.unit_of(1), pin)])
  let fight =
    boss_fight_support.run(opened, 2300)
    |> boss_fight_support.controlled
    |> boss_fight_support.run(2800)
    |> let_go
    |> boss_fight_support.run(9999)
  assert boss_fight_support.casts(fight, big_bang) == []
    as "the waiting Big Bang is dropped"
  assert boss_fight_support.cast_times(fight, barrage) == [4666]
    as "he acts an attack interval after Pin closes, with no hold"
}

pub fn vicious_barrage_strikes_along_four_facings_test() -> Nil {
  use <- owned_test.run(60_000)
  // Spell4 38465 casts 38461 at gos 0 to 3 (1500 ms apart) and turns by -0.1 of a turn in
  // 500 ms at gos 1 to 3 (86956, 86958, 86960). TelegraphDamage 1716 is a cone of 40 degrees
  // along the facing. Players 2 to 6 stand 20 m out, 36 degrees apart: player 2 one step
  // before the first facing, players 3 to 6 along the four facings.
  let facing = fn(number) {
    int.to_float(number) *. -36.0 *. maths.pi() /. 180.0
  }
  let opened =
    list.fold(
      [-1, 0, 1, 2, 3],
      boss_fight_support.fought(rows: [
        boss_fight_support.kit_special(mordechai, barrage, 0),
      ]),
      fn(fight, number) {
        boss_fight_support.joined(
          fight,
          number + 3,
          along(facing(number), 20.0),
        )
      },
    )
  let fight = boss_fight_support.run(opened, 12_000)
  assert boss_fight_support.cast_times(fight, barrage_child)
    == [3000, 4500, 6000, 7500]
  assert boss_fight_support.strikes(fight, barrage) == []
    as "the parent's own rows strike no one"
  // A child opens as a turn starts, so its 0x7ff still has the facing before that turn.
  list.map2(
    boss_fight_support.casts(fight, barrage_child),
    [0, 0, 1, 2],
    fn(cast, number) {
      assert float.loosely_equals(
        yaw_of(cast.1),
        with: facing(number),
        tolerating: 0.001,
      )
    },
  )
  list.index_map(
    boss_fight_support.casts(fight, barrage_child),
    fn(cast, number) {
      let gos = list.map([500, 750, 1000, 1250], int.add(cast.0, _))
      let struck_by_it = fn(player) {
        list.filter_map(
          boss_fight_support.struck(fight, barrage_child),
          fn(strike) {
            case
              strike.1 == boss_fight_support.unit_of(player)
              && list.contains(gos, strike.0)
            {
              True -> Ok(strike.0)
              False -> Error(Nil)
            }
          },
        )
      }
      assert struck_by_it(number + 3) == gos
        as "each child strikes along the facing at its own gos"
      assert struck_by_it(number + 2) == []
        as "and not along the facing before it"
    },
  )
  // He dies during the second turn.
  let died =
    boss_fight_support.run(opened, 4700)
    |> boss_fight_support.told(input: creature_fight.Killed)
    |> boss_fight_support.run(12_000)
  assert boss_fight_support.cast_times(died, barrage_child) == [3000, 4500]
  list.each(boss_fight_support.casts(died, barrage_child), fn(cast) {
    assert list.length(boss_fight_support.finished(died, { cast.1 }.cast_id))
      == 1
  })
  assert list.filter(boss_fight_support.struck(died, barrage_child), fn(strike) {
      strike.0 > 4700
    })
    == []
    as "the turn and every child end"
}
