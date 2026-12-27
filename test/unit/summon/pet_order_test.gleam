//// What one bot attacks and where it goes under its owner's orders
//// (genesis_prime/unit/summon/pet_order). The stances are the client's texts 563859 (Assist),
//// 563861 (Stay), 563863 (Passive), 563865 (Defensive) and 563867 (Aggressive), and the
//// commands its texts 229250 (Attack), 232141 (Stop) and 368986 (Go To Location). The 30 m
//// and 15 m of the picks, and what the texts leave open, are after bezgelor.

import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/shared/combat/hit
import genesis_prime/shared/creature/creature_combat.{Attackable}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/life/player_life
import genesis_prime/unit/sight/shown
import genesis_prime/unit/summon/bot_step.{Placed}
import genesis_prime/unit/summon/pet_order.{
  Aggressive, Assist, AttackPressed, Defensive, GoToPressed, OrderTargetGone,
  Ordered, Orders, OwnerJumped, Passive, Sight, StancePicked, Stay, StopPressed,
  TargetChanged, There, ToOwner, ToSpot,
}
import genesis_prime/unit/summon/summoned_unit
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set
import shared/creature/spawn_support
import shared/spell/crowd_control_support
import support/pet_support
import support/player_state_support
import support/shown_creature_support
import tools/owned_test
import unit/life/player_life_support

pub fn what_a_bot_attacks_is_the_first_line_that_holds_test() -> Nil {
  use <- owned_test.run(10_000)
  let spot = pet_support.here(0.0, 0.0)
  let ordered =
    Orders(
      ..pet_support.in_stance(Passive),
      attack: Some(Ordered(unit_id: 60, life: 1)),
    )
  let held = pet_support.foe(50, 10.0, True, True)
  let other = pet_support.foe(60, 20.0, False, False)
  let seen =
    Sight(owner: spot, jumped: False, held: Some(50), foes: [
      held,
      other,
    ])
  let jumped = Sight(..seen, jumped: True)
  list.each(
    [
      #("the owner jumped and the bot holds no spot", ordered, jumped, None),
      #(
        "a held bot keeps its order through a jump",
        Orders(..ordered, spot: Some(spot)),
        jumped,
        Some(60),
      ),
      #("an Attack order, whatever the stance", ordered, seen, Some(60)),
      #(
        "an order whose creature is not there in that life",
        Orders(..pet_support.in_stance(Assist), attack: Some(Ordered(60, 2))),
        seen,
        Some(50),
      ),
      #("Stay", pet_support.in_stance(Stay), seen, None),
      #("Passive", pet_support.in_stance(Passive), seen, None),
      #(
        "on its way to its spot",
        Orders(..pet_support.in_stance(Assist), spot: Some(spot), way: ToSpot),
        seen,
        None,
      ),
      #(
        "on its way back to its owner",
        Orders(..pet_support.in_stance(Assist), way: ToOwner(from: spot)),
        seen,
        None,
      ),
      #("by its stance", pet_support.in_stance(Assist), seen, Some(50)),
      #(
        "never the left target",
        Orders(..pet_support.in_stance(Assist), left: Some(50)),
        Sight(..seen, foes: [held]),
        None,
      ),
    ],
    fn(row) {
      let #(name, orders, sight, expected) = row
      assert pet_support.picked_from(orders:, sight:, casting_at: None)
        == expected
        as name
    },
  )
}

