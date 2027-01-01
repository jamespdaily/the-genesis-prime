//// The cast rule's use of a unit with no activate spell (`genesis_prime/unit/cast/cast.activate_unit`),
//// the client's 0xb3. Expected values come from these places.
//// - `opcode.0xb3` and `0x14039d510`: the client sends 0xb3 only when the unit's activate
////   spell is 0 (the creature's pick, `0x14046c580`); a unit that has a spell is cast at
////   with 0x97 (`cast_activate_test`). The use is at once, with no cast.
//// - `0x14039d2c0` (ClickInteraction) and `0x140c48c48` (the interaction kind table's
////   entry of kind 39, Interact): the client sends 0xb3 only for a unit whose interaction
////   entry is active and within the entry's range, which is 5.0 for the entry's 0.0, measured
////   edge to edge in three dimensions with no height limit (`0x1403ebe80`).
//// - Creature2 26462 (the Seaspine Mollusk): activate spell 1817 behind Prerequisite 9358,
////   and the default activate spell 8 when that fails (`cast_activate_test`).
//// - Creature2 73500 (the primal manifestation of quest 10520's objective 21294): it has
////   no activate column.
//// - Creature2 34758 (a market terminal): activate spell 38925 behind Prerequisite 13244, a
////   type 94 condition (comparison 2) on quest 7153's objective 0: the spell is picked
////   while the unit's checklist bit is clear, and the default spell 8 once it is set.

import character/world_entry_support
import connection/intent_support
import genesis_prime/character/message as character_message
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/client_activate_unit.{ClientActivateUnit}
import genesis_prime/data/message/interaction_result
import genesis_prime/data/table/creature2
import genesis_prime/data/table/id.{Creature2Id}
import genesis_prime/data/world/spawn_id.{SpawnId}
import genesis_prime/platform/step/step.{LogWarning, Now}
import genesis_prime/root/server
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/player/zone_exit
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/quest/objective_link
import genesis_prime/shared/quest/quest_view.{type QuestView}
import genesis_prime/shared/spell/activate
import genesis_prime/shared/unit/unit_news.{CastStarted}
import genesis_prime/unit/cast/cast
import genesis_prime/unit/cast/press as cast_press
import genesis_prime/unit/cast/state.{type Effect} as cast_state
import genesis_prime/unit/input as unit_input
import genesis_prime/unit/intent/unit as intent_unit
import genesis_prime/unit/out as unit_out
import genesis_prime/unit/spell/casting
import genesis_prime/unit/state as unit_state
import genesis_prime/unit/unit_settings.{type UnitSettings, UnitSettings}
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import root/unit_take_support
import support/character_tables
import support/fixture_tables
import support/game_connection_support
import support/place_support
import support/portal_support
import support/quest_support
import support/zone_exit_support
import tools/owned_test
import unit/cast/cast_support as support

const the_mollusk = 26_462

const a_manifestation = 73_500

const a_market_terminal = 34_758

const a_linked_creature = 10_036

const market_quest = 7153

const a_cannon = 11_251

const its_unit = 5000

// Hit radii of exactly representable size: the player's and the unit's.
const caster_radius = 0.5

const unit_radius = 0.25

/// The unit of the creature, `east` units east of the standing caster.
fn unit(
  creature creature: Int,
  checklist_index checklist_index: Int,
  east east: Float,
  offered offered: Bool,
) -> cast_state.UsedUnit {
  let assert Ok(row) =
    creature2.get(fixture_tables.shared(), Creature2Id(creature))
    as "the fixture holds the creature's row"
  cast_state.UsedUnit(
    creature_id: creature,
    creature: activate.creature_of(row:),
    checklist_index:,
    link: activate.NoLink,
    body: activate.Body(
      place: place_support.at(
        world_id: 3460,
        world_zone_id: 6009,
        x: 4096.0 +. east,
        y: 0.0,
        z: 512.0,
      ),
      radius: unit_radius,
    ),
    alive: True,
    offered:,
    limits: activate.use_limits,
  )
}

