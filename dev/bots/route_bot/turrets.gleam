//// The quest bot's turret flow: the turret's charge, its opening and the presses in it.

import bots/fight_bot
import bots/fight_plan
import bots/game_client
import bots/route_bot/bot_state.{
  type Bot, type Halt, type Point, Blocked, Bot, Stopped,
}
import bots/route_bot/fights
import bots/route_bot/finding.{StoredSpawn}
import bots/route_bot/hearing
import bots/route_bot/moving
import bots/route_bot/presses.{
  type PressAnswer, PressConfirmed, PressRefusedWith, PressUnanswered,
}
import bots/route_bot/stops.{ChargeNotBroken}
import genesis_prime/data/message/bit_stream
import genesis_prime/data/message/combat_log_immunity
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/shared/creature/creature_kind
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/pair
import gleam/result
import gleam/string
import tools/open_wait

/// The presses of the killer that fit in an opening of `opening_ms`, and the time they use
/// from the interrupt: the first goes at the interrupter's linger, each next one a wait
/// later, the last one's go within the opening; one press is made even when none fits.
pub fn opening_presses(
  opening_ms opening_ms: Int,
  interrupter interrupter: fight_plan.Press,
  killer killer: fight_plan.Press,
) -> #(Int, Int) {
  let presses =
    int.max(
      1,
      { opening_ms - interrupter.linger_ms - killer.lands_ms }
        / killer.wait_ms
        + 1,
    )
  #(
    presses,
    interrupter.linger_ms + { presses - 1 } * killer.wait_ms + killer.lands_ms,
  )
}

/// What the frames since an interrupting press show of the turret's charge.
pub type ChargeVerdict {
  /// The server refused the press.
  InterruptRefused
  /// The charge finished, the next phase started, the guard came off and the state landed.
  Broken
  /// The charge broke, and the press strikes damage, but the turret wrote no 'Immune' log.
  ImmunityMissing
  /// The charge stands and a go of the press named the turret: the stun landed and did not
  /// break it. `struck` is every unit those gos named.
  StunnedUnbroken(struck: List(Int))
  /// The charge stands and no go of the press named the turret.
  NotStunned(struck: List(Int))
}

/// The verdict on the frames the server wrote after the press with this client cast id.
pub fn charge_verdict(
  frames frames: List(Frame),
  client_cast_id client_cast_id: Int,
  charge_cast charge_cast: Int,
  guard_cast guard_cast: Int,
  opening_spell4_id opening_spell4_id: Int,
  turret turret: Int,
  strikes_damage strikes_damage: Bool,
) -> ChargeVerdict {
  let events = game_client.casts_in(frames:)
  let broken =
    list.contains(events, game_client.CastFinished(cast_id: charge_cast))
    && game_client.starts_of(events:, spell4_id: opening_spell4_id) != []
    && list.contains(
      game_client.targets_removed_in(frames:),
      #(guard_cast, [turret]),
    )
    && list.any(frames, fn(frame) { frame.message_id == 0x087F })
  case fight_bot.refusals_in(frames:, cast_id: client_cast_id) != [], broken {
    True, _ -> InterruptRefused
    False, True ->
      case strikes_damage && !immunity_shown(frames:, turret:) {
        True -> ImmunityMissing
        False -> Broken
      }
    False, False -> {
      let struck =
        press_go_targets(
          frames:,
          events:,
          press: presses.press_answer(frames:, client_cast_id:),
        )
      case list.contains(struck, turret) {
        True -> StunnedUnbroken(struck:)
        False -> NotStunned(struck:)
      }
    }
  }
}

/// The units named by the gos of the confirmed press's own cast and of the casts its Proxy
/// children start, which name the press's spell as their root (0x7ff): the turret's casts
/// and every other unit's are none of the press's.
fn press_go_targets(
  frames frames: List(Frame),
  events events: List(game_client.CastEvent),
  press press: PressAnswer,
) -> List(Int) {
  case press {
    PressConfirmed(server_cast_id:) -> {
      let spell4_ids =
        list.filter_map(events, fn(event) {
          case event {
            game_client.CastStarted(cast_id:, spell4_id:, ..)
              if cast_id == server_cast_id
            -> Ok(spell4_id)
            _ -> Error(Nil)
          }
        })
      let children =
        list.filter_map(events, fn(event) {
          case event {
            game_client.CastStarted(cast_id:, root_spell4_id:, ..) ->
              case list.contains(spell4_ids, root_spell4_id) {
                True -> Ok(cast_id)
                False -> Error(Nil)
              }
            _ -> Error(Nil)
          }
        })
      let casts = [server_cast_id, ..children]
      list.filter(game_client.go_targets_in(frames:), fn(go) {
        list.contains(casts, go.0)
      })
      |> list.flat_map(fn(go) { go.1 })
    }
    PressRefusedWith(..) | PressUnanswered -> []
  }
}

