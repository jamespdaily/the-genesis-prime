//// A player's health and shield in a fight, and the creatures it fights: the
//// feature of the game connection's rule (genesis_prime/connection/connection) that takes
//// a creature's strike on its own player and keeps the player's combat flag. The
//// player's connection owns its unit, so every 0x938, 0x92f, 0x937 and 0x89a of the
//// player comes from one sender. The creature's side is
//// genesis_prime/unit/creature/creature_fight, whose module holds the whole sequence
//// from aggro to home.
////
//// ```
//// creature C                          this rule (P's connection)                       P's client and P's viewers
//// Threatened(C, life) ─────────▶ C not in gone: fighters + C
////                                the first fighter:                           ─▶ 0x89a(P, 1) to P and its viewers
////                                Stream(C): P's place now, its move seq ──────▶ TargetMoved to C
////                                each accepted 0x637 after: TargetMoved to every fighter
//// Attacks(Strike(key, C, CreatureStriker(unit, spell4_id), offence))
////                             ─▶ dead: Answer(C, Refused(Dead))
////                                alive: rolls from P's seed (12 bytes)
////                                the hit rule on P's health, shield and absorbs (genesis_prime/shared/combat/hit)
////                                the absorbs' sum changed:                    ─▶ 0x938(P, 22, sum) to P and its viewers
////                                the shield changed:                         ─▶ 0x938(P, 20, shield) to P and its viewers
////                                                                             ─▶ 0x92f(P, health) to P
////                                                                             ─▶ 0x937(P, health) to its viewers
////                                StatesLanded(states), when P is alive and the strike carried states:
////                                P's connection holds them (genesis_prime/unit/life/player_control) ─▶ 0x87f to P,
////                                                                              CrowdControlApplied to its viewers
////                                Answer(C, Landed(descriptions, states) | Deflected)  ─▶ StrikeAnswered to C, via the map
//// Unlisted(key, ids) ──────────▶ the states of those instance ids end (player_control `unlisted`) ─▶ 0x880 to P,
////                                                                              CrowdControlEnded to its viewers
//// Released(C) ─────────────────▶ fighters - C; the last one:                  ─▶ 0x89a(P, 0) to P and its viewers
////                                                                              CombatLeft (the cast rule's `combat_left`)
//// the map's Gone(C) ───────────▶ the same as Released(C), and C joins gone
////
//// another player's connection H
//// SentByPlayer(Strike(PlayerStrike(key, H, stay_H, outgoing, heals)))
////                             ─▶ dead: PlayerDead, no row
////                                alive: each heal row in order on P's life (`heals_taken`)
////                                                                          ─▶ the same 0x938, 0x92f and viewers' news as P's own heal
////                                a row with a delay: split now, StartTimer(delayed timer, delay)
////                                delayed timer ─▶ the split raises the vitals ─▶ the same news
////                                Tell(map, TellLanding(P, stay_P, H, stay_H, HealAnswer(PlayerAnswered(key, outcome))))
//// ```
////
//// A duel (genesis_prime/unit/player/duel) puts both players in combat from its start to its
//// end, and each takes the other's blows down to 1 health:
////
//// ```
//// the start, 0x895 (`duel_started`) ─▶ in the duel; with no fighter:          ─▶ 0x89a(P, 1) to P and its viewers
//// FoeStrike(Strike(key, H, PlayerStriker(..), offence)) from the opponent H
////                             ─▶ no duel with H, or yielded: AnswerFoe(H, Refused(NotDueling))
////                                dead: AnswerFoe(H, Refused(Dead))
////                                else the hit rule, as for a creature's strike, leaving at least 1 health
////                                                                             ─▶ the same news, AnswerFoe(H, outcome)
////                                a blow's damage that brought P to 1:         ─▶ Yield: the map ends the duel
//// the end, 0x894 (`duel_ended`) ─▶ out of the duel; with no fighter:          ─▶ 0x89a(P, 0), CombatLeft
//// ```
////
//// Health and shield regenerate on two timers this rule asks for as effects, as the
//// class resource's (genesis_prime/shared/spell/class_resource) do. The client predicts
//// neither (`regen.client`), so each change is a message:
////
//// ```
//// P below its max health, alive, out of combat   ─▶ StartTimer(health_timer, health_tick_ms)
//// health_timer ─▶ + max(1, floor(max x fraction x multiplier)), capped
////                ─▶ 0x92f(P, health) to P, 0x937(P, health) to its viewers
////                below the max still ─▶ StartTimer(health_timer, health_tick_ms)
//// the first fighter ─▶ CancelTimer(health_timer);  the last release ─▶ StartTimer(health_timer)
//// a blow that lowers shield or health, P alive    ─▶ CancelTimer(shield_timer) if running,
////                                                    StartTimer(shield_timer, ShieldRebootTime)
//// shield_timer ─▶ + max(1, floor(max_shield x ShieldRegenPct)), capped
////                ─▶ 0x938(P, 20, shield) to P and to its viewers
////                below the max still ─▶ StartTimer(shield_timer, ShieldTickTime)
//// death ─▶ both cancelled;  coming back is full: nothing started
//// a heal of the shield (genesis_prime/unit/cast/cast `Heal`) ─▶ + amount, capped
////                ─▶ 0x938(P, 20, shield) to P and to its viewers; the clocks as they were
//// a heal of the health ─▶ + amount, capped (HealToShieldConversion, property 111, first
////                gives that share of it to the shield) ─▶ 0x92f to P, 0x937 to its viewers
//// property 44 (InterruptArmor_Threshold) rises or falls (a type 11 or a type 52 row)
////                ─▶ the armor follows it: 0x938(P, 21, armor) to P and to its viewers,
////                after the 0x93a that raised the maximum and before the one that lowers it
//// ```
////
//// The absorb pools (genesis_prime/unit/cast/cast `Absorb`) start and end by the cast rule's
//// caster changes and are spent by the hit rule; the sum of what they have left is stat 22:
////
//// ```
//// the cast rule's CasterChangeStarts(source, Absorb(amount, mask))
////                ─▶ absorb_started: the pool joins last, or refills the one of `source`
////                ─▶ 0x938(P, 22, sum) to P and to its viewers, when the sum moved
//// a creature's blow, the hit rule: absorbs by mask, oldest first, then the shield, then health
////                ─▶ 0x938(P, 22, sum), then 0x938(P, 20, shield), then 0x92f / 0x937, each only when it moved
////                ─▶ BlowTaken(striker, Landed(lowered, critical, shield_depleted)) for every landed blow;
////                   the shield's reboot restarts only when the shield or the health fell (text 531855)
//// a creature's blow the player deflects ─▶ BlowTaken(striker, Deflected) and no news
//// the cast rule's CasterChangeEnds(source) ─▶ absorb_ended: the pool of `source` goes
////                ─▶ 0x938(P, 22, sum) to P and to its viewers, when the sum moved
//// death ─▶ every pool dropped, 0x938(P, 22, 0) after the killing blow's 0x92f when the sum was above 0
//// ```
////
//// Death and coming back, when a strike leaves P at 0:
////
//// ```
//// creature C                 this rule (P's connection)                  P's client                P's viewers
//// Attacks(..) health 0  ─▶  Dead, the body where it fell; fighters emptied
////                            Answer(C, Landed killed) ─▶ C releases P
////                                                    ─▶ 0x92f(P, 0)               0x937(P, 0, dead)
////                            absorbs dropped, when their sum was above 0
////                                                    ─▶ 0x938(P, 22, 0)           0x938(P, 22, 0)
////                                                    ─▶ 0x88c(P, 1)               0x88c(P, 1)
////                                                    ─▶ 0x89a(P, 0)               0x89a(P, 0)
////                            CombatLeft, when P was in combat: the cast rule's `combat_left`
////                            TellMap(False): the map keeps P out of every ring and tells each
////                            creature P sees `PlayerDied` (genesis_prime/map/map `LifeChanged`),
////                            before the `StealthChanged` that EndCasts ends a stealthed P's casts with
////                            EndCasts: each own cast ─▶ 0x7fe                     0x7fe (those told its start)
////                                                    ─▶ 0x247 type 22 P           0x247 type 22 P
////                                                    ─▶ 0x262 ghost (type 23)
////                                                    ─▶ 0x1b3 {ghost, 0, 0, 1, 3, 0, 0, 0}, the 3 the
////                                                       choices: 34 in a built dungeon, 2 in another
////                                                    ─▶ 0x636 ghost
//// 0x637 while dead      ─▶  decoded and dropped (genesis_prime/connection/connection): the body, the map,
////                            viewers and fighters untouched
//// 0x15a {P, 1, 0}       ─▶  Alive at the body's place, full health and shield
////                                                    ─▶ 0x92f(P, max)             0x937(P, max)
////                                                    ─▶ 0x938(P, 20, max)         0x938(P, 20, max)
////                                                    ─▶ 0x88c(P, 0)               0x88c(P, 0)
////                                                    ─▶ 0x1b3 {ghost, .., dead 0, ..}
////                                                    ─▶ 0x355 ghost
////                                                    ─▶ 0x636 P
////                                                    ─▶ 0x247 type 23 P           0x247 type 23 P
////                            TellMap(True): the map decides P's rings again and sends `Approached`
////                            to each creature whose ring holds P
//// 0x15a {P, 2, 0}       ─▶  the same but TellMap, then GoToHolocrypt: the connection leaves the map and
////                            joins at the Holocrypt place (genesis_prime/connection/connection)
//// 0x15a {P, 32, 0}      ─▶  the same, with GoOutside: it joins at the dungeon's return place
//// ```
////
//// - **One owner rolls.** A creature keeps no random state, so the struck player's
////   connection draws the strike's rolls from its own seed, and a recording of the
////   connection replays them (genesis_prime/shared/combat/strike_tell).
//// - **A player's defence** reads its base deflect, critical deflect and glance, 5% deflect and no
////   other at every level (`player.level1_defence`, `player.base_combat_properties`); its
////   mitigation of each damage type is GameFormula 1234 from its Armor (its gear's unless a
////   modifier changes it) plus the mitigation offsets (`0x140464240`,
////   `player.level1_gear_properties`); its shield takes up to ShieldMitigationMax of each blow
////   (genesis_prime/shared/combat/hit). These are the player's properties
////   (genesis_prime/shared/unit/unit_properties).
//// - **Interrupt Armor** is this rule's, up to the maximum, property 44: a raised maximum
////   adds the difference, as the Soldier's Clear the Lines (Spell4 36861, row 78035: a
////   type 11 row of +2 on property 44, no type 52 row) says in its tooltip, text 298981,
////   "Interrupt Armor rises by 2", and a lowered one cuts the armor to it. Worn armor
////   comes back only with such a raise (a guess: no timer), and dataBits01 of a type 52
////   row (whether its end takes its points back) is read into the plan and not used here.
////   A maximum that becomes infinite (-1), or stops being so, sets the armor to it, and
////   an infinite one shows 0 (guesses). Stat 21 follows each change (`armor_followed`),
////   clamped by the client to 0 and the maximum when a 0x938 arrives
////   (`opcode.0x938.interrupt_armor`).
////   A strike's states meet the armor by the rule a creature's side uses
////   (genesis_prime/shared/combat/interrupt_armor), once for the whole strike, on a player
////   left alive by its blows:
////
////   ```
////   struck(states) ─▶ no armor left: StatesLanded, the answer lists the states
////                  ─▶ armor left, or infinite: none lands and the answer lists none;
////                     0x247 type 1 for each state to P, then 0x938(P, 21, armor) to P and
////                     to its viewers when a point was taken
////   ```
////
////   Not handled: other players get no line or floater for a blocked state, a state that
////   lands on a player writes no 0x247 line, a forced move is not stopped by armor (its
////   rows are not carried to players), and a state does not interrupt a player's cast.
//// - **A strike's states** are `struck`'s `states`, listed with the answer: they land only
////   while the player is alive after the blows, so a refusal for a dead player and a killing
////   blow answer with none. A deflect answers with none too: a guess (no retail record or
////   client rule says whether a deflected strike's state lands), chosen to match the creature
////   side (`player_control.gaps` lists the question), whose states land only for a strike answered `Landed` or `Immune`
////   (genesis_prime/unit/creature/creature `controls_after`). A strike with states and no blows runs no hit rule:
////   it draws no rolls, writes no health, shield or absorption, starts no shield reboot,
////   raises no `BlowTaken` and so puts no creature on the player's fight list and changes no
////   combat flag. `StatesLanded` comes before the answer, so the player holds a state before
////   the creature lists it (genesis_prime/unit/life/player_control).
//// - **The absorbs** are this rule's state, in start order, one pool for each cast effect:
////   the client has no class for an Absorption effect, so the server keeps the pools and
////   sends their sum as stat 22 at each change (`Spell4Effects.effectType.29`,
////   `opcode.0x938`). The pools die with the connection: an entry holds none, and the
////   client is created with stat 22 only while the sum is above 0. A pool used up leaves
////   the list and its cast keeps its node; the cast rule's later end for it changes
////   nothing. A blow wholly taken by the absorbs counts as damage taken for the stealth
////   and does not restart the shield's reboot, since neither health nor shield fell
////   (server choices; text 531855).
//// - **Health** stays in [0, max]. At 0 the answer is `Landed` with the killed bit,
////   the creature releases the player, and a later strike is refused `Dead`.
//// - **Health regenerates** while P is alive, out of combat and below its maximum,
////   each `health_tick_ms` by `health_fraction` of the maximum times
////   HealthRegenMultiplier (UnitProperty2 8), at least 1: the client's text says only
////   "slowly out of combat" (149418), so the fraction and the tick are the server's
////   choices, two game_number rows (migration 0015), and the multiplier is the
////   player's property, the UnitProperty2 default unless a modifier changes it
////   (`UnitProperty2.176`).
//// - **The shield regenerates** ShieldRebootTime after the last blow that lowered
////   health or shield (text 531855), then each ShieldTickTime by ShieldRegenPct of
////   its maximum (text 531859), in or out of combat. ShieldRegenPct and
////   ShieldRebootTime are the player's shield item's (properties 176 and 178 of its
////   0x262); ShieldTickTime is the player's property, UnitProperty2 177's default unless
////   a modifier changes it (`UnitProperty2.176`).
//// - **The combat flag** has no client timer (`opcode.0x89a`): the server sends it on
////   with the first fighter and off with the last. `CombatLeft` follows the flag's news
////   when it goes off, with the last release and with a death that had a fighter, and
////   never when the flag was off already; it is the event of a Proc of kind 44
////   (`Spell4Effects.effectType.14.dataBits00.0_44`).
//// - **The stream** goes only to fighters: a creature that holds P on its threat list
////   is told P's place at once, then each accepted 0x637, and nothing after it releases P.
//// - **A `Threatened` from a unit the map reported gone** is dropped: the creature
////   ended after it sent it. So is one that reaches a dead player.
//// - **Death** is the client's: 0x88c sets the unit dead and draws it so, and
////   leaves its combat flag, so 0x89a (P, 0) follows (`opcode.0x88c`,
////   `death.combat_flag`); the combat log line is 0x247 type 22, which the client
////   shows for a player (`opcode.0x247.death`).
//// - **The ghost** is a unit of type 23 for P's own client only (the server's
////   choice: viewers need only the body), with the id `map.ghost_unit_id` gives,
////   at the body's place (`0x140096970`). 0x1b3 hands the client's control to it
////   (`opcode.0x1b3`) and 0x636 its movement (`opcode.0x636`).
//// - **Entering dead**: a save while dead keeps health 0 and the body's place, and
////   an entry at a saved health of 0 (`entering`) is dead, with the ghost at the
////   saved place and the window open, with a shield of 0, and no 0x88c, no 0x89a and
////   no regeneration:
////   the client creates a unit of health 0 dead (`0x140457bc5`, `death.enter_dead`).
//// - **The window's values** are the server's choices (`death.server_choices`):
////   no cost, penalty, cooldown or forced release, since any cost disables Wake
////   Here with no currency sent (`death.window`); the choices Wake Here and
////   Holocrypt, flags 1 and 2 (`lua.GameLib.RezType`), and others in a dungeon
////   (genesis_prime/unit/life/resurrection `offered`).
//// - **0x15a** names P's own unit, a choice offered and 0 (`opcode.0x15a`); any
////   other, or one while alive, is refused with no change. P comes back at full
////   health and full shield (the server's choice, `death.server_choices`) where
////   the body lies.
//// - **The ghost's moves** come as 0x637 for the player while the ghost is the
////   controlled unit, and the client expects no answer (`ghost.movement`): the
////   connection decodes each with the checks of the body's moves, and drops it.
////   After the Holocrypt's join, a ghost's move sent before the join's 0xAD
////   reached the client is dropped the same way, until the stay's first 0xF2
////   (`readiness.InWorldLoading`).
//// - **The stay.** A threat, a release and a strike travel for P's stay, and the
////   connection drops one of an earlier stay: one sent before a Holocrypt or a
////   camp that reaches the next stay.
////
//// What happens at each deadline and process death on P's side:
////
//// | Point | What happens | Test |
//// |---|---|---|
//// | C crashes mid-fight | the map's `Gone(C)`: C leaves the fighters, and 0x89a (P, 0) goes when none is left | `the_map_reporting_a_fighter_gone_clears_the_combat_flag_test`, `a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test` |
//// | P's answer reaches C after C's deadline | C's go leaves P out; P's hit stands and P's 0x92f shows it | `an_answer_after_the_deadline_is_left_out_of_the_go_test` |
//// | C's strike reaches P after P's connection ended | dropped by the registry; C's deadline leaves P out | `a_message_to_an_address_that_ended_is_dropped_by_the_unit_registry_test`, `an_answer_after_the_deadline_is_left_out_of_the_go_test` |
//// | P and C strike each other at one instant | each strike is a tell, each answered in its owner's own step | `a_medic_and_a_beast_striking_each_other_at_one_instant_both_get_their_answers_before_either_deadline_test` |
//// | P camps and enters again while a move of its first stay is in flight | the move sequence number counts for the connection's life, so the old move is lower and the creature drops it | `the_move_sequence_number_counts_through_a_camp_and_the_next_entry_test` |
//// | C's round for a strike that carried states passes its deadline before P's answer | C tells P `Unlisted` for the ids it sent; P ends the states of those ids with 0x880 | `an_answer_after_the_deadline_leaves_the_state_out_of_the_go_and_tells_the_player_test`, `a_state_the_creature_never_listed_ends_at_once_on_unlisted_test` |
//// | a state's timer fires after P died, left the stay or the state ended | nothing: the state is gone, the timer finds no control of its number | `a_state_ends_with_the_connection_and_leaves_no_timer_test` |
//// | C dies or leashes before its go names the state | C tells `Unlisted` for each id it sent; P ends the state with its 0x880 | `a_creature_that_dies_before_its_answer_tells_unlisted_for_every_state_test` |
//// | P dies holding a state | the states drop with their timers cancelled; no 0x880 (the client clears them at death) | `a_player_that_dies_holding_a_state_clears_it_with_no_0x880_test` |
//// | C's strike reaches P after P died | refused `Dead`; C's go leaves P out | `a_strike_on_a_dead_player_is_refused_dead_and_writes_nothing_test` |
//// | 0x15a comes twice | the second finds P alive (also when it was sent while the Holocrypt's leave and join ran) and is refused unchanged | `a_second_choice_is_refused_unchanged_test`, `what_the_dead_client_sends_during_the_holocrypts_leave_and_join_is_taken_as_from_the_dead_test` |
//// | the dead client's frames wait while the Holocrypt's leave and join are asked | taken after the join: a ghost's 0x637 is dropped, until the stay's first 0xF2; nothing the dead client may send ends the connection | `what_the_dead_client_sends_during_the_holocrypts_leave_and_join_is_taken_as_from_the_dead_test` |
//// | the Holocrypt's leave has no answer by its deadline | the connection ends, as the camp's leave does | `a_holocrypt_leave_with_no_answer_ends_the_connection_test` |
//// | the Holocrypt's join is refused or has no answer | refused: 0x0594 and character select; no answer: the connection ends, as entry's join does | `a_refused_holocrypt_join_returns_to_character_select_test`, `a_holocrypt_join_with_no_answer_ends_the_connection_test` |
//// | P's connection ends while dead | the map's `Leave` as for any end; the ghost was P's client's alone; the save keeps health 0 and the body's place, and the next entry is dead at the body (`entering`) | `a_save_while_dead_keeps_0_and_the_place_of_the_body_test`, `a_player_dead_at_camp_enters_again_dead_at_the_body_and_a_character_never_saved_enters_alive_and_full_test` |
//// | the map crashes while P is dead | the connection ends, as for any player in the world, after the save of the place the body lies at | `the_map_ending_while_the_player_is_dead_saves_where_the_body_lies_and_ends_the_connection_test` |
//// | P's connection restarts with a pool held | the connection enters with none and the client is created again with stat 22 absent | `an_entry_holds_no_absorb_test` |
//// | two casts start a pool each | two pools, the oldest soaks first; the sum is stat 22 | `the_oldest_absorb_soaks_first_and_the_next_takes_the_rest_test` |
//// | a cast starts the pool of a source that is held | the pool is refilled to the new amount, held once | `the_same_absorb_started_again_is_refilled_test` |
//// | two creatures' blows reach P in one millisecond | taken in arrival order, each on the pools the other left | `two_blows_in_one_millisecond_each_see_the_pools_the_other_left_test` |
//// | a blow uses up two pools | both drop, one stat 22 | `an_absorb_used_up_by_one_blow_leaves_the_next_blow_of_the_strike_to_the_shield_test` |
//// | the cast rule's end reaches a pool that was used up or dropped | nothing is written | `an_absorb_end_tells_the_new_sum_and_an_end_for_a_pool_not_held_writes_nothing_test` |
//// | the cast rule's end and a blow reach P in one millisecond | arrival order: the pool soaks and then ends, or ends first | `an_end_and_a_blow_in_one_millisecond_are_taken_in_arrival_order_test` |
//// | a blow reaches P after a pool's end | the shield and the health take it | `a_blow_after_the_absorbs_end_goes_to_the_shield_and_health_test` |
//// | a blow kills P with a pool of another damage type held | the pools drop, stat 22 = 0 after the 0x92f and before the 0x88c, the cast rule's death ends write nothing | `a_death_drops_every_absorb_and_tells_zero_before_the_death_state_test` |
//// | a pool starts for a dead P | no pool, nothing is written | `a_pool_started_on_a_dead_player_is_not_held_test` |
//// | C's killing strike reaches P mid-cast | each live cast ends with 0x7fe to P and the viewers told its start, its timers cancelled; a round that closes later has no go | `a_creatures_killing_strike_on_a_player_mid_cast_ends_the_cast_with_0x7fe_to_it_and_every_viewer_told_its_start_test`, `a_dead_casters_casts_end_with_their_timers_cancelled_and_0x7fe_to_the_caster_and_the_map_test` |
//// | the map's notice, a peer's news or a creature's threat, release or strike sent for P's earlier stay arrives after the Holocrypt's join, a camp and a new entry, or a join to a restarted run that gives the same unit id | dropped: it names the earlier stay | `the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test` |
//// | a heal another player told (`PlayerStrike`) reaches P after P died | refused `PlayerDead`: no row is applied, so no partial heal, and nothing is written | `heal_rows_told_by_another_player_are_applied_in_order_each_on_the_life_the_one_before_left_test` |
//// | two players' heals reach P in one millisecond | taken in arrival order, each on the life the other left, each answered to its own caster | `a_heal_told_by_another_player_raises_the_targets_health_and_is_answered_to_the_caster_for_its_stay_before_the_news_test` |
//// | a heal another player told reaches P during an ask (a save, a purchase, a turn-in) | waits in the connection's mailbox and is applied after the ask's answer, in arrival order, possibly after the caster's round closed | `a_heal_another_player_told_during_a_buy_is_applied_after_the_answer_to_the_life_the_strike_left_test` (the rule's side), `messages_and_timers_arriving_during_an_ask_are_taken_after_its_answer_in_arrival_order_test` (the shell's order) |
//// | a heal another player told is waiting in the mailbox when P's connection ends | never taken: the process ends with the rest of its mailbox, no row is applied and no answer is told | `a_stop_during_an_ask_ends_the_wait_at_once_and_stopping_counts_from_the_stops_arrival_test` |