/// What the caster's 0xb3 for `unit_id` gives, when the units its client shows are these,
/// by unit id.
fn used_by(
  caster caster: cast_state.Caster,
  seen seen: List(#(Int, cast_state.UsedUnit)),
  unit_id unit_id: Int,
) -> List(Effect) {
  let units = dict.from_list(seen)
  let assert Ok(body) =
    client_activate_unit.encode(ClientActivateUnit(unit_id:))
    as "a unit id fits the message"
  cast.activate_unit(
    cast: cast_state.new(),
    used: intent_support.unit_activation(body:),
    caster:,
    activations: activate.activations(tables: fixture_tables.shared()),
    unit_of: fn(unit) { dict.get(units, unit) },
    caster_radius:,
  )
}

fn used(
  seen seen: List(#(Int, cast_state.UsedUnit)),
  unit_id unit_id: Int,
) -> List(Effect) {
  used_by(caster: support.activating_caster(), seen:, unit_id:)
}

/// The one warning a refused 0xb3 gives: nothing else is done.
fn refusal_text(effects effects: List(Effect)) -> String {
  let assert [cast_state.Log(level: LogWarning, text:)] = effects
    as "a refused use is logged and nothing else: no Activated, no write"
  text
}

pub fn a_client_activate_unit_on_a_unit_with_no_activate_spell_is_used_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  assert used(
      seen: [
        #(
          its_unit,
          unit(
            creature: a_manifestation,
            checklist_index: 2,
            east: 1.0,
            offered: True,
          ),
        ),
      ],
      unit_id: its_unit,
    )
    == [
      cast_state.Activated(
        unit_id: its_unit,
        creature_id: a_manifestation,
        alive_at_press: True,
        by_item: False,
        cast_id: None,
      ),
    ]
    as "a creature with no activate column is used with no cast and no wait"
}

pub fn a_client_activate_unit_on_a_unit_with_an_activate_spell_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let text =
    used(
      seen: [
        #(
          its_unit,
          unit(
            creature: the_mollusk,
            checklist_index: 0,
            east: 1.0,
            offered: True,
          ),
        ),
      ],
      unit_id: its_unit,
    )
    |> refusal_text
  assert string.contains(text, "0x97")
    as "the log says the client casts such a unit with 0x97"
}

pub fn a_client_activate_unit_on_a_unit_the_client_does_not_show_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let text =
    used(
      seen: [
        #(
          its_unit,
          unit(
            creature: a_manifestation,
            checklist_index: 2,
            east: 1.0,
            offered: True,
          ),
        ),
      ],
      unit_id: its_unit + 1,
    )
    |> refusal_text
  assert string.contains(text, "no creature or object") as "the log says why"
}

pub fn a_client_activate_unit_is_refused_out_of_the_interaction_range_test() -> Nil {
  use <- owned_test.run(10_000)
  let used_at = fn(east) {
    used(
      seen: [
        #(
          its_unit,
          unit(
            creature: a_manifestation,
            checklist_index: 2,
            east:,
            offered: True,
          ),
        ),
      ],
      unit_id: its_unit,
    )
  }
  assert used_at(5.75)
    == [
      cast_state.Activated(
        unit_id: its_unit,
        creature_id: a_manifestation,
        alive_at_press: True,
        by_item: False,
        cast_id: None,
      ),
    ]
    as "the gap between the edges is 5.75 less 0.5 and 0.25, exactly the range 5.0: within it"
  let text = refusal_text(effects: used_at(6.0))
  assert string.contains(text, "range")
    as "the gap of 5.25 is out of the range 5.0: the use is logged and counts nothing"
}

pub fn a_client_activate_unit_on_a_unit_the_server_does_not_offer_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let text =
    used(
      seen: [
        #(
          its_unit,
          unit(
            creature: a_manifestation,
            checklist_index: 2,
            east: 1.0,
            offered: False,
          ),
        ),
      ],
      unit_id: its_unit,
    )
    |> refusal_text
  assert string.contains(text, "not offered")
    as "a unit that neither an open objective with its bit clear nor a path mission counts a use of is not offered its interaction, so the client never sends the use"
}

