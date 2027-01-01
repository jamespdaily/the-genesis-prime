//// A creature's health, shield, death, corpse and respawn: the feature of the creature's
//// rule (genesis_prime/unit/creature/creature) that takes a strike and decides what it does to
//// the creature. The creature's process owns them, so every 0x937, 0x938 and 0x88c of the
//// unit comes from one sender, in the order the strikes landed.
////
//// ```
//// Alive(health, shield) ── Strike ──▶ the hit rule (genesis_prime/shared/combat/hit)
////   Landed, health' > 0:  Alive(health', shield')  news Shield(shield') if it moved, then Health
////                         the shield timer restarts: the reboot wait
////   Landed, health' = 0:  Dead  news Shield(0) if it was above 0, Health(0, dead), then Died
////                         the corpse timer starts (the kind's respawn time), the shield timer stops
////   Deflected:            unchanged, no news, the shield timer as it was
//// Alive ── the shield timer ──▶ + a tick   news Shield(shield'); the next tick while below the maximum
//// Alive ── a leash ──▶ full (or wounded) health, full shield   news Shield(max) if it moved; the shield timer stops
//// Dead ──── Strike ──▶ Dead                          Answered(Refused(Dead)), no news
//// Dead ──── the corpse timer ──▶ Alive(health, max shield)   news Removed (0x355), then 0x262
//// ```
////
//// - **One strike at a time, in the order they arrive:** the second finds the first's health, or
////   a corpse and is refused as dead.
//// - **The shield** is the creature's property 41 cut to a whole number, and starts full
////   (`creature.shield_max`). The client lowers none from a damage description, so each change
////   is a 0x938 of stat 20 (`opcode.0x938`), sent before the 0x937 it comes with: a server
////   choice, the client redraws both bars each frame. The shield takes up to
////   ShieldMitigationMax of a blow (the hit rule), the health the rest.
//// - **A creature's shield refills** (a server guess: the client holds the numbers and runs
////   nothing, `regen.client`) as the player's does: ShieldRebootTime after the last blow that
////   lowered shield or health, then each ShieldTickTime the shared tick
////   (genesis_prime/shared/combat/shield). A leash refills it with the health; a dead creature has 0.
//// - **The news** is Health (0x937, after each landed hit) and Died (0x88c, after the hit that
////   takes the health to 0; `opcode.0x937`, `opcode.0x88c`, `death.corpse`); a deflect sends none.
//// - **A viewer that arrives while the creature is dead** is sent its 0x262 with stat 0 at 0,
////   which the client creates dead (`opcode.0x262.creature`).
//// - **The corpse** stays until the creature's own timer ends (`death.corpse`); at the respawn
////   each viewer gets 0x355 and a full 0x262 with the same unit id (`death.creature_respawn`).
//// - **A dead creature told to retire** stops at its respawn: its map keeps the spawn retiring
////   until the creature ends.

import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/hit.{type Offence}
import genesis_prime/shared/combat/shield.{type Regeneration}
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type Tell, Answered, CreatureStriker, Landed, PlayerStriker,
  Refused,
}
import genesis_prime/shared/creature/creature_combat.{
  type Attack, type Combat, type GoStrike,
}
import gleam/bit_array
import gleam/bool
import gleam/crypto
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// The attack's offence for one go: its blows that the go names, with the attack's critical
/// hit chance and severity and its strikethrough.
pub fn offence_of_go(
  attack attack: Attack,
  strike strike: GoStrike,
) -> Offence {
  hit.Offence(
    ..attack.offence,
    blows: list.filter(attack.offence.blows, fn(blow) {
      list.contains(strike.spell4_effects_ids, blow.spell4_effects_id)
    }),
  )
}

/// A creature's fixed values for a fight: its health, its shield, what it brings and its
/// kind's respawn time (genesis_prime/shared/creature/creature_kind). `max_shield` is 0 for a
/// creature with no shield; its ShieldMitigationMax (175) is in `combat.defence`. A server
/// guess: ShieldDamageTypes (179, -1 in every row) is read as every damage type, since the
/// client has no reader of it and the hit rule has no mask.
pub type Body {
  Body(
    max_health: Int,
    /// The health a creature captured wounded stands at, below `max_health`; `None`
    /// stands at full.
    wounded_health: Option(Int),
    max_shield: Int,
    regeneration: Regeneration,
    combat: Combat,
    respawn_ms: Int,
  )
}