import genesis_prime/data/message/crowd_control_result.{type CrowdControlResult}
import genesis_prime/data/message/crowd_control_state.{type CrowdControlState}
import genesis_prime/data/table/id.{type Spell4Id, UnitProperty2Id}
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type TimerId, TimerId}
import genesis_prime/shared/combat/damage
import genesis_prime/shared/combat/heal_parts
import genesis_prime/shared/combat/hit.{type Defence, type Rolls}
import genesis_prime/shared/combat/interrupt_armor
import genesis_prime/shared/combat/rating.{type Formulas}
import genesis_prime/shared/combat/shield as shared_shield
import genesis_prime/shared/combat/strike_tell.{type Tell, Answered}
import genesis_prime/shared/creature/creature_combat.{type InterruptArmor}
import genesis_prime/shared/item/item_property
import genesis_prime/shared/player/entry_health
import genesis_prime/shared/spell/effect_kind
import genesis_prime/shared/unit/unit_facts.{type OwnLife, OwnLife}
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/shared/unit/unit_properties.{type Properties}
import genesis_prime/unit/life/heal_split
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set.{type Set}

/// A player's health and shield, each with its full value, the creatures that
/// hold it on their threat lists, by unit id, with each one's life, those that have
/// struck it in that fight, whether it is alive, and where it stands in a duel.
pub opaque type Life {
  Life(
    health: Int,
    max_health: Int,
    shield: Int,
    max_shield: Int,
    fighters: Dict(Int, Int),
    strikers: Set(Int),
    state: State,
    duel: DuelMark,
    regeneration: Regeneration,
    health_clock: Clock,
    shield_clock: Clock,
    /// The Interrupt Armor the player has, which its client was last told (stat 21).
    armor: Int,
    /// The Interrupt Armor maximum, property 44, the armor last followed.
    armor_maximum: InterruptArmor,
    /// The absorb pools the player holds, in start order: the order they soak in
    /// (genesis_prime/shared/combat/hit `soak`). The player's client and viewers are told their
    /// sum (stat 22).
    absorbs: List(hit.Absorb),
    /// The delayed heals another player told that wait for their time, by the number of
    /// their timer, each with its split as measured when it was told.
    delayed: Dict(Int, heal_parts.Split),
    /// How many delayed heals have waited, which numbers the next one's timer.
    heals_delayed: Int,
  )
}