/// Whether a 0x247 shows the turret immune to a hit (combat log entry type 18).
fn immunity_shown(frames frames: List(Frame), turret turret: Int) -> Bool {
  list.any(frames, fn(frame) {
    frame.message_id == 0x0247
    && result.map(
      combat_log_immunity.read(bit_stream.new_reader(frame.body)),
      fn(read) {
        let #(immunity, _) = read
        immunity.target_unit_id == turret
      },
    )
    |> result.unwrap(or: False)
  })
}

/// How far beyond a Sim-Turret the bot prefers to stand: inside its aggro range of 10, so it
/// charges. A press that does not reach so far is made from the nearest distance it reaches.
const turret_distance = 8.0

/// What the bot reads of a Sim-Turret's kind: the spells it casts and how long its opening
/// lasts, as the server's `creature_kind` record holds them.
type TurretSpells {
  TurretSpells(
    /// The guard it casts, which makes it take no damage.
    guard_spell4_id: Int,
    /// The opening that lifts the guard, and how long it lasts.
    opening_spell4_id: Int,
    opening_ms: Int,
    /// The charge it casts at each attack tick, and the time between ticks.
    charge_spell4_id: Int,
    interval_ms: Int,
  )
}

/// The most openings a bot may take to destroy a turret: a bound, not a count, since the
/// loop ends at the turret's death. A turret deflects a strike with chance 0.016
/// (CreatureLevel 101's 0.05 times Creature2Difficulty 1's multiplier 0.32), and a class whose
/// killer takes little health a press needs several openings.
const openings_to_destroy_a_turret = 12

/// Walks in range of the nearest Sim-Turret and destroys it: one press interrupts each of
/// its charges, and the presses within the opening that follows are all the damage it takes
/// (its guard takes none), so a turret stays up through several openings.
pub fn destroy_a_turret(
  bot: Bot,
  turret creature: Int,
  kind kind: creature_kind.Kind,
) -> Result(Bot, Halt) {
  use guard <- result.try(option.to_result(
    kind.guard,
    Blocked(
      bot:,
      reason: "the creature "
        <> int.to_string(creature)
        <> " has no guard in its kind, so it is no turret",
    ),
  ))
  let spells =
    TurretSpells(
      guard_spell4_id: guard.spell4_id,
      opening_spell4_id: guard.opening.spell4_id,
      opening_ms: guard.opening.ends_after_ms,
      charge_spell4_id: { kind.attack_spell4_id }.value,
      interval_ms: kind.attack_interval_ms,
    )
  use #(bot, turret, place) <- result.try(finding.find(
    bot,
    [creature],
    StoredSpawn,
  ))
  let guarded = fn(frames) { guards_of(frames:, turret:, spells:) != [] }
  let bot = case guarded(list.flatten(bot.chunks)) {
    True -> bot
    False ->
      hearing.read_until(
        bot,
        what: "the turret's guard cast (0x7ff)",
        found: guarded,
      )
  }
  use plan <- result.try(fights.plan_of(bot))
  let interrupter = plan.interrupter
  let stands = #(
    place.0
      +. fight_plan.nearest_reach(press: interrupter, metres: turret_distance),
    place.1,
    place.2,
  )
  game_client.move_to(
    game: bot.game,
    clock: bot.clock,
    x: stands.0,
    y: stands.1,
    z: stands.2,
  )
  let bot = Bot(..bot, at: stands, clock: bot.clock + 100)
  moving.face(bot:, from: stands, target: place)
  let bot = Bot(..bot, clock: bot.clock + 100)
  let own = bot.own
  let bot =
    hearing.read_until(
      bot,
      what: "the turret's aggro on the player",
      found: fn(frames) {
        list.contains(
          game_client.fight_in(frames:),
          game_client.Targeted(unit_id: turret, target_unit_id: own, threat: 1),
        )
      },
    )
  use bot <- result.map(
    open_and_press(
      bot:,
      turret:,
      spells:,
      place:,
      openings: openings_to_destroy_a_turret,
      broken: [],
    ),
  )
  // The kill's credit comes from the creature after its death is written.
  hearing.settle(hearing.spend(bot, turret))
}