pub fn a_client_activate_unit_on_a_dead_creature_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  let dead =
    cast_state.UsedUnit(
      ..unit(
        creature: a_manifestation,
        checklist_index: 2,
        east: 1.0,
        offered: True,
      ),
      alive: False,
    )
  let text = used(seen: [#(its_unit, dead)], unit_id: its_unit) |> refusal_text
  assert string.contains(text, "dead")
    as "a creature its client shows dead is not offered its interaction (0x140c48c48), so the client never sends the use: it is logged and counts nothing, though it is within reach and offered"
}

/// What the 0xb3 for the market terminal (index 5) gives a caster whose quest 7153
/// holds this progress for its one objective.
fn market_terminal_used(progress progress: Int) -> List(Effect) {
  used_by(
    caster: cast_state.Caster(
      ..support.activating_caster(),
      quests: quest_support.view_of(rows: [
        quest_support.accepted(quest_id: market_quest, progress: [progress]),
      ]),
    ),
    seen: [
      #(
        its_unit,
        unit(
          creature: a_market_terminal,
          checklist_index: 5,
          east: 1.0,
          offered: True,
        ),
      ),
    ],
    unit_id: its_unit,
  )
}

pub fn a_client_activate_unit_picks_with_the_checklist_bit_of_the_unit_test() -> Nil {
  use <- owned_test.run(10_000)
  assert string.contains(
    refusal_text(effects: market_terminal_used(progress: 0)),
    "activate spell is 38925",
  )
    as "bit 5 of quest 7153's objective is clear: Prerequisite 13244 passes and the column's spell is picked"
  assert market_terminal_used(progress: 32)
    == [
      cast_state.Activated(
        unit_id: its_unit,
        creature_id: a_market_terminal,
        alive_at_press: True,
        by_item: False,
        cast_id: None,
      ),
    ]
    as "bit 5 is set: the condition fails and the next column, prerequisite 0 with spell 0, wins: no activate spell, so the client's use is at once (0x14046c580)"
}

/// What the 0xb3 for Creature2 10036, which has no activate spell and a questAnim link to
/// quest 3244's objective 0, gives a caster whose quest log is this one, when the server
/// offers the unit by another objective's count: the link is read by the rule that reads
/// it (genesis_prime/shared/quest/objective_link `of`).
fn linked_creature_used(quests quests: QuestView) -> List(Effect) {
  let tables = fixture_tables.shared()
  let caster = cast_state.Caster(..support.activating_caster(), quests:)
  let assert Ok(row) =
    creature2.get(tables:, id: Creature2Id(a_linked_creature))
    as "the fixture holds the creature's row"
  let link =
    objective_link.of(
      tables:,
      activations: activate.activations(tables:),
      subject: cast_press.subject_for_use(
        cast: cast_state.new(),
        caster:,
        unit_id: its_unit,
        checklist_index: 0,
      ),
      quests:,
      row:,
      checklist_index: 0,
    )
  used_by(
    caster:,
    seen: [
      #(
        its_unit,
        cast_state.UsedUnit(
          ..unit(
            creature: a_linked_creature,
            checklist_index: 0,
            east: 1.0,
            offered: True,
          ),
          link:,
        ),
      ),
    ],
    unit_id: its_unit,
  )
}

pub fn a_use_of_a_creature_with_no_open_link_is_refused_test() -> Nil {
  use <- owned_test.run(10_000)
  assert linked_creature_used(
      quests: quest_support.view_of(rows: [
        quest_support.accepted(quest_id: 3244, progress: [0]),
      ]),
    )
    == [
      cast_state.Activated(
        unit_id: its_unit,
        creature_id: a_linked_creature,
        alive_at_press: True,
        by_item: False,
        cast_id: None,
      ),
    ]
    as "quest 3244 is Accepted with its objective 4242 open: the link is open, and a creature with no activate spell is used at once"
  let text =
    linked_creature_used(
      quests: quest_support.view_of(rows: [
        quest_support.active(
          quest_id: 3244,
          state: 2,
          placeholder: 0,
          tracked: False,
          done_mask: 0b1,
          progress: [1],
        ),
      ]),
    )
    |> refusal_text
  assert string.contains(text, "link")
    as "objective 4242 is done: the client offers the creature nothing, so the use is logged and counts nothing"
}

/// The cannon (Creature2 11251) of unit 5000 as the caster's picture shows it: it stands one
/// unit east of the standing caster at the spawn 18042 and holds the bit `checklist_index` of
/// a checklist objective, taken by the rule at the time.
fn cannon_shown(checklist_index checklist_index: Int) -> activate.Target {
  support.usable_spawn_at(
    creature_id: a_cannon,
    spawn_id: SpawnId(18_042),
    checklist_index:,
    x: 4097.0,
    radius: unit_radius,
  )
}

