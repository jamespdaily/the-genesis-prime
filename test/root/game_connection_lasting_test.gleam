//// A viewer's connection (`genesis_prime/unit/sight/viewers`) and the lasting
//// effects of a cast it was told: the 0x811 and 0x813 of a cast of a unit its client
//// shows, written only for a cast whose start the viewer wrote, as a go is
//// (`opcode.0x811`: the client drops a message that names a cast it does not hold;
//// `opcode.0x813`: the same). Expected values come from those records.

import genesis_prime/connection/connection as game_connection
import genesis_prime/connection/state as connection_state
import genesis_prime/data/message/combat_result
import genesis_prime/data/message/damage_type
import genesis_prime/data/message/spell_damage_description.{
  SpellDamageDescription,
}
import genesis_prime/data/message/spell_effect_tick.{SpellEffectTick}
import genesis_prime/data/message/spell_go.{SpellGo}
import genesis_prime/data/message/spell_position.{SpellPosition}
import genesis_prime/data/message/spell_stack_removed.{SpellStackRemoved}
import genesis_prime/data/message/spell_started
import genesis_prime/data/message/spell_targets_removed.{SpellTargetsRemoved}
import genesis_prime/data/table/id.{Spell4EffectsId, Spell4Id}
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/generation
import genesis_prime/platform/socket/exchange as connection_exchange
import genesis_prime/platform/step/step.{OwnEvent}
import genesis_prime/shared/unit/unit_casts
import genesis_prime/shared/unit/unit_news.{
  Appeared, CastFinished, CastStarted, CastWent, Removed,
}
import genesis_prime/unit/creature/creature
import genesis_prime/unit/exchange
import gleam/list
import gleam/option.{None, Some}
import map/map_support
import support/connection_rule_support as support
import support/game_connection_support
import support/unit_driver
import tools/owned_test
import unit/cast/cast_support
import unit/life/player_life_support

pub fn a_viewer_writes_0x811_and_0x813_only_for_a_cast_whose_start_it_wrote_test() -> Nil {
  use <- owned_test.run(10_000)
  let start =
    game_connection_support.spell_started_of(cast_id: 2_147_497_985, caster: 9)
  let removed =
    game_connection_support.news_of(
      unit_id: 9,
      news: unit_news.CastTargetsRemoved(
        removed: SpellTargetsRemoved(cast_id: start.cast_id, unit_ids: [9]),
        destroyed: False,
      ),
    )
  let stack =
    game_connection_support.news_of(
      unit_id: 9,
      news: unit_news.CastStackRemoved(removed: SpellStackRemoved(
        cast_id: start.cast_id,
        unit_id: 9,
      )),
    )
  let #(state, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: Appeared(
          game_connection_support.another_unit(),
          generation: generation.first(),
          ride: None,
          place: player_life_support.place(),
        ),
      )),
    )
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(removed),
    )
  assert game_connection_support.written_ids(taken) == []
    as "the viewer did not write the cast's start: the client would drop a 0x811 for a cast it does not hold"
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(stack),
    )
  assert game_connection_support.written_ids(taken) == []
    as "and a 0x813 for it"
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: CastStarted(start:),
      )),
    )
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(removed),
    )
  assert game_connection_support.written_ids(taken) == [0x0811]
    as "a cast it wrote the start of is taken off the units on the viewer's client too"
  assert game_connection_support.decoded(
      game_connection_support.heard(taken, game_connection_support.keyed()),
      0x0811,
      spell_targets_removed.decode,
    )
    == [SpellTargetsRemoved(cast_id: start.cast_id, unit_ids: [9])]
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(stack),
    )
  assert game_connection_support.written_ids(taken) == [0x0813]
  assert game_connection_support.decoded(
      game_connection_support.heard(taken, game_connection_support.keyed()),
      0x0813,
      spell_stack_removed.decode,
    )
    == [SpellStackRemoved(cast_id: start.cast_id, unit_id: 9)]
  Nil
}

