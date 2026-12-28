//// What a press the server cannot build says: the refusal's log names what is missing
//// and no issue, and a press is logged once for its key.
////
//// - A refused right-click is answered with its result and logged once for its key
////   (`cast_press.not_built_refusal`); the key's family says which cast it was.
//// - The press's own path for an ability is `cast_test`'s
////   `a_non_normal_ability_is_refused_285_and_logged_once_test`.

import connection/intent_support
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/spell_effect_tick
import genesis_prime/data/message/spell_finished
import genesis_prime/data/message/spell_go
import genesis_prime/data/message/spell_started
import genesis_prime/data/table/id.{Spell4BaseId, Spell4Id}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/table/spell4
import genesis_prime/data/table/spell_level
import genesis_prime/platform/step/step.{LogWarning}
import genesis_prime/shared/item/loadout
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/ability_book
import genesis_prime/shared/spell/class_resource
import genesis_prime/shared/spell/spell_area
import genesis_prime/shared/spell/spell_plan
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/state as cast_state
import gleam/dict
import gleam/int

import gleam/list
import gleam/option.{None, Some}
import gleam/string
import shared/spell/ability_book_support
import support/client_tables
import support/fixture_tables
import support/planted_table.{Integer}
import support/spell_tables
import tools/owned_test
import unit/cast/cast_support as support
import unit/cast/class_resource_support
import unitest

/// One family of `Unbuilt` key: the key for Spell4 100, and the log its first press writes.
type Family {
  Family(name: String, key: cast_state.Unbuilt, first_log: String)
}