/// The 0x7ff of the guard's Spell4 that the turret cast, in the order sent: each as the
/// cast's id and the caster.
fn guards_of(
  frames frames: List(Frame),
  turret turret: Int,
  spells spells: TurretSpells,
) -> List(#(Int, Int)) {
  list.filter(
    game_client.starts_of(
      events: game_client.casts_in(frames:),
      spell4_id: spells.guard_spell4_id,
    ),
    fn(guard) { guard.1 == turret },
  )
}

/// The 0x7ff of the charge's Spell4 that the turret cast, in the order sent: each as the
/// cast's id and the caster.
fn charges_of(
  frames frames: List(Frame),
  turret turret: Int,
  spells spells: TurretSpells,
) -> List(#(Int, Int)) {
  list.filter(
    game_client.starts_of(
      events: game_client.casts_in(frames:),
      spell4_id: spells.charge_spell4_id,
    ),
    fn(charge) { charge.1 == turret },
  )
}

/// The turret's charges read so far that are none of the `broken` ones.
fn open_charges(
  bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  broken broken: List(Int),
) -> List(#(Int, Int)) {
  list.filter(
    charges_of(frames: list.flatten(list.reverse(bot.chunks)), turret:, spells:),
    fn(charge) { !list.contains(broken, charge.0) },
  )
}

/// How far the clock moves at a time while a route waits for its interrupter or for the
/// charge after it.
const recharge_step_ms = 500

/// The most such moves a route waits for that charge: thirty seconds, more than the
/// charge's cast and the turret's interval together.
const moves_to_a_charge = 60

/// On a route, when the interrupter still recharges from the bot's last press of it, in a
/// fight or at a turret (`Bot.ready_ms`), moves the clock until it has, and then until the
/// turret opens a charge: the charges read by then may be about to end, so they join `broken`
/// and the next one is taken. A play of the tutorial presses at once, as its committed measure
/// does.
fn recharged(
  bot bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  interrupter interrupter: fight_plan.Press,
  broken broken: List(Int),
) -> #(Bot, List(Int)) {
  let left = case
    bot.going,
    dict.get(bot.ready_ms, interrupter.spell4_base_id)
  {
    Some(_), Ok(ready_ms) -> ready_ms - bot.env.now()
    Some(_), Error(Nil) | None, _ -> 0
  }
  use <- bool.guard(when: left <= 0, return: #(bot, broken))
  let bot = waited(bot, turret:, ms: left)
  let read = list.map(open_charges(bot, turret:, spells:, broken:), pair.first)
  let broken = list.append(read, broken)
  #(
    until_a_charge(bot, turret:, spells:, broken:, moves: moves_to_a_charge),
    broken,
  )
}

/// Moves the clock by `ms`, a step at a time, reading what each step brought.
fn waited(bot: Bot, turret turret: Int, ms ms: Int) -> Bot {
  use <- bool.guard(when: ms <= 0, return: bot)
  turret_settled(bot:, turret:, when: "while the interrupter recharges")
  bot.env.advance(int.min(ms, recharge_step_ms))
  waited(hearing.settle(bot), turret:, ms: ms - recharge_step_ms)
}

/// Moves the clock a step at a time until the turret has opened a charge that is none of
/// the `broken` ones, or the moves are spent.
fn until_a_charge(
  bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  broken broken: List(Int),
  moves moves: Int,
) -> Bot {
  case open_charges(bot, turret:, spells:, broken:) {
    [] if moves > 0 ->
      until_a_charge(
        waited(bot, turret:, ms: recharge_step_ms),
        turret:,
        spells:,
        broken:,
        moves: moves - 1,
      )
    [] | [_, ..] -> bot
  }
}