pub fn a_cast_the_client_destroyed_with_a_0x811_is_forgotten_and_no_stale_finish_is_written_test() -> Nil {
  use <- owned_test.run(10_000)
  let start =
    game_connection_support.spell_started_of(cast_id: 2_147_497_985, caster: 9)
  let removed =
    game_connection_support.news_of(
      unit_id: 9,
      news: unit_news.CastTargetsRemoved(
        removed: SpellTargetsRemoved(cast_id: start.cast_id, unit_ids: [9]),
        destroyed: True,
      ),
    )
  let #(state, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: Appeared(
          game_connection_support.another_unit(),
          generation: generation.first(),
          ride: None,
          place: player_life_support.place(),
        ),
      )),
    )
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: CastStarted(start:),
      )),
    )
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(removed),
    )
  assert game_connection_support.written_ids(taken) == [0x0811]
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: unit_news.Removed,
      )),
    )
  assert game_connection_support.written_ids(taken) == [0x0355]
    as "opcode.0x811: a cast left with no target and a method other than 1, 3, 8 and 10 is destroyed on the client, so the unit's removal writes no 0x7fe for it"
}

pub fn a_creatures_0x355_drops_its_nodes_and_the_lingering_cast_left_with_none_finishes_test() -> Nil {
  use <- owned_test.run(60_000)
  // Paralytic Surge with the client's Fluff row 66766 added to it: the Beast 40 holds a
  // node of the cast, which lingers with no 0x7fe.
  use tables <- game_connection_support.with_a_lingering_node_row()
  let #(state, gone, cast_id) =
    game_connection_support.medic_with_a_lingering_node_on_beast(tables)
  assert !list.contains(game_connection_support.written_ids(gone), 0x07FE)
    as "the Beast's node has no end by time: the cast lingers and writes no 0x7fe (cast.target_node_end)"
  let #(_, removed) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 40,
        news: unit_news.Removed,
      )),
    )
  assert game_connection_support.written_ids(removed) == [0x0355, 0x07FE]
    as "the client dropped the Beast's nodes with its 0x355 (0x1404550d0): the lingering cast has none left and ends with its 0x7fe"
  assert list.contains(
    game_connection_support.news_broadcast(removed),
    unit_news.CastFinished(cast_id:),
  )
    as "the viewer told the cast's start is told its finish"
}

pub fn a_viewer_gets_a_tick_only_for_a_cast_it_was_shown_test() -> Nil {
  use <- owned_test.run(10_000)
  // `0x140561c30` (opcode.0x7f8): the client looks the tick's cast up among those it
  // holds and drops the message when it holds none, so a viewer writes a tick only
  // for a cast whose start it wrote.
  let start =
    game_connection_support.spell_started_of(cast_id: 2_147_497_985, caster: 9)
  let tick =
    SpellEffectTick(
      cast_id: start.cast_id,
      spell4_effects_id: 96_125,
      unit_id: 9,
      descriptions: [
        SpellDamageDescription(
          raw_damage: 6,
          scaled_raw_damage: 6,
          absorbed: 0,
          shield_absorbed: 0,
          health_damage_with_overkill: 6,
          overkill: 0,
          glance: 0,
          killed: 0,
          combat_result: combat_result.Hit,
          damage_type: damage_type.Magic,
          hits: [],
        ),
      ],
    )
  let ticked =
    game_connection_support.news_of(
      unit_id: 9,
      news: unit_news.CastTicked(tick:),
    )
  let #(state, _) =
    game_connection_support.feed(
      game_connection_support.in_world(),
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: Appeared(
          game_connection_support.another_unit(),
          generation: generation.first(),
          ride: None,
          place: player_life_support.place(),
        ),
      )),
    )
  let #(state, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(ticked),
    )
  assert game_connection_support.written_ids(taken) == []
    as "the viewer did not write the cast's start: the client would drop a 0x7f8 for a cast it does not hold"
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news: CastStarted(start:),
      )),
    )
  let #(_, taken) =
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(ticked),
    )
  assert game_connection_support.written_ids(taken) == [0x07F8]
    as "a cast it wrote the start of shows each tick on the viewer's client too"
  assert game_connection_support.decoded(
      game_connection_support.heard(taken, game_connection_support.keyed()),
      0x07F8,
      spell_effect_tick.decode,
    )
    == [tick]
}