pub fn a_press_the_server_cannot_build_is_refused_and_logged_once_with_what_is_missing_test() -> Nil {
  use <- owned_test.run(5000)
  let why =
    "has a cast condition of the PrerequisiteType 118, which the server does not read"
  list.each(
    [
      Family(
        "a quest button's shortcut cast",
        cast_state.UnbuiltShortcut(spell4_id: 100),
        "the shortcut cast of Spell4 100 " <> why <> ": it is refused with 285",
      ),
      Family(
        "the use of an item's spell",
        cast_state.UnbuiltItemSpell(spell4_id: 100),
        "the use of an item whose spell is Spell4 100 "
          <> why
          <> ": it is refused with 285",
      ),
      Family(
        "an activate cast",
        cast_state.UnbuiltSpell(spell4_id: 100),
        "the activate cast of Spell4 100 " <> why <> ": it is refused with 285",
      ),
    ],
    fn(family) {
      let refuse = fn(state) {
        let assert Ok(taken) =
          cast_press.not_built_refusal(
            cast: state,
            client_cast_id: 7,
            spell4_id: 100,
            key: family.key,
            result: cast_result.IllegalSpellCast,
            why:,
          )
          as family.name
        taken
      }
      let #(state, first) = refuse(cast_state.new())
      assert support.logs(effects: first) == [#(LogWarning, family.first_log)]
        as family.name
      assert support.refusal_results(effects: first) == [285] as family.name
      let #(_, second) = refuse(state)
      assert support.logs(effects: second) == [] as family.name
      assert support.refusal_results(effects: second)
        == support.refusal_results(effects: first)
        as family.name
      assert !string.contains(string.lowercase(family.first_log), "issue")
        && !string.contains(family.first_log, "#")
        as family.name
    },
  )
}

pub fn the_abilities_a_hit_row_placement_held_back_are_accepted_by_a_press_test() -> Nil {
  use <- owned_test.run(60_000)
  use <- unitest.guard(client_tables.present())
  let tables = client_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  list.each(
    list.append(
      spell_tables.flag_8_abilities,
      spell_tables.flag_0_or_2_abilities,
    ),
    fn(spell4_id) {
      let assert Ok(row) =
        list.find(spell_level.all(tables), fn(row) {
          row.spell4_id == spell4_id && loadout.is_class_ability(row:)
        })
        as "the ability is a class ability row"
      let assert Ok(spell4_row) = spell4.get(tables:, id: Spell4Id(spell4_id))
        as "the ability is a Spell4 row"
      let base = Spell4BaseId(spell4_row.spell4_base_id_base_spell)
      let assert Ok(ability) = spell_plan.in_plans(plans:, base:)
        as "the plans hold the ability"
      let resource = class_resource_support.resource_of(row.class_id)
      let caster =
        cast_state.Caster(
          ..support.caster(),
          abilities: [base],
          book: [base],
          resources: class_resource.new(
            resource: class_resource.Resource(..resource, start: resource.max),
            properties: class_resource_support.properties_of(
              class_id: row.class_id,
              changes: [],
              level: row.character_level,
            ),
          ),
          player: prerequisite.Player(
            ..support.caster().player,
            class_id: row.class_id,
            level: row.character_level,
          ),
          checker: prerequisite.Checker(
            items: [],
            book: [base],
            world_difficulty: 0,
            in_duel: False,
            healthy_gaming_state: 0,
            tradeskill_tiers: prerequisite.no_tradeskill_tiers(),
            bar: None,
            achievements: None,
            materials: [],
            generic_unlocks: None,
            looks: None,
            amps: None,
            entitlements: None,
          ),
        )
      let assert Ok(resolution) =
        cast_press.resolved(
          cast: cast_state.new(),
          caster:,
          bag_spell: ability.spell4_id,
          ability:,
        )
        as "the press resolves to a spell"
      let verdict =
        cast_press.verdict(
          cast: cast_state.new(),
          caster:,
          spell: resolution.spell,
          now_ms: 100_000,
          is_release: False,
          target_subject: None,
          level_refusal: None,
        )
      assert case verdict {
        cast_state.Accept(..) -> True
        cast_state.Refuse(..)
        | cast_state.NotBuilt(..)
        | cast_state.Hold(..)
        | cast_state.HoldForCast -> False
      }
        as "a press of the ability is accepted with its class resource full"
    },
  )
}

/// The level 10 Esper: the ability bag the loadout gives (Telekinetic Storm, base 19024, at
/// bag index 12: the Recall Ability item sits after the innate, and a recording of this server
/// taken before the item had the Storm at 11), the book, and the class resource full.
fn level_10_esper(
  tables tables: table_store.Tables,
) -> #(cast_state.Caster, Int) {
  let esper = 3
  let loadout = ability_book_support.loadout_of(tables:, class_id: esper)
  let bag = ability_book.bag(loadout:, level: 10)
  let book = ability_book.book(tables:, loadout:, level: 10)
  let resource = class_resource_support.resource_of(esper)
  let caster =
    cast_state.Caster(
      ..support.caster(),
      abilities: bag,
      book:,
      resources: class_resource.new(
        resource: class_resource.Resource(..resource, start: resource.max),
        properties: class_resource_support.properties_of(
          class_id: esper,
          changes: [],
          level: 10,
        ),
      ),
      player: prerequisite.Player(
        ..support.caster().player,
        class_id: esper,
        level: 10,
      ),
      checker: prerequisite.Checker(
        items: [],
        book:,
        world_difficulty: 0,
        in_duel: False,
        healthy_gaming_state: 0,
        tradeskill_tiers: prerequisite.no_tradeskill_tiers(),
        bar: None,
        achievements: None,
        materials: [],
        generic_unlocks: None,
        looks: None,
        amps: None,
        entitlements: None,
      ),
    )
  let assert Ok(index) =
    list.index_map(bag, fn(base, index) { #(base, index) })
    |> list.find(fn(entry) { entry.0 == Spell4BaseId(19_024) })
    as "the level 10 Esper's bag holds Telekinetic Storm"
  #(caster, index.1)
}

pub fn a_press_of_telekinetic_storm_on_the_level_10_espers_bag_is_cast_and_its_damage_ticks_test() -> Nil {
  use <- owned_test.run(60_000)
  // The fixture's Esper holds no Mind Over Body (SpellLevel 767, level 6, Spell4 32820) and no
  // Phantasmal Armor (773, level 6, Spell4 32823), which sit before Telekinetic Storm in the bag;
  // the tests that press them add each row as it is.
  let added = fn(rows, id, spell4_id) {
    let assert Ok(rows) =
      fixture_tables.add(rows:, table: "SpellLevel", copy_of: 647, id:, with: [
        #("characterLevel", Integer(6)),
        #("spell4Id", Integer(spell4_id)),
      ])
    rows
  }
  let rows = added(added(fixture_tables.rows(), 767, 32_820), 773, 32_823)
  use tables <- fixture_tables.on_rows(rows:, reaching: [])
  let plans = spell_plan.plans_with_later(tables:)
  let #(caster, bag_index) = level_10_esper(tables:)
  assert bag_index == 14
    as "the bag puts Telekinetic Storm at bag index 14: three after the 11 an earlier recording of this server shows, since the Recall Ability item, the House item and the Escape House item now sit after the innate"
  let #(_, first) =
    support.pressed_raw_in(
      plans:,
      state: cast_state.new(),
      caster:,
      bag_index:,
      target: 0,
      at: 1000,
    )
  assert support.refused_in(effects: first) == []
    as "a press of bag index 12 is not refused with a 0x7fc (SpellUnknown): the ability is built"
  // The child 32828 holds row 62036: the area rule's ticking row, struck at its go.
  let assert Ok(area) =
    spell_area.of_spell(
      areas: spell_area.areas(tables:),
      spell4_id: Spell4Id(32_828),
    )
    as "the area load holds Telekinetic Storm's child"
  let assert Ok(strike) = spell_area.phase(spell: area, phase: 0, spent: None)
    as "the child has a first phase"
  // The press's spell 32814 starts the Hit spell 43248 on the caster; its area Proxies (row
  // 98835) start 32828 on each unit the area selects, and 32828's go strikes with row 62036.
  let creature = fn(asked: cast_state.GoAsked) {
    case asked.spell4_id {
      Spell4Id(43_248) -> [
        support.hit_with(
          unit_id: 10,
          unit: cast_state.HitCreature(life: 1),
          descriptions: [],
          controls: [],
          ticking: [],
        ),
      ]
      Spell4Id(32_828) -> [
        support.hit_with(
          unit_id: 10,
          unit: cast_state.HitCreature(life: 1),
          descriptions: [],
          controls: [],
          ticking: strike.ticking,
        ),
      ]
      _ -> []
    }
  }
  let press = fn(taken_by: String) {
    let intent = case taken_by {
      "the hold" ->
        intent_support.held(body: support.hold_body(
          bag_index:,
          target: 0,
          held: 1,
        ))
      _ ->
        intent_support.pressed(body: support.press_body(
          client_cast_id: 9,
          bag_index:,
          target: 0,
          press: 1,
        ))
    }
    let assert Ok(taken) =
      cast.take(
        target_of: support.creature_in_sight,
        cast: cast_state.new(),
        asked: intent,
        caster:,
        plans:,
        now: support.at(ms: 1000),
      )
      as "a press or a hold that fits the message is taken"
    let #(state, raw) = support.then_procs(step: taken, caster:, at: 1000)
    let #(state, effects) =
      support.answered_each(
        caster:,
        state:,
        effects: raw,
        at: 1000,
        struck_of: creature,
        rolls: [],
        poses: dict.new(),
      )
    #(state, effects)
  }
  list.each(["the press", "the hold"], fn(by) {
    let #(_, effects) = press(by)
    assert support.refused_in(effects:) == []
      as { by <> " is not refused with a 0x7fc: the ability is built" }
    assert list.map(support.writes(effects:), fn(frame) { frame.message_id })
      |> list.filter(fn(id) {
        id == spell_started.message_id || id == spell_go.message_id
      })
      != []
      as { by <> " is answered with the cast's 0x7ff and 0x7f4" }
  })
  // The press's cast runs: the go lists row 62036, its ticks arrive as 0x7f8 and the 0x7fe
  // follows at the aura's end, 7000 ms after the cast's start.
  let #(state, effects) = press("the press")
  assert support.goes_in(effects:) != []
    as "the press's go is sent (the damage row 62036 has a delay, so its strikes arrive as ticks, not in the go)"
  let #(_, steps) =
    run_ticks(
      caster:,
      state:,
      pending: support.due_of(effects:, now_ms: 1000),
      creature:,
      steps: [],
    )
  let ticks =
    list.flat_map(steps, fn(step) {
      list.map(
        support.decoded_in(
          effects: step.1,
          message_id: spell_effect_tick.message_id,
          decode: spell_effect_tick.decode,
        ),
        fn(tick) { #(step.0, tick.spell4_effects_id) },
      )
    })
  assert ticks
    == [
      #(3000, 62_036),
      #(4000, 62_036),
      #(5000, 62_036),
      #(6000, 62_036),
      #(7000, 62_036),
      #(8000, 62_036),
    ]
    as "six 0x7f8, 2000 to 7000 ms after the cast's start (the marked guess: delay 1000, tickTime 1000, a tick at the end kept)"
  let finished =
    list.filter(steps, fn(step) {
      support.frames_of(message_id: spell_finished.message_id, effects: step.1)
      != []
    })
  assert list.map(finished, fn(step) { step.0 }) |> list.unique == [8000]
    as "every 0x7fe (one for each cast the press starts) follows at 7000 ms after the press, the aura's end"
  Nil
}

/// Every timer the effects start fires at its time, earliest first, and each timer those
/// steps start, until none is left: each go strikes the units `creature` gives, and each tick
/// strike is answered as a landed hit on its unit.
fn run_ticks(
  caster caster: cast_state.Caster,
  state state: cast_state.State,
  pending pending: List(#(Int, step.TimerId)),
  creature creature: fn(cast_state.GoAsked) -> List(cast_state.Struck),
  steps steps: List(#(Int, List(cast_state.Effect))),
) -> #(cast_state.State, List(#(Int, List(cast_state.Effect)))) {
  case list.sort(pending, fn(a, b) { int.compare(a.0, b.0) }) {
    [] -> #(state, steps)
    [#(due, timer), ..rest] -> {
      let #(state, raw) = support.fired_raw_as(caster:, state:, timer:, at: due)
      let #(state, answered) =
        support.answered_each(
          caster:,
          state:,
          effects: raw,
          at: due,
          struck_of: creature,
          rolls: [],
          poses: dict.new(),
        )
      let #(state, effects) =
        support.ticks_closed(state:, effects: answered, close: fn(state, asked) {
          cast.ticked(
            cast: state,
            caster:,
            now: support.at(ms: due),
            asked:,
            struck: Some(
              support.hit_with(
                unit_id: asked.unit_id,
                unit: cast_state.HitCreature(life: asked.life),
                descriptions: [],
                controls: [],
                ticking: [],
              ),
            ),
          )
        })
      let cancelled = support.cancelled_timers(effects:)
      run_ticks(
        caster:,
        state:,
        pending: list.append(
          list.filter(rest, fn(other) { !list.contains(cancelled, other.1) }),
          support.due_of(effects:, now_ms: due),
        ),
        creature:,
        steps: list.append(steps, [#(due, effects)]),
      )
    }
  }
}

pub fn a_press_of_a_bag_ability_an_amp_gates_is_refused_as_unknown_only_while_it_is_locked_test() -> Nil {
  use <- owned_test.run(60_000)
  // A Spellslinger's gated ability whose spell the plans build, Spell4Base 23463 (SpellLevel row
  // of Spell4 39116), is in its bag whether or not its AMP is held; the caster's locked list says
  // whether the press reaches it. (The spell of Spell4Base 23274 is left out of the plans, so
  // its press is refused as unknown whether or not it is locked.)
  let tables = fixture_tables.shared()
  let plans = spell_plan.plans_with_later(tables:)
  let base = Spell4BaseId(23_463)
  let pressed = fn(locked) {
    let caster =
      cast_state.Caster(..support.caster(), abilities: [base], locked:)
    let #(_, effects) =
      support.pressed_raw_in(
        plans:,
        state: cast_state.new(),
        caster:,
        bag_index: 0,
        target: 0,
        at: 1000,
      )
    list.map(support.refused_with(effects:), fn(refused) { refused.2 })
  }
  assert pressed([base]) == [4]
    as "a press of a locked ability is refused with 4 (SpellUnknown), the server's choice: the client does not send it"
  assert !list.contains(pressed([]), 4)
    as "a press of the same ability with its AMP held is not refused as unknown: its spell is planned"
}