/// The right-click of the cannon of unit 5000, taken or refused by the rule at the time, with
/// the unit as the picture shows it (`target`).
fn cannon_pressed(
  state state: cast_state.State,
  target target: activate.Target,
  at ms: Int,
) -> Result(#(cast_state.State, List(Effect)), cast_state.Refusal) {
  support.right_click_by(
    caster: support.activating_caster(),
    state:,
    activations: activate.activations(tables: fixture_tables.shared()),
    unit_id: its_unit,
    seen: fn(unit_id) {
      case unit_id == its_unit {
        True -> target
        False -> activate.Unseen
      }
    },
    caster_radius:,
    at: ms,
  )
}

/// The right-click of the cannon of unit 5000, which the rule takes.
fn cannon_clicked(
  state state: cast_state.State,
  checklist_index checklist_index: Int,
  at ms: Int,
) -> #(cast_state.State, List(Effect)) {
  let assert Ok(taken) =
    cannon_pressed(state:, target: cannon_shown(checklist_index:), at: ms)
    as "a right-click of a unit in range is taken"
  taken
}

/// The state of a player under a live cast of Spell4 56662, the spell Prerequisite 23269
/// names (`support.under_a_cast_of`).
fn under_a_cast_of_56662(at ms: Int) -> cast_state.State {
  support.under_a_cast_of(spell4_id: 56_662, at: ms)
}

/// The activations the state holds, by cast id.
fn activations_held(
  state state: cast_state.State,
) -> List(cast_state.Activating) {
  list.filter_map(dict.values(state.casts), fn(live) {
    case live.activation {
      Some(activating) -> Ok(activating)
      None -> Error(Nil)
    }
  })
}

