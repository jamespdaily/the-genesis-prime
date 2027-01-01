//// An ordinary creature casting a strike through its parent, in the creature's fight rule
//// alone (`support/boss_fight_support`). The Virtual Battle Beast (Creature2 73464) stands at
//// the origin with one stored special and player 1 comes to 4 m ahead of it, toward -z. Its
//// first attack tick, at 1500 ms, casts the special's parent. Times are the parents' and
//// children's summed SpellPhase delays from there.

import genesis_prime/data/message/spell_started.{type SpellStarted}
import genesis_prime/shared/unit/unit_news
import genesis_prime/unit/creature/creature_fight
import gleam/dict
import gleam/list
import shared/creature/spawn_support
import support/boss_fight_support.{type Fight, Fight}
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

const player = 10

/// The fight of the Beast whose one stored special is `spell4_id`.
fn fought(spell4_id spell4_id: Int) -> Fight {
  boss_fight_support.fought_by(spawn: spawn_support.summoned_with(
    number: 1,
    creature_id: beast,
    kinds: spawn_support.loaded_kinds(
      special_rows: spawn_support.stored_specials(
        creature_id: beast,
        spell4_ids: [spell4_id],
      ),
    ),
  ))
}

fn run(fight: Fight, until_ms: Int) -> Fight {
  boss_fight_support.run(fight:, until_ms:)
}

/// The fight run to `at_ms`, where player 1 then stands `x` metres to the side.
fn stepped_to(fight: Fight, at_ms: Int, x: Float) -> Fight {
  boss_fight_support.moved(
    fight: run(fight, at_ms),
    player: 1,
    place: boss_fight_support.at(x, -4.0),
  )
}

fn player_died(fight: Fight) -> Fight {
  let assert Ok(address) = dict.get(fight.players, 1) as "a player"
  boss_fight_support.told(fight:, input: creature_fight.PlayerDied(by: address))
}

fn struck_times(fight: Fight, spell4_id: Int) -> List(Int) {
  list.map(boss_fight_support.struck(fight, spell4_id), fn(strike) { strike.0 })
}

/// How many places the start of the spell's one cast draws its telegraphs at.
fn circles(fight: Fight, spell4_id: Int) -> Int {
  list.length(boss_fight_support.one_cast(fight, spell4_id).telegraph_positions)
}

pub fn the_child_strikes_in_the_circle_its_parent_drew_test() -> Nil {
  use <- owned_test.run(60_000)
  // TelegraphDamage 4737 and 5314 are fixed where the target stood as the parent's cast
  // began (flag 0x4000), three circles each. 46152 starts 58390 at 1100 ms; 39037 starts 74369
  // at 1733 ms, which strikes 0, 200 and 500 ms later, and only its middle circle lies on the
  // target.
  let rows = [
    #(missile, missile_barrage, [2600]),
    #(tri_shot_hit, tri_shot, [3433]),
  ]
  list.each(rows, fn(row) {
    let #(child, parent, times) = row
    let stayed = run(fought(child), 4000)
    assert circles(stayed, parent) == 3 as "the warning"
    assert struck_times(stayed, child) == times
      as "a player who stays is struck"
    let walked = run(stepped_to(fought(child), 2000, 15.0), 4000)
    assert boss_fight_support.casts(walked, child) != []
    assert struck_times(walked, child) == []
      as "a player who walks out during the cast is not struck"
  })
}

pub fn a_mortar_falls_where_the_player_stood_when_its_circle_was_drawn_test() -> Nil {
  use <- owned_test.run(60_000)
  // 51960 starts 52010 at 700 and 1500 ms; 52010 draws TelegraphDamage 7107 (2.5 m, fixed)
  // and starts 65459 500 ms later.
  assert circles(run(fought(mortar), 2400), mortar_circle) == 1
  let stayed = run(fought(mortar), 4500)
  assert boss_fight_support.struck(stayed, mortar)
    == [#(2700, player), #(3500, player)]
  // Out of each circle after it is drawn, at 2200 and 3000 ms.
  let stepped =
    fought(mortar)
    |> stepped_to(2400, 10.0)
    |> stepped_to(3200, 20.0)
    |> run(4500)
  assert boss_fight_support.cast_times(stepped, mortar) == [2700, 3500]
  assert boss_fight_support.struck(stepped, mortar) == []
  let died = run(player_died(run(fought(mortar), 2800)), 8000)
  assert boss_fight_support.cast_times(died, mortar_circle) == [2200]
    && boss_fight_support.cast_times(died, mortar) == [2700]
    as "a player dead between the two circles is cast at no more"
}

/// Each cast started: its Spell4, its parent and its root.
fn started(fight: Fight, spell4_ids: List(Int)) -> List(SpellStarted) {
  list.flat_map(spell4_ids, fn(spell4_id) {
    list.map(boss_fight_support.casts(fight, spell4_id), fn(cast) { cast.1 })
  })
}

pub fn a_creature_never_casts_the_child_by_itself_test() -> Nil {
  use <- owned_test.run(60_000)
  // The stored child, how long three cooldowns of its parent take, and each child of the
  // chain with its parent and the chain's first spell (`opcode.0x7ff.root_parent`).
  let rows = [
    #(missile, 35_000, [#(missile, missile_barrage, missile_barrage)]),
    #(tri_shot_hit, 35_000, [#(tri_shot_hit, tri_shot, tri_shot)]),
    #(spore, 35_000, [#(spore, spore_bomb, spore_bomb)]),
    #(mortar, 20_000, [
      #(mortar_circle, mortar_barrage, mortar_barrage),
      #(mortar, mortar_circle, mortar_barrage),
    ]),
  ]
  list.each(rows, fn(row) {
    let #(stored, until_ms, chain) = row
    let fight = run(fought(stored), until_ms)
    list.each(chain, fn(link) {
      let #(child, parent, root) = link
      let casts = started(fight, [child])
      assert list.length(casts) >= 3
      assert list.all(casts, fn(start) {
        start.parent_spell4_id == parent && start.root_spell4_id == root
      })
        as "every cast of the child is its parent's"
    })
  })
}