/// `cast.target_node_end` and `opcode.0x811`: no timer ends a node on the client, and a
/// message that names a cast it does not hold is dropped, so a viewer that was given a
/// cast in a unit create is written the cast's later go, 0x811 and 0x7fe, and the 0x7fe of
/// each cast of a unit that leaves sight comes before its 0x355 (`finishes_of_forgotten_casts`).
pub fn a_cast_listed_in_a_unit_create_is_written_and_finished_like_a_watched_one_test() -> Nil {
  use <- owned_test.run(10_000)
  let first = 2_147_497_985
  let second = 2_147_497_986
  let created =
    game_connection_support.another_unit_casting(
      casts: [
        game_connection_support.listed_cast(cast_id: first, caster: 9),
        game_connection_support.listed_cast(cast_id: second, caster: 9),
      ],
      cast_id: first,
    )
  let told = fn(state, news) {
    game_connection_support.feed(
      state,
      game_connection_support.sent_by_a_peer(game_connection_support.news_of(
        unit_id: 9,
        news:,
      )),
    )
  }
  let #(state, taken) =
    told(
      game_connection_support.in_world(),
      Appeared(
        created,
        generation: generation.first(),
        ride: None,
        place: player_life_support.place(),
      ),
    )
  assert game_connection_support.written_ids(taken) == [0x0262]
  let go =
    CastWent(go: SpellGo(
      cast_id: first,
      ignore_cooldown: 0,
      destination: SpellPosition(x: 0, y: 0, z: 0),
      targets: [],
      initial_positions: [],
      telegraph_positions: [],
      missiles: [],
      phase: 0,
    ))
  let #(_, taken) = told(state, go)
  assert game_connection_support.written_ids(taken) == [0x07F4]
    as "a later go of a listed cast is written: the cast is recorded with its caster"
  let #(_, taken) =
    told(
      state,
      unit_news.CastTargetsRemoved(
        removed: SpellTargetsRemoved(cast_id: first, unit_ids: [9]),
        destroyed: False,
      ),
    )
  assert game_connection_support.written_ids(taken) == [0x0811]
    as "a listed cast's 0x811 is written"
  let #(state, taken) =
    told(
      state,
      Appeared(
        created,
        generation: generation.first(),
        ride: None,
        place: player_life_support.place(),
      ),
    )
  assert game_connection_support.written_ids(taken) == []
    as "a second create of the shown unit writes nothing"
  let #(after, taken) = told(state, CastFinished(cast_id: first))
  assert game_connection_support.written_ids(taken) == [0x07FE]
    as "a listed cast's 0x7fe is written, once"
  let #(_, taken) = told(after, CastFinished(cast_id: first))
  assert game_connection_support.written_ids(taken) == []
    as "the finished cast is forgotten, so a second 0x7fe writes nothing"
  // The removal is of a player of its own that was shown the same create: the unit that stands
  // beside a state is the one the last step changed (`unit_driver`), so `state` would meet a unit
  // with one cast finished.
  let #(shown, _) =
    told(
      game_connection_support.in_world(),
      Appeared(
        created,
        generation: generation.first(),
        ride: None,
        place: player_life_support.place(),
      ),
    )
  let #(_, taken) = told(shown, Removed)
  assert game_connection_support.written_ids(taken) == [0x07FE, 0x07FE, 0x0355]
    as "the caster's removal finishes each listed cast before the 0x355"
}