pub fn each_stance_picks_the_bots_target_as_its_text_says_test() -> Nil {
  use <- owned_test.run(10_000)
  let t_fighting = [
    pet_support.foe(50, 40.0, True, False),
    pet_support.foe(51, 2.0, True, True),
  ]
  let t_idle_other_fighting = [
    pet_support.foe(50, 5.0, False, False),
    pet_support.foe(51, 40.0, True, False),
  ]
  let no_t_fighting = [pet_support.foe(51, 25.0, True, False)]
  let only_idle = [
    pet_support.foe(50, 5.0, False, False),
    pet_support.foe(52, 3.0, False, False),
  ]
  list.each(
    [
      #("Assist: T in combat", Assist, Some(50), t_fighting, Some(50)),
      #(
        "Assist: another in combat, at any distance",
        Assist,
        Some(50),
        t_idle_other_fighting,
        Some(51),
      ),
      #("Assist: no T", Assist, None, no_t_fighting, Some(51)),
      #("Assist: only idle", Assist, Some(50), only_idle, None),
      #("Stay: T in combat", Stay, Some(50), t_fighting, None),
      #("Stay: another in combat", Stay, Some(50), t_idle_other_fighting, None),
      #("Stay: only idle", Stay, Some(50), only_idle, None),
      #("Passive: T in combat", Passive, Some(50), t_fighting, None),
      #(
        "Passive: another in combat",
        Passive,
        Some(50),
        t_idle_other_fighting,
        None,
      ),
      #("Passive: only idle", Passive, Some(50), only_idle, None),
      #(
        "Defensive: T once it has struck",
        Defensive,
        Some(50),
        [
          pet_support.foe(50, 40.0, True, True),
          pet_support.foe(51, 2.0, True, True),
        ],
        Some(50),
      ),
      #(
        "Defensive: T in combat that has not struck",
        Defensive,
        Some(50),
        [
          pet_support.foe(50, 5.0, True, False),
          pet_support.foe(51, 20.0, True, True),
        ],
        Some(51),
      ),
      #(
        "Defensive: the nearest that has struck",
        Defensive,
        Some(50),
        [
          pet_support.foe(50, 5.0, False, False),
          pet_support.foe(51, 25.0, True, True),
          pet_support.foe(53, 28.0, True, True),
        ],
        Some(51),
      ),
      #(
        "Defensive: struck from beyond 30 m",
        Defensive,
        None,
        [pet_support.foe(51, 31.0, True, True)],
        None,
      ),
      #("Defensive: only idle", Defensive, Some(50), only_idle, None),
      #(
        "Aggressive: T in combat at any distance",
        Aggressive,
        Some(50),
        t_fighting,
        Some(50),
      ),
      #(
        "Aggressive: T idle within 15 m",
        Aggressive,
        Some(50),
        [
          pet_support.foe(50, 14.0, False, False),
          pet_support.foe(51, 2.0, True, False),
        ],
        Some(50),
      ),
      #(
        "Aggressive: T idle beyond 15 m, an idle foe within",
        Aggressive,
        Some(50),
        [
          pet_support.foe(50, 20.0, False, False),
          pet_support.foe(52, 10.0, False, False),
        ],
        Some(52),
      ),
      #(
        "Aggressive: the nearest idle foe",
        Aggressive,
        None,
        [
          pet_support.foe(52, 12.0, False, False),
          pet_support.foe(53, 8.0, False, False),
        ],
        Some(53),
      ),
      #(
        "Aggressive: an attacker 20 m away and nothing nearer",
        Aggressive,
        None,
        [pet_support.foe(51, 20.0, True, True)],
        Some(51),
      ),
      #(
        "Aggressive: a fighter at 20 m that has not struck",
        Aggressive,
        None,
        [pet_support.foe(51, 20.0, True, False)],
        None,
      ),
      #(
        "Aggressive: the nearer of the near and the one that struck",
        Aggressive,
        None,
        [
          pet_support.foe(51, 25.0, True, True),
          pet_support.foe(52, 12.0, False, False),
        ],
        Some(52),
      ),
      #(
        "Aggressive: idle beyond 15 m",
        Aggressive,
        Some(50),
        [pet_support.foe(50, 16.0, False, False)],
        None,
      ),
    ],
    fn(row) {
      let #(name, stance, held, foes, expected) = row
      assert pet_support.picked(
          orders: pet_support.in_stance(stance),
          held:,
          foes:,
        )
        == expected
        as name
    },
  )
  // T and another foe are both in reach of every stance that fights.
  let both = [
    pet_support.foe(50, 5.0, True, True),
    pet_support.foe(51, 8.0, True, True),
  ]
  list.each(
    [
      #("Assist", Assist),
      #("Defensive", Defensive),
      #("Aggressive", Aggressive),
    ],
    fn(row) {
      let #(name, stance) = row
      let picked = fn(casting_at) {
        pet_support.picked_from(
          orders: pet_support.in_stance(stance),
          sight: Sight(
            owner: pet_support.here(0.0, 0.0),
            jumped: False,
            held: Some(50),
            foes: both,
          ),
          casting_at:,
        )
      }
      assert picked(Some(51)) == Some(51)
        as { name <> ": T in combat, a cast open at another foe" }
      assert picked(None) == Some(50)
        as { name <> ": T in combat, the cast at another foe over" }
    },
  )
}

pub fn defensive_takes_only_what_has_struck_the_owner_test() -> Nil {
  use <- owned_test.run(60_000)
  // The creature 7 is the Beast `player_life_support` strikes with.
  let picks = fn(life) {
    let creature =
      pet_support.foe(
        7,
        5.0,
        list.any(player_life.fighters(life:), fn(one) { one.0 == 7 }),
        set.contains(player_life.strikers(life:), 7),
      )
    pet_support.picked(
      orders: pet_support.in_stance(Defensive),
      held: None,
      foes: [creature],
    )
  }
  let engaged = fn(life) {
    player_life.threatened(life:, unit_id: 7, creature_life: 3, gone: set.new()).0
  }
  let struck_by = fn(life, defence) {
    player_life_support.struck_with(
      life:,
      defence:,
      offence: spawn_support.beast_attack().offence,
      states: [],
      cast_id: 1,
    ).0
  }
  let fought =
    engaged(player_life.new(
      health: 736,
      shield: 450,
      regeneration: player_life_support.regeneration,
    ))
  assert picks(fought) == None as "in combat and not struck yet"
  let struck = struck_by(fought, player_life_support.defence())
  assert picks(struck) == Some(7) as "it has struck"
  let again = engaged(player_life.released(life: struck, unit_id: 7).0)
  assert picks(again) == None as "released and engaged again"
  let deflected =
    struck_by(
      fought,
      hit.Defence(..player_life_support.defence(), deflect_chance: 1.0),
    )
  assert player_life.health(life: deflected) == 736 as "the blow is deflected"
  assert picks(deflected) == Some(7) as "a deflected blow counts"
  let stunned =
    player_life_support.struck_carrying(
      life: fought,
      offence: player_life_support.without_blows(),
      states: [crowd_control_support.beast_stun_landed(removes: 0)],
      cast_id: 1,
    ).0
  assert picks(stunned) == Some(7) as "a strike of a state alone counts"
}