/// Where the player stands in a duel, from its start to its end: with the unit `opponent`,
/// whose blows alone it takes. A player that `Yielded` was brought to 1 health by its
/// opponent and takes no further blow of it.
type DuelMark {
  NoDuel
  Duelling(opponent: Int)
  Yielded
}

/// The numbers health and shield regenerate by (`regeneration` builds them).
pub type Regeneration {
  Regeneration(
    /// The share of the maximum health a health tick adds, before the multiplier.
    health_fraction: Float,
    /// HealthRegenMultiplier (UnitProperty2 8).
    health_multiplier: Float,
    /// The time between health ticks, in milliseconds.
    health_tick_ms: Int,
    /// The shield's, or none for a player with no shield item, whose shield has no
    /// clock.
    shield: Option(shared_shield.Regeneration),
  )
}

/// Whether a regeneration timer is running.
type Clock {
  Idle
  Running
}

/// Whether the player is alive. A dead player's body lies where it fell, which
/// the movement keeps (genesis_prime/unit/movement/movement); its client moves its ghost,
/// whose moves the server drops (`ghost.movement`).
pub type State {
  Alive
  Dead
}

/// What a blow did to the player.
pub type Took {
  /// The blow landed. `lowered` says the absorbs, the shield or the health fell, which is
  /// what breaks a stealth damage ends. `critical` says a description of the blow is a
  /// critical, even when the absorbs took all of it (a guess: no client code reads a Proc
  /// row, `Spell4Effects.effectType.14.client_evaluation`). `shield_depleted` says the
  /// shield went from above 0 to 0 in this blow (a guess, the same record).
  Landed(lowered: Bool, critical: Bool, shield_depleted: Bool)
  /// The player deflected the blow: nothing changed.
  Deflected
}