// ---- the caster tells the creature what its casts hold on it ----

/// A level 4 Medic who has pressed Fissure (Spell4Base 26038) at the Beast 40 ahead of it:
/// the proxy 41844's first round was struck at 1000 and landed at 1200, which started the
/// child 41886, whose round was struck and landed at 1200. The node is stamped with the
/// child's round (1200), not the proxy's (1000); the proxy's later phases (1250 and 1500
/// after the press) are not run.
type Fissure {
  Fissure(
    /// The connection after the child's landing.
    state: game_connection.State,
    /// The step of the child's landing, whose go leaves the node on the Beast.
    landed: step.ConnectionStep(exchange.Request),
    /// The Medic's unit.
    unit_id: Int,
    /// The cast id the child was started under, read from its 0x7ff.
    child_cast_id: Int,
    /// The life of the Beast the child's strike was told to.
    beast_life: Int,
  )
}

/// A dev command chat line that leaves the map for another world.
const go_elsewhere = "!go 870 1227 -7700 -941 -659"

/// The Beast's life in the strikes the step tells creatures.
fn struck_lives(
  taken taken: step.ConnectionStep(exchange.Request),
) -> List(Int) {
  list.filter_map(game_connection_support.creature_tells(taken), fn(tell) {
    case tell {
      #(_, life, map_message.Strike(..)) -> Ok(life)
      #(_, _, _) -> Error(Nil)
    }
  })
}

fn fissure_pressed() -> Fissure {
  let #(state, _, unit_id, bag_index) =
    game_connection_support.entered_burst_with_settings(
      settings: game_connection_support.settings_with_dev_commands(),
      class_id: 4,
      level: 4,
      ability: 26_038,
    )
  let #(state, _) =
    game_connection_support.feed(
      state,
      game_connection_support.beast_appears(unit_id: 40),
    )
  let #(state, pressed) =
    game_connection_support.at(
      state:,
      ms: 1000,
      event: OwnEvent(
        step.Read(game_connection_support.world_message(
          message_id: 0x009A,
          body: cast_support.press_body(
            client_cast_id: 1,
            bag_index:,
            target: 0,
            press: 1,
          ),
        )),
      ),
    )
  // Each strike lands 200 ms after it is told, and each timer fires at its due time, so the
  // child's round is struck when the proxy's lands.
  let landing = fn(state, ms, taken) {
    game_connection_support.landing(state:, ms: ms + 200, taken:)
  }
  let #(state, first) = landing(state, 1000, pressed)
  let assert [_, ..after_press] = first
  let #(state, _, steps) =
    game_connection_support.casts_run_answered(
      state:,
      world: Nil,
      pending: list.append(
        game_connection_support.cast_timers(steps: [pressed], ms: 1000),
        game_connection_support.cast_timers(steps: after_press, ms: 1200),
      ),
      until_ms: 1249,
      steps: first,
      answer: fn(world, state, ms, taken) {
        let #(state, steps) = landing(state, ms, taken)
        #(world, state, steps)
      },
    )
  let assert Ok(landed) = list.last(steps)
    as "the last step lands the child's round, whose go leaves the node"
  let assert [beast_life] =
    list.unique(list.flat_map(steps, fn(taken) { struck_lives(taken:) }))
    as "both strikes are told to the Beast of one life"
  let assert Ok(child_cast_id) =
    list.flat_map(steps, fn(taken) {
      game_connection_support.decoded(
        game_connection_support.heard(taken, game_connection_support.keyed()),
        0x07FF,
        spell_started.decode,
      )
    })
    |> list.find_map(fn(started) {
      case started.spell4_id {
        41_886 -> Ok(started.cast_id)
        _ -> Error(Nil)
      }
    })
    as "the child's start is written"
  Fissure(state:, landed:, unit_id:, child_cast_id:, beast_life:)
}