pub fn each_event_leaves_the_bots_orders_as_the_table_says_test() -> Nil {
  use <- owned_test.run(10_000)
  let spot = pet_support.here(5.0, 0.0)
  let point = pet_support.here(9.0, 0.0)
  let at = pet_support.here(1.0, 1.0)
  let start =
    Orders(
      stance: Assist,
      attack: Some(Ordered(60, 1)),
      spot: Some(spot),
      left: Some(55),
      way: ToSpot,
    )
  let picked_stance = fn(stance) { StancePicked(stance:, here: at) }
  list.each(
    [
      #(
        "Attack pressed",
        AttackPressed(Ordered(61, 1)),
        Orders(..start, attack: Some(Ordered(61, 1)), left: None, way: There),
      ),
      #(
        "Stop pressed",
        StopPressed(held: Some(50), owner: at),
        Orders(
          ..start,
          attack: None,
          spot: None,
          left: Some(50),
          way: ToOwner(from: at),
        ),
      ),
      #(
        "Stop pressed with no target",
        StopPressed(held: None, owner: at),
        Orders(
          ..start,
          attack: None,
          spot: None,
          left: None,
          way: ToOwner(from: at),
        ),
      ),
      #(
        "Go To pressed",
        GoToPressed(point),
        Orders(..start, attack: None, spot: Some(point), way: ToSpot),
      ),
      #(
        "Stay picked",
        picked_stance(Stay),
        Orders(..start, stance: Stay, attack: None, spot: Some(at), way: There),
      ),
      #(
        "Passive picked",
        picked_stance(Passive),
        Orders(..start, stance: Passive, attack: None, spot: None, way: There),
      ),
      #(
        "Assist picked",
        picked_stance(Assist),
        Orders(..start, spot: None, way: There),
      ),
      #(
        "Defensive picked",
        picked_stance(Defensive),
        Orders(..start, stance: Defensive, spot: None, way: There),
      ),
      #(
        "Aggressive picked",
        picked_stance(Aggressive),
        Orders(..start, stance: Aggressive, spot: None, way: There),
      ),
      #(
        "the order's target dies or leaves sight",
        OrderTargetGone,
        Orders(..start, attack: None),
      ),
      #(
        "the owner picks another target",
        TargetChanged(Some(99)),
        Orders(..start, left: None),
      ),
      #(
        "the owner picks none",
        TargetChanged(None),
        Orders(..start, left: None),
      ),
      #("the owner holds the left target", TargetChanged(Some(55)), start),
      #("the owner jumps", OwnerJumped(at), start),
    ],
    fn(row) {
      let #(name, event, expected) = row
      assert pet_order.after(orders: start, event:) == expected as name
    },
  )
  // A return ends at a jump: a Stay bot holds where it is placed.
  let returning = Orders(..pet_support.in_stance(Stay), way: ToOwner(spot))
  assert pet_order.after(orders: returning, event: OwnerJumped(at))
    == Orders(..returning, spot: Some(at), way: There)
}