/// What a creature's strike, threat or release asks the player's connection to do,
/// in order.
pub type Effect {
  /// News of the player's own unit for its own client: 0x89a, 0x938 of stat 20,
  /// and its health as 0x92f.
  ToClient(written: Written)
  /// News of the player's own unit for each of its viewers: 0x89a, 0x938 of stat
  /// 20 and 0x937.
  ToViewers(news: News)
  /// The answer to a creature's strike, told to the creature `unit_id` of life `life`
  /// through the player's map.
  Answer(
    unit_id: Int,
    life: Int,
    spell4_id: Spell4Id,
    answered: strike_tell.Answered,
  )
  /// Tell the creature `unit_id` of life `life` the player's place now, with its
  /// move sequence number: the start of the stream.
  StreamTo(unit_id: Int, life: Int)
  /// The states a creature's strike landed on the player (`struck`'s `states`): the
  /// connection holds each (genesis_prime/unit/life/player_control `hold`), writes its 0x87f
  /// and tells the viewers, and starts its timer. It comes after the blows' news and before
  /// the answer that lists the states, and only for a player that is alive after the blows.
  StatesLanded(cast_id: Int, states: List(strike_tell.ControlLanded))
  /// A creature's blow reached the player, landed or deflected, after the news of the
  /// shield and the health and before the answer and any death: the connection tells the
  /// cast rule (genesis_prime/unit/cast/cast `blow_taken`), which ends the stealth damage breaks
  /// and raises the events of the player's procs of blows taken. A dead player is told
  /// none: it answers `Refused(Dead)` only.
  BlowTaken(striker: strike_tell.Striker, took: Took)
  /// The player's combat flag went off, right after its news (0x89a off): the last
  /// fighter released it, or it died with a fighter on its list. The connection tells the
  /// cast rule (genesis_prime/unit/cast/cast `combat_left`).
  CombatLeft
  /// The player died: each of its own live casts ends with 0x7fe to its client
  /// and to every viewer told the cast's start (genesis_prime/unit/cast/cast `died`).
  EndCasts
  /// The player chose the Holocrypt: the connection takes it out of its map and
  /// joins it at the Holocrypt place, whose entry burst follows.
  GoToHolocrypt
  /// The player chose Exit Instance: the connection takes it out of the dungeon's
  /// copy and joins it at the dungeon's return place.
  GoOutside
  /// Tell the player's map it died (`alive` False) or woke where its body lies
  /// (True), so the map keeps a dead player out of every creature's ring and tells the
  /// creatures it sees (genesis_prime/map/map `LifeChanged`). A death puts it before
  /// `EndCasts`, so the map takes it before the `StealthChanged` that ends a stealthed
  /// player's casts at its death; a Wake Here puts it after the coming back's news; the
  /// Holocrypt and Exit Instance send none, since their `Leave` follows at once.
  TellMap(alive: Bool)
  /// The answer to the duel opponent's blow, told to its unit `to` through the player's
  /// map.
  AnswerFoe(to: UnitAddress, answered: strike_tell.Answered)
  /// The opponent's blow brought the player to 1 health: the map is told the player lost
  /// the duel. It comes after the answer.
  Yield
  /// Start a regeneration timer: its firing comes back to `timer_fired`.
  StartTimer(timer: TimerId, after_ms: Int)
  /// Cancel a regeneration timer.
  CancelTimer(timer: TimerId)
}

/// The timer of the health tick; the class resource's timers are 4 to 7
/// (genesis_prime/shared/spell/class_resource) and the connection's other timers are
/// below them.
const health_timer = TimerId(8)

/// The timer of the shield's reboot, then each of its ticks.
const shield_timer = TimerId(9)

/// The first timer id of the delayed heals: the controls' timers end below it
/// (genesis_prime/unit/life/player_control) and the cast rule's start at 1000
/// (genesis_prime/unit/cast/state `first_timer`).
const first_delayed_timer = 900

/// How many timer ids the delayed heals have: a heal's number is wrapped into them, far
/// more than the heals that wait at once.
const delayed_timer_count = 100

/// Whether the timer is one of this rule's, for the connection to hand it to
/// `timer_fired`.
pub fn owns(timer timer: TimerId) -> Bool {
  let TimerId(number) = timer
  timer == health_timer
  || timer == shield_timer
  || number >= first_delayed_timer
  && number < first_delayed_timer + delayed_timer_count
}

/// What the player's own client is written about its own unit.
pub type Written {
  /// 0x89a: the player is in a fight or out of one.
  OwnCombatState(in_combat: Bool)
  /// 0x938 of stat 20: the player's shield.
  OwnShield(shield: Int)
  /// 0x938 of stat 21: the player's Interrupt Armor.
  OwnInterruptArmor(armor: Int)
  /// 0x938 of stat 22: the sum of the player's absorb pools (`opcode.0x938`).
  OwnAbsorption(absorption: Int)
  /// 0x92f: the player's health.
  OwnHealth(health: Int)
  /// 0x88c {P, dead, 0, 0}: the player died or came back. The 5-bit value is
  /// read and not used, and the 32-bit one is used only for a unit under client
  /// control that comes back, through a method not read: 0 (`opcode.0x88c`).
  OwnDeathState(dead: Bool)
  /// 0x247 type 22 of the player (`opcode.0x247.death`).
  OwnDeathLogged
  /// 0x247 type 1 of the player: a creature's state its Interrupt Armor kept off, with the
  /// points it took and the result (`opcode.0x247.cc_state`).
  OwnStateBlocked(
    caster_unit_id: Int,
    spell4_id: Spell4Id,
    state: CrowdControlState,
    points: Int,
    result: CrowdControlResult,
  )
  /// 0x247 type 23 of the player (`opcode.0x247.death`).
  OwnCameBackLogged
  /// 0x262 of type 23: the player's ghost, at `place` (`0x140096970`).
  GhostCreated(place: Place)
  /// 0x1b3 with the ghost's id and the server's choices, dead or not
  /// (`opcode.0x1b3`).
  OwnResurrectionWindow(dead: Bool)
  /// 0x355 of the ghost (`opcode.0x355`).
  GhostRemoved
  /// 0x636 for the unit the client moves (`opcode.0x636`).
  ControlGiven(to: Controlled)
}

/// What a step of the player's life did to the player's own state that other rules follow:
/// the death and the coming back, and the combat flag, as the player's own client is written
/// them.
pub type LifeEvent {
  Died
  CameBack
  CombatChanged(in_combat: Bool)
}

/// The life events of the effects, in the order the rule gave them: the rules that follow the
/// player's life (the class resource, the sprint) each map these, and none reads the effects
/// itself.
pub fn life_events(effects effects: List(Effect)) -> List(LifeEvent) {
  list.filter_map(effects, fn(effect) {
    case effect {
      ToClient(written:) ->
        case written {
          OwnDeathState(dead: True) -> Ok(Died)
          OwnDeathState(dead: False) -> Ok(CameBack)
          OwnCombatState(in_combat:) -> Ok(CombatChanged(in_combat:))
          OwnShield(..)
          | OwnInterruptArmor(..)
          | OwnAbsorption(..)
          | OwnHealth(..)
          | OwnDeathLogged
          | OwnStateBlocked(..)
          | OwnCameBackLogged
          | GhostCreated(..)
          | OwnResurrectionWindow(..)
          | GhostRemoved
          | ControlGiven(..) -> Error(Nil)
        }
      _ -> Error(Nil)
    }
  })
}

/// The unit whose movement the player's client is given.
pub type Controlled {
  ControlBody
  ControlGhost
}

/// The Wake Here cost in credits, the death penalty, the Wake Here cooldown and
/// the forced-release countdown 0x1b3 carries: 0 each. The server's choice
/// (`death.server_choices`): no currency is sent, so any cost leaves Wake Here
/// disabled (`death.window`).
pub const window_zero = 0

/// The numbers a player regenerates by: the server's two choices from the
/// game_number rows, the player's HealthRegenMultiplier and ShieldTickTime
/// properties, and ShieldRegenPct and ShieldRebootTime of the player's shield item;
/// with no shield item the shield has no clock.
pub fn regeneration(
  numbers numbers: GameNumbers,
  properties properties: Properties,
  shield shield: Option(item_property.Shield),
) -> Regeneration {
  Regeneration(
    health_fraction: numbers.health_regen_fraction,
    health_multiplier: health_multiplier(properties:),
    health_tick_ms: numbers.health_regen_tick_ms,
    shield: option.map(shield, shield_regeneration(item: _, properties:)),
  )
}

/// The shield's regeneration: ShieldRegenPct and ShieldRebootTime of the shield item, and
/// the player's ShieldTickTime.
fn shield_regeneration(
  item item: item_property.Shield,
  properties properties: Properties,
) -> shared_shield.Regeneration {
  shared_shield.Regeneration(
    percent: item.regen_percent,
    reboot_ms: item.reboot_time_ms,
    tick_ms: shield_tick_ms(properties:),
  )
}

/// The number a health tick's share is multiplied by: the player's
/// HealthRegenMultiplier.
fn health_multiplier(properties properties: Properties) -> Float {
  unit_properties.value(
    properties:,
    property: unit_properties.health_regen_multiplier,
  )
}

/// The milliseconds between shield ticks: the player's ShieldTickTime, rounded.
fn shield_tick_ms(properties properties: Properties) -> Int {
  float.round(unit_properties.value(
    properties:,
    property: unit_properties.shield_tick_time,
  ))
}

/// The life after the player's properties changed: the maxima are the BaseHealth and
/// ShieldCapacityMax values, the health and the shield are kept and capped at the new
/// maxima (the server's choice: the client holds no rule for a maximum that changes), and
/// the regeneration takes the new HealthRegenMultiplier and ShieldTickTime. A health or
/// shield the cap lowers is written to the player's client and its viewers, and the
/// health clock starts or stops as the new maximum asks. The shield's clock is left as it
/// is: a raised maximum does not start it, the next blow does.
pub fn properties_changed(
  life life: Life,
  properties properties: Properties,
) -> #(Life, List(Effect)) {
  let shield =
    option.map(life.regeneration.shield, fn(shield) {
      shared_shield.Regeneration(..shield, tick_ms: shield_tick_ms(properties:))
    })
  properties_followed(life:, properties:, shield:)
}

/// The life after the player's worn items changed its properties: as
/// `properties_changed`, with the regeneration of the shield now worn (`None` for
/// none, which stops a running shield clock). The shield kept is capped, so a shield worn
/// for the first time or put back starts below its maximum; a living player whose shield
/// clock is idle then starts the reboot as a blow would (`shield_rebooted`), and the shield
/// charges from its current value.
pub fn gear_changed(
  life life: Life,
  properties properties: Properties,
  shield worn: Option(item_property.Shield),
) -> #(Life, List(Effect)) {
  let shield = option.map(worn, shield_regeneration(item: _, properties:))
  let #(changed, effects) = properties_followed(life:, properties:, shield:)
  case shield, changed.shield_clock {
    None, Running -> #(
      Life(..changed, shield_clock: Idle),
      list.append(effects, [CancelTimer(timer: shield_timer)]),
    )
    Some(_), Idle if changed.state != Dead -> {
      let #(rebooting, timers) = shield_rebooted(life: changed)
      #(rebooting, list.append(effects, timers))
    }
    None, Idle | Some(_), Running | Some(_), Idle -> #(changed, effects)
  }
}