/// Whether the creature stands, lies dead or has been removed from the field by a DespawnUnit
/// effect, its health and its shield, and whether its shield timer runs. A despawned creature is gone as a dead one is (`is_dead`) and leaves
/// no corpse (`is_shown`): its viewers are sent no 0x262 until the corpse timer stands it again.
pub opaque type Life {
  Alive(health: Int, shield: Int)
  Dead
  Despawned
}

/// What the creature's rule asks of the shield timer (one id, `creature` carries it out).
/// A restart is a cancel and a start, since the shell ends the process when a timer id
/// already running is started.
pub type ShieldTimer {
  StartShieldTimer(after_ms: Int)
  CancelShieldTimer
}

/// What a viewer is told about the creature's health, which the viewer's connection
/// writes as 0x937 and 0x88c.
pub type News {
  /// The creature's shield: 0x938 of stat 20, told before the health it comes with.
  Shield(shield: Int)
  /// The creature's health and whether it is dead: 0x937.
  Health(health: Int, dead: Bool)
  /// The creature died: 0x88c with dead 1.
  Died
}

/// What a strike did: the creature's life after it, the answer to the caster, the
/// news for every viewer in order, whether the corpse timer starts and what the shield
/// timer does.
pub type Reaction {
  Reaction(
    life: Life,
    answer: Answered,
    news: List(News),
    /// The time in milliseconds the corpse timer starts for, set when the strike
    /// killed the creature.
    corpse_for_ms: Option(Int),
    /// The shield timer's requests, in order: none when a strike leaves it as it was.
    shield_timer: List(ShieldTimer),
  )
}

/// What the shield did apart from a strike (a tick, a leash, a changed maximum): the life
/// after it, the news for every viewer and the shield timer's requests.
pub type Moved {
  Moved(life: Life, news: List(News), shield_timer: List(ShieldTimer))
}

/// A creature standing at full shield and at full health, or at its wounded health.
pub fn new(body body: Body) -> Life {
  let health = case body.wounded_health {
    Some(wounded) -> int.min(wounded, body.max_health)
    None -> body.max_health
  }
  Alive(health:, shield: body.max_shield)
}

/// The creature's health: 0 when it lies dead.
pub fn health(life life: Life) -> Int {
  case life {
    Alive(health:, ..) -> health
    Dead | Despawned -> 0
  }
}

/// The creature's shield: 0 when it lies dead or is gone.
pub fn shield(life life: Life) -> Int {
  case life {
    Alive(shield:, ..) -> shield
    Dead | Despawned -> 0
  }
}

/// The stat 20 of the creature's 0x262: its shield when it has one to show (its maximum is
/// above 0), else none, so a creature with no shield adds no stat.
pub fn shield_stat(life life: Life, body body: Body) -> Option(Int) {
  use <- bool.guard(when: body.max_shield <= 0, return: None)
  Some(shield(life:))
}

/// The life under the maximums of `body`: a creature above its maximum health or shield
/// falls to it, one at or below keeps its value, and a raised maximum adds none and starts
/// no reboot (the next blow does, as the player's `properties_changed` does). A shield that
/// fell is told.
pub fn clamped(life life: Life, body body: Body) -> Moved {
  case life {
    Alive(health:, shield: held) -> {
      let cut = int.min(held, body.max_shield)
      Moved(
        life: Alive(health: int.min(health, body.max_health), shield: cut),
        news: case cut != held {
          True -> [Shield(shield: cut)]
          False -> []
        },
        shield_timer: [],
      )
    }
    Dead | Despawned -> Moved(life:, news: [], shield_timer: [])
  }
}

/// The shield timer fired: one tick of the shared arithmetic, told, and the next tick
/// while the shield is below its maximum. A creature that lies dead has no timer.
pub fn shield_ticked(life life: Life, body body: Body) -> Moved {
  case life {
    Alive(health:, shield: held) if held < body.max_shield -> {
      let after =
        shield.ticked(
          shield: held,
          max_shield: body.max_shield,
          percent: body.regeneration.percent,
        )
      Moved(
        life: Alive(health:, shield: after),
        news: [Shield(shield: after)],
        shield_timer: case refills(body:) && after < body.max_shield {
          True -> [StartShieldTimer(after_ms: body.regeneration.tick_ms)]
          False -> []
        },
      )
    }
    Alive(..) | Dead | Despawned -> Moved(life:, news: [], shield_timer: [])
  }
}