pub fn an_open_cast_keeps_its_target_and_nearest_is_asked_between_casts_test() -> Nil {
  use <- owned_test.run(10_000)
  let held = pet_support.foe(50, 40.0, False, False)
  let at = fn(first, second) {
    [
      held,
      pet_support.foe(51, first, True, False),
      pet_support.foe(52, second, True, False),
    ]
  }
  list.each(
    [
      #("the nearest with no cast open", at(5.0, 8.0), None, Some(51)),
      #("the open cast keeps its target", at(5.0, 8.0), Some(52), Some(52)),
      #("its target is gone", at(5.0, 8.0), Some(53), Some(51)),
      #("they swap places, a cast open", at(8.0, 5.0), Some(51), Some(51)),
      #("they swap places, between casts", at(8.0, 5.0), None, Some(52)),
      #("a tie goes to the lower unit id", at(-5.0, 5.0), None, Some(51)),
      #("a tie under an open cast", at(-5.0, 5.0), Some(52), Some(52)),
    ],
    fn(row) {
      let #(name, foes, casting_at, expected) = row
      let sight =
        Sight(
          owner: pet_support.here(0.0, 0.0),
          jumped: False,
          held: Some(50),
          foes:,
        )
      assert pet_support.picked_from(
          orders: pet_support.in_stance(Assist),
          sight:,
          casting_at:,
        )
        == expected
        as name
    },
  )
  // The owner holds 52 while a cast is open at 51.
  let both = fn(first, x, fighting, struck) {
    [
      pet_support.foe(51, x, fighting, struck),
      pet_support.foe(52, first, True, True),
    ]
  }
  let in_stance = pet_support.in_stance
  let ordered =
    Orders(..in_stance(Assist), attack: Some(Ordered(unit_id: 52, life: 1)))
  list.each(
    [
      #(
        "Assist: the open cast over the owner's new target",
        in_stance(Assist),
        both(5.0, 8.0, True, False),
        Some(51),
        Some(51),
      ),
      #(
        "Assist: the owner's new target between casts",
        in_stance(Assist),
        both(5.0, 8.0, True, False),
        None,
        Some(52),
      ),
      #(
        "an Attack order comes before the open cast",
        ordered,
        both(5.0, 8.0, True, False),
        Some(51),
        Some(52),
      ),
      #(
        "Assist: a cast target that no longer fights",
        in_stance(Assist),
        both(5.0, 8.0, False, False),
        Some(51),
        Some(52),
      ),
      #(
        "Defensive: a cast target that struck, within 30 m",
        in_stance(Defensive),
        both(5.0, 20.0, True, True),
        Some(51),
        Some(51),
      ),
      #(
        "Defensive: a cast target beyond 30 m that the owner left",
        in_stance(Defensive),
        both(5.0, 31.0, True, True),
        Some(51),
        Some(52),
      ),
      #(
        "Aggressive: a cast target that idles within 15 m",
        in_stance(Aggressive),
        both(5.0, 14.0, False, False),
        Some(51),
        Some(51),
      ),
      #(
        "Aggressive: a cast target beyond 15 m that has not struck",
        in_stance(Aggressive),
        both(5.0, 25.0, True, False),
        Some(51),
        Some(52),
      ),
    ],
    fn(row) {
      let #(name, orders, foes, casting_at, expected) = row
      let sight =
        Sight(
          owner: pet_support.here(0.0, 0.0),
          jumped: False,
          held: Some(52),
          foes:,
        )
      assert pet_support.picked_from(orders:, sight:, casting_at:) == expected
        as name
    },
  )
}

/// The bot of `state` in the stance of these bits.
fn in_bits(state: summoned_unit.State, bits: Int) -> summoned_unit.State {
  summoned_unit.stance_picked(
    state:,
    unit_id: pet_support.first_bot,
    bits:,
    now_ms: 0,
  ).0
}

/// The owner's view of the picture at `now_ms`, with these creatures in the fight and
/// these as strikers.
fn view_of(
  picture picture: shown.Picture,
  fighters fighters: List(#(Int, Int)),
  strikers strikers: List(Int),
  now_ms now_ms: Int,
) -> summoned_unit.View {
  summoned_unit.View(
    picture:,
    faction: player_faction.Exile,
    owner_unit_id: pet_support.owner_unit_id,
    fighters:,
    strikers: set.from_list(strikers),
    now_ms:,
  )
}

/// The bots of `state` once the owner pressed Attack with `held` in the picture.
fn attacked(
  state state: summoned_unit.State,
  held held: Option(Int),
  picture picture: shown.Picture,
) -> summoned_unit.State {
  summoned_unit.attack_pressed(
    state:,
    held:,
    picture:,
    faction: player_faction.Exile,
    owner_unit_id: pet_support.owner_unit_id,
  )
}

pub fn attack_sends_the_bots_at_the_held_target_before_it_fights_test() -> Nil {
  use <- owned_test.run(10_000)
  let picture = creatures_at([#(50, 10.0)])
  let foes =
    summoned_unit.foes(view_of(picture:, fighters: [], strikers: [], now_ms: 0))
  list.each([#("Assist", 0x01), #("Stay", 0x02), #("Passive", 0x04)], fn(row) {
    let #(name, bits) = row
    let state =
      attacked(
        state: in_bits(pet_support.one_bot(), bits),
        held: Some(50),
        picture:,
      )
    assert pet_support.picked(
        orders: pet_support.orders_of(state, pet_support.first_bot),
        held: Some(50),
        foes:,
      )
      == Some(50)
      as name
  })
}

/// A picture of one unit 50.
fn showing(shown: shown.Shown) -> shown.Picture {
  dict.from_list([#(50, shown)])
}

pub fn attack_with_nothing_the_owner_may_attack_changes_nothing_test() -> Nil {
  use <- owned_test.run(10_000)
  let assert shown.ShownCreature(..) as creature =
    shown_creature_support.a_creature(
      at: pet_support.here(3.0, 0.0),
      face: None,
      faced_yaw: None,
    )
  let friendly = Attackable(exile: False, dominion: False)
  list.each(
    [
      #("nothing held", showing(creature), None, False),
      #(
        "a player",
        showing(shown.ShownPlayer(state: player_state_support.a_player())),
        Some(50),
        False,
      ),
      #(
        "a dead creature",
        showing(shown.ShownCreature(..creature, alive: False)),
        Some(50),
        False,
      ),
      #(
        "a Friendly creature",
        showing(shown.ShownCreature(..creature, attackable: friendly)),
        Some(50),
        False,
      ),
      #(
        "a gathering node",
        showing(shown.ShownCreature(..creature, area_pickable: False)),
        Some(50),
        False,
      ),
      #("a creature it may attack", showing(creature), Some(50), True),
    ],
    fn(row) {
      let #(name, picture, held, ordered) = row
      let before = pet_support.one_bot()
      let after = attacked(state: before, held:, picture:)
      let expected = case ordered {
        True -> Some(Ordered(50, creature.life))
        False -> None
      }
      assert pet_support.orders_of(after, pet_support.first_bot).attack
        == expected
        as name
    },
  )
}

/// One turn of a bot with the Artillerybot's attack, which its owner sees from `owner`.
fn turn(
  orders orders: pet_order.Orders,
  bot bot: bot_step.Bot,
  owner owner: Place,
  held held: Option(Int),
  foes foes: List(pet_order.Foe),
  halt halt: Bool,
  at now_ms: Int,
) -> #(pet_order.Orders, bot_step.Bot, List(bot_step.Effect)) {
  pet_order.turn(
    orders:,
    bot:,
    attack: pet_support.attack_of(pet_support.artillery),
    halt:,
    sight: Sight(owner:, jumped: False, held:, foes:),
    speed: 8.0,
    cast_id: 900,
    now_ms:,
  )
}