pub fn a_press_of_a_cannon_of_creature_11251_picks_spell_56641_and_counts_its_use_at_the_press_test() -> Nil {
  use <- owned_test.run(60_000)
  // Creature2 11251: activate column 0 is Spell4 56641 (castTime 0) behind Prerequisite 23269,
  // a type 15 condition that a player under no live cast of Spell4 56662 passes; column 1 is
  // Spell4 56661 (castTime 4000) behind none, picked only when column 0 fails. Its own
  // activateSpellCastTime is 0.
  //
  // A bare player: column 0, an instant cast, so the use counts at the press.
  let #(bare, pressed) =
    cannon_clicked(state: cast_state.new(), checklist_index: 3, at: 1000)
  let assert [CastStarted(start: started)] = support.tells(effects: pressed)
    as "the map is told the start once"
  assert started.spell4_id == 56_641
    as "the pick is column 0, Spell4 56641: Prerequisite 23269 passes for a player under no cast of 56662"
  assert support.started_timers(effects: pressed) == []
    as "Spell4 56641 has a cast time of 0: no go timer is started"
  assert support.activations(effects: pressed) == []
    as "the go waits for the client's answer to the interaction, which it sends at once"
  // The client's answer 1 (Succeeded) comes at the press (the word is the spell's base id,
  // 36260, plus one), and the go it asks is answered as a round that struck nobody.
  let assert Ok(#(bare, asked)) =
    support.interaction_answered(
      state: bare,
      cast_id: support.pressed_id(effects: pressed),
      result: interaction_result.Succeeded,
      word: 36_261,
      caster: support.caster(),
      at: 1000,
    )
    as "the client's answer to the cast's interaction is taken"
  let #(bare, answered) =
    support.answered_with_no_targets(state: bare, effects: asked, at: 1000)
  let assert [#(unit_id, creature_id, alive_at_press, by_item, Some(_))] =
    support.activations(effects: answered)
    as "the use is counted once, by the cast, at the press, with no cast time to wait"
  assert unit_id == its_unit
    && creature_id == a_cannon
    && alive_at_press
    && !by_item
    as "of the cannon, which lived at the press"
  assert activations_held(state: bare) == []
    as "the instant cast holds no activation after its go"
  // A press of a unit the picture does not show counts nothing: the rule refuses it with
  // CasterMustHaveTarget and starts no cast.
  let assert Ok(#(unseen, refused)) =
    cannon_pressed(state: cast_state.new(), target: activate.Unseen, at: 1000)
    as "a press of a unit the picture does not show is answered, not dropped"
  assert support.refusals(effects: refused)
    == [cast_result.CasterMustHaveTarget]
    && support.activations(effects: refused) == []
    && support.started_timers(effects: refused) == []
    as "it is refused with CasterMustHaveTarget and counts no use"
  assert unseen == cast_state.new() as "and it leaves the state as it was"
  // A player under a live cast of Spell4 56662: Prerequisite 23269 fails, so the pick is
  // column 1, Spell4 56661, which waits its 4000 ms before its go.
  let #(state, pressed) =
    cannon_clicked(
      state: under_a_cast_of_56662(at: 500),
      checklist_index: 3,
      at: 1000,
    )
  let assert [CastStarted(start: started)] = support.tells(effects: pressed)
    as "the map is told the start once"
  assert started.spell4_id == 56_661
    as "the pick is column 1, Spell4 56661: column 0's prerequisite fails for a player under a cast of 56662"
  assert support.activations(effects: pressed) == []
    as "no use is counted at the press"
  assert list.map(support.started_timers(effects: pressed), fn(timer) {
      timer.1
    })
    == [4000]
    as "the go waits the spell's 4000 ms"
  let assert [activating] = activations_held(state:)
    as "the press holds one activation"
  assert activating.checklist_index == 3
    && activating.unit_id == its_unit
    && activating.creature_id == a_cannon
    && activating.spawn_id == SpawnId(18_042)
    as "the activation carries the unit's index and spawn, the bit its use sets"
  // The final go raises the one use, once, at 4000 ms after the press.
  let #(_, fired) = support.run_timers(state:, effects: pressed, from_ms: 1000)
  let activated =
    list.flat_map(fired, fn(step) { support.activations(effects: step.1) })
  let assert [#(unit_id, creature_id, alive_at_press, by_item, Some(_))] =
    activated
    as "the final go raises one use, by the cast"
  assert unit_id == its_unit
    && creature_id == a_cannon
    && alive_at_press
    && !by_item
    as "of the cannon, which lived at the press"
  assert list.map(fired, fn(step) { step.0 })
    |> list.any(fn(at_ms) { at_ms == 5000 })
    as "at 5000 ms"
  // A cancel before the go counts nothing.
  let id = support.pressed_id(effects: pressed)
  let assert Ok(#(_, cancelled)) =
    support.cancelled(
      state:,
      cast_id: id,
      reason: cast_result.SpellCancelled,
      bit: 1,
      at: 3000,
    )
    as "the client's 0x801 is taken"
  assert support.activations(effects: cancelled) == []
    && support.cancelled_timers(effects: cancelled) != []
    as "a cancelled press counts no use and its go timer is cancelled"
  // The target gone from the picture before the go counts nothing: the go's use finds no
  // unit to credit.
  let #(_, entered) = world_entry_support.entering(class_id: 1, level: 1)
  let unit_settings =
    server.unit_settings_of(settings: game_connection_support.settings())
  let #(_, outs) =
    casting.cast_effects(
      entered:,
      unit_settings:,
      now: Now(monotonic_ms: 5000, filetime: 0),
      effects: [
        cast_state.Activated(
          unit_id: its_unit,
          creature_id: a_cannon,
          alive_at_press: True,
          by_item: False,
          cast_id: Some(id),
        ),
      ],
    )
  assert list.all(outs, fn(out) {
    case out {
      unit_out.ToCharacter(message: character_message.Event(..)) -> False
      _ -> True
    }
  })
    as "a use of a unit the picture no longer shows tells the character no event"
}

// ---- a portal with no activate spell, through the unit ----

/// Creature2 50431, the Exile portal into world 2189, InstancePortal 80 of type 1.
const an_exit_portal = 50_431

/// The unit settings over the fixture's tables with these exits.
fn with_exits(exits exits: zone_exit.Exits) -> UnitSettings {
  UnitSettings(
    ..world_entry_support.unit_settings(),
    tables: zone_exit_support.over(tables: character_tables.shared(), exits:),
  )
}

fn with_stored_exits() -> UnitSettings {
  UnitSettings(
    ..world_entry_support.unit_settings(),
    tables: zone_exit_support.migrated(tables: character_tables.shared()),
  )
}

/// The uses the unit tells its character for a player of the side who is shown the
/// creature `edge` metres from its own edge, and clicks it (0xb3). The shown unit's hit
/// radius is 4 (`portal_support.seeing_as`).
fn clicked(
  creature creature: Int,
  faction faction: Int,
  level level: Int,
  edge edge: Float,
  settings settings: UnitSettings,
) -> List(objective_event.Event) {
  let player = portal_support.player_of(faction:, level:)
  let radius =
    hit_radius.of_playing(
      tables: settings.tables,
      race_id: player.identity.race_id,
    )
  let shown =
    portal_support.seeing(
      unit: player,
      creature_id: creature,
      place: portal_support.along_x(unit: player, metres: edge +. radius +. 4.0),
    )
  used_by_press(shown, settings:)
}

/// What the player's 0xb3 for `portal_support.portal_unit` counts, by the unit's take.
fn used_by_press(
  player: unit_state.State,
  settings settings: UnitSettings,
) -> List(objective_event.Event) {
  let #(_, outs) =
    unit_take_support.take_under(
      state: player,
      monotonic_ms: 0,
      unit_settings: settings,
      input: unit_input.Intended(
        intent: intent_unit.UnitActivated(activation: ClientActivateUnit(
          unit_id: portal_support.portal_unit,
        )),
      ),
    )
  portal_support.used(outs:)
}

pub fn a_press_of_an_exit_portal_is_activated_test() -> Nil {
  use <- owned_test.run(60_000)
  let press = fn(settings) {
    clicked(
      creature: an_exit_portal,
      faction: 167,
      level: 28,
      edge: 1.0,
      settings:,
    )
  }
  let assert [objective_event.Used(..)] = press(with_stored_exits())
    as "the press of the exit is a use, with no goal that wants the portal"
  assert press(with_exits(zone_exit.none())) == []
    as "a portal with no exit row is not offered, and counts for nothing"
  // A portal the visibility rule hides is not among the units the client is shown.
  assert used_by_press(
      portal_support.player_of(faction: 167, level: 28),
      settings: with_stored_exits(),
    )
    == []
    as "a press of a hidden portal does nothing"
}

pub fn a_ship_with_no_spell_for_the_player_is_not_offered_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = with_stored_exits()
  // #(the capital ship, the side its spells are for)
  [
    #(67_480, 167),
    #(67_487, 167),
    #(67_488, 167),
    #(67_490, 167),
    #(67_491, 166),
    #(67_492, 166),
    #(67_493, 166),
    #(67_494, 166),
  ]
  |> list.each(fn(row) {
    let #(ship, own) = row
    let name = "Creature2 " <> int.to_string(ship)
    let assert Ok(creature) = creature2.get(settings.tables, Creature2Id(ship))
      as name
    assert #(
        creature.prerequisite_id_activate_spell02,
        creature.spell4_id_activate02,
      )
      == #(0, 0)
      as { name <> ": the third column holds for anyone, with no spell" }
    let other = case own {
      167 -> 166
      _ -> 167
    }
    list.each([20, 50], fn(level) {
      assert clicked(
          creature: ship,
          faction: other,
          level:,
          edge: 1.0,
          settings:,
        )
        == []
        as { name <> " takes no player of the other side" }
    })
  })
}

pub fn a_portal_is_used_from_six_metres_and_no_further_test() -> Nil {
  use <- owned_test.run(60_000)
  let settings = with_stored_exits()
  let portal = fn(edge) {
    clicked(creature: an_exit_portal, faction: 167, level: 28, edge:, settings:)
  }
  assert list.length(portal(5.9)) == 1 as "within the 6 of interaction kind 36"
  assert portal(6.1) == [] as "past it"
  // Any other unit is offered by what the server counts, and keeps the 5 of kind 39.
  let counted =
    UnitSettings(..settings, use_targets: fn(_) { fn(_, _, _) { True } })
  let other = fn(edge) {
    clicked(
      creature: a_manifestation,
      faction: 167,
      level: 28,
      edge:,
      settings: counted,
    )
  }
  assert list.length(other(4.9)) == 1 as "within 5"
  assert other(5.1) == [] as "past 5"
}