/// The life after its properties changed, the shield regeneration being `shield`.
fn properties_followed(
  life life: Life,
  properties properties: Properties,
  shield shield: Option(shared_shield.Regeneration),
) -> #(Life, List(Effect)) {
  let max_health =
    float.round(unit_properties.value(
      properties:,
      property: unit_properties.base_health,
    ))
  let max_shield =
    shared_shield.maximum_of(property: unit_properties.value(
      properties:,
      property: unit_properties.shield_capacity_max,
    ))
  let regeneration =
    Regeneration(
      ..life.regeneration,
      health_multiplier: health_multiplier(properties:),
      shield:,
    )
  let health = int.min(life.health, max_health)
  let shield = int.min(life.shield, max_shield)
  let changed =
    Life(..life, max_health:, max_shield:, health:, shield:, regeneration:)
  let #(changed, armor_effects) = armor_followed(life: changed, properties:)
  let #(changed, timers) = health_clock_settled(life: changed)
  #(
    changed,
    list.flatten([
      case health == life.health {
        True -> []
        False -> health_told(health:, dead: False)
      },
      case shield == life.shield {
        True -> []
        False -> shield_told(shield:)
      },
      armor_effects,
      timers,
    ]),
  )
}

/// A player at full `health` with a full `shield`, alive and fighting no one,
/// regenerating by `regeneration`.
pub fn new(
  health health: Int,
  shield shield: Int,
  regeneration regeneration: Regeneration,
) -> Life {
  Life(
    health:,
    max_health: health,
    shield:,
    max_shield: shield,
    fighters: dict.new(),
    strikers: set.new(),
    state: Alive,
    duel: NoDuel,
    regeneration:,
    health_clock: Idle,
    shield_clock: Idle,
    armor: 0,
    armor_maximum: creature_combat.NoArmor,
    absorbs: [],
    delayed: dict.new(),
    heals_delayed: 0,
  )
}

/// A player entering the world with the health its last save kept: `saved`
/// capped at `max_health`, or `max_health` when nothing was saved, alive and
/// fighting no one, with a full `shield`. The cap and "nothing saved is full" are
/// the server's choices: the client holds no saved health (the stat 0 of the
/// player's 0x262 is the health it shows, `opcode.0x262`). Below its maximum, out
/// of combat, the player starts regenerating: the effect starts its health timer.
///
/// A saved health of 0 is a player that left dead: it enters dead with its body
/// at `place`, where the character is saved. The client creates a unit with
/// health 0 dead and refuses nothing for it (`0x140457bc5`), so the entry sends
/// no 0x88c and no 0x89a, which would run the death branch again, and no timer
/// starts; its effects are the ghost's 0x262 at `place`, 0x1b3 with dead 1 and
/// control of the ghost, which the entry burst places before its 0x636
/// (`death.enter_dead`, `death.player_branch`). Its shield is 0: a death in the
/// world leaves what the killing blow left, which no save keeps, so a player that
/// enters dead holds none (the server's choice, as the save holds no shield),
/// and coming back gives it the maximum.
pub fn entering(
  saved saved: Option(Int),
  max_health max_health: Int,
  shield shield: Int,
  regeneration regeneration: Regeneration,
  place place: Place,
) -> #(Life, List(Effect)) {
  let health = entry_health.entering_health(saved:, max_health:)
  let life = Life(..new(health: max_health, shield:, regeneration:), health:)
  case entry_health.saved_dead(saved:) {
    True -> #(Life(..life, shield: 0, state: Dead), [
      ToClient(GhostCreated(place:)),
      ToClient(OwnResurrectionWindow(dead: True)),
      ToClient(ControlGiven(to: ControlGhost)),
    ])
    False -> health_clock_settled(life:)
  }
}

/// The health a save keeps: the player's health now, 0 while it is dead, so a
/// player who camps or drops dead comes back dead (`death.enter_dead`). The table
/// holds 0 and above (`character_health_is_not_negative`).
pub fn saved_health(life life: Life) -> Int {
  case life.state {
    Alive -> life.health
    Dead -> 0
  }
}

/// A player's defence from its properties, by the rule a creature's defence follows
/// (`hit.defence_of`): its ratings, including those its worn items give (33, 43, 58, 61),
/// and its ShieldMitigationMax (property 175), 0 for a player with no shield
/// (`player.level1_defence`).
pub fn defence(
  properties properties: Properties,
  level level: Int,
  formulas formulas: Formulas,
) -> Defence {
  let value = fn(property: Int) {
    unit_properties.value(properties:, property: UnitProperty2Id(property))
  }
  hit.defence_of(
    formulas:,
    level:,
    value:,
    shield_mitigation_max: unit_properties.value(
      properties:,
      property: unit_properties.shield_mitigation_max,
    ),
  )
}

/// A strike on the player standing at `place`: the hit rule on its health and shield, the
/// news of both, and the answer; a refusal for a dead player. A creature's strike is taken on
/// `rolls` from the player's seed and is answered to the creature; one that leaves the player
/// at 0 kills it: the death's messages follow the health's, and its ghost stands at `place`.
/// A player's strike is taken on the rolls it brought and refused from any player but the
/// opponent of a duel under way; it never leaves less than 1 health, and is answered to the
/// striker's unit. The first of them that reaches the health and leaves 1 wins the duel:
/// `Yield` follows its answer.
///
/// `states` are the strike's states as the player would take them
/// (genesis_prime/unit/life/player_control `proposed`). They land, and the answer lists them,
/// only when the player is alive after the blows and no Interrupt Armor is left to keep
/// them off (`states_met`): `StatesLanded` comes after the blows' news and before the
/// answer. A refusal and a killing blow carry none and take no armor, and so does a
/// deflect, by a guess that matches the creature side (`creature` `controls_after`). A
/// strike with no blows runs no hit rule: no rolls are used, and nothing but the armor's news or
/// `StatesLanded`, and the answer, comes out. One with neither blows nor `states` is a strike the
/// player's movement avoided (genesis_prime/unit/life/life `struck`): it strikes nobody, and its
/// answer lands nothing.
pub fn struck(
  life life: Life,
  defence defence: Defence,
  strike strike: Tell,
  states states: List(strike_tell.ControlLanded),
  rolls rolls: Rolls,
  place place: Place,
) -> #(Life, List(Effect)) {
  case strike_tell.player_sender(tell: strike), strike.striker {
    Ok(address), strike_tell.PlayerStriker(unit_id:, rolls: strikers, ..) -> {
      let answering = fn(outcome) {
        AnswerFoe(to: address, answered: Answered(key: strike.key, outcome:))
      }
      let not_dueling = #(life, [
        answering(strike_tell.Refused(why: strike_tell.NotDueling)),
      ])
      case life.state, life.duel {
        Alive, Duelling(opponent:) if opponent != unit_id -> not_dueling
        Alive, NoDuel | Alive, Yielded -> not_dueling
        Alive, Duelling(..) | Dead, _ ->
          struck_by(
            life:,
            defence:,
            strike:,
            states:,
            rolls: strikers,
            place:,
            least_health: 1,
            answering:,
          )
      }
    }
    Ok(_), strike_tell.CreatureStriker(..) | Error(Nil), _ -> {
      let assert #(
        step.Creature(unit_id:, life: creature_life, ..),
        strike_tell.CreatureStriker(spell4_id:, ..),
      ) = #(strike.from, strike.striker)
        as "a strike on a player is a creature's, told from its own address with its attack's spell, or a player's"
      // A creature of the fight has struck the player, by a blow, landed or deflected, or
      // by states alone. A dead player has no fighter.
      let strikes = strike.offence.blows != [] || states != []
      let life = case strikes && dict.has_key(life.fighters, unit_id) {
        True -> Life(..life, strikers: set.insert(life.strikers, unit_id))
        False -> life
      }
      let answering = fn(outcome) {
        Answer(
          unit_id:,
          life: creature_life,
          spell4_id:,
          answered: Answered(key: strike.key, outcome:),
        )
      }
      struck_by(
        life:,
        defence:,
        strike:,
        states:,
        rolls:,
        place:,
        least_health: 0,
        answering:,
      )
    }
  }
}