fn cast_at(effects: List(bot_step.Effect)) -> List(Option(Int)) {
  list.map(pet_support.started(effects), fn(one) { one.1 })
}

fn run_ends(effects: List(bot_step.Effect)) -> List(Place) {
  list.map(pet_support.runs(effects), creature_path.end)
}

fn placed(effects: List(bot_step.Effect)) -> List(Place) {
  list.filter_map(effects, fn(effect) {
    case effect {
      Placed(place:) -> Ok(place)
      _ -> Error(Nil)
    }
  })
}

/// The orders of a bot in the stance whose owner pressed Stop with the unit 50 held, and
/// whether it is to halt.
fn stopped_in(bits: Int) -> #(pet_order.Orders, Bool) {
  let state =
    summoned_unit.stop_pressed(
      state: in_bits(pet_support.one_bot(), bits),
      held: Some(50),
      owner: pet_support.here(0.0, 0.0),
    )
  let assert Ok(running) =
    summoned_unit.bot(state:, unit_id: pet_support.first_bot)
  #(running.orders, running.halt)
}

pub fn stop_returns_the_bots_and_leaves_the_held_target_alone_test() -> Nil {
  use <- owned_test.run(10_000)
  let owner = pet_support.here(0.0, 0.0)
  let near = [pet_support.foe(50, 5.0, True, True)]
  let #(orders, halt) = stopped_in(0x10)
  let #(_, _, effects) =
    turn(
      orders:,
      bot: bot_step.new(place: owner),
      owner:,
      held: Some(50),
      foes: near,
      halt:,
      at: 10_000,
    )
  assert cast_at(effects) == [] as "Aggressive with that target in range"
  // A cast is open at that target when Stop is pressed.
  let #(_, casting, started) =
    turn(
      orders: pet_support.in_stance(Aggressive),
      bot: bot_step.new(place: owner),
      owner:,
      held: Some(50),
      foes: near,
      halt: False,
      at: 10_000,
    )
  assert cast_at(started) == [Some(50)]
  let #(_, _, stopped) =
    turn(
      orders:,
      bot: casting,
      owner:,
      held: Some(50),
      foes: near,
      halt:,
      at: 10_100,
    )
  assert list.any(stopped, fn(effect) {
    case effect {
      bot_step.Ended(..) -> True
      _ -> False
    }
  })
    as "Stop ends the open cast"
  // The bot is 20 m out when Stop is pressed, with another creature near its owner.
  let foes = [
    pet_support.foe(50, 5.0, True, True),
    pet_support.foe(52, 3.0, False, False),
  ]
  let #(orders, bot, sent) =
    turn(
      orders:,
      bot: bot_step.new(place: pet_support.here(20.0, 0.0)),
      owner:,
      held: Some(50),
      foes:,
      halt:,
      at: 10_000,
    )
  assert cast_at(sent) == [] as "nothing on its way back"
  let assert [end] = run_ends(sent) as "it runs to its owner"
  assert creature_path.distance(from: end, to: owner) <=. 5.0
  let #(_, _, arrived) =
    turn(orders:, bot:, owner:, held: Some(50), foes:, halt: False, at: 20_000)
  assert cast_at(arrived) == [Some(52)] as "it picks again once arrived"
  let #(orders, halt) = stopped_in(0x02)
  let #(orders, bot, _) =
    turn(
      orders:,
      bot: bot_step.new(place: pet_support.here(20.0, 0.0)),
      owner:,
      held: Some(50),
      foes: near,
      halt:,
      at: 10_000,
    )
  let #(orders, bot, _) =
    turn(
      orders:,
      bot:,
      owner:,
      held: Some(50),
      foes: near,
      halt: False,
      at: 20_000,
    )
  let assert Some(spot) = orders.spot
    as "a Stay bot takes a spot where it arrives"
  assert creature_path.distance(from: spot, to: owner) <=. 5.0
  let #(_, _, after) =
    turn(
      orders:,
      bot:,
      owner: pet_support.here(30.0, 0.0),
      held: Some(50),
      foes: near,
      halt: False,
      at: 21_000,
    )
  assert run_ends(after) == [] && placed(after) == [] as "it stays there"
}