/// The views the step tells creatures, as the creature's unit, its life and the message
/// the creature takes the tell as from its map (`creature.told_by_map`), the connection's the
/// sender.
fn views_told(
  taken taken: step.ConnectionStep(exchange.Request),
) -> List(#(Int, Int, creature.Message)) {
  list.filter_map(game_connection_support.creature_tells(taken), fn(tell) {
    let #(unit_id, life, payload) = tell
    case
      creature.told_by_map(map_message.ToldCreature(
        by: map_support.address(number: 1),
        payload:,
      ))
    {
      Ok(creature.CastViewSet(..) as told)
      | Ok(creature.CastViewEnds(..) as told) -> Ok(#(unit_id, life, told))
      Ok(_) | Error(Nil) -> Error(Nil)
    }
  })
}

/// The Beast's 0x355, as its process sends it when the Medic stops seeing it.
fn beast_removed() -> step.Event(
  step.ConnectionEvent(exchange.Message, exchange.Answer),
) {
  game_connection_support.sent_by_a_peer(game_connection_support.news_of(
    unit_id: 40,
    news: unit_news.Removed,
  ))
}

/// `opcode.0x262.casts`: a creature that comes into sight lists the casts that hold a node on
/// it, so each creature is told what the player's casts hold on it, after the input that
/// changed it, whatever the input was: the answer that lands a round, the creature's own news,
/// a camp, a move to another world and the player's death.
///
/// No row reads the Beast's 0x355 during the camp's save or the leave: the stay is over there,
/// so the connection drops the message before any cast code runs (`stay_sent`) and no input
/// reaches the cast state, so whatever record `effects.world_left` returns is never read
/// again (a move to another world builds a new cast state at the join). The same news while
/// a save that goes on is out is the test
/// `a_change_told_by_the_step_before_a_step_that_asks_is_told_once_test`.
pub fn the_creature_is_told_after_each_input_that_changes_its_node_test() -> Nil {
  use <- owned_test.run(60_000)
  let fissure = fissure_pressed()
  // Each input is taken by a player of its own that pressed the same cast: the unit that stands
  // beside a state is the one the last step changed (`unit_driver`), and the Beast's removal
  // above all of them would end the view for the rest.
  let fresh = fn() { fissure_pressed().state }
  let medic = map_support.address(number: 1)
  let ends = creature.CastViewEnds(by: medic, cast_id: fissure.child_cast_id)
  let #(_, removed) = game_connection_support.feed(fresh(), beast_removed())
  let #(_, moved) =
    game_connection_support.read(fresh(), game_connection_support.a_move(1.5))
  let #(camping, _) =
    game_connection_support.read(
      fresh(),
      game_connection_support.camp_request_message(True),
    )
  let #(_, camped) =
    game_connection_support.read(
      camping,
      game_connection_support.camp_finished_message(),
    )
  let #(_, left) =
    game_connection_support.at(
      state: fresh(),
      ms: 2500,
      event: OwnEvent(
        step.Read(game_connection_support.chat_line_message(4, go_elsewhere)),
      ),
    )
  let #(_, killed) = game_connection_support.killed(fresh())
  list.each(
    [
      #(
        "the child's landing tells the Beast the node, for the child's round, after the go's frames",
        views_told(taken: fissure.landed),
        [
          #(
            40,
            fissure.beast_life,
            creature.CastViewSet(
              by: medic,
              view: unit_casts.CastView(
                caster_unit_id: fissure.unit_id,
                cast_id: fissure.child_cast_id,
                spell4_id: Spell4Id(41_886),
                primary_target: 40,
                gone: True,
                current: False,
                targets: [
                  unit_casts.ViewTarget(unit_id: 40, count: 1, effects: [
                    unit_casts.HeldEffect(
                      effect_id: Spell4EffectsId(94_370),
                      starts_ms: 1200,
                      ends: unit_casts.EndsAt(ms: 9200),
                    ),
                  ]),
                ],
              ),
            ),
          ),
        ],
      ),
      #(
        "the Beast's 0x355 ends its node on the caster's client and tells the Beast the view ended",
        views_told(taken: removed),
        [#(40, fissure.beast_life, ends)],
      ),
      #(
        "an input that changes no node tells nothing",
        views_told(taken: moved),
        [],
      ),
      #(
        "a camp's end tells the Beast the view ended, before the save is asked",
        views_told(taken: camped),
        [#(40, fissure.beast_life, ends)],
      ),
      #(
        "a move to another world tells the Beast the view ended, before the map is asked to leave",
        views_told(taken: left),
        [#(40, fissure.beast_life, ends)],
      ),
      #(
        "a killing blow from the Beast ends the casts and tells the Beast the view ended",
        views_told(taken: killed),
        [#(40, fissure.beast_life, ends)],
      ),
    ],
    fn(row) {
      assert row.1 == row.2 as row.0
    },
  )
}