/// Takes the turret's charge that is not one of the `broken` ones of the earlier openings,
/// moving the clock to the attack tick only when it has not been read, interrupts it with one
/// press and presses on within the opening until the turret is destroyed; when the opening
/// ends with the turret up, the guard returns and the next charge is the next opening, up to
/// `openings` of them.
fn open_and_press(
  bot bot: Bot,
  turret turret: Int,
  spells spells: TurretSpells,
  place place: Point,
  openings openings: Int,
  broken broken: List(Int),
) -> Result(Bot, Halt) {
  let assert Ok(#(guard_cast, _)) =
    list.last(guards_of(
      frames: list.flatten(list.reverse(bot.chunks)),
      turret:,
      spells:,
    ))
    as "the turret's guard was read"
  use plan <- result.try(fights.plan_of(bot))
  let interrupter = plan.interrupter
  let killer = plan.killer
  let #(bot, broken) = recharged(bot:, turret:, spells:, interrupter:, broken:)
  // The attack tick, within the kind's interval of the aggro or the guard's return, opens the charge. The
  // opening's end and a tick that falls at the same instant run in no fixed order: when the
  // guard returns first, the tick charges in the same advance, and the charge's 0x7ff was
  // read with the guard's return, so the charge is looked for in all that was read, and the
  // clock moves on only when it is not there.
  let open_charges = open_charges(_, turret:, spells:, broken:)
  let bot = case open_charges(bot) {
    [_, ..] -> bot
    [] -> {
      turret_settled(bot:, turret:, when: "before the attack tick")
      bot.env.advance(spells.interval_ms)
      hearing.settle(bot)
    }
  }
  use charge_cast <- result.try(case open_charges(bot) {
    [#(charge_cast, _), ..] -> Ok(charge_cast)
    [] ->
      Error(Blocked(
        bot:,
        reason: "the turret "
          <> int.to_string(turret)
          <> " opened no charge, 0x7ff of Spell4 "
          <> int.to_string(spells.charge_spell4_id)
          <> ", in "
          <> int.to_string(spells.interval_ms)
          <> " ms after its aggro or its guard's return",
      ))
  })
  // The press interrupts the charge: the interrupter's stun breaks it, and the turret's guard
  // comes off. The read waits for each message of the
  // interrupt, which the turret and the connection write in no fixed order.
  turret_settled(bot:, turret:, when: "before the interrupting press")
  let interrupt_cast = bot.cast_id
  // The press's own frames are counted from here: the read before the advance and the one
  // after it.
  let before = list.length(bot.chunks)
  game_client.press_ability(
    game: bot.game,
    client_cast_id: interrupt_cast,
    bag_index: interrupter.bag_index,
    target: 0,
  )
  // The id is spent from the press on: a halt after it, which past the landing sets the
  // turret's quest aside and goes on, hands the next press an id no earlier press sent.
  let bot =
    Bot(
      ..bot,
      cast_id: interrupt_cast + 1,
      ready_ms: dict.insert(
        bot.ready_ms,
        interrupter.spell4_base_id,
        bot.env.now() + interrupter.wait_ms,
      ),
    )
  // The server's answer to the press is read before the clock moves: a frame still in flight
  // at the advance makes what the read holds depend on timing.
  turret_settled(bot:, turret:, when: "before the read of the press's answer")
  let bot = hearing.settle(bot)
  bot.env.advance(interrupter.lands_ms)
  let verdict_of = fn(frames) {
    charge_verdict(
      frames:,
      client_cast_id: interrupt_cast,
      charge_cast:,
      guard_cast:,
      opening_spell4_id: spells.opening_spell4_id,
      turret:,
      strikes_damage: interrupter.strikes_damage,
    )
  }
  let settled = fn(frames) {
    case verdict_of(frames) {
      InterruptRefused | Broken -> True
      ImmunityMissing | StunnedUnbroken(..) | NotStunned(..) -> False
    }
  }
  // The press's own frames are all the server wrote after it: the stun lands at the cast's
  // delays, which the clock has run, and a connection's pong follows every frame the turret
  // and the connection wrote for it (`settle`). A charge still unbroken then gets the cast's
  // whole life, and one still unbroken after that is a stun that did not land.
  let since = fn(bot: Bot) {
    list.take(bot.chunks, list.length(bot.chunks) - before)
    |> list.reverse
    |> list.flatten
  }
  turret_settled(bot:, turret:, when: "before the read of the interrupt")
  let bot = hearing.settle(bot)
  let #(bot, lingered) = case settled(since(bot)) {
    True -> #(bot, False)
    False -> {
      bot.env.advance(interrupter.linger_ms)
      turret_settled(bot:, turret:, when: "after the interrupter's cast ended")
      #(hearing.settle(bot), True)
    }
  }
  use <- bool.guard(
    when: !settled(since(bot))
      && presses.press_answer(
      frames: since(bot),
      client_cast_id: interrupt_cast,
    )
      == PressUnanswered,
    return: Error(Blocked(
      bot:,
      reason: "the interrupting press "
        <> int.to_string(interrupt_cast)
        <> " was neither confirmed with a 0x7fd nor refused with a 0x7fc",
    )),
  )
  use _ <- result.try(case verdict_of(since(bot)) {
    ImmunityMissing ->
      Error(Blocked(
        bot:,
        reason: "the interrupting press "
          <> int.to_string(interrupt_cast)
          <> " broke the charge, and its tree holds a damage effect, but the turret wrote no 0x247 of type 18",
      ))
    NotStunned(struck:) ->
      Error(Blocked(
        bot:,
        reason: "the interrupting press "
          <> int.to_string(interrupt_cast)
          <> " broke no charge and its gos named units ["
          <> string.join(list.map(struck, int.to_string), " ")
          <> "], none the turret",
      ))
    StunnedUnbroken(struck:) ->
      Error(Stopped(
        bot:,
        stop: ChargeNotBroken(client_cast_id: interrupt_cast, struck:),
      ))
    InterruptRefused | Broken -> Ok(Nil)
  })
  let refusals =
    fight_bot.refusals_in(
      frames: list.flatten(bot.chunks),
      cast_id: interrupt_cast,
    )
  use <- bool.guard(
    when: refusals != [],
    return: Error(fights.refused(
      bot,
      fight_bot.Refused(
        client_cast_id: interrupt_cast,
        results: refusals,
        frames: [],
        have: bot.have,
      ),
    )),
  )
  turret_settled(bot:, turret:, when: "before the first press of the opening")
  let bot = case lingered {
    True -> bot
    False -> {
      bot.env.advance(interrupter.linger_ms)
      hearing.settle(bot)
    }
  }
  let killer_at = #(
    place.0 +. fight_plan.nearest_reach(press: killer, metres: turret_distance),
    place.1,
    place.2,
  )
  use bot <- result.try(case killer_at == bot.at {
    True -> Ok(bot)
    False -> {
      use bot <- result.map(moving.move(bot, to: killer_at))
      moving.face(bot:, from: killer_at, target: place)
      Bot(..bot, clock: bot.clock + 100)
    }
  })
  // The presses that fit in the opening: the first goes at the interrupter's linger, each
  // next one a wait later, the last one's go within the opening.
  let #(presses_in_the_opening, opening_used_ms) =
    opening_presses(opening_ms: spells.opening_ms, interrupter:, killer:)
  use #(killed, have) <- result.try(
    result.map_error(
      fight_bot.presses_at_most(
        ability: fights.ability_of(press: killer),
        aim: fn(_) { Nil },
        reading: bot.env.reading,
        advance: bot.env.advance,
        recharge_ms: 0,
        game: bot.game,
        have: bot.have,
        caster: bot.own,
        target: turret,
        cast_id: bot.cast_id,
        seen: [],
        presses: presses_in_the_opening,
        silence: bot.env.silence,
      ),
      fights.refused(bot, _),
    ),
  )
  let bot =
    Bot(
      ..hearing.took(bot:, frames: killed, have:),
      cast_id: bot.cast_id + presses_in_the_opening,
    )
  case list.contains(game_client.deaths_in(frames: killed), #(turret, True)) {
    True -> Ok(bot)
    False if openings <= 1 ->
      Error(Blocked(
        bot:,
        reason: "the turret " <> int.to_string(turret) <> " was not destroyed",
      ))
    False -> {
      // The opening ends its own length after the interrupt, and the guard is cast anew.
      turret_settled(bot:, turret:, when: "before the opening ends")
      bot.env.advance(int.max(0, spells.opening_ms - opening_used_ms))
      // The advance has written the guard's return, which the connection's pong follows.
      let bot = hearing.settle(bot)
      let returned = case
        list.last(guards_of(
          frames: list.flatten(list.reverse(bot.chunks)),
          turret:,
          spells:,
        ))
      {
        Ok(#(latest, _)) -> latest != guard_cast
        Error(Nil) -> False
      }
      use <- bool.guard(
        when: !returned,
        return: Error(Blocked(
          bot:,
          reason: "the turret "
            <> int.to_string(turret)
            <> " cast no guard anew when its opening ended",
        )),
      )
      open_and_press(
        bot:,
        turret:,
        spells:,
        place:,
        openings: openings - 1,
        broken: [charge_cast, ..broken],
      )
    }
  }
}

/// Waits until the turret has taken all it was sent, named for the wait it ends.
fn turret_settled(bot bot: Bot, turret turret: Int, when when: String) -> Nil {
  open_wait.named(
    "the turret "
      <> int.to_string(turret)
      <> " has taken what it was sent "
      <> when,
    fn() { bot.env.settled(turret) },
  )
}