pub fn a_held_bot_picks_only_what_it_reaches_from_its_spot_test() -> Nil {
  use <- owned_test.run(10_000)
  let spot = pet_support.here(0.0, 0.0)
  let foes = [pet_support.foe(50, 20.0, True, True)]
  let seen = Sight(owner: spot, jumped: False, held: Some(50), foes:)
  list.each(
    [
      #("Assist, within reach", Assist, 30.0, Some(50)),
      #("Assist, out of reach", Assist, 6.0, None),
      #("Aggressive, out of reach", Aggressive, 6.0, None),
    ],
    fn(row) {
      let #(name, stance, reach, expected) = row
      let orders = Orders(..pet_support.in_stance(stance), spot: Some(spot))
      let found =
        pet_order.pick(
          orders:,
          sight: seen,
          here: spot,
          casting_at: None,
          reach: fn(_) { reach },
        )
      assert option.map(found, fn(target) { target.unit_id }) == expected
        as name
    },
  )
  // An Attack order takes the bot off its spot, and it comes back.
  let orders =
    Orders(
      ..pet_support.in_stance(Assist),
      spot: Some(spot),
      attack: Some(Ordered(60, 1)),
    )
  let #(orders, bot, out) =
    turn(
      orders:,
      bot: bot_step.new(place: spot),
      owner: spot,
      held: None,
      foes: [pet_support.foe(60, 50.0, False, False)],
      halt: False,
      at: 10_000,
    )
  let assert [end] = run_ends(out) as "it runs at the ordered creature"
  assert creature_path.distance(from: end, to: spot) >. 10.0
  let #(_, _, back) =
    turn(
      orders:,
      bot:,
      owner: spot,
      held: None,
      foes: [],
      halt: False,
      at: 20_000,
    )
  assert run_ends(back) == [spot] as "the order is gone and it returns"
}

pub fn a_bot_keeps_its_spot_however_far_its_owner_goes_test() -> Nil {
  use <- owned_test.run(10_000)
  let spot = pet_support.here(0.0, 0.0)
  let held = Orders(..pet_support.in_stance(Assist), spot: Some(spot))
  let far = pet_support.here(100.0, 0.0)
  let seen = fn(orders, jumped) {
    let #(_, _, effects) =
      pet_order.turn(
        orders:,
        bot: bot_step.new(place: spot),
        attack: pet_support.attack_of(pet_support.artillery),
        halt: False,
        sight: Sight(owner: far, jumped:, held: None, foes: []),
        speed: 8.0,
        cast_id: 900,
        now_ms: 10_000,
      )
    #(run_ends(effects), placed(effects))
  }
  assert seen(held, False) == #([], []) as "walked away"
  assert seen(held, True) == #([], []) as "jumped"
  assert seen(pet_order.new(), True) == #([], [far])
    as "a bot with no spot is placed beside"
}

/// A picture of creatures at these metres along the ground.
fn creatures_at(places: List(#(Int, Float))) -> shown.Picture {
  list.map(places, fn(place) {
    #(
      place.0,
      shown_creature_support.a_creature(
        at: pet_support.here(place.1, 0.0),
        face: None,
        faced_yaw: None,
      ),
    )
  })
  |> dict.from_list
}