/// The Beast is told once that the node ended: the news that ended it arrived while the summon was
/// out and is taken after its answer, then the save timer that fired, whose save asks. The two
/// steps are joined, so the row shows the one tell, not which step made it; no step here both
/// changes a node and asks. The news' tell, and neither the step that asks nor the save's answer
/// nor a later step that changes no node, tells it again (`creature_view.compared` compares against what the
/// creature was told).
pub fn a_change_told_by_the_step_before_a_step_that_asks_is_told_once_test() -> Nil {
  use <- owned_test.run(60_000)
  the_change_told_once()
}

/// The same, with the unit as a process of its own: its messages are taken after the step that
/// told it (`unit_driver.replying_after_the_tells`), so the news that ended the node, the save
/// timer's step that asks and the save's answer meet the unit's own record of what the Beast was
/// told. The told ledger is the unit's and the host's ask touches none of it.
pub fn a_change_told_by_the_step_before_a_step_that_asks_is_told_once_in_two_processes_test() -> Nil {
  use <- owned_test.run(60_000)
  unit_driver.replying_after_the_tells(the_change_told_once)
}

fn the_change_told_once() -> Nil {
  let fissure = fissure_pressed()
  let ends =
    creature.CastViewEnds(
      by: map_support.address(number: 1),
      cast_id: fissure.child_cast_id,
    )
  let #(summoning, summon) =
    game_connection_support.at(
      state: fissure.state,
      ms: 2000,
      event: OwnEvent(
        step.Read(game_connection_support.chat_line_message(4, "!summon 75048")),
      ),
    )
  let #(saving, summoned) =
    game_connection_support.taken_after(
      answered: game_connection_support.answer(
        state: summoning,
        taken: summon,
        outcome: step.Answer(
          connection_exchange.FromGame(
            exchange.FromMap(map_message.Summoned(unit_id: 9)),
          ),
        ),
      ),
      arrived: [
        fn(state) { game_connection_support.feed(state, beast_removed()) },
        fn(state) {
          game_connection_support.fired_at(
            state:,
            timer: connection_state.save_timer,
            ms: 2100,
          )
        },
      ],
    )
  let assert Some(_) = support.asked(summoned)
    as "the save timer is taken after the news, and its save asks"
  let #(playing, answered) =
    game_connection_support.answer(
      state: saving,
      taken: summoned,
      outcome: game_connection_support.place_saved(),
    )
  let #(_, moved) =
    game_connection_support.read(playing, game_connection_support.a_move(1.5))
  list.each(
    [
      #(
        "the step that takes the news tells the Beast the view ended, and the save timer's step after it, which asks, tells nothing more",
        views_told(taken: summoned),
        [#(40, fissure.beast_life, ends)],
      ),
      #(
        "the save's answer tells nothing again",
        views_told(taken: answered),
        [],
      ),
      #(
        "a later step that changes no node tells nothing",
        views_told(taken: moved),
        [],
      ),
    ],
    fn(row) {
      assert row.1 == row.2 as row.0
    },
  )
}