/// Whether the creature's shield refills: it has one, and its ShieldRegenPct (176) adds a
/// share; five shielded Creature2 rows set it to 0 (22288 among them).
fn refills(body body: Body) -> Bool {
  body.max_shield > 0 && body.regeneration.percent >. 0.0
}

/// A leash restores the creature to how it first stood: its health and full shield (a
/// server guess), the shield told when it moved, the shield timer cancelled.
pub fn restored(life life: Life, body body: Body) -> Moved {
  let has_shield = body.max_shield > 0
  Moved(
    life: new(body:),
    news: case has_shield && shield(life:) != body.max_shield {
      True -> [Shield(shield: body.max_shield)]
      False -> []
    },
    shield_timer: case has_shield {
      True -> [CancelShieldTimer]
      False -> []
    },
  )
}

/// Whether the creature lies dead or has been removed from the field: a strike, a throw, a
/// modifier and the fight treat both as gone.
pub fn is_dead(life life: Life) -> Bool {
  case life {
    Alive(..) -> False
    Dead | Despawned -> True
  }
}

/// Whether a viewer is sent the creature's unit: false for a despawned creature, which is
/// shown again when its corpse timer stands it.
pub fn is_shown(life life: Life) -> Bool {
  case life {
    Alive(..) | Dead -> True
    Despawned -> False
  }
}