pub fn the_bots_sight_gives_each_stance_the_pick_the_whole_picture_does_test() -> Nil {
  use <- owned_test.run(10_000)
  let owner = pet_support.here(0.0, 0.0)
  // The owner holds 50, idle; 51 has struck it and 52 has not; 60 is idle and takes the
  // Attack order; 70 is idle and the nearest, and nothing names it.
  let picture =
    creatures_at([#(50, 20.0), #(51, 10.0), #(52, 8.0), #(60, 14.0), #(70, 3.0)])
  let held = Some(50)
  // The creatures of `a_creature` are in their life 4.
  let fighters = [#(51, 4), #(52, 4)]
  let view = view_of(picture:, fighters:, strikers: [51], now_ms: _)
  let whole = summoned_unit.foes(view(10_100))
  let in_stance = fn(bits) { in_bits(pet_support.one_bot(), bits) }
  let ordered_at_60 = fn(state) { attacked(state:, held: Some(60), picture:) }
  // An Aggressive bot that has run toward a Go To point 40 m away since 10_000.
  let going =
    summoned_unit.go_to(
      state: in_stance(0x10),
      point: pet_support.here(-40.0, 0.0),
    )
  let turned = fn(state, now_ms) {
    turn_of(state:, owner:, held:, foes: whole, at: now_ms).0
  }
  let going = turned(going, 10_000)
  // Stop calls that bot back from 24 m at 13_000: at 15_400 it is 4.8 m off and still runs.
  let returning =
    turned(summoned_unit.stop_pressed(state: going, held:, owner:), 13_000)
  list.each(
    [
      #("Assist", in_stance(0x01), Some(52), False, 10_100),
      #("Defensive", in_stance(0x08), Some(51), False, 10_100),
      #(
        "Stay with an Attack order",
        ordered_at_60(in_stance(0x02)),
        Some(60),
        False,
        10_100,
      ),
      #(
        "Passive with an Attack order",
        ordered_at_60(in_stance(0x04)),
        Some(60),
        False,
        10_100,
      ),
      #(
        "Aggressive takes what nothing names",
        in_stance(0x10),
        Some(70),
        True,
        10_100,
      ),
      #(
        "Aggressive beside its owner after Stop, not yet marked arrived",
        summoned_unit.stop_pressed(state: in_stance(0x10), held:, owner:),
        Some(70),
        True,
        10_100,
      ),
      #("Aggressive running on its way", going, None, False, 10_100),
      #(
        "Aggressive back by this step though still running",
        returning,
        Some(70),
        True,
        15_400,
      ),
    ],
    fn(row) {
      let #(name, state, expected, takes_unnamed, now_ms) = row
      let sight =
        summoned_unit.sighted(state:, view: view(now_ms), held:, owner:)
      assert list.any(sight, fn(foe) { foe.target.unit_id == 70 })
        == takes_unnamed
        as name
      let assert [running] = summoned_unit.bots(state:)
      let step = fn(foes) {
        turn(
          orders: running.orders,
          bot: running.bot,
          owner:,
          held:,
          foes:,
          halt: running.halt,
          at: now_ms,
        )
      }
      let #(_, _, effects) = step(sight)
      assert step(sight) == step(whole) as name
      assert list.filter_map(cast_at(effects), option.to_result(_, Nil))
        == option.values([expected])
        as name
    },
  )
}

/// The bot of `state` after one turn at `now_ms`, and what the turn did.
fn turn_of(
  state state: summoned_unit.State,
  owner owner: Place,
  held held: Option(Int),
  foes foes: List(pet_order.Foe),
  at now_ms: Int,
) -> #(summoned_unit.State, List(bot_step.Effect)) {
  let assert [running] = summoned_unit.bots(state:)
  let #(orders, bot, effects) =
    turn(
      orders: running.orders,
      bot: running.bot,
      owner:,
      held:,
      foes:,
      halt: running.halt,
      at: now_ms,
    )
  #(summoned_unit.stepped(state:, running:, bot:, orders:), effects)
}