/// The one cast of each open spell of the Mortar Barrage at 2400 ms.
fn open_ids(fight: Fight) -> List(Int) {
  list.map([mortar_barrage, mortar_circle], fn(spell4_id) {
    boss_fight_support.one_cast(fight, spell4_id).cast_id
  })
}

pub fn a_chain_ends_with_its_creature_test() -> Nil {
  use <- owned_test.run(60_000)
  let open = run(fought(mortar), 2400)
  let ids = open_ids(open)
  let died =
    run(
      boss_fight_support.told(fight: open, input: creature_fight.Killed),
      8000,
    )
  let leashed = run(player_died(open), 8000)
  list.each([died, leashed], fn(ended) {
    list.each(ids, fn(cast_id) {
      assert boss_fight_support.finished(ended, cast_id) == [2400]
    })
    assert boss_fight_support.casts(ended, mortar) == []
  })
  let stunned = run(boss_fight_support.controlled(open), 8000)
  list.each(ids, fn(cast_id) {
    assert boss_fight_support.interrupted(stunned, cast_id) == [2400]
    assert boss_fight_support.finished(stunned, cast_id) == []
  })
  assert boss_fight_support.casts(stunned, mortar) == []
  // 57626 ends at 3500 ms as it starts 57659, which has no cast bar and strikes from 6500.
  let bombing = run(fought(spore), 3600)
  let bomb = boss_fight_support.one_cast(bombing, spore)
  let stunned = run(boss_fight_support.controlled(bombing), 12_000)
  assert boss_fight_support.interrupted(stunned, bomb.cast_id) == []
    && list.any(struck_times(stunned, spore), fn(at_ms) { at_ms > 3600 })
    as "the bomb runs on"
  // The second 57626 charges from 7000 ms, while the first one's bomb strikes until 9000: the
  // stun breaks the cast that charges and leaves the earlier cast's bomb.
  let again = run(fought(spore), 7500)
  let assert [_, #(7000, second)] = boss_fight_support.casts(again, spore_bomb)
    as "two casts of the parent"
  let stunned = run(boss_fight_support.controlled(again), 12_000)
  assert boss_fight_support.interrupted(stunned, second.cast_id) == [7500]
  assert boss_fight_support.interrupted(stunned, bomb.cast_id) == []
    && list.map(boss_fight_support.went_phases(stunned, bomb.cast_id), fn(go) {
      go.0
    })
    == [3500, 6500, 7000, 7500, 8000, 8500, 9000]
    as "the first cast's bomb runs on"
  // The mortar open two levels below the cast that still charges.
  let silent = run(Fight(..fought(mortar), silent: [#(player, mortar)]), 2700)
  let falling = boss_fight_support.one_cast(silent, mortar)
  let stunned = run(boss_fight_support.controlled(silent), 8000)
  assert boss_fight_support.interrupted(stunned, falling.cast_id) == [2700]
    as "a child's child ends with the chain's first cast"
}

/// The Spell4 and parent of each cast an arriving viewer is told of.
fn arrival(fight: Fight) -> List(#(Int, Int, Int)) {
  creature_fight.arrival_news(
    state: fight.state,
    fighter: fight.fighter,
    now_ms: fight.now_ms,
  )
  |> list.filter_map(fn(news) {
    case news {
      unit_news.CastStarted(start:) ->
        Ok(#(start.spell4_id, start.parent_spell4_id, start.root_spell4_id))
      _ -> Error(Nil)
    }
  })
}

pub fn a_viewer_who_comes_during_the_second_child_is_told_of_it_test() -> Nil {
  use <- owned_test.run(60_000)
  assert arrival(run(fought(mortar), 2400))
    == [
      #(mortar_barrage, 0, mortar_barrage),
      #(mortar_circle, mortar_barrage, mortar_barrage),
    ]
  // The mortar's strike is left unanswered, so its cast stays open after its circle closed.
  let silent = Fight(..fought(mortar), silent: [#(player, mortar)])
  assert arrival(run(silent, 2700))
    == [
      #(mortar_barrage, 0, mortar_barrage),
      #(mortar, mortar_circle, mortar_barrage),
    ]
}