/// A DespawnUnit effect reaches the creature: the life it leaves the field with and the time in
/// milliseconds the corpse timer starts for (the kind's respawn time), or none for a creature
/// that lies dead or is already gone, which the effect does not reach.
pub fn despawned(life life: Life, body body: Body) -> Option(#(Life, Int)) {
  case life {
    Alive(..) -> Some(#(Despawned, body.respawn_ms))
    _ -> None
  }
}

/// A creature that stands dies with no strike to answer, as of a killing blow: its life and
/// news, what the shield timer does and the time in milliseconds the corpse timer starts for;
/// none for one that lies dead or is gone.
pub fn killed(life life: Life, body body: Body) -> Option(#(Moved, Int)) {
  case life {
    Alive(shield: held, ..) -> Some(#(death(body:, held:), body.respawn_ms))
    Dead | Despawned -> None
  }
}

/// The death of a creature that held the shield `held`: the shield told when it was above 0,
/// its health of 0, its death, and the shield timer stopped.
fn death(body body: Body, held held: Int) -> Moved {
  Moved(
    life: Dead,
    news: list.flatten([
      case held > 0 {
        True -> [Shield(shield: 0)]
        False -> []
      },
      [Health(health: 0, dead: True), Died],
    ]),
    shield_timer: case body.max_shield > 0 {
      True -> [CancelShieldTimer]
      False -> []
    },
  )
}

/// A strike on the creature: the hit rule on its health and defence, or a refusal
/// for a corpse.
pub fn struck(
  life life: Life,
  body body: Body,
  strike strike: Tell,
) -> Reaction {
  case life {
    Dead ->
      Reaction(
        life:,
        answer: Answered(
          key: strike.key,
          outcome: Refused(why: strike_tell.Dead),
        ),
        news: [],
        corpse_for_ms: None,
        shield_timer: [],
      )
    Despawned ->
      Reaction(
        life:,
        answer: Answered(
          key: strike.key,
          outcome: Refused(why: strike_tell.Despawned),
        ),
        news: [],
        corpse_for_ms: None,
        shield_timer: [],
      )
    Alive(health:, shield: held) ->
      case
        hit.apply(
          target: damage.Vitals(
            health:,
            max_health: body.max_health,
            shield: held,
            max_shield: body.max_shield,
          ),
          absorbs: [],
          offence: strike.offence,
          defence: body.combat.defence,
          rolls: rolls_of(strike),
          least_health: 0,
        )
      {
        hit.Deflected ->
          Reaction(
            life:,
            answer: Answered(
              key: strike.key,
              outcome: strike_tell.Deflected(gates_passed: []),
            ),
            news: [],
            corpse_for_ms: None,
            shield_timer: [],
          )
        hit.Landed(descriptions:, killed: True, ..) -> {
          let fallen = death(body:, held:)
          Reaction(
            life: fallen.life,
            answer: Answered(
              key: strike.key,
              outcome: Landed(
                descriptions:,
                controls: [],
                armor_removed: 0,
                gates_passed: [],
                stack: None,
              ),
            ),
            news: fallen.news,
            corpse_for_ms: Some(body.respawn_ms),
            shield_timer: fallen.shield_timer,
          )
        }
        hit.Landed(descriptions:, health: left, shield: kept, killed: False, ..) ->
          Reaction(
            life: Alive(health: left, shield: kept),
            answer: Answered(
              key: strike.key,
              outcome: Landed(
                descriptions:,
                controls: [],
                armor_removed: 0,
                gates_passed: [],
                stack: None,
              ),
            ),
            news: list.flatten([
              case kept != held {
                True -> [Shield(shield: kept)]
                False -> []
              },
              [Health(health: left, dead: False)],
            ]),
            corpse_for_ms: None,
            // A server guess, as the player's rule: the reboot wait restarts after a blow
            // that lowered the shield or the health; a creature whose shield never refills
            // (no shield, or ShieldRegenPct 0) has no timer.
            shield_timer: case
              refills(body:) && { kept < held || left < health }
            {
              True -> [
                CancelShieldTimer,
                StartShieldTimer(after_ms: body.regeneration.reboot_ms),
              ]
              False -> []
            },
          )
      }
  }
}

/// The rolls of a strike on a creature: a player's, from its seed. A creature keeps no
/// random state, so those of a creature's blow come from the digest of the blow's key, and
/// the same blow rolls the same.
fn rolls_of(strike: Tell) -> hit.Rolls {
  case strike.striker {
    PlayerStriker(rolls:, ..) -> rolls
    CreatureStriker(..) ->
      case
        crypto.hash(crypto.Sha256, blow_bytes(strike.key))
        |> bit_array.slice(0, hit.roll_bytes)
        |> result.try(hit.rolls_of)
      {
        Ok(rolls) -> rolls
        Error(Nil) -> panic as "a SHA-256 holds the bytes of the rolls"
      }
  }
}

/// The bytes that name one blow: its cast, the unit struck and the occasion of the cast.
fn blow_bytes(key: strike_tell.Key) -> BitArray {
  let occasion = case key.occasion {
    strike_tell.AtGo(phase:) -> <<0, phase:32>>
    strike_tell.AtTick(effect_id:, go:, tick:) -> <<
      1,
      effect_id.value:32,
      go:32,
      tick:32,
    >>
    strike_tell.AtBot -> <<2>>
  }
  <<key.cast_id:32, key.unit_id:32, occasion:bits>>
}

/// What a creature told to retire does: a creature that stands stops at once, and
/// one that lies dead stops at its respawn, since its map keeps the spawn retiring
/// until it ends.
pub type OnRetire {
  StopNow
  StopAtRespawn
}

/// What the creature does when the map tells it to retire.
pub fn on_retire(life life: Life) -> OnRetire {
  case life {
    Alive(..) -> StopNow
    Dead | Despawned -> StopAtRespawn
  }
}

/// What the corpse timer's firing leads to.
pub type AtCorpse {
  /// The creature lies dead or despawned and its map starts the next life: it tells the
  /// map it expired and stops.
  Expires
  /// The creature was told to retire while dead: it stops, with no viewer to tell.
  Ends
}

/// The corpse timer fired: the creature expires, or ends when it was told to retire while
/// dead (`death.creature_respawn`: the creature comes back as it first stood, under its map's next life).
/// The timer is armed only at a kill and a despawn, so a creature that stands is a bug.
pub fn corpse_timer_fired(
  life life: Life,
  retiring retiring: Bool,
) -> AtCorpse {
  case life, retiring {
    Dead, True | Despawned, True -> Ends
    Dead, False | Despawned, False -> Expires
    Alive(..), _ ->
      panic as "a corpse timer fires only for a creature that lies dead or despawned"
  }
}