pub fn a_bot_called_back_turns_round_at_once_test() -> Nil {
  use <- owned_test.run(10_000)
  let owner = pet_support.here(0.0, 0.0)
  let going =
    turn_of(
      state: summoned_unit.go_to(
        state: pet_support.one_bot(),
        point: pet_support.here(38.0, 0.0),
      ),
      owner:,
      held: None,
      foes: [],
      at: 10_000,
    ).0
  // The creature stands at 70 m: the bot closes to 40 m from the owner.
  let foes =
    summoned_unit.foes(view_of(
      picture: creatures_at([#(50, 70.0)]),
      fighters: [],
      strikers: [],
      now_ms: 0,
    ))
  let ordered =
    turn_of(
      state: attacked(
        state: pet_support.one_bot(),
        held: Some(50),
        picture: creatures_at([#(50, 70.0)]),
      ),
      owner:,
      held: Some(50),
      foes:,
      at: 10_000,
    ).0
  // The bot has run 8 m a second since 10_000.
  list.each(
    [
      #("Assist picked on the way to its spot", in_bits(going, 0x01), 11_000),
      #(
        "Assist picked while still near its owner",
        in_bits(going, 0x01),
        10_500,
      ),
      #("its ordered creature is gone", ordered, 11_000),
      #("its ordered creature is gone while it is near", ordered, 10_500),
    ],
    fn(row) {
      let #(name, state, now_ms) = row
      let #(_, effects) =
        turn_of(state:, owner:, held: None, foes: [], at: now_ms)
      let assert [path] = pet_support.runs(effects) as name
      assert start_place.x(creature_path.end(path)) <=. 5.0 as name
      assert creature_path.arrives_ms(path:, now_ms:) - now_ms <= 700 as name
    },
  )
}

/// Where the owner stands `step` quarter seconds into four walks of 20 m and back along z.
fn wandering(step: Int) -> Place {
  let leg = step % 20
  let z = case leg <= 10 {
    True -> leg * 2
    False -> { 20 - leg } * 2
  }
  pet_support.here(10.0, int.to_float(z))
}

pub fn a_bot_that_was_off_its_owners_trail_does_not_run_the_whole_of_it_test() -> Nil {
  use <- owned_test.run(10_000)
  let spot = pet_support.here(20.0, 0.0)
  let origin = pet_support.here(0.0, 0.0)
  let creature = [pet_support.foe(50, 25.0, True, True)]
  list.each(
    [
      #("it held a spot", Orders(..pet_order.new(), spot: Some(spot)), spot, []),
      #("it fought where it stood", pet_order.new(), origin, creature),
    ],
    fn(row) {
      let #(name, orders, start, foes) = row
      let #(orders, bot) =
        int.range(
          from: 0,
          to: 81,
          with: #(orders, bot_step.new(place: start)),
          run: fn(so_far, step) {
            let #(orders, bot) = so_far
            let #(orders, bot, _) =
              turn(
                orders:,
                bot:,
                owner: wandering(step),
                held: None,
                foes:,
                halt: False,
                at: 10_000 + step * 250,
              )
            #(orders, bot)
          },
        )
      // Stop for the held bot; the fought one's creature just dies.
      let orders = case orders.spot {
        Some(_) ->
          pet_order.after(
            orders:,
            event: StopPressed(held: None, owner: wandering(80)),
          )
        None -> orders
      }
      let owner = wandering(80)
      let #(_, _, effects) =
        turn(
          orders:,
          bot:,
          owner:,
          held: None,
          foes: [],
          halt: False,
          at: 31_000,
        )
      let assert [path] = pet_support.runs(effects) as name
      assert creature_path.distance(from: creature_path.end(path), to: owner)
        <=. 5.0
        as name
      assert creature_path.arrives_ms(path:, now_ms: 31_000) - 31_000 <= 1300
        as name
    },
  )
}

pub fn a_return_ends_though_the_owner_keeps_moving_test() -> Nil {
  use <- owned_test.run(30_000)
  // The bot is 10 m behind at Stop and the owner runs on, moved every 250 ms. From a step
  // on, a creature 8 m ahead of the owner is its target and has struck it.
  list.each(
    [
      #("at 8 m/s", 8.0, 20),
      #("at 7 m/s", 7.0, 20),
      #("at 6 m/s", 6.0, 20),
      #("a creature there from the start", 8.0, 1),
    ],
    fn(row) {
      let #(name, speed, appears) = row
      let #(orders, halt) = stopped_in(0x01)
      let start = bot_step.new(place: pet_support.here(-10.0, 0.0))
      let #(_, _, casts) =
        int.range(
          from: 0,
          to: 41,
          with: #(orders, start, []),
          run: fn(so_far, step) {
            let #(orders, bot, casts) = so_far
            let x = speed *. 0.25 *. int.to_float(step)
            let #(held, foes) = case step >= appears {
              True -> #(Some(52), [pet_support.foe(52, x +. 8.0, True, True)])
              False -> #(Some(50), [])
            }
            let #(orders, bot, effects) =
              turn(
                orders:,
                bot:,
                owner: pet_support.here(x, 0.0),
                held:,
                foes:,
                halt: halt && step == 0,
                at: 10_000 + step * 250,
              )
            assert orders.way == There || cast_at(effects) == []
              as "nothing before it is back"
            #(orders, bot, list.append(casts, cast_at(effects)))
          },
        )
      assert list.first(casts) == Ok(Some(52)) as name
    },
  )
}

pub fn a_stay_bot_whose_owner_runs_on_stands_where_it_got_back_test() -> Nil {
  use <- owned_test.run(10_000)
  let #(orders, halt) = stopped_in(0x02)
  let start = bot_step.new(place: pet_support.here(-10.0, 0.0))
  let #(orders, bot, ran_after) =
    int.range(
      from: 0,
      to: 41,
      with: #(orders, start, []),
      run: fn(so_far, step) {
        let #(orders, bot, ran_after) = so_far
        let back = orders.way == There
        let #(orders, bot, effects) =
          turn(
            orders:,
            bot:,
            owner: pet_support.here(2.0 *. int.to_float(step), 0.0),
            held: None,
            foes: [],
            halt: halt && step == 0,
            at: 10_000 + step * 250,
          )
        let ran_after = case back {
          True -> list.append(ran_after, run_ends(effects))
          False -> ran_after
        }
        #(orders, bot, ran_after)
      },
    )
  let assert Some(spot) = orders.spot as "it takes a spot where it got back"
  assert bot_step.standing(bot:, now_ms: 20_000) == Ok(spot)
  assert start_place.x(spot) <=. 5.0 as "it did not follow its owner on"
  assert ran_after == []
}