/// The strike as `struck` takes it, on `rolls`, leaving no less than `least_health`, each
/// outcome answered by `answering`.
fn struck_by(
  life life: Life,
  defence defence: Defence,
  strike strike: Tell,
  states states: List(strike_tell.ControlLanded),
  rolls rolls: Rolls,
  place place: Place,
  least_health least_health: Int,
  answering answering: fn(strike_tell.Outcome) -> Effect,
) -> #(Life, List(Effect)) {
  case life.state {
    Dead -> #(life, [answering(strike_tell.Refused(why: strike_tell.Dead))])
    Alive if strike.offence.blows == [] -> {
      let #(life, states, state_news) = states_met(life:, strike:, states:)
      #(
        life,
        list.append(state_news, [
          answering(strike_tell.Landed(
            descriptions: [],
            controls: states,
            armor_removed: 0,
            gates_passed: [],
            stack: None,
          )),
        ]),
      )
    }
    Alive -> {
      case
        hit.apply(
          target: vitals(life:),
          absorbs: life.absorbs,
          offence: strike.offence,
          defence:,
          rolls:,
          least_health:,
        )
      {
        hit.Deflected -> #(life, [
          BlowTaken(striker: strike.striker, took: Deflected),
          answering(strike_tell.Deflected(gates_passed: [])),
        ])
        hit.Landed(descriptions:, health: left, shield:, absorbs:, ..) -> {
          let #(life, absorption_news) = absorbs_changed(life:, absorbs:)
          let shield_news = case shield == life.shield {
            True -> []
            False -> shield_told(shield:)
          }
          let lowered = shield != life.shield || left != life.health
          let shield_depleted = life.shield > 0 && shield == 0
          let #(life, after) = case left {
            0 -> died(life: Life(..life, health: left, shield:), place:)
            _ ->
              blow_landed(life: Life(..life, health: left, shield:), lowered:)
          }
          let #(life, states, state_news) = states_met(life:, strike:, states:)
          // Only a blow with a least health leaves it at that: it reaching the health wins
          // the duel.
          let won =
            left == least_health
            && left > 0
            && list.any(descriptions, fn(description) {
              hit.health_damage_with_overkill(description.damage) > 0
            })
          let #(life, yield) = case won {
            True -> #(Life(..life, duel: Yielded), [Yield])
            False -> #(life, [])
          }
          #(
            life,
            list.flatten([
              absorption_news,
              shield_news,
              health_told(health: left, dead: left == 0),
              [
                BlowTaken(
                  striker: strike.striker,
                  took: Landed(
                    lowered: lowered || absorption_news != [],
                    critical: list.any(descriptions, hit.is_critical),
                    shield_depleted:,
                  ),
                ),
              ],
              state_news,
              [
                answering(strike_tell.Landed(
                  descriptions:,
                  controls: states,
                  armor_removed: 0,
                  gates_passed: [],
                  stack: None,
                )),
              ],
              yield,
              after,
            ]),
          )
        }
      }
    }
  }
}

/// What a strike's `states` come to on the player's Interrupt Armor after its blows: the
/// states that land, and the effects in order, `StatesLanded` of those, or a log line for
/// each state the armor kept off and then the armor left when a point was taken. A dead
/// player takes none and its armor is left alone.
fn states_met(
  life life: Life,
  strike strike: Tell,
  states states: List(strike_tell.ControlLanded),
) -> #(Life, List(strike_tell.ControlLanded), List(Effect)) {
  use <- bool.guard(
    when: states == [] || life.state == Dead,
    return: #(life, [], []),
  )
  let points = list.map(states, fn(told) { told.tell.row.armor_removed })
  case
    interrupt_armor.met(
      maximum: life.armor_maximum,
      current: life.armor,
      points:,
    )
  {
    interrupt_armor.Lands -> #(life, states, [
      StatesLanded(cast_id: strike.key.cast_id, states:),
    ])
    interrupt_armor.Blocks(left:, lines:) -> {
      // Only a creature's strike carries states, so only its states have a line.
      let logged = case strike.striker {
        strike_tell.CreatureStriker(unit_id:, spell4_id:) ->
          list.map2(states, lines, fn(told, line) {
            ToClient(OwnStateBlocked(
              caster_unit_id: unit_id,
              spell4_id:,
              state: told.tell.row.state,
              points: line.points,
              result: line.result,
            ))
          })
        strike_tell.PlayerStriker(..) -> []
      }
      let #(life, armor_news) = armor_moved(life:, armor: left)
      #(life, [], list.append(logged, armor_news))
    }
  }
}

/// A blow left the living player with the health and shield it has now: when it
/// `lowered` either, the shield's reboot starts again, and the health tick runs or
/// not as the player's state asks.
fn blow_landed(
  life life: Life,
  lowered lowered: Bool,
) -> #(Life, List(Effect)) {
  let #(life, shield_timers) = case lowered {
    True -> shield_rebooted(life:)
    False -> #(life, [])
  }
  let #(life, health_timers) = health_clock_settled(life:)
  #(life, list.append(shield_timers, health_timers))
}

/// The player at 0 dies where its body lies, `place`: it is dead with its ghost
/// there, it fights no one, and the death's messages go out in the client's order:
/// 0x88c and 0x89a to it and its viewers, the combat left when it had a fighter, its casts
/// ended, 0x247 type 22, then for its own client the ghost's 0x262, 0x1b3 and 0x636.
fn died(life life: Life, place place: Place) -> #(Life, List(Effect)) {
  let #(life, cancels) = stopped(life:)
  let combat_left = case in_combat(life:) {
    True -> [CombatLeft]
    False -> []
  }
  let absorption_dropped = case absorption(life:) > 0 {
    True -> absorption_told(absorption: 0)
    False -> []
  }
  #(
    Life(
      ..life,
      fighters: dict.new(),
      strikers: set.new(),
      duel: NoDuel,
      state: Dead,
      absorbs: [],
    ),
    list.flatten([
      absorption_dropped,
      [
        ToClient(OwnDeathState(dead: True)),
        ToViewers(unit_news.Died),
      ],
      combat_told(in_combat: False),
      combat_left,
      [
        TellMap(alive: False),
        EndCasts,
        ToClient(OwnDeathLogged),
        ToViewers(unit_news.DeathLogged),
        ToClient(GhostCreated(place:)),
        ToClient(OwnResurrectionWindow(dead: True)),
        ToClient(ControlGiven(to: ControlGhost)),
      ],
      cancels,
    ]),
  )
}

/// The player comes back alive at full health and full shield (the server's
/// choice, `death.server_choices`) where its body lies: the health and the shield
/// to it and its viewers, 0x88c (P, 0) to both, 0x1b3 with dead 0, the ghost's
/// 0x355, 0x636 for the body, and 0x247 type 23 to both.
pub fn came_back(life life: Life) -> #(Life, List(Effect)) {
  let health = life.max_health
  let shield = life.max_shield
  #(
    Life(..life, health:, shield:, state: Alive),
    list.flatten([
      health_told(health:, dead: False),
      shield_told(shield:),
      came_back_news(),
    ]),
  )
}

/// What the player's coming back tells after its health and shield: the death state,
/// the resurrection window, the ghost's removal, the body's control and the combat log.
fn came_back_news() -> List(Effect) {
  [
    ToClient(OwnDeathState(dead: False)),
    ToViewers(unit_news.CameBack),
    ToClient(OwnResurrectionWindow(dead: False)),
    ToClient(GhostRemoved),
    ToClient(ControlGiven(to: ControlBody)),
    ToClient(OwnCameBackLogged),
    ToViewers(unit_news.CameBackLogged),
  ]
}

/// The player's health written to its own client (0x92f) and told to its viewers (0x937).
fn health_told(health health: Int, dead dead: Bool) -> List(Effect) {
  [
    ToClient(OwnHealth(health:)),
    ToViewers(unit_news.Health(health:, dead:)),
  ]
}

/// The player's shield written to its own client and told to its viewers (0x938 of
/// stat 20).
fn shield_told(shield shield: Int) -> List(Effect) {
  [ToClient(OwnShield(shield:)), ToViewers(unit_news.Shield(shield:))]
}

/// The player's absorption written to its own client (0x938 of stat 22) and told to its
/// viewers.
fn absorption_told(absorption absorption: Int) -> List(Effect) {
  [
    ToClient(OwnAbsorption(absorption:)),
    ToViewers(unit_news.Absorption(absorption:)),
  ]
}

/// The player's absorption: the sum of what its pools have left, which stat 22 holds
/// (`opcode.0x938`).
pub fn absorption(life life: Life) -> Int {
  absorption_of(absorbs: life.absorbs)
}

fn absorption_of(absorbs absorbs: List(hit.Absorb)) -> Int {
  list.fold(absorbs, 0, fn(sum, absorb) { sum + absorb.left })
}

/// The most the pools held can take: the sum of what each started with. The client is sent it
/// only for a group member (`opcode.0x466`); that it is this sum is a guess the server makes.
pub fn absorption_maximum(life life: Life) -> Int {
  list.fold(life.absorbs, 0, fn(sum, absorb) { sum + absorb.began_with })
}

/// A pool of `amount` that takes the damage types of `mask` starts for the cast effect
/// `source` (genesis_prime/unit/cast/cast `CasterChangeStarts` of an `Absorb`): it joins the
/// pools last, or, when `source` is held, takes that pool's place in the order with the
/// new amount and mask (a later go of the cast refills it). The sum is told to the
/// player's client and its viewers when it moved. A dead player takes none, and a
/// pool of 0 or less is not held.
pub fn absorb_started(
  life life: Life,
  source source: unit_properties.Source,
  amount amount: Int,
  mask mask: Int,
) -> #(Life, List(Effect)) {
  case life.state, amount > 0 {
    Alive, True ->
      absorbs_changed(
        life:,
        absorbs: pool_placed(
          absorbs: life.absorbs,
          pool: hit.Absorb(source:, left: amount, mask:, began_with: amount),
        ),
      )
    Alive, False -> absorb_ended(life:, source:)
    Dead, _ -> #(life, [])
  }
}

/// The pools with `pool` among them: it takes the place of the pool of its source when one
/// is held, so a refilled pool keeps its place in the order, and else joins last.
fn pool_placed(
  absorbs absorbs: List(hit.Absorb),
  pool pool: hit.Absorb,
) -> List(hit.Absorb) {
  case list.any(absorbs, held_by(source: pool.source)) {
    True ->
      list.map(absorbs, fn(absorb) {
        case held_by(source: pool.source)(absorb) {
          True -> pool
          False -> absorb
        }
      })
    False -> list.append(absorbs, [pool])
  }
}

/// The pool of the cast effect `source` ends (genesis_prime/unit/cast/cast
/// `CasterChangeEnds`, which every owner of a caster change takes by source): the pool
/// goes and the new sum is told when it moved. A source that holds no pool here, one
/// used up, dropped by a death or never started, changes nothing and tells nothing. The
/// pools are the life's alone, so this is the one owner that ends them.
pub fn absorb_ended(
  life life: Life,
  source source: unit_properties.Source,
) -> #(Life, List(Effect)) {
  absorbs_changed(
    life:,
    absorbs: list.filter(life.absorbs, fn(absorb) { !held_by(source:)(absorb) }),
  )
}

fn held_by(source source: unit_properties.Source) -> fn(hit.Absorb) -> Bool {
  fn(absorb: hit.Absorb) { absorb.source == source }
}

/// The life with `absorbs` as its pools, and the new sum told when it differs from the
/// old one.
fn absorbs_changed(
  life life: Life,
  absorbs absorbs: List(hit.Absorb),
) -> #(Life, List(Effect)) {
  let sum = absorption_of(absorbs:)
  #(Life(..life, absorbs:), case sum == absorption(life:) {
    True -> []
    False -> absorption_told(absorption: sum)
  })
}

/// The player's duel with the unit `opponent` started: it counts as in combat until the
/// duel's end, so its health does not come back. A dead player is in no duel.
pub fn duel_started(
  life life: Life,
  opponent opponent: Int,
) -> #(Life, List(Effect)) {
  use <- bool.guard(when: life.state == Dead, return: #(life, []))
  combat_marked(life:, change: fn(life) {
    Life(..life, duel: Duelling(opponent:))
  })
}

/// The player's duel ended.
pub fn duel_ended(life life: Life) -> #(Life, List(Effect)) {
  combat_marked(life:, change: fn(life) { Life(..life, duel: NoDuel) })
}

/// The player with the creatures that fight it or its duel changed by `change`: the combat
/// flag goes on or off when `in_combat` does, with the combat left when it goes off, then the
/// health tick runs or not as the player's state asks.
fn combat_marked(
  life life: Life,
  change change: fn(Life) -> Life,
) -> #(Life, List(Effect)) {
  let changed = change(life)
  let flag = case in_combat(life:), in_combat(life: changed) {
    False, True -> combat_told(in_combat: True)
    True, False -> list.append(combat_told(in_combat: False), [CombatLeft])
    True, True | False, False -> []
  }
  let #(changed, timers) = health_clock_settled(life: changed)
  #(changed, list.append(flag, timers))
}

/// The 0x89a of the player's combat flag, to its client and its viewers.
fn combat_told(in_combat in_combat: Bool) -> List(Effect) {
  [
    ToClient(OwnCombatState(in_combat:)),
    ToViewers(unit_news.CombatState(in_combat:)),
  ]
}

/// Whether the player is alive.
pub fn state(life life: Life) -> State {
  life.state
}

/// The creature `unit_id` of life `creature_life` threatens the player: it joins
/// the fighters, the first one sets the combat flag, and its stream starts. Dropped
/// for a unit in `gone`, for one already a fighter, and while the player is dead.
pub fn threatened(
  life life: Life,
  unit_id unit_id: Int,
  creature_life creature_life: Int,
  gone gone: Set(Int),
) -> #(Life, List(Effect)) {
  use <- bool.guard(
    when: set.contains(gone, unit_id)
      || dict.has_key(life.fighters, unit_id)
      || life.state == Dead,
    return: #(life, []),
  )
  let #(life, marked) =
    combat_marked(life:, change: fn(life) {
      Life(..life, fighters: dict.insert(life.fighters, unit_id, creature_life))
    })
  #(life, list.append(marked, [StreamTo(unit_id:, life: creature_life)]))
}

/// The creature `unit_id` released the player, or the map reported it gone: it
/// leaves the fighters, and the last one clears the combat flag.
pub fn released(
  life life: Life,
  unit_id unit_id: Int,
) -> #(Life, List(Effect)) {
  use <- bool.guard(
    when: !dict.has_key(life.fighters, unit_id),
    return: #(life, []),
  )
  combat_marked(life:, change: fn(life) {
    Life(
      ..life,
      fighters: dict.delete(life.fighters, unit_id),
      strikers: set.delete(life.strikers, unit_id),
    )
  })
}

/// A timer of the rule fired. A health tick adds its share, capped at the maximum, and a
/// shield tick likewise; each asks for its next tick while the player is below its
/// maximum. A delayed heal raises its vitals by the split it waited with. A timer that
/// fires after its cancel, after the player died, in combat (health) or at its maximum
/// changes nothing.
pub fn timer_fired(
  life life: Life,
  timer timer: TimerId,
) -> #(Life, List(Effect)) {
  case timer == health_timer, timer == shield_timer {
    True, _ -> health_ticked(life:)
    False, True -> shield_ticked(life:)
    False, False -> delayed_due(life:, timer:)
  }
}

/// The delayed heal of the timer raises the vitals by its split and is told, as a heal
/// applied at once is; a timer no heal waits on changes nothing.
fn delayed_due(life life: Life, timer timer: TimerId) -> #(Life, List(Effect)) {
  let TimerId(number) = timer
  case dict.get(life.delayed, number) {
    Ok(split) ->
      raised(
        life: Life(..life, delayed: dict.delete(life.delayed, number)),
        split:,
      )
    Error(Nil) -> #(life, [])
  }
}

/// The timers to cancel when the player leaves the world: those running.
pub fn left(life life: Life) -> List(TimerId) {
  list.flatten([
    case life.health_clock {
      Running -> [health_timer]
      Idle -> []
    },
    case life.shield_clock {
      Running -> [shield_timer]
      Idle -> []
    },
    dict.keys(life.delayed)
      |> list.sort(int.compare)
      |> list.map(TimerId),
  ])
}

/// Whether health should be regenerating: the player is alive, out of combat and
/// below its maximum.
fn regenerates_health(life life: Life) -> Bool {
  life.state == Alive && !in_combat(life:) && life.health < life.max_health
}

/// The health clock made to match `regenerates_health`: started when it should
/// run and does not, cancelled when it runs and should not.
fn health_clock_settled(life life: Life) -> #(Life, List(Effect)) {
  case regenerates_health(life:), life.health_clock {
    True, Idle -> #(Life(..life, health_clock: Running), [
      StartTimer(
        timer: health_timer,
        after_ms: life.regeneration.health_tick_ms,
      ),
    ])
    False, Running -> #(Life(..life, health_clock: Idle), [
      CancelTimer(timer: health_timer),
    ])
    True, Running | False, Idle -> #(life, [])
  }
}

/// A health tick: the share added to the health, 0x92f to the player and 0x937 to
/// its viewers, and the next tick while the player is below its maximum. The share
/// is floor(max x fraction x multiplier), raised to at least 1 so a tick always
/// moves the health (the server's choice: the client holds no health rate).
fn health_ticked(life life: Life) -> #(Life, List(Effect)) {
  use <- bool.guard(when: life.health_clock == Idle, return: #(life, []))
  let life = Life(..life, health_clock: Idle)
  use <- bool.guard(when: !regenerates_health(life:), return: #(life, []))
  let regeneration = life.regeneration
  let share =
    int.to_float(life.max_health)
    *. regeneration.health_fraction
    *. regeneration.health_multiplier
    |> float.truncate
    |> int.max(1)
  let health = int.min(life.health + share, life.max_health)
  let #(life, timers) = health_clock_settled(life: Life(..life, health:))
  #(life, list.append(health_told(health:, dead: False), timers))
}

/// A blow lowered the health or the shield of a living player: the shield's clock
/// starts again for ShieldRebootTime from the blow, if the player has a shield
/// below its maximum.
fn shield_rebooted(life life: Life) -> #(Life, List(Effect)) {
  let cancel = case life.shield_clock {
    Running -> [CancelTimer(timer: shield_timer)]
    Idle -> []
  }
  case life.regeneration.shield, life.shield < life.max_shield {
    Some(shared_shield.Regeneration(reboot_ms:, ..)), True -> #(
      Life(..life, shield_clock: Running),
      list.append(cancel, [
        StartTimer(timer: shield_timer, after_ms: reboot_ms),
      ]),
    )
    Some(..), False | None, _ -> #(Life(..life, shield_clock: Idle), cancel)
  }
}

/// A shield tick, the first after the reboot: the share added to the shield, 0x938
/// of stat 20 to the player and its viewers, and the next tick while the shield is
/// below its maximum. The share is floor(max shield x ShieldRegenPct) (text
/// 531859), raised to at least 1 so a tick always moves the shield (the server's
/// choice: the client holds no minimum).
fn shield_ticked(life life: Life) -> #(Life, List(Effect)) {
  use <- bool.guard(when: life.shield_clock == Idle, return: #(life, []))
  let life = Life(..life, shield_clock: Idle)
  use <- bool.guard(
    when: life.state == Dead || life.shield >= life.max_shield,
    return: #(life, []),
  )
  case life.regeneration.shield {
    Some(regeneration) -> shield_gained(life:, regeneration:)
    None -> #(life, [])
  }
}

/// The shield's tick of `regeneration` taken for a living player whose shield is
/// below its maximum.
fn shield_gained(
  life life: Life,
  regeneration regeneration: shared_shield.Regeneration,
) -> #(Life, List(Effect)) {
  let shield =
    shared_shield.ticked(
      shield: life.shield,
      max_shield: life.max_shield,
      percent: regeneration.percent,
    )
  let life = Life(..life, shield:)
  let #(life, timers) = case shield < life.max_shield {
    True -> #(Life(..life, shield_clock: Running), [
      StartTimer(timer: shield_timer, after_ms: regeneration.tick_ms),
    ])
    False -> #(life, [])
  }
  #(life, list.append(shield_told(shield:), timers))
}

/// A heal of the player's own `vital` by `amount` (genesis_prime/unit/cast/cast `Heal`), worked
/// out by genesis_prime/unit/life/heal_split `split` from the player's own `properties`, which
/// is the one function the cast rule's go also tells the client its amount and overheal
/// by: the amount times HealingMultiplierOutgoing (162) and HealingMultiplierIncoming
/// (163), both the player's own because it heals only itself, and for a health heal the
/// share HealToShieldConversion (111) gives the shield (`0x1405d8350`). Each vital rises
/// by its part, capped at its maximum (`Spell4Effects.effectType.10`, `.118`), and is
/// written to the player's client and told to its viewers as a tick's is; the shield is
/// told first. A heal that moves nothing, on a full vital or a dead player, is not told,
/// and the shield's clock is left as it was: only a blow restarts the reboot (text
/// 531855).
pub fn healed(
  life life: Life,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  extra extra: Option(Int),
  properties properties: Properties,
) -> #(Life, List(Effect)) {
  let #(life, _, effects) =
    healed_by(
      life:,
      vital:,
      amount:,
      extra:,
      outgoing: heal_split.scaling_of(properties:).outgoing,
      properties:,
    )
  #(life, effects)
}

/// A heal of `vital` by the formula's `amount` that a healer with HealingMultiplierOutgoing
/// `outgoing` gives the player: the player's own HealingMultiplierIncoming (163) and
/// HealToShieldConversion (111) from its `properties` (`heal_split.scaling_between`),
/// its room, the life raised and told as `healed` does, and the split of the amount, with
/// that of `extra`, a multi-heal's extra heal, added to it.
pub fn healed_by(
  life life: Life,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  extra extra: Option(Int),
  outgoing outgoing: Float,
  properties properties: Properties,
) -> #(Life, heal_parts.Split, List(Effect)) {
  let #(split, extra) =
    measured(life:, vital:, amount:, extra:, outgoing:, properties:)
  let total = heal_parts.total(split:, extra:)
  use <- bool.guard(
    when: life.state == Dead || total.amount <= 0,
    return: #(life, total, []),
  )
  let #(life, effects) = raised(life:, split: total)
  #(life, total, effects)
}

/// What a heal of `vital` by the formula's `amount` comes to for the player as it is now,
/// and what the extra heal of its multi-heal, of the formula's amount `extra`, comes to in
/// the room the main heal leaves.
fn measured(
  life life: Life,
  vital vital: effect_kind.Vital,
  amount amount: Int,
  extra extra: Option(Int),
  outgoing outgoing: Float,
  properties properties: Properties,
) -> #(heal_parts.Split, Option(heal_parts.Split)) {
  let scaling = heal_split.scaling_between(outgoing:, properties:)
  let health_room = life.max_health - life.health
  let shield_room = life.max_shield - life.shield
  let split =
    heal_split.split(vital:, amount:, scaling:, health_room:, shield_room:)
  let extra =
    option.then(extra, fn(amount) {
      heal_parts.extra(split: heal_split.split(
        vital:,
        amount:,
        scaling:,
        health_room: health_room - split.health,
        shield_room: shield_room - split.shield,
      ))
    })
  #(split, extra)
}

/// The vitals raised by the split's parts, the shield told first.
fn raised(
  life life: Life,
  split split: heal_parts.Split,
) -> #(Life, List(Effect)) {
  let #(life, shield_effects) = shield_raised(life:, amount: split.shield)
  let #(life, health_effects) = health_raised(life:, amount: split.health)
  #(life, list.append(shield_effects, health_effects))
}

/// A heal that waits `after_ms`: its split is measured now (a guess: no client code reads
/// the server's vitals), and a timer raises the vitals by it. A split that raises neither
/// vital waits for nothing.
fn heal_waited(
  life life: Life,
  split split: heal_parts.Split,
  after_ms after_ms: Int,
) -> #(Life, List(Effect)) {
  use <- bool.guard(when: split.shield + split.health <= 0, return: #(life, []))
  let number = first_delayed_timer + life.heals_delayed % delayed_timer_count
  #(
    Life(
      ..life,
      delayed: dict.insert(life.delayed, number, split),
      heals_delayed: life.heals_delayed + 1,
    ),
    [StartTimer(timer: TimerId(number), after_ms:)],
  )
}

/// The heal rows another player's connection told this player, in the order told, each on
/// the life the one before left: the life, the answer, and the news of each row that moved a
/// vital. A row with a delay is answered now with its split and raises the vitals when its
/// timer fires. A dead player takes no row and answers `PlayerDead`.
pub fn heals_taken(
  life life: Life,
  properties properties: Properties,
  strike strike: strike_tell.PlayerStrike,
) -> #(Life, strike_tell.PlayerOutcome, List(Effect)) {
  case life.state {
    Dead -> #(life, strike_tell.PlayerDead, [])
    Alive -> {
      let #(life, landed, effects) =
        list.fold(strike.heals, #(life, [], []), fn(so_far, row) {
          let #(life, landed, effects) = so_far
          let #(split, extra) =
            measured(
              life:,
              vital: row.vital,
              amount: row.amount,
              extra: row.extra,
              outgoing: strike.outgoing,
              properties:,
            )
          let total = heal_parts.total(split:, extra:)
          let #(life, more) = case row.delay_ms > 0 {
            True -> heal_waited(life:, split: total, after_ms: row.delay_ms)
            False -> raised(life:, split: total)
          }
          #(
            life,
            [
              strike_tell.HealLanded(
                effect_id: row.effect_id,
                vital: row.vital,
                split:,
                critical: row.critical,
                extra:,
              ),
              ..landed
            ],
            list.append(effects, more),
          )
        })
      #(life, strike_tell.HealsLanded(heals: list.reverse(landed)), effects)
    }
  }
}

/// The shield raised by `amount`, capped at its maximum, and told; nothing when it moves
/// nothing.
fn shield_raised(life life: Life, amount amount: Int) -> #(Life, List(Effect)) {
  let shield = int.min(life.shield + amount, life.max_shield)
  use <- bool.guard(when: shield <= life.shield, return: #(life, []))
  #(Life(..life, shield:), shield_told(shield:))
}

/// The health raised by `amount`, capped at its maximum, and told; nothing when it moves
/// nothing.
fn health_raised(life life: Life, amount amount: Int) -> #(Life, List(Effect)) {
  let health = int.min(life.health + amount, life.max_health)
  use <- bool.guard(when: health <= life.health, return: #(life, []))
  #(Life(..life, health:), health_told(health:, dead: False))
}

/// The player's Interrupt Armor as its client was last told it: stat 21.
pub fn interrupt_armor(life life: Life) -> Int {
  life.armor
}

/// The most Interrupt Armor the player can hold, as property 44 gives it: -1 for armor no
/// state wears down.
pub fn interrupt_armor_maximum(life life: Life) -> Int {
  creature_combat.interrupt_armor_points(armor: life.armor_maximum)
}

/// The player's armor written to its own client (0x938 of stat 21) and told to its
/// viewers.
fn armor_told(armor armor: Int) -> List(Effect) {
  [
    ToClient(OwnInterruptArmor(armor:)),
    ToViewers(unit_news.InterruptArmor(armor:)),
  ]
}

/// Sets the player's armor to `armor`, and tells it when that moves it.
fn armor_moved(life life: Life, armor armor: Int) -> #(Life, List(Effect)) {
  use <- bool.guard(when: armor == life.armor, return: #(life, []))
  #(Life(..life, armor:), armor_told(armor:))
}

/// The armor follows the maximum, property 44, in `properties`: a raised maximum adds the
/// difference to it, a lowered one cuts it to the maximum, and one that becomes infinite or
/// stops being so sets it anew. The player's client and its viewers are told the new armor
/// when it moved, once (0x938 of stat 21). The client clamps the armor it is sent to the
/// maximum it holds and keeps an armor above a lowered maximum until the next 0x938
/// (`opcode.0x938.interrupt_armor`), so the connection tells the armor before the maximum
/// falls, with the properties the end leaves, and after the maximum has risen, with
/// `properties_changed`, which follows too.
pub fn armor_followed(
  life life: Life,
  properties properties: Properties,
) -> #(Life, List(Effect)) {
  let maximum =
    creature_combat.interrupt_armor_of(maximum: unit_properties.value(
      properties:,
      property: unit_properties.interrupt_armor_threshold,
    ))
  let armor = case life.armor_maximum, maximum {
    _, creature_combat.NoArmor | _, creature_combat.InfiniteArmor -> 0
    creature_combat.Armor(points: before), creature_combat.Armor(points:) ->
      int.min(life.armor + int.max(0, points - before), points)
    creature_combat.NoArmor, creature_combat.Armor(points:)
    | creature_combat.InfiniteArmor, creature_combat.Armor(points:)
    -> points
  }
  armor_moved(life: Life(..life, armor_maximum: maximum), armor:)
}

/// Both clocks stopped, each running one cancelled.
fn stopped(life life: Life) -> #(Life, List(Effect)) {
  let cancels = list.map(left(life:), fn(timer) { CancelTimer(timer:) })
  #(
    Life(..life, health_clock: Idle, shield_clock: Idle, delayed: dict.new()),
    cancels,
  )
}

/// The creatures the player's accepted moves are told to, by unit id with their
/// life, in unit id order.
pub fn fighters(life life: Life) -> List(#(Int, Int)) {
  dict.to_list(life.fighters)
  |> list.sort(fn(first, second) { int.compare(first.0, second.0) })
}

/// The creatures that have struck the player in the fight it is in.
pub fn strikers(life life: Life) -> Set(Int) {
  life.strikers
}

/// The player's health.
pub fn health(life life: Life) -> Int {
  life.health
}

/// The player's shield.
pub fn shield(life life: Life) -> Int {
  life.shield
}

/// The player's full health.
pub fn max_health(life life: Life) -> Int {
  life.max_health
}

/// The player's full shield.
pub fn max_shield(life life: Life) -> Int {
  life.max_shield
}

/// The player's health and shield with their maxima, as a damage formula's flat kinds
/// read a unit.
pub fn vitals(life life: Life) -> damage.Vitals {
  damage.Vitals(
    health: life.health,
    max_health: life.max_health,
    shield: life.shield,
    max_shield: life.max_shield,
  )
}

/// Whether the player is in combat: a creature holds it on its threat list, or it is in a
/// duel.
pub fn in_combat(life life: Life) -> Bool {
  !dict.is_empty(life.fighters) || life.duel != NoDuel
}

/// The three things the rules of the character read of the player's life, which they
/// cannot import this module for.
pub fn own(life life: Life) -> OwnLife {
  OwnLife(
    dead: state(life:) == Dead,
    in_combat: in_combat(life:),
    saved_health: saved_health(life:),
  )
}
