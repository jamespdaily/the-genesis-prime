//// A creature's fight: the feature of the creature's rule
//// (genesis_prime/unit/creature/creature) that decides whom it fights, where it runs,
//// when it strikes and when it gives up and walks home. Its health stays
//// creature_life's (genesis_prime/unit/creature/creature_life); the player's side of a
//// fight is the player's connection's (genesis_prime/unit/life/player_life). It runs in
//// the creature's process, so every 0x908, 0x90a, 0x89a, 0x638, 0x7ff, 0x7f4 and
//// 0x7fe of the unit comes from its one owner.
////
//// From aggro to home, and what each side sends:
////
//// ```
//// P's connection           map                          creature C (this rule)                   C's viewers
//// 0x637 ─Moved(place, seq)─▶ P is ready, hostile, and
////                            crossed C's ring (aggro_range of the spawn)
////                          ─Approached(P, unit, place, seq)─▶ Resting, P a viewer:
////                                                         threat {P: aggro_threat}; near + P
////                                                         ─0x908(C, P, threat) 0x89a(C, 1)──────▶
//// ◀──────────────────────────────── Threatened(C, life) ──
//// 0x89a(P, 1) to P and P's viewers; P's place now, then each accepted 0x637:
//// ─TargetMoved(place, seq)────────────────────────────────▶ the newest seq per connection wins
////                                                         StartTimer(attack tick, interval)
////                                                         the target out of reach of the path's end:
////                                                         ─0x638[kind 0, kind 4 to the target less
////                                                            chase_stop_fraction x reach, at the run
////                                                            speed, clipped at the leash circle]──▶
//// the attack tick, the target in reach of place_at(path, now):
////                                                         ─0x7ff───────────────────────────────▶
//// ◀──────────── Attacks(Strike(key, C, CreatureStriker(unit, spell4_id), offence)) ─ StartTimer(strike deadline, 1 s)
//// the hit rule on P's health and shield, rolls from P's seed
//// 0x938(20), 0x92f to P; 0x938, 0x937 to P's viewers
//// ─StrikeAnswered(Answered(key, Landed)), via P's map────▶ ─0x7f4(effect, P's descriptions) 0x7fe─▶
////                                                         the deadline first: the go leaves P out
//// the attack tick finds C at the leash circle with the target out of reach, or no threat is left:
////                                                         ─0x90a(C, X, 0) for each X, 0x89a(C, 0),
////                                                            0x937 full, 0x638 home────────────▶
//// ◀──────────────────────────────── Released(C) ─ to each threatened connection
//// 0x89a(P, 0) when no fighter is left; the stream stops   Returning: strikes Refused(Returning),
////                                                         Approached only adds to near
//// the home timer ─────────────────────────────────────▶   Resting; each near player it still sees
////                                                         is aggroed as by Approached
//// ```
////
//// A player's death, and what the creature does with it (the player's side is
//// genesis_prime/unit/life/player_life; the map's is genesis_prime/map/map `LifeChanged`):
////
//// ```
//// C strikes P; the hit leaves P at 0
//// P's connection                map                          creature C                      C's viewers
//// StrikeAnswered(Landed, killed) ─▶ the map ─────────────────▶ P out of near; the entry is
////                                                            released (below)
//// LifeChanged(False) told to the map ─LifeChanged(P, False)─▶ P Dead; `inside` emptied
////                          ─PlayerDied(P)─▶ C, and each Live spawn P sees
////                                                         P not near, not on the list: nothing
//// C2 fighting P too, takes PlayerDied(P):
////                                                         P out of near; P's entry erased:
////                                                         ─0x90a(C2, P, 0)─────────────────────▶
////                                                         another entry: 0x908 names it, Released
////                                                         to P; the next attack tick strikes it
////                                                         P the only entry: the leash, as
////                                                         for a release; at home no one is aggroed
//// C Resting or Returning, P near, takes PlayerDied(P):
////                                                         P out of near: the home timer aggros
////                                                         no one for P
//// P wakes in C's ring: LifeChanged(P, True) ─Approached(P, ..)─▶ C Resting: aggro, as a walk-in
//// ```
////
//// A charge, the attack of a creature whose spell has a cast time (`creature_combat.Charged`, or
//// `TargetAlone` for a special with no area row aimed at its cast's own target, whose go strikes
//// that unit alone when it is in reach: `cast_target_in_reach`): the
//// attack of the kind or one of its specials (`creature_combat.Special`), whose gos (`Go`) are the
//// spell's phases, each with the strike its damage rows name or none:
////
//// ```
//// the attack tick, the target in reach of the attack `chosen` (the first due special whose
//// health window holds the creature's health, else the attack), no round open:
////                                                         a creature that can move turns to face the target:
////                                                         ─0x638 (a kind 14 turn in place)─────────────────▶
////                                                         round = Charging(CastEnds generation, go 0, no entries);
////                                                            the attack tick's generation moves on and no
////                                                            next attack tick starts: the round's close starts it
////                                                         ─0x7ff(cast id, spell, target, C's place)────────▶ the client draws the
////                                                         StartTimer(CastEnds, first go's due time)          telegraph from the spell
//// CastEnds of the round's generation, a go C reaches (alive and Fighting):
////                                                         the go joins the round's entries in go order, and the
////                                                         next go's CastEnds is armed (a new generation); after
////                                                         the last go the round is Striking
////                                                         a go with no strike, or that strikes nobody: an empty
////                                                            entry, complete at once
////                                                         a strike go: the fighters on the threat list inside the
////                                                         shapes of the go's own strike (from C's place along its
////                                                         aim) by their newest sightings
//// ◀─── Attacks(Strike(key AtGo(go), C, CreatureStriker(unit, spell4_id), the go's blows)) to each fighter ─ StartTimer(the go's strike deadline, 1 s)
//// each fighter's answer, or the go's deadline ───▶ the entry is complete when no answer is awaited
////                                                         each complete entry at the front of the entries is written:
////                                                         ─0x7f4 (the go's phase, each fighter that landed)─▶
////                                                         after the last go's entry: ─0x7fe─▶ and the next attack
////                                                            tick (the hold, else interval) is started
//// a viewer that arrives while the charge is open:
////                                                         ─0x7ff(the open charge's cast id, spell, target, place),
////                                                            then the 0x7f4 of each go already written, no unit─▶
//// a crowd-control state or a throw takes hold of C while a go is still to come (`Controlled`, `Thrown`):
////                                                         CancelTimer(CastEnds) and each open deadline; each entry
////                                                            reached is written at once, in go order, as it stands;
////                                                            the next attack tick (interval) started
////                                                         ─0x7f4 of each entry─▶
////                                                         ─0x7f9(cast id, result 11) 0x7fe─────────────────▶
////                                                         ChargeInterrupted(cast id, Spell4 id) ─▶ creature_guard `Interrupted`,
////                                                            and the mark on the first state landed (strike_tell `Interrupted`)
//// ```
////
//// A kit cast (a boss's, or an ordinary creature's through a parent, `parent_spell`) can start
//// child casts (`creature_combat.Go.starts`), and a child its own, two levels deep, and can turn
//// the creature (`Go.turn`):
////
//// ```
//// a go of the parent, its delay past (else a `Waiting` child and its CastEnds timer):
////                                                         one child on the boss, one on each unit the go
////                                                         selected that passes its facing gate, or one at
////                                                         the parent's target (`ChildTarget`)
////                                                         ─0x7ff(own cast id, the parent's Spell4, and the
////                                                            first spell of the chain as root)──────────▶
////                                                         a second open round beside the parent's, with its
////                                                            own gos, strike deadlines, 0x7f4 and 0x7fe
//// a go of the same phase as an earlier one (a delayed state row): its states land on the units
////                                                         that earlier go selected, less those gone
//// a go that turns the boss (a forced move of no distance):
////                                                         ─0x638 (kind 20, turns over its time)───────────▶
//// ```
////
//// - **A child is the parent's alone.** It starts no cooldown and no attack tick: the parent
////   closes without it, and it runs on. A broken parent takes every cast below it
////   (`Round.ancestors`).
//// - **A child with a cast time and a cast bar holds the boss** (`child_holds`) from its
////   parent's go until it goes off or is dropped: he walks nowhere, starts no attack and does
////   not turn after his target. Any other child holds up nothing.
//// - **A unit under a spell.** A go that selects a unit holds it under the spell for the time of its
////   Fluff row (`Attack.holds_ms`), and a cast whose area leaves that spell out passes it over
////   (`Attack.leaves_out`).
////
//// A field (`creature_combat.Field`, a ChanneledField such as Stormtalon's Lightning Storm,
//// Spell4 39826) is a round in `children` with no parent, beside the creature's casts:
////
//// ```
//// charges ─▶ FieldStood, the 0x7ff on that unit, the field's round, the attack tick after the cast time with its Hold ─▶ it fights on
//// CastEnds(go n) ─▶ who stands inside now ─▶ strikes, 0x7f4 ─▶ CastEnds(go n+1)
//// Charging ── last go ──▶ Finishing ── channelMaxTime ──▶ Striking ── last answer ──▶ 0x7fe, FieldGone
////          └── no later finish (Spell4 43316) ─────────▶ Striking
//// ```
////
//// - **A field lies at a unit of its own** (genesis_prime/shared/creature/field_unit) when its
////   row names one (`Spell4Base.creature2IdPositionalAoe`): the cast is on the spot where its
////   target stood (`CastSpot`), the 0x7ff names the unit, and no viewer is asked for the
////   target (`centre_of`). Its id follows from the cast (`unit_id_range.field_unit_id`). The
////   unit is gone when the cast ends, however it ends (`round_ended`). A field with no unit is
////   cast on its target.
//// - **Each pulse selects anew**, from the threat list's newest sightings, around where the
////   cast's target stood at its start, whoever walks (`centre_of`).
//// - **A state or a throw breaks a field the creature cast itself only before its first go**,
////   and ends its hold (a server choice: the client has no rule). After it the field goes on,
////   and so does the hold, which its tick ends.
//// - **A field another cast starts** (Spell4 43316 from 42424, 39826 from 39825, 36614 from
////   36613) is a child, and no state or throw stops it: not one open, not one waiting, not one
////   that falls due while the state is held (a server choice).
//// - **A child at the parent's target** lies where the parent's picture lies when the parent's
////   area is fixed at its target (42424), and a field with a unit of its own needs nobody there
////   any more. Of a parent with no area (36613) it is cast on the target where it then is, and on nobody once the
////   target is off the threat list or out of sight.
////
//// A go whose rows include crowd-control states (`creature_combat.GoState`), and the states' end
//// when the go's strike is never answered:
////
//// ```
//// a strike go, for each fighter:
////                                                         the strike carries a `ControlTell` for each state row, its
////                                                            instance id from C's own counter (`controls_told`);
////                                                            the entry's `GoRound.states` keeps the ids by strike key
////                                                            and the address they went to, until the go is written
//// ◀─ Attacks(Strike(.., controls, ..)) ─ the player's connection lands the states, then answers
//// ─StrikeAnswered(Landed(.., controls))──▶                each state landed is written in the go's 0x7f4
//// the round's end (`unlisted_of`), for each state told that no written go names:
////                                                         ─Unlisted(key, ids) via P's map─▶ the player's connection ends
////                                                            the states it landed (genesis_prime/unit/life/player_control)
////   - the go's deadline passes: each strike still awaited (the go leaves P out, as for any strike unanswered)
////   - the leash or a broken charge writes the entries reached: each strike still awaited
////   - C dies, and writes no go: every state of every entry not written, answered or not
//// C's process crashes: no `Unlisted`; the player's own timer ends each state
//// ```
////
//// - **A creature's states have their own counter.** `State.controls_told` numbers the instance ids of the
////   states C puts on other units, and runs on across rounds, so no two states C told share an id
////   (`crowd_control.instance_id`). A round that ends with no go naming a state tells the struck
////   unit the ids of that strike and no others: a state the written go lists is not told.
//// - **Aggro** comes only from a viewer, by `Approached` while Resting: the map
////   sends it for a hostile creature (faction level 0 to 2), and for an attacker of a
////   Soldier event to that event's participants whatever its faction
////   (genesis_prime/map/map `RingReach`). Any other Neutral creature
////   (3 to 7) enters a fight only by a player's strike (`0x1403ad540`). Any threat
////   above 0 shows the creature hostile (`0x14045a950`). The map leaves a stealthed
////   player out of every ring (genesis_prime/map/map `StealthChanged`, a
////   server choice): it sends `Withdrew` when the player enters stealth and
////   `Approached` when it leaves stealth inside the ring. So the home timer and the
////   respawn, which aggro the players in `near`, do not aggro a stealthed one, and a
////   creature already fighting it keeps it on its threat list, since `Withdrew`
////   touches only `near`.
//// - **A patroller notices from where it is.** A creature that patrols (`Fighter.patrols`) is told of
////   every player inside the gate around its whole route (genesis_prime/map/map), on each of the player's
////   events. `aggro` keeps, of the players it is asked about, those within `aggro_range` of
////   `creature_path.place_at(path, now)`: the walked place on a route (a pause, and a one-way creature
////   held at its end node, included), where it stands after a fight or a throw, and the spawn point after
////   the walk home. The same filter applies to `Approached` while Resting, to `HomeArrival` (the players
////   in `near`) and to `RingAtStart`. A player out of range is sighted and in `near`, and nothing else; a
////   fight in progress or a walk home only refreshes the sighting. A strike from outside the gate or range
////   starts the fight as it does for any creature (`StruckBy` is no notice). The leash circle is
////   centred where the creature was first hit; after the leash it walks home to its spawn point and
////   stands there.
//// - **What a patroller's notice does at the edges.**
////   - Dead, or a dead life: `alive` is False, so the player is sighted and near and nothing starts; a
////     message for a life that ended is dropped by its address. A `Respawning` start takes `RingAtStart`
////     from the map's `inside` and the same filter applies.
////   - A process that crashes, or one that retires and starts again: it is rebuilt at the map clock's phase
////     on its route with an empty ring (`Retiring` and `WaitingForRestart` starts), and the map sends one
////     `Approached` for each player inside its gate, so each is noticed again through the filter.
////   - A deadline that passes: a route timer that fires after the fight began finds a path that is not
////     a one-way `Routed` and does nothing; the cancel is made in the same step as the news, after it
////     (creature.gleam `fought_breaking`). A `HomeArrival` of an earlier generation is ignored.
////   - A player who sends no movement: after every input the rule checks each near viewer's cached entry
////     (`State.entries`, the absolute millisecond `creature_route.next_entry` finds the route brings the
////     patroller within `aggro_range`), and `notice_due` is the earliest one. The shell keeps one timer
////     (`creature.notice_timer`) at it while the creature rests on a route; its firing is the input
////     `NoticeDue`, which carries no news, and the check strikes whoever is in range then.
//// - **A dead player is not aggroed** (server choice: the client holds no creature rule,
////   and a dead unit is struck by nothing, `Spell4ValidTargets.targetBitmask`). The map
////   leaves a dead player out of every ring and sends `PlayerDied` to each creature the
////   player sees (genesis_prime/map/map `LifeChanged`); the creature drops the
////   player from `near` and from its threat list. A player that wakes inside the ring is
////   sent `Approached` as a walk-in or a stealth exit is, so it is aggroed. The player's
////   connection tells the map the killing answer, the death and the wake in that order, and
////   the map sends them in that order, so the creature takes `StrikeAnswered`,
////   `PlayerDied` and `Approached` as the player lived them, and the wake always follows
////   the answer that dropped the player.
//// - **Threat** added by a strike is the damage taken times the effect's
////   `Spell4Effects.threatMultiplier`. The top entry is the target: a change of target
////   sends 0x908, and every other entry 0x90a (`opcode.0x908`, `opcode.0x90a`).
//// - **Threat only for viewers.** A strike or a `TargetMoved` from a connection that
////   is not a viewer adds no threat, and `Unseen` drops the viewer's entry, so the
////   threat list is always within the viewers and the map's sweep, which retires only a
////   creature with no viewer, never retires a fighting one.
//// - **Ordering.** Each accepted 0x637 gets its connection's next move sequence
////   number (genesis_prime/connection/connection). The creature keeps the newest per
////   connection and drops a lower one; an equal one is the same move. `Approached` and
////   `TargetMoved` both come from the map, in the order the map took them from the player's
////   connection. 0x637's client clock is not used: two moves of one frame share it
////   (`opcode.0x637.client_clock`).
//// - **The chase** is a straight path of kind 4 at the creature's run speed
////   (`movement_command.kind_4`, `0x1405b45e0`), planned again only when the target is
////   beyond reach of the current path's end, and clipped at the leash circle
////   (genesis_prime/shared/creature/creature_path).
//// - **A path that ends in standing is replaced.** A new path that is no distance
////   to run (the leash in the instant a chase began, a target that doubled back
////   onto the creature, a death) is sent as 0x638 of kind 2 at the creature's place with its
////   blend bit clear, which places the unit at once (`0x1407138f0`, `0x140714120`), but
////   only while the path last sent is still being run; a creature that has stood
////   since its path ended sends nothing. A death mid-path places the viewers where
////   the creature fell the same way.
//// - **Reach** is the attack spell's `targetMaxRange` plus the creature's hit radius,
////   centre to centre (a server choice), and for a charge on its target the target's hit
////   radius too, as the client ranges a cast on a unit (`0x1403b2240`;
////   genesis_prime/unit/creature/creature_life `Attack`).
//// - **One round at a time.** The attack interval is never below the strike
////   deadline (genesis_prime/shared/creature/creature_kind), so a tick of an attack with no cast
////   time never finds a round open. A charge is the open round while a go is still to come
////   (`Charging`) and while an entry is open after the last go (`Striking`): it starts no attack
////   tick, the close of its round starts the next, and a tick that finds a charge open does
////   nothing, so there is never a second round. The strikes of two gos may be open at once, each
////   with its own deadline timer, and their 0x7f4 are written in go order: the client keeps the
////   phase it was last told (`opcode.0x7f4.phase`), and the player's own cast closes its rounds
////   in the order they began (`unit/spell/strike.gleam` `close_ready`).
//// - **The charge's area** is the attack spell's damage telegraph, in the order of its area
////   row: nearest or furthest first, or Random by the round's cast id and the go as the seed
////   (genesis_prime/shared/spell/spell_area `area_of_spell`, genesis_prime/shared/combat/area `select_ordered`),
////   centred where the picture is (`Charged.anchor`). A row with TelegraphDamage flag 0x4000 or
////   0x1000 is drawn only from the positions the 0x7ff carries (genesis_prime/shared/spell/telegraph_entries),
////   made at the cast's start and kept in the round (`Round.start`), where it stays whatever
////   moves: its hit is centred on the pose the cast started at, the creature's
////   (`FixedAtCaster`) or the cast target's (`FixedAtTarget`), and a viewer that arrives
////   mid-cast is sent the same entries. A row with neither is drawn by the
////   client on its unit each frame from that unit's own yaw
////   (`0x14054b1b0.follows_caster`): on the caster, its hit is centred on the creature at the
////   strike (`FollowsCaster`); on the cast's target, on that player's newest sighting with its
////   facing (`FollowsTarget`). A row on the cast's target, following or fixed, is drawn for as
////   long as the target's unit is in the viewers' world, so a target that died or left the
////   fight still has its row struck, and nobody is struck when the target is no longer a
////   viewer (`centre_of`, `0x14054b1b0.unit_gone`). The cast's target is the one the
////   creature had when the cast began (`Start.target`, the 0x7ff's primary target), not the
////   0x908 target of a later moment. A creature that cannot move turns its aim toward its 0x908 target
////   through the cast only when the spell has `Spell4.propertyFlags` 0x2, and holds the aim it
////   had at the cast's start otherwise (`0x14046cdc0.turret_cast_aim`).
//// - **The auto-attacks alternate**: a creature whose kind lists several (`Fighter.attack`, then
////   `Fighter.alternates`) strikes the first, then each next, then the first again, one for each
////   attack tick that strikes (`State.autos_struck`); a special cast between them, and a tick that
////   finds the attack refused, leave the turn where it was, and a new fight opens with the first.
////   Each waits the kind's attack interval. The turn's attack is the one a tick closes in on and
////   strikes with; the leash keeps the first's reach (`chosen`, `ticked`).
//// - **A special** is chosen at the attack tick: the first of `Fighter.specials` that is due and whose
////   health window holds the creature's health, whatever the target's distance, else the next
////   auto-attack; none while the creature holds a state (`chosen`). The cooldown starts at the cast's start
////   (`ready_at`, a server choice). A new fight (`start_fight`) makes each special due its `first_ms`
////   after it: 0 for an ordinary creature, so its fight opens with its specials ready, and a boss's
////   own time (genesis_prime/shared/creature/boss_ability). A special's gos are armed from the cast's start, each for `max(0, due - now)`
////   (`due_in`), so a timer handled late does not push the gos after it.
//// - **A creature that can move keeps facing its target** (`State.turn`, `wanted`, `faced`): the client
////   never turns a creature by itself (`creature.facing`), so the creature sends kind 18 naming its
////   target's unit (`movement_command.kind_18`), which the client keeps through the chase, the circling of
////   the target and the strikes with no further message, and which only a later rotation command replaces.
////   The turn goes before the path it goes with (a kind 4 path never turns it) and is sent again only when
////   the face changes: a new target, the leash (kind 19 toward home, `movement_command.kind_19`), the
////   arrival home (`Home`, the spawn's facing, which a viewer's frame writes as a blended kind 19 along it), a charge, a state, a flight, a death.
////   - A charge turns the creature once before the 0x7ff (`turned_to_face`, kind 14) and holds that turn
////     through the cast and the strikes: the 0x7ff's entries are made from the pose the creature has when
////     the cast starts, so a cone drawn from an entry (flag 0x4000, as Earthen Roar's) points along that
////     facing and stays there, and a cone the client draws on the caster each frame
////     (`0x14054b1b0.follows_caster`) points along the facing the creature holds; the strike go's area
////     points along it (`aim_of`). The close of the round turns it to its target again,
////     and so does the hold after a special, in which it starts no path.
////   - A Stun, Knockdown, Knockback or an opened guard (`Fighter.turn_held`) stands the creature as it
////     faces, by a kind 14 at that facing (a server's choice, a guess: no client fact covers it); a Root
////     and the other states that only stop its run leave it turning. The creature's rule tells the fight
////     when this changes without the creature's run changing (`Reconsidered`).
////   - A death or a despawn freezes the facing it had by a kind 14 that moves nothing, so the corpse
////     follows no one; the flight a throw gives is left to its own news.
////   - A throw whose row turns the creature sets that turn (the path's kind 14); the first step after the
////     flight turns it to its target again.
////   - A creature that cannot move is sent no rotation (a turret aims itself, `0x14046cdc0.turret_cast_aim`;
////     an object's creature belongs to its object).
////   - The server's own yaw for the creature (`place_at`, which the gates and the strike read) is the
////     facing its viewers' clients show: the fixed facing, or the bearing to the unit it keeps or to home,
////     taken as done at once, where the client blends a kind 18 or 19 over half a second (`0x140715c00`);
////     a target on the creature's own ground point leaves the facing it had (the client's too-close case).
//// - **The hold** (`Hold`): the next attack tick starts `Charged.hold_ms` after the round closes (the
////   NpcExecutionDelay rows, whose effect the client's code does not hold, `Spell4Effects.effectType.35`: a
////   guess), else after the attack interval. The tick is the creature's only driver in the hold: it starts
////   no path and casts or strikes nothing until the tick.
//// - **The charge's aim.** An aiming turret turns its aim toward its 0x908 target, not the
////   0x7ff's, all through a cast whose spell has the follow flag, and its telegraph turns with
////   it (`0x14046cdc0.turret_cast_aim`). So at `CastEnds` the area points along the bearing
////   from the turret to the fight's target, the unit its 0x908 names, by that player's
////   newest sighting, not along where the player stood at the go: a fighter that left that
////   line is not struck, and one that walked round the turret with its target is. With no
////   sighting of the target the strike goes along the turret's body yaw, the facing of its
////   place. The server never turns the body: the 0x7ff's yaw turns nothing
////   (`creature.facing`).
//// - **A creature that cannot move** (a turret, or a creature placed as part of a map
////   object: `creature_unit_type.can_move`) sends no 0x638 to chase or walk home. An attack tick that
////   finds its target beyond the leash range from home releases it as the leash does, but goes
////   straight to Resting where it stands: no walk and no home timer. A player that entered
////   its ring before is aggroed again only when it enters it again (`Approached`).
//// - **Reach of a charge** is the smaller of the area row's max range and the farthest point of
////   its hit shapes, not the spell's `targetMaxRange` (genesis_prime/shared/creature/spawn
////   `attack_of`): the charge starts when the target is inside the range the area covers. A ready
////   special is gone for beyond its reach: the creature closes to it.
//// - **The leash** is taken on an attack tick that finds the creature at the circle,
////   `leash_range` from its spawn, with its target out of reach, or when no threat is
////   left (274 section 3). Walking home it takes no strike and turns to no one; at home,
////   at the health it first stood with, it aggroes the players still in its ring.
//// - **Death** sends each threat entry's erase (0x90a 0), 0x89a (C, 0) and `Released` to
////   everyone on the threat list (`death.combat_flag`); the respawn aggroes the players
////   in its ring. Whether the creature stands or lies dead is creature_life's alone: the
////   fight leaves at the kill, and the creature's place, kept apart from the fight's
////   status, stays where it fell.
//// - **A leash restores the health**: the fight asks the creature's rule
////   (`RestoreHealth`), which sets creature_life's health to what it first stood with and sends the 0x937.
//// - **Every timer carries a generation**: a tick of a fight that ended, a deadline
////   of a round that closed or a home timer of an earlier walk does nothing when it
////   fires, though it waited in the mailbox when it was cancelled.
//// - **A player at 0** answers `Landed` with the killed bit, or `Refused(Dead)` to a strike
////   that finds it dead; the creature releases it and also drops it from `near`, so its home
////   timer, which can fire 0 ms after a kill at its spawn, does not aggro the body before the
////   map's `PlayerDied` arrives. `PlayerDied` does the same for a creature whose strike did not
////   kill it, and for one that holds the player only in `near` or on its list.
//// - **What a held state stops** (genesis_prime/unit/creature/creature_control), by the state:
////   - A state whose CCStates flags hold the value 2 (Stun, Sleep, Root, Hold, Knockdown, Disable,
////     Knockback, Pushback, Pull, PositionSwitch, DisableCinematic) starts no chase or walk
////     home, and a path the creature runs stops where it stands, as at a death
////     (`Fighter.still`). When the last such state ends it acts again from where it stands
////     (`Controlled`, `ControlEnded`).
////   - A state the attack spell's caster conditions mask (Spell4CCConditions) starts no strike
////     of an instant attack, and a Stun, Knockdown or Knockback starts none whatever the mask
////     (`Fighter.attack_refused`).
////   - A charge starts only while no state is held (`Fighter.holds_a_state`), although the
////     client's conditions for the charge spells mask nothing.
////   - The attack tick goes on and does nothing else; threat, targets and the viewers' news are
////     kept as usual, and a creature that stands still (`Fighter.still`) does not leash from its
////     tick: out of reach at its leash circle it stays in the fight, with its threat and its health,
////     and leashes at the first tick after the state ends. It leashes in place only when its
////     last threat entry goes while it is held (`Released`), when the walk home waits for `ControlEnded`.
//// - **A state breaks a charge**, a field apart (above). Any crowd-control state, or a throw, that takes hold while the
////   round is `Charging` (a go is still to come) ends the cast; the hits that went stand. The rule is the server's choice ("any crowd control
////   that lands during the charge is the interrupt"); the client holds no rule for it. Spell4 85474's
////   tooltip, text 748852 ("unless it is interrupted while charging"), and Spell4 85469's hint, text
////   748860, are evidence for the Sim-Turrets only. Interrupt Armor already decides whether a state
////   lands (genesis_prime/unit/creature/creature_control), so the fight breaks the charge only when a
////   state took hold. The fight cancels the `CastEnds` timer and each open deadline, writes
////   every entry reached in go order with what was struck so far (a viewer's connection forgets a
////   cast at its 0x7f9, and the client drops a 0x7f4 of a cast it no longer holds), then 0x7f9 with
////   result 11 (SpellInterrupted) and the 0x7fe, closes the round, starts the next attack tick and asks the
////   creature's rule to tell the guard (`ChargeInterrupted`, with the charge's cast id and Spell4, which the rule also puts on the first state the strike landed), which opens the creature
////   (genesis_prime/unit/creature/creature_guard). A creature holding a state starts no charge, so a state
////   that lands in a charge is the first; once the last go is reached (`Striking`) the strikes are
////   out and nothing breaks. The break is the fight's
////   for any creature with a charge, guarded or not: a bare turret's charge breaks the same way
////   and the guard, finding itself `Bare`, opens nothing.
//// - **An opened creature is held** (`Fighter.still`, `attack_refused` and `holds_a_state`): it
////   starts no charge, strike, chase or walk until its opening ends, when `ControlEnded` lets it
////   act again.
////
//// What happens at each deadline and process death:
////
//// | Point | What happens | Test |
//// |---|---|---|
//// | P's answer comes after the strike deadline | the go leaves P out; the hit stands and P's 0x92f shows it | `an_answer_after_the_deadline_is_left_out_of_the_go_test` |
//// | P's connection ends, camps or P goes out of sight | the map's `Unseen` drops P from threat; with no threat left the creature leashes | `unwatched_drops_the_player_from_the_threat_list_and_the_next_entry_is_the_target_test`, `a_target_that_dies_or_is_unwatched_turns_the_creature_to_the_next_entry_and_a_last_one_makes_it_face_home_test` |
//// | a strike or `TargetMoved` from a connection that is not a viewer (a race with `Unseen`) | the damage applies, no threat is added | `a_strike_from_a_non_viewer_adds_no_threat_test` |
//// | P and C strike each other at one instant | both are tells; each side answers in its own step, before the other's deadline | `a_medic_and_a_beast_striking_each_other_at_one_instant_both_get_their_answers_before_either_deadline_test` |
//// | C crashes mid-fight | the map sends every player `Gone`; P drops C, and sends 0x89a (P, 0) when no fighter is left (genesis_prime/unit/life/player_life) | `a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`, `the_map_reporting_a_fighter_gone_clears_the_combat_flag_test` |
//// | C is told `Retire` while Returning | it stops; the map's sweep sends it only with no viewer, so no one is on its threat list, and after a release or an event's removal the map sends the viewers `Gone` | `over_random_sights_rings_strikes_and_ticks_the_threat_list_stays_within_the_viewers_test` |
//// | a timer of a round that closed, or of a fight that ended, fires | it is of an old generation and does nothing | `a_deadline_timer_already_fired_for_a_closed_round_does_nothing_test` |
//// | C dies while it runs | it rests where it fell, and a viewer that arrives before its respawn is shown it there | `a_viewer_arriving_between_a_running_creatures_death_and_its_respawn_sees_it_where_it_fell_test` |
//// | P dies and C's killing answer and the map's `PlayerDied` both reach C | one sender, in the order P's connection told them: the answer drops P from `near` and the threat list, `PlayerDied` finds nothing | `a_creature_told_player_died_for_its_target_erases_its_entry_names_the_next_and_never_strikes_the_body_test`, `player_died_for_a_player_neither_near_nor_on_the_list_changes_nothing_test` |
//// | P died and C's home timer fires before `PlayerDied` reaches C | C aggroes the body; P drops `Threatened`, C's first strike is refused `Dead`, and C releases P and drops it from `near`: at most one swing, in the window of one map hop | `a_creature_that_kills_its_only_target_in_its_ring_does_not_aggro_the_body_at_its_home_timer_test`, `a_creature_whose_strike_is_refused_dead_does_not_aggro_the_body_at_its_home_timer_test` |
//// | P died and C's map starts C's next life: the ring `CreatureStart.ring` holds P only when the map took the death after the start; a death the map took first leaves P out of the ring | P in the ring: the next life aggroes P, the strike is refused `Dead` and `PlayerDied` drops it; P out of it: nothing | `a_death_a_stealth_or_a_wake_decides_the_new_lifes_ring_by_whether_the_map_took_it_before_the_start_test` |
//// | the map starts C's next life with a ring | every ring player is sighted and near, and one fight starts over those who are viewers: the first is the target, each other is named | `a_creature_started_with_a_ring_answers_each_viewer_then_aggroes_the_ring_players_it_has_as_viewers_in_one_step_test`, `a_ring_at_a_start_puts_every_ring_player_into_near_and_aggroes_the_viewers_in_one_fight_test` |
//// | a strike P's connection tells after its death (a `Died` proc's cast, a standing spell's tick) reaches C after `PlayerDied` | `StruckBy` adds P to the threat list: C keeps no list of the dead; C's first strike is refused `Dead` and releases it | `a_strike_told_after_the_players_death_threatens_the_creature_and_its_first_strike_is_refused_dead_test` |
//// | `PlayerDied` for a player on neither `near` nor the threat list (its `Unseen` came first, or the killing answer dropped it) | nothing | `player_died_for_a_player_neither_near_nor_on_the_list_changes_nothing_test` |
//// | C is Returning, or dead, when `PlayerDied` reaches it | Returning: P out of `near`, nothing sent; dead: the send is dropped, and the map's `inside` holds no dead player for C's next start | `a_near_player_told_player_died_is_not_aggroed_at_the_home_timer_and_one_approached_again_is_test` |
//// | P dies, wakes inside C's ring, and C takes the killing answer, `PlayerDied` and the wake's `Approached` | in that order: P is in `near` and, a viewer, aggroed; one that is no viewer is near and not threatened; the answer alone, or `PlayerDied` alone, drops P | `a_player_who_wakes_in_a_ring_after_its_killing_answer_and_death_is_near_and_aggroed_test` |
//// | the home timer fires | C stands at its spawn, Resting, at the health it first stood with, and aggroes the near players it sees | `at_home_the_creature_aggroes_the_near_players_test` |
//// | Charge start: the attack tick finds the target in reach, no round open, the attack is `Charged` | round Charging, 0x7ff of the spell, `StartTimer(CastEnds, cast time)`, no strike and no next attack tick; the tick's generation moves on | `a_charge_starts_with_its_cast_time_and_telegraph_test` |
//// | Charge start: the special has server-placed telegraph rows (flag 0x4000 or 0x1000) | the 0x7ff carries their entries at the creature's pose after it turned to its target | `the_specials_cast_start_carries_the_entries_of_its_server_placed_rows_test` |
//// | a viewer arrives while a charge with server-placed rows is open | it is sent the entries made at the cast's start, not ones made where the creature stands now | `a_viewer_arriving_mid_charge_gets_the_entries_of_the_cast_start_test` |
//// | CastEnds timer: a turret's charge has a row the client draws fixed, and the target moved since the start | the rectangle is the one the 0x7ff showed, not turned to the target | `a_turret_strikes_a_fixed_caster_row_from_the_pose_stored_at_the_start_test` |
//// | CastEnds timer: a turret's charge whose spell lacks propertyFlags 0x2, and the target walked round it | the rectangle stays at the aim it had at the cast's start | `a_turret_whose_spell_lacks_the_aim_bit_holds_its_aim_from_the_start_test` |
//// | CastEnds timer: a fixed row with a rotation | the hit is where the client draws the turned shape | `the_rotated_cone_of_52448_strikes_where_the_client_draws_it_test` |
//// | Charge start: a second attack tick finds the charge open | nothing: the tick it came from is of an old generation | `a_second_attack_tick_during_a_charge_starts_nothing_test`, `a_second_attack_tick_during_a_special_starts_nothing_test` |
//// | a special's go, a strike go too, is handled late | the next go's timer is armed for what is left of its due time, never below 0; a strike's deadline is 1,000 ms from the handling | `a_late_go_timer_arms_the_next_go_for_what_is_left_of_its_due_time_test` |
//// | a go's timer fires of an earlier generation, or after the round closed | it does nothing | `a_stale_go_timer_does_nothing_test` |
//// | a state takes hold between a special's gos | the cast breaks as a charge does, the cooldown stays spent | `a_state_between_gos_breaks_the_special_and_the_cooldown_stays_spent_test` |
//// | a special has several strike gos | each strike go strikes at its own phase, with the blows that name it; the 0x7f4 of each go is written when its entry is complete and every entry before it is written; the cast finishes after the last go's entry, and the hold counts from that close | `each_damage_go_strikes_at_its_phase_and_the_cast_finishes_after_the_last_go_test` |
//// | the strikes of two gos are open at once | each has its own deadline timer; the entries are written in go order, a late or missing answer holding the entries behind it until its answer or its deadline | `the_rounds_of_overlapping_hits_are_written_in_go_order_test` |
//// | a hit selects nobody, or its row is on a target that is gone | an empty entry in go order; the cast goes on | `a_hit_that_selects_nobody_is_an_empty_entry_and_the_cast_goes_on_test` |
//// | the hits of one cast have different shapes and blows | each strikes the fighters inside its own go's shapes, with the blows that name its go and the attack's crit and strikethrough | `each_hit_strikes_the_fighters_and_the_blows_that_name_its_go_test` |
//// | a hit kills a fighter | the next hit does not strike it; a kill that empties the threat list leashes inside the answer | `a_fighter_the_first_hit_killed_is_not_struck_by_the_second_test` |
//// | a state or a throw takes hold between hits | the pending go and each open deadline are cancelled, the open entries are written at once as they stand, then 0x7f9; the later timers and answers do nothing; a second state finds none | `a_state_between_hits_ends_the_rest_of_the_cast_and_closes_the_open_rounds_at_once_test` |
//// | a state takes hold between the hits of a guarded creature's cast | the viewer is sent the stun, the open entries' 0x7f4, the 0x7f9, then the guard's opening, once | `a_stun_between_hits_of_a_guarded_creatures_cast_opens_it_once_after_the_cast_is_closed_test` |
//// | death or the leash between hits | every timer of the cast is cancelled once; death sends the 0x7fe alone, the leash writes the open entries first; a late timer or answer does nothing | `death_and_the_leash_between_hits_cancel_every_timer_and_close_the_cast_once_test` |
//// | a viewer arrives between hits | it is sent the open cast and the 0x7f4 of the gos already written, with no target; the rest reaches it when it is written; none after a break | `a_viewer_arriving_between_hits_is_told_only_the_gos_already_written_test` |
//// | a go's timer or an answer comes again, or the last answer and a deadline cross | the other rounds are left alone and an entry is written once | `a_timer_or_an_answer_that_comes_again_leaves_the_other_rounds_alone_test` |
//// | death or the leash between a special's gos | the pending go's timer is cancelled and the cast finishes | `death_between_gos_ends_the_special_test`, `leash_between_gos_ends_the_special_test` |
//// | the target or another fighter moves, is named or leaves, a state that held it ends, or a kill retargets, in a hold, a cast or the strikes of a charged round | the creature starts no path | `a_creature_in_its_hold_neither_chases_nor_strikes_test`, `a_specials_cone_faces_its_target_test`, `no_path_starts_while_a_charged_round_strikes_or_holds_test` |
//// | a ready special whose reach the target is beyond | the creature closes to the special's reach, then casts it | `a_ready_special_closes_to_its_own_reach_test` |
//// | C dies, leaves or leashes with child casts open or waiting | each open cast is finished once, each waiting child is dropped, late timers and answers do nothing | `a_boss_that_dies_or_leashes_ends_every_child_and_starts_no_waiting_one_test`, `a_chain_ends_with_its_creature_test` |
//// | a state or a throw takes hold while the parent charges | the parent and every open child but a field are broken (0x7f9, 0x7fe) and no waiting child but a field is cast | `a_state_on_the_boss_breaks_its_charging_casts_and_drops_every_waiting_child_test`, `no_state_stops_a_field_a_cast_started_test`, `a_chain_ends_with_its_creature_test` |
//// | a state takes hold after the parent closed | a child with a cast bar is broken, one with none runs on; no waiting child but a field is cast | the same tests |
//// | a child that is no field falls due while C holds a state | it is never cast | the same tests |
//// | a state takes hold after the parent closed, the child that holds C waiting or charging | it is dropped or broken, the hold ends and C acts at its next tick | `a_stun_after_pin_closed_drops_or_breaks_big_bang_test` |
//// | a child's strike is never answered, or answered after its cast ended | the go leaves the player out at the deadline; the late answer and the old timer do nothing | `children_open_at_once_each_keep_their_own_timers_and_answers_test` |
//// | a viewer arrives during a child cast or a turn | it is sent the parent and each open child, and the turn with its start | `a_viewer_that_arrives_during_a_child_cast_or_a_turn_is_sent_it_test`, `a_viewer_who_comes_during_the_second_child_is_told_of_it_test` |
//// | the tick strikes: the creature has several auto-attacks | it strikes the first, then each next in turn, then the first again, each waiting the attack interval | `a_creature_strikes_its_auto_attacks_in_turn_test`, `each_auto_attack_waits_the_attack_interval_test` |
//// | the tick finds the attack refused by a state, or a special is cast between the auto-attacks | nothing is struck and the turn stays | `a_refused_auto_attack_does_not_advance_the_turn_test`, `a_special_between_autos_leaves_the_turn_unchanged_test` |
//// | a new fight begins | the turn is the first auto-attack | `a_new_fight_opens_with_the_lead_auto_attack_test` |
//// | the next auto-attack reaches farther than the first | the creature closes in to the next's reach | `the_next_alternates_reach_is_closed_in_on_test` |
//// | a round names an alternate's spell after the creature's values change | the attack is found among the alternates | `a_round_naming_an_alternates_spell_finds_its_attack_test` |
//// | a viewer arrives between a special's gos, or while its strikes are out | it is sent the open cast and the gos that went | `a_viewer_arriving_between_gos_gets_the_open_cast_and_the_gos_so_far_test` |
//// | a state or a throw takes hold before a field's first go | the field is broken (0x7f9, 0x7fe, `ChargeInterrupted`), its hold ends and the next tick starts after the interval; from the first go on nothing is broken | `a_stun_breaks_a_field_only_before_its_first_go_test` |
//// | C dies, leashes or loses its last target with a field open, its finish still to come too | the go or finish timer is cancelled and the cast finishes once | `a_field_ends_once_with_its_boss_test` |
//// | a field's strike is answered late, or its finish falls before the last answer | each go is written at its answer or deadline, in order, and the 0x7fe after the last | `a_field_waits_for_its_last_answer_before_its_finish_test` |
//// | a field is cast while another of the same spell lies | two rounds, two cast ids, each with its own timers | `two_fields_of_one_spell_pulse_side_by_side_test` |
//// | a viewer arrives after a field's last go and before its finish | it is sent the open cast and every go | `a_viewer_who_arrives_before_the_finish_sees_the_field_test` |
//// | Charge start: the guard holds the number `next_cast` offers | the round takes the next free id and `next_cast` moves past that id, so two charges in a row take different ids and a late answer to the first closes nothing of the second | `two_charges_under_a_held_guard_take_different_cast_ids_test` |
//// | CastEnds timer: it fires for the open charge | each fighter on the threat list inside the rectangle along the bearing to the target now gets a strike, and the strike deadline starts; none inside, the go (0x7f4) names no unit and 0x7fe follows | `at_its_end_the_charge_strikes_each_fighter_inside_its_rectangle_test`, `a_charge_faces_its_target_test`, `a_charge_with_nobody_inside_goes_with_no_target_test` |
//// | CastEnds timer: it fires for a charge that ended (a death or a leash) or of an old generation | it does nothing | `a_stale_cast_end_does_nothing_test` |
//// | a state takes hold during the charge | `CancelTimer(CastEnds)`, 0x7f9 (cast id, 11) and 0x7fe, the round closed, the next attack tick started, `ChargeInterrupted` | `a_state_that_takes_hold_during_the_charge_breaks_it_so_the_cast_end_strikes_no_one_test`, `a_stun_on_the_target_during_the_charge_breaks_it_and_the_next_attack_tick_starts_test`, `a_stun_during_the_charge_interrupts_it_and_opens_the_turret_test` |
//// | CastEnds timer: it fires after an interrupt | the round was closed and the generation moved on, so it does nothing | `a_cast_end_after_an_interrupt_is_stale_test` |
//// | a state takes hold after the go (the round is `Striking`) | nothing breaks: the strikes are out | `an_interrupt_after_the_go_opens_nothing_test` |
//// | a second state takes hold in the same round | the first state closed the round, so the second finds no charge: nothing more | `a_second_state_in_the_same_round_opens_nothing_more_test` |
//// | a state takes hold during a charge or a special | `ChargeInterrupted` names the charge's Spell4, which marks the first state of the strike that landed | `a_break_names_the_spell_of_the_charge_it_broke_test`, `the_first_state_a_strike_lands_in_a_charge_is_marked_with_the_charges_spell_test` |
//// | a second player's state takes hold in the same round | the state lands and carries no mark | `two_players_stunning_one_charge_mark_only_the_first_strike_the_creature_took_test` |
//// | armor stops the state, no round is open, the round is `Striking` or the creature rests | no charge breaks and nothing is marked | `a_state_that_breaks_no_charge_marks_nothing_test` |
//// | death or a leash in a charge | no `ChargeInterrupted`, no mark | `a_death_or_a_leash_in_a_charge_marks_no_answer_test` |
//// | CastEnds timer: a fighter was released during the charge | it is off the threat list, so it is not struck | `a_fighter_released_mid_charge_is_not_struck_test` |
//// | Strike to a fighter: its answer, the last one or the deadline | each answer joins the go as a round's does; the last answer or the deadline closes the round (0x7f4, 0x7fe), and the next attack tick starts | `the_struck_go_and_finish_follow_the_answers_test` |
//// | Death or leash during the charge: C is killed, or its last threat entry is released | `CancelTimer(CastEnds)` and 0x7fe for the charge, no 0x7f4, then the death or the release as without a charge; the later CastEnds does nothing | `death_during_a_charge_ends_it_test`, `leash_during_a_charge_ends_it_test` |
//// | a viewer arrives while the charge is open | its news holds the charge's 0x7ff, with its cast id, so its client takes the later 0x7f4 | `a_viewer_arriving_mid_charge_gets_the_open_cast_test` |
//// | a viewer arrives while the charge is open and the threat list's top entry changed since it began | its 0x908 names the top entry, its 0x7ff the cast's own target and the entries of the start | `a_viewer_arriving_mid_charge_is_told_the_casts_own_target_test` |
//// | Charge start: the special has a row placed on its target | the 0x7ff names the target as primary target and carries its initial position and telegraph position with the role bit 2 | `a_charge_on_a_target_row_opens_with_the_target_in_its_0x7ff_test` |
//// | CastEnds timer: a target row the client draws fixed (`FixedAtTarget`), and the target moved since the start | the circle is the one the 0x7ff showed, around where the target stood | `a_fixed_target_row_strikes_around_where_the_target_stood_at_the_start_test` |
//// | CastEnds timer: a target row the client draws on its target (`FollowsTarget`) | the area is around where the cast's target stands now, turned by its facing | `a_client_placed_target_row_strikes_around_the_cast_targets_place_at_the_strike_test`, `a_cone_on_the_target_turns_with_the_targets_facing_test` |
//// | CastEnds timer: a target row, and the 0x908 target changed since the start | the area is around the cast's target, not the 0x908 target | `a_target_row_uses_the_cast_target_not_the_0x908_target_of_the_moment_test` |
//// | CastEnds timer: the cast's target died or left the ring, and is still a viewer | the row follows the body or the unit, or stays at its stored place, and strikes the fighters in it | `a_target_row_strikes_while_its_cast_target_is_in_the_world_test` |
//// | CastEnds timer: the cast's target is no longer a viewer (`Unseen`) | a row on it, following or fixed, strikes nobody and the cast finishes as an empty strike does | `a_target_row_strikes_while_its_cast_target_is_in_the_world_test` |
//// | a creature that cannot move: its target is out of reach, or beyond the leash range from home | out of reach: no 0x638, it keeps its place; beyond the leash range: the release as the leash does, with no walk, to Resting | `a_turret_never_chases_or_walks_home_test`, `a_turret_leashes_in_place_when_its_target_is_beyond_its_leash_range_test`, `a_creature_placed_as_part_of_a_map_object_does_not_chase_a_target_that_leaves_its_reach_test`, `a_creature_placed_as_part_of_a_map_object_leaves_combat_without_a_walk_home_test`, `a_creature_placed_as_part_of_a_map_object_leaves_combat_in_place_when_its_target_is_beyond_its_leash_range_test` |
//// | `Thrown` reaches a creature that is dead, Returning, cannot move (a Turret, or a creature placed as part of a map object) or does not run (run speed 0) | the fight drops it: no path, no timer, no news | `a_turret_is_not_thrown_test`, `a_creature_placed_as_part_of_a_map_object_is_not_moved_by_a_forced_move_test`, `a_throw_at_a_dead_or_returning_creature_is_dropped_test` |
//// | `Thrown` reaches a creature that runs, Fighting or Resting | the path is `Timed` from where it is, `FlightEnds` starts, the viewers are sent one 0x638; an open charge breaks as `held` does, unless the throw moves the creature nowhere | `a_thrown_creature_sends_its_viewers_the_flight_once_test`, `a_throw_breaks_an_open_charge_test`, `a_throw_that_moves_the_creature_nowhere_leaves_an_open_charge_test` |
//// | `Thrown` reaches a creature already in flight | the new path starts from where the first had reached, the old `FlightEnds` is cancelled and a new one starts | `a_second_throw_mid_flight_starts_from_where_the_first_had_reached_test` |
//// | an attack tick fires in flight | no round starts: the creature does not attack or chase until it lands | `a_thrown_creature_does_not_chase_or_attack_until_it_lands_test` |
//// | `FlightEnds` fires of the flight's generation | the creature stands at the last point with no news and chases again from there, unless a state holds it | `a_bare_throw_resumes_the_chase_from_the_landing_test`, `a_flight_ending_while_a_state_holds_does_not_resume_test` |
//// | `FlightEnds` fires of an older generation | nothing | `a_stale_flight_end_does_nothing_test` |
//// | a state takes hold in flight | the run stops only for a path that is `Running`; a `Timed` flight is kept and finishes | `a_state_landing_mid_flight_lets_the_flight_finish_test` |
//// | the last state ends in flight | the creature acts again at `FlightEnds`, not before | `a_state_ending_mid_flight_does_not_resume_until_the_landing_test` |
//// | the leash fires in flight | the creature is `Returning` and sends no walk: the flight finishes and `FlightEnds` starts the walk home from the landing | `a_leash_in_flight_walks_home_from_the_landing_test` |
//// | the creature dies in flight | `CancelTimer(FlightEnds)`, the path is kept and no kind 2 is sent: the corpse lies at the landing | `a_creature_killed_mid_flight_lies_at_the_landing_test` |
//// | a creature is killed or despawned while it keeps facing its target, walks home, charges or flies | a kind 14 at the facing it had, which no later turn changes; in flight the corpse flies on at that yaw | `a_killed_or_despawned_creature_is_turned_where_it_faces_and_stops_following_test`, `a_creature_that_dies_walking_home_or_in_a_charge_or_in_flight_freezes_the_facing_it_had_test` |
//// | a Stun ends while a Root holds the creature, or the guard opens as a Root breaks a charge | `Reconsidered`: it turns to its target again or stands as it faces, and starts no path | `a_stun_ending_while_a_root_holds_turns_the_creature_again_and_starts_no_path_test`, `a_root_that_breaks_a_charge_leaves_the_creature_standing_as_the_opened_guard_holds_it_test` |
//// | the walk home stops where it stands, or starts again after a state | the arrival timer of the stopped walk is cancelled, and the walk that follows has a new arrival timer | `a_walk_home_after_a_leash_in_a_state_starts_one_fresh_arrival_timer_test` |
//// | the walk home ends with a player near | the spawn's facing, then the new fight's turn | `a_creature_that_walks_home_and_finds_a_player_near_turns_to_the_spawn_before_it_turns_to_the_player_test` |
//// | a chase path is built, or its speed changes while the creature fights | `CancelTimer(ChaseArrival)` then `StartTimer(ChaseArrival)` for the path's end, so the creature's shell never starts a timer whose id runs | `a_chase_path_cancels_and_restarts_the_arrival_timer_for_the_paths_end_test` |
//// | `ChaseArrival` fires while the creature fights along a running path | the viewers are sent `CreaturePlaced` at the path's end, which ends the walk animation the path's frame started (kind 11 and kind 24); the state does not change | `the_arrival_timer_sends_the_creature_placed_where_the_chase_ends_test` |
//// | `ChaseArrival` fires after a stand, a flight, a walk home or a death replaced the path | nothing | `the_arrival_timer_of_a_path_that_is_no_longer_run_sends_nothing_test` |
//// | `HomeArrival` fires of the walk's generation | `CreaturePlaced` at the spawn when the walk is a running path, then the spawn's facing and the aggro | `the_walk_home_arrival_sends_the_creature_placed_at_home_before_the_turn_test` |
//// | a special's go has a move of the creature itself | the go's strikes are picked from where the creature stands, its 0x7f4 goes out, then the move's path: measured from the cast's own target by its newest sighting at the go, drawn from the cast id and the go index, clipped at the leash circle; the cast stays open and the next go strikes from where the creature is then | `a_self_move_flies_the_creature_as_its_row_says_test`, `a_random_self_move_goes_the_way_its_cast_and_go_draw_test`, `the_moving_gos_strikes_are_picked_from_where_the_creature_stood_test`, `a_self_move_leaves_its_charge_open_and_the_next_go_strikes_from_where_it_carried_the_creature_test`, `a_go_with_a_move_and_no_strike_still_moves_the_creature_test`, `an_open_self_moving_cast_is_interrupted_as_the_table_says_test` |
//// | the cast's target walked, is no longer the 0x908 target, died or left the world before a moving go | the move is measured from where that unit stands now, the body too; once it is no viewer the creature does not move and the gos go on | `a_self_move_aims_at_the_casts_own_target_where_it_stands_at_the_go_test` |
//// | a moving go's 0x7f4 is written later, on an answer or a deadline | it names the place the creature had at the go | `a_moving_gos_message_carries_the_place_at_the_go_test` |
//// | a moving go is due while the creature is in the flight of an earlier one | the new path starts from where it has got to, and the earlier `FlightEnds` is cancelled | `a_second_self_move_in_flight_replaces_the_first_and_its_landing_timer_is_stale_test` |
//// | the cast's end and the flight's end are due at one moment | either order ends the same | `a_cast_end_and_a_landing_at_one_moment_end_the_same_in_either_order_test` |
//// | the cast closes while the creature is in its own flight | no chase or attack until the landing | `a_creature_does_not_chase_or_attack_in_its_own_flight_and_chases_from_the_landing_test` |
//// | a chase starts | the turn goes out before the path | `a_chase_sends_the_turn_before_the_path_test` |
//// | a viewer arrives in flight | it is sent the rest of the path from where the creature is now | `an_arriving_viewer_mid_flight_is_sent_the_rest_of_the_path_test` |

import genesis_prime/data/gap
import genesis_prime/data/table/id.{type Spell4Id}
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/start_place.{type Facing, type Place}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/step/step.{type Address, type RingMember}
import genesis_prime/shared/combat/area.{type Inside, type Row}
import genesis_prime/shared/combat/forced_move
import genesis_prime/shared/combat/hit.{type Offence}
import genesis_prime/shared/combat/kill_share
import genesis_prime/shared/combat/strike_tell.{
  type Answered, type Fight as Told, type Key, Attacks, CreatureStriker,
  Released, Threatened,
}
import genesis_prime/shared/creature/creature_combat.{
  type Attack, type Special, Charged, InCone, Instant, TargetAlone,
}
import genesis_prime/shared/creature/creature_ground_path.{type Height}
import genesis_prime/shared/creature/creature_path.{
  type Circle, type Path, Circle, Routed, Running, Standing, Timed,
}
import genesis_prime/shared/creature/creature_route_book
import genesis_prime/shared/creature/creature_route_phase
import genesis_prime/shared/creature/creature_turn.{type Face, Fixed}
import genesis_prime/shared/creature/field_unit.{type FieldUnit}
import genesis_prime/shared/quest/prerequisite
import genesis_prime/shared/spell/crowd_control
import genesis_prime/shared/spell/telegraph_entries
import genesis_prime/shared/unit/sight
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{type News}
import genesis_prime/unit/cast/frame as cast_frame
import genesis_prime/unit/cast/state as cast_state
import genesis_prime/unit/creature/creature_life
import gleam/bool
import gleam/dict.{type Dict}
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
import gleam/result
import gleam/set.{type Set}

/// What the creature fights with: its unit and address, the place of its spawn,
/// which is home and the leash circle's centre, its attack and alternates, the time between its
/// attack ticks and the run's game numbers, which are fixed for its life; what its held
/// crowd-control states stop it doing now, which the creature's rule gives each step
/// (genesis_prime/unit/creature/creature_control); and the ids of the guard's live casts
/// (`creature_guard.live_casts`), which its casts take no id of (`cast_state.mint`). An opened
/// creature (genesis_prime/unit/creature/creature_guard `opened`) is stopped in all three.
/// - `still`: it holds a state that stops its run (genesis_prime/shared/spell/crowd_control
///   `stopping_mask`), so `chase` starts no path, `leash` starts no walk and a state that
///   takes hold stands it where it is.
/// - `attack_refused`: it holds a state its attack spell's caster conditions mask, or a
///   Stun, Knockdown or Knockback, so `ticked` starts no strike of an instant attack.
/// - `holds_a_state`: it holds any state, so `ticked` starts no charge (though the client's conditions for the charge spells mask nothing) and a state that takes hold during a charge breaks it.
/// - `can_move`: the creature may move (`creature_unit_type.can_move`); one that may not never
///   chases or walks home.
/// - `alternates`: the auto-attacks it strikes with after `attack` in turn, in the order its kind
///   lists them (`creature_combat.Combat.alternates`); empty for a creature with one auto-attack.
/// - `specials`: the spells it casts besides its auto-attacks, in the order its kind lists them
///   (`creature_combat.Combat.specials`). A creature that holds any state casts none of them
///   (`holds_a_state`), which covers every state a special's caster conditions name.
/// - `health` and `max_health`: its health as this message finds it and its maximum, which a
///   special's health window is read against (`chosen`).
/// - `turn_held`: it holds a Stun, Knockdown or Knockback, or is opened: it stands facing as
///   it did and does not turn to its target until that ends (a server's choice, a guess: the
///   client holds no rule for turning under a state; a Root and the other run-stopping states
///   leave it turning, since they only stop its run).
/// - `fights`: the creature takes part in combat (`creature_combat.Combat.fights`); one that does
///   not starts no fight, whoever approaches or strikes it (a prop, Jabbit or Splorg that never
///   strikes is one, and a player may still kill it).
/// - `ground`: the height of the ground of the creature's world, which its chase and its walk home follow
///   (genesis_prime/shared/creature/creature_ground_path); none keeps their straight lines.
/// - `patrols`: its spawn has a route (genesis_prime/shared/creature/creature_route), so its leash circle is
///   centred where it was first hit and not at `home` (`State.leash_centre`); every other creature leashes
///   around `home`, but an event's attacker of defended units, which leashes around the first
///   unit it was given.
/// An attack that is `Charged` is a charge.
pub type Fighter {
  Fighter(
    unit_id: Int,
    address: Address,
    can_move: Bool,
    home: Place,
    attack: Attack,
    alternates: List(Attack),
    interval_ms: Int,
    numbers: GameNumbers,
    still: Bool,
    attack_refused: Bool,
    holds_a_state: Bool,
    guard_casts: List(Int),
    hit_radius: Float,
    specials: List(Special),
    health: Int,
    max_health: Int,
    turn_held: Bool,
    fights: Bool,
    /// It keeps who hit it though it starts no fight, as a plant does.
    keeps_hits: Bool,
    patrols: Bool,
    ground: Option(Height),
  )
}

/// Where a standing creature is in a fight. Whether it is alive is creature_life's
/// (genesis_prime/unit/creature/creature_life): a creature that dies leaves its fight
/// and rests where it fell until its respawn.
pub type Status {
  /// Fighting no one: a viewer's `Approached` or a strike starts a fight.
  Resting
  /// On a fight: its threat list, never empty, the target it last named, the
  /// strike round it waits on, the generation of its attack tick and the hold it stands in
  /// (it ends with the tick it names, and with the fight). `children` are the open rounds of
  /// the child casts its casts started and of the fields it cast itself, which have no parent,
  /// `waiting` the child casts not due yet, and `under` the monotonic
  /// time until which a unit a go selected stays under a spell (`Attack.holds_ms`), by its
  /// address and the Spell4 id.
  Fighting(
    threat: Dict(UnitAddress, Threat),
    target: UnitAddress,
    round: Option(Round),
    tick: Int,
    hold: Option(Hold),
    children: List(Round),
    waiting: List(Waiting),
    under: Dict(#(UnitAddress, Int), Int),
  )
  /// Walking home after a leash, taking no strike, until its home timer of this
  /// generation fires.
  Returning(home: Int)
}

/// One entry of the threat list: the player's unit and its threat; the player is named
/// by the unit address that keys the list.
pub type Threat {
  Threat(unit_id: Int, amount: Float)
}

/// One open cast of the creature: the number of its cast (`cast_state.cast_id`, the 0x7ff,
/// 0x7f4 and 0x7fe of the round name it), the Spell4 it casts and, for a child, the casts
/// above it, the first one first and its parent last (the attack of the round is
/// found by these ids in the fighter each time, `round_attack`, so a property change between
/// gos works the strike out again), what
/// the cast fixed when it started, how far it has got, the gos it has reached whose 0x7f4 is
/// not written yet, and the units the go of each phase selected, on which a later go of that
/// phase and the children of the go fall. `hold_dropped`: the child that held the creature was
/// lost while the round was open, so no `Hold` follows its close (`ticking_again`).
pub type Round {
  Round(
    cast_id: Int,
    spell4_id: Spell4Id,
    ancestors: List(Ancestor),
    start: Start,
    stage: Stage,
    go_rounds: List(GoRound),
    selected: Dict(Int, List(UnitAddress)),
    hold_dropped: Bool,
  )
}

/// A child cast that is not due yet: the generation of the `CastEnds` timer it waits for, the
/// casts above it (`Round.ancestors`), its own Spell4, and what it is cast on.
pub type Waiting {
  Waiting(
    ends: Int,
    ancestors: List(Ancestor),
    spell4_id: Spell4Id,
    on: ChildTarget,
  )
}

/// A cast above a child: its number, which tells it from an earlier cast of the same spell
/// whose child still runs, and its Spell4.
pub type Ancestor {
  Ancestor(cast_id: Int, spell4_id: Spell4Id)
}

/// What a child is cast on.
pub type ChildTarget {
  /// The creature itself.
  OnCreature
  /// A unit, where it is when the child is cast; nothing is cast once it is off the threat
  /// list or out of sight.
  OnUnit(unit: UnitAddress)
  /// Where the parent's picture lies. A field with a unit of its own needs nobody there by then.
  AtPicture(cast_target: CastTarget)
}

/// One go of a round that was reached and not yet written (0x7f4), in go order: the go's
/// index in the attack's gos, which its strikes' keys name, the phase its 0x7f4 carries,
/// where the
/// creature stood at the go, which its 0x7f4 names however late it is written (a guess), what it
/// still awaits (`Awaiting`) and what the answers struck so far. An entry is complete when it awaits
/// nothing (no strike, a strike that struck nobody, every answer in, or its deadline passed);
/// it is written when it is complete and every entry before it is written.
pub type GoRound {
  GoRound(
    index: Int,
    phase: Int,
    place: Place,
    awaiting: Awaiting,
    struck: List(cast_state.Struck),
    states: List(StatesTold),
  )
}

/// The instance ids of the states one strike of a go carried, and the address it went to:
/// kept from the strike's sending until its go is written, whether the answer came or not, so
/// a round that ends with no go naming them can end them on the struck unit (`unlisted_of`).
pub type StatesTold {
  StatesTold(key: Key, to: UnitAddress, instance_ids: List(Int))
}

/// The strikes of a go not answered yet. `Pending` holds the generation of the go's
/// `StrikeDeadline` timer with the key of each strike not answered, each with the address it
/// went to. It is built only by `pending` and `without_answer`, which give
/// `Complete` for no key, so a go never awaits an answer with no deadline to end the wait, and
/// a deadline is never held for a go that awaits nothing.
pub type Awaiting {
  Complete
  Pending(deadline: Int, keys: Dict(Key, UnitAddress))
}

/// The go awaits the strikes of `keys` until its `StrikeDeadline` of `deadline`; no key is
/// `Complete`.
fn pending(
  deadline deadline: Int,
  keys keys: Dict(Key, UnitAddress),
) -> Awaiting {
  use <- bool.guard(when: dict.is_empty(keys), return: Complete)
  Pending(deadline:, keys:)
}

/// `awaiting` after the answer of `key`: `Complete` when it was the last one awaited.
fn without_answer(awaiting awaiting: Awaiting, key key: Key) -> Awaiting {
  case awaiting {
    Complete -> Complete
    Pending(deadline:, keys:) ->
      pending(deadline:, keys: dict.delete(keys, key))
  }
}

/// What a cast fixed when it started: the creature's pose, which is its facing after it turned
/// to its target (a creature that cannot move: the aim toward its 0x908 target), the unit the
/// cast is on (none for an attack with no cast time), and the entries its 0x7ff carried. A row
/// the client draws where the 0x7ff put it keeps its hit at the pose it names, and a viewer
/// that arrives later is sent the same cast target and entries.
pub type Start {
  Start(
    aim: area.Pose,
    target: Option(CastTarget),
    opening: telegraph_entries.Opening,
  )
}

/// What a charge is cast on, which the 0x7ff names as its primary target and the client
/// draws a client-placed target row on (`opcode.0x7ff`, `0x140546e60.placement_branches`):
/// a unit id and a place, fixed when the cast began, which the entries are made from and a
/// fixed row is struck around. The 0x908 target of a later moment does not change it.
pub type CastTarget {
  /// The player the creature had as its target then, by its address.
  CastUnit(placed: telegraph_entries.Placed, unit: UnitAddress)
  /// A field's spot, where its target stood: the id is the field's own unit's.
  CastSpot(placed: telegraph_entries.Placed, unit: FieldUnit)
}

/// Where a round stands. An attack with no cast time starts at `Striking` with one entry
/// awaiting its answer; a charge is `Charging` while a go is still to come, then `Striking`:
/// every go has been reached and the entries still open are all that is left. A field whose
/// channel ends after its last pulse (`creature_combat.Field`) is `Finishing` between the two.
pub type Stage {
  /// The cast is under way: the generation of the `CastEnds` timer of the go it waits for, the
  /// index of that go in the attack's `Charged.gos` (the phase its 0x7f4 carries), and the
  /// monotonic time the cast started. A go is due `started_ms + at_ms`, and its timer is
  /// armed for `max(0, due - now_ms)`, so a late timer does not push the later gos. A state
  /// that takes hold while it lasts breaks it (`held`), but a field only before its first go.
  Charging(ends: Int, go: Int, started_ms: Int)
  /// Every go is reached and the finish timer, of generation `ends`, is still to fire.
  Finishing(ends: Int)
  /// Every go is reached. The round closes (0x7fe) when its last entry is written.
  Striking
}

/// The newest place the creature knows a unit's player at, with the move
/// sequence number it came with, and the hit radius of the player's race
/// (genesis_prime/shared/combat/hit_radius), which a charge's rectangle counts the player by.
pub type Sighting {
  Sighting(unit_id: Int, place: Place, seq: Int, hit_radius: Float)
}

/// A creature's fight: its status, where it stands or runs (kept apart from the
/// status, and still where it fell while it lies dead), the players inside its
/// ring (from `Approached` and `Withdrew`), the newest place of each player it
/// heard of, the number of its next cast, the next timer generation, a throw it is in,
/// and when each special may be cast again (`ready_at`: a Spell4 id to the monotonic time;
/// absent means ready; `start_fight` sets each special's to its first time),
/// and how many auto-attacks it has struck with this fight (`autos_struck`: the next auto-attack
/// is `attack` and `alternates` at that count's remainder; zero from `start_fight`, so every
/// fight opens with the lead), `turn`, what its viewers' clients hold its rotation to
/// (genesis_prime/shared/creature/creature_turn): the facing of its spawn until the fight turns it,
/// and `facing`, the facing its viewers' clients showed it at the end of the last input: the
/// one it keeps when the unit it faces stands on its own ground point (`facing_of`), and
/// `hits`, the players that hit the creature in this fight, in the order of each one's first
/// blow (genesis_prime/shared/combat/kill_share). The first is the tagger, told to the viewers
/// in 0x93e with its group: it is set by the first strike that leaves the creature fighting, by
/// the first that lands on a plant (`Fighter.keeps_hits`), or by the blow that kills it (`LastBlow`), told again when a later strike of the first hitter
/// names another group, cleared with the whole list by the leash and a despawn, and kept by a
/// kill (the corpse keeps its tag, so a viewer that comes later is created with it). A later
/// hitter the creature stops seeing leaves the list, and the first one is marked away until it
/// strikes again; a death drops nobody. A fight a walk-in started has no hit until a strike
/// lands, and a strike its player's connection tells after the player's death
/// (`StruckBy.striker_dead`) adds none.
pub opaque type State {
  State(
    status: Status,
    path: Path,
    near: Set(UnitAddress),
    sightings: Dict(UnitAddress, Sighting),
    next_cast: Int,
    /// How many states the creature has told in its strikes: the count of the next instance
    /// id (`controls_of`).
    controls_told: Int,
    next_generation: Int,
    flight: Option(Flight),
    ready_at: Dict(Int, Int),
    autos_struck: Int,
    turn: Face,
    facing: Facing,
    leash_centre: Place,
    hits: List(kill_share.Hit),
    entries: Dict(UnitAddress, Option(Int)),
    route: Option(KeptRoute),
    aim: Option(creature_path.Rejoining),
  )
}

/// The route a creature walked before its fight took it off, which the walk back runs to: the key and the clock
/// (`base_ms`) of its `Routed` path, kept for the creature's life.
pub type KeptRoute {
  KeptRoute(key: creature_route_book.RouteKey, base_ms: Int)
}

/// A creature standing still after a special (`Charged.hold_ms`, from the strike's
/// NpcExecutionDelay rows, a server choice) or for the cast time of its field: the generation of the `AttackTick` that ends it
/// and the monotonic time that tick is due. While it lasts the creature starts no path
/// (`chase`, whether a target moved, a new target was named, `ControlEnded` or `SpeedChanged`
/// asked) and starts no cast, since the tick is its only driver; a field it cast pulses on. The creature
/// already stands: its path was turned in place when the cast began (`turned_to_face`) and
/// `chase` starts none while a charge is open or its strikes are out (`casting_or_holding`). The tick that ends it clears it; so do the
/// leash, a death and a new fight, by leaving `Fighting`.
pub type Hold {
  Hold(ends: Int, until_ms: Int)
}

/// A throw the creature is in (genesis_prime/shared/combat/forced_move): the generation of its
/// `FlightEnds` timer and the monotonic time the path's last point is reached.
pub type Flight {
  Flight(ends: Int, until_ms: Int)
}

/// What the creature's rule turns its messages and timers into for the fight.
pub type Input {
  /// The map: the player `member` entered the creature's ring at its
  /// place of its move, with the hit radius of its race. A creature that patrols is sent it on every
  /// event of a player inside the gate around its route (genesis_prime/map/map), so it may repeat for one
  /// player; the sighting takes the newest seq, and `aggro` keeps only the players within the aggro range
  /// of where the creature is.
  Approached(member: RingMember)
  /// The route's timer restarted the walk: `path` is the same route with the passes counted again. The
  /// entries held are of the walk that ended and are dropped.
  Restarted(path: Path)
  /// The map: a dungeon's event has the creature go along `path`, or stand where it is told. A
  /// creature at rest takes it, faces as the path ends and its viewers are sent the rest of it;
  /// one that fights, walks home or lies dead drops it.
  Led(path: Path)
  /// The notice timer fired (`creature.notice_timer`), or a viewer arrived (`creature.Seen`, which gives
  /// the check an input of its own). It carries no news: the check after every input finds the player
  /// the route has brought in range.
  NoticeDue
  /// The map: the player of `by` left the creature's ring.
  Withdrew(by: UnitAddress)
  /// The map: the player of `by` died. It leaves `near` and the threat list.
  PlayerDied(by: UnitAddress)
  /// The player of `by`, on the threat list, moved to `place`
  /// of move `seq`; its race's hit radius is `hit_radius`.
  TargetMoved(by: UnitAddress, place: Place, seq: Int, hit_radius: Float)
  /// A player's strike landed on the creature for `threat`
  /// (`threat_of`), from `place` of move `seq`; its race's hit radius is `hit_radius`;
  /// `group_id` is the group the player struck in (0 for none) and `striker_dead` is whether
  /// the player was dead as it told the strike.
  StruckBy(
    by: UnitAddress,
    unit_id: Int,
    group_id: Int,
    place: Place,
    seq: Int,
    hit_radius: Float,
    striker_dead: Bool,
    threat: Float,
  )
  /// The map: the player of `by` no longer sees the creature.
  Unseen(by: UnitAddress)
  /// The player's answer to the creature's strike.
  StrikeAnswered(answered: Answered)
  /// One of the fight's timers fired.
  TimerFired(timer: Timer)
  /// creature_life: a player's strike or press is about to kill the creature. That player joins
  /// the hits whatever it is to the creature (no viewer of it, dead, or a creature that does not
  /// fight), so a kill by a player has an owner. Told before `Killed`.
  LastBlow(hit: kill_share.Hit)
  /// creature_life: a strike or a press killed the creature.
  Killed
  /// creature_life: a DespawnUnit effect removed the creature from the field. The fight ends
  /// as it does at a death (`Killed`): a path stops, a charge ends, each threat entry is erased
  /// (0x90a 0), each threatened player is `Released`.
  Despawned
  /// The map's start of this life carries the players in the creature's ring
  /// (`CreatureStart.ring`): each is sighted and enters `near`, and one fight starts over
  /// those who are viewers (`aggro`).
  RingAtStart(members: List(RingMember))
  /// creature_control: a state took hold of the creature while it lives. An open charge
  /// breaks; a path it runs stops where it stands (0x638 of kind 2 for its viewers, as at a
  /// death) when its states stop its run (`Fighter.still`).
  Controlled
  /// creature_control: the last state that stopped the creature's run ended. It acts again
  /// from where it stands: a fight chases its target and goes on; a creature that was to walk home
  /// when a state held it starts the walk.
  ControlEnded
  /// creature: a property modifier changed the creature's run speed
  /// (`fighter.attack.run_speed`). A path it runs at another speed is run on from where
  /// the creature stands at the new speed, to the same end. A speed not above 0 stops the
  /// run where the creature stands; a creature that stands starts again when its speed is
  /// above 0 and no state holds it (a fight chases; a walk home away from home goes on,
  /// with its home timer; `ControlEnded` starts them when a state holds the creature).
  SpeedChanged
  /// creature: a ForcedMove effect of a player's cast reaches the creature
  /// (genesis_prime/shared/combat/forced_move `Throw`): the move the row asks for, the two
  /// fractions the caster's connection drew, and the unit it is measured from. A creature
  /// that is walking home, or does not run, takes no throw. Else it takes the path the move
  /// builds from where it is, the viewers are sent it, and `FlightEnds` ends the flight.
  /// A throw breaks an open charge as a held state does.
  Thrown(throw: forced_move.Throw)
  /// creature: whether the creature may turn (`Fighter.turn_held`) changed with no other change
  /// to the fight, as a state ended while another still holds the creature, or the guard opened
  /// or closed. It turns, or stands, as the fight now wants and does nothing else.
  Reconsidered
}

/// The fight's timers, each of the generation it was started with: a timer of a
/// generation the fight no longer waits on (a round that closed, a tick of a fight
/// that ended) does nothing when it fires.
pub type Timer {
  /// Every `interval_ms` while Fighting: strike when the target is in reach, else
  /// chase or leash.
  AttackTick(generation: Int)
  /// The strike round's deadline (genesis_prime/shared/combat/strike_tell `deadline_ms`).
  StrikeDeadline(generation: Int)
  /// The walk home is run.
  HomeArrival(generation: Int)
  /// A go of the charge is due (`Charged.gos`, counted from the 0x7ff): a go that strikes
  /// sends the strikes, any other sends its 0x7f4 and arms the next go. Also the finish of a
  /// field whose channel ends after its last go (`Finishing`).
  CastEnds(generation: Int)
  /// The thrown creature's path is run: it stands at the path's last point, and acts
  /// again unless a state holds it.
  FlightEnds(generation: Int)
  /// The chase path is run: the viewers are told the creature stands at its end, which stops the
  /// walk animation the path's frame started. A creature has one chase path at a time, so the
  /// timer has no generation; it does nothing unless the creature is Fighting with a running path.
  ChaseArrival
}

/// What the fight asks the creature's rule to do, in order.
pub type Effect {
  /// News of the creature's own unit for each viewer.
  ToViewers(news: News)
  /// A tell to the player of the unit `to`, who is in the fight.
  ToPlayer(to: UnitAddress, told: Told)
  /// The creature stands at the health it first stood with again: creature_life
  /// restores it and each viewer is sent its 0x937.
  RestoreHealth
  /// A crowd-control state broke the open charge `cast_id` of the Spell4 `spell4_id`: its
  /// `CancelTimer(CastEnds)`, the 0x7f9 of result 11 and the 0x7fe are in the effects before
  /// it, and the creature's rule tells the guard (`creature_guard.Interrupted`), which opens
  /// the creature, and marks the first state of the strike that landed
  /// (`strike_tell.ControlLanded.interrupted`) with the Spell4.
  ChargeInterrupted(cast_id: Int, spell4_id: Spell4Id)
  StartTimer(timer: Timer, after_ms: Int)
  CancelTimer(timer: Timer)
}

/// A creature resting at its spawn, with no one near.
pub fn new(home home: Place) -> State {
  State(
    status: Resting,
    path: Standing(at: home),
    near: set.new(),
    sightings: dict.new(),
    next_cast: 1,
    controls_told: 0,
    next_generation: 1,
    flight: None,
    ready_at: dict.new(),
    autos_struck: 0,
    turn: Fixed(facing: start_place.facing(home)),
    facing: start_place.facing(home),
    leash_centre: home,
    hits: [],
    entries: dict.new(),
    route: None,
    aim: None,
  )
}

/// A creature that walks `path` from its start: a resting creature at its spawn whose path is the route it
/// walks (`creature_path.Routed`), or standing when `path` is.
pub fn on_path(home home: Place, path path: Path) -> State {
  State(..new(home:), path:, route: case path {
    Routed(key:, base_ms:, ..) -> Some(KeptRoute(key:, base_ms:))
    _ -> None
  })
}

/// The creature's path, for the creature's rule (the route's timer follows it) and a test.
pub fn path_of(state state: State) -> Path {
  state.path
}

/// The players that hit the creature in this fight, in the order of each one's first blow.
pub fn hits_of(state state: State) -> List(kill_share.Hit) {
  state.hits
}

/// The group of the player that tagged the creature, 0 for none.
pub fn tag_group_of(state state: State) -> Int {
  case state.hits {
    [first, ..] -> first.group_id
    [] -> 0
  }
}

/// The unit id of the player that tagged the creature, 0 for none.
pub fn tagger_of(state state: State) -> Int {
  case state.hits {
    [first, ..] -> first.unit_id
    [] -> 0
  }
}

/// The monotonic time the creature next has a player within the aggro range of the place it walks to, for the creature's
/// rule to arm its notice timer at, or none when it has none to wait for (a creature that does not rest, is dead or does not walk a
/// route, or no player whose entry is held). It is always after `now_ms`: an entry that is not is searched again
/// by the check after every input.
pub fn notice_due(
  state state: State,
  fighter fighter: Fighter,
  viewers viewers: Set(UnitAddress),
  alive alive: Bool,
  now_ms now_ms: Int,
) -> Option(Int) {
  case noticing(state:, fighter:, alive:) {
    False -> None
    True ->
      dict.fold(state.entries, None, fn(earliest, player, entry) {
        case entry {
          Some(due) ->
            case
              due > now_ms
              && set.contains(state.near, player)
              && set.contains(viewers, player)
            {
              True -> Some(int.min(due, option.unwrap(earliest, due)))
              False -> earliest
            }
          None -> earliest
        }
      })
  }
}

/// Whether the creature looks for a player its route brings it to: it rests, stands, walks a route, fights
/// and patrols.
fn noticing(
  state state: State,
  fighter fighter: Fighter,
  alive alive: Bool,
) -> Bool {
  case state.status, state.path {
    Resting, Routed(..) -> alive && fighter.fights && fighter.patrols
    Resting, _ | Fighting(..), _ | Returning(..), _ -> False
  }
}

/// The next entry of each player the creature holds an entry for, by monotonic time, for a test.
pub fn entries(state state: State) -> Dict(UnitAddress, Option(Int)) {
  state.entries
}

/// The centre of the creature's leash circle now, for a test: where it was first hit while it fights, else
/// its spawn.
pub fn leash_centre(state state: State) -> Place {
  state.leash_centre
}

/// One input of the fight in, the new state and the effects out. `viewers` are the
/// creature's viewers now, each by its unit address, `alive` whether
/// creature_life holds it standing, and `now_ms` the monotonic time of the input.
/// A player's strike or move of an address that is not a viewer is of a unit that ended
/// (its sight ended, or it left and joined again): it starts and moves nothing.
pub fn step(
  state state: State,
  fighter fighter: Fighter,
  viewers viewers: Set(UnitAddress),
  alive alive: Bool,
  input input: Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, effects) =
    stepped(
      state: shown_facing(state:, now_ms:),
      fighter:,
      viewers:,
      alive:,
      input:,
      now_ms:,
    )
  let #(state, noticed) = notice(state:, fighter:, viewers:, alive:, now_ms:)
  let #(state, turned) = faced(state:, fighter:, now_ms:)
  #(shown_facing(state:, now_ms:), list.flatten([effects, noticed, turned]))
}

/// The check after every input of a creature that looks for a player (`noticing`): it strikes the
/// players within the aggro range of where it has walked to, whatever the input was (an input of one
/// player at the millisecond another is reached must not miss that one), then holds the next entry of each
/// near viewer it did not strike. Any other creature holds none.
fn notice(
  state state: State,
  fighter fighter: Fighter,
  viewers viewers: Set(UnitAddress),
  alive alive: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case noticing(state:, fighter:, alive:) {
    False -> #(State(..state, entries: dict.new()), [])
    True -> {
      let players = near_viewers(state:, viewers:)
      let #(state, news) = aggro(state:, fighter:, viewers:, players:, now_ms:)
      case noticing(state:, fighter:, alive:) {
        True -> #(entries_held(state:, fighter:, players:, now_ms:), news)
        False -> #(State(..state, entries: dict.new()), news)
      }
    }
  }
}

/// The state holding an entry for each near viewer: the one held while it is still ahead, else the
/// next one searched from `now_ms` (`creature_route_phase.entry_after`). A player whose sighting changed
/// holds none (`sighted`), so it is searched here. The entries are kept as they are when every near viewer
/// that has a place holds one still ahead and no other player does.
fn entries_held(
  state state: State,
  fighter fighter: Fighter,
  players players: List(UnitAddress),
  now_ms now_ms: Int,
) -> State {
  case state.path {
    Routed(key:, base_ms:, cycles:, ..) -> {
      let sighted_players =
        list.filter_map(players, fn(player) {
          dict.get(state.sightings, player)
          |> result.map(fn(sighting) { #(player, sighting) })
        })
      let ahead = fn(held: #(UnitAddress, Sighting)) {
        let player = held.0
        case dict.get(state.entries, player) {
          Ok(Some(due)) -> due > now_ms
          Ok(None) -> True
          Error(Nil) -> False
        }
      }
      case
        list.all(sighted_players, ahead)
        && dict.size(state.entries) == list.length(sighted_players)
      {
        True -> state
        False ->
          State(
            ..state,
            entries: searched(
              state:,
              fighter:,
              sighted: sighted_players,
              key:,
              base_ms:,
              cycles:,
              now_ms:,
            ),
          )
      }
    }
    Standing(..) | Running(..) | Timed(..) ->
      State(..state, entries: dict.new())
  }
}

/// The entry of each of these sighted players: the one held while it is still ahead, else the next one
/// searched from `now_ms` on the route of `key`.
fn searched(
  state state: State,
  fighter fighter: Fighter,
  sighted sighted: List(#(UnitAddress, Sighting)),
  key key: creature_route_book.RouteKey,
  base_ms base_ms: Int,
  cycles cycles: Int,
  now_ms now_ms: Int,
) -> Dict(UnitAddress, Option(Int)) {
  let #(route, _) = creature_route_book.found(key:)
  list.fold(sighted, dict.new(), fn(held, sighted) {
    let #(player, sighting) = sighted
    let entry = case dict.get(state.entries, player) {
      Ok(None) -> None
      Ok(Some(due)) if due > now_ms -> Some(due)
      Ok(Some(..)) | Error(Nil) ->
        creature_route_phase.entry_after(
          route:,
          base_ms:,
          cycles:,
          after_ms: now_ms,
          target: #(
            start_place.x(sighting.place),
            start_place.y(sighting.place),
            start_place.z(sighting.place),
          ),
          range: fighter.numbers.aggro_range,
        )
    }
    dict.insert(held, player, entry)
  })
}

/// The state holding the facing its viewers' clients show the creature at `now_ms`, which an
/// input that puts the unit it faces on its own ground point leaves it with. It is taken before
/// the input (the facing the clients show when the input arrives) and after (the facing the
/// input's news gave).
fn shown_facing(state state: State, now_ms now_ms: Int) -> State {
  let facing = case state.turn {
    creature_turn.Spinning(from:, turns:, duration_ms:, started_ms:) ->
      creature_turn.spun(from:, turns:, duration_ms:, started_ms:, now_ms:)
    Fixed(..)
    | creature_turn.Home(..)
    | creature_turn.Unit(..)
    | creature_turn.Point(..) ->
      facing_of(state:, here: creature_path.place_at(path: state.path, now_ms:))
  }
  State(..state, facing:)
}

fn stepped(
  state state: State,
  fighter fighter: Fighter,
  viewers viewers: Set(UnitAddress),
  alive alive: Bool,
  input input: Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case input {
    Approached(member:) -> {
      let state = entered(state:, member:)
      case state.status, alive && set.contains(viewers, member.by) {
        Resting, True ->
          aggro(state:, fighter:, viewers:, players: [member.by], now_ms:)
        Resting, False | Fighting(..), _ | Returning(..), _ -> #(state, [])
      }
    }
    Restarted(path:) -> #(State(..state, path:, entries: dict.new()), [])
    Led(path:) -> led(state:, alive:, path:, now_ms:)
    NoticeDue -> #(state, [])
    Withdrew(by:) -> #(State(..state, near: set.delete(state.near, by)), [])
    PlayerDied(by:) -> fell(state:, fighter:, by:, now_ms:)
    TargetMoved(by:, place:, seq:, hit_radius:) -> {
      use <- bool.guard(when: !set.contains(viewers, by), return: #(state, []))
      let state =
        sighted(
          state:,
          by:,
          unit_id: unit_of(state:, by:),
          place:,
          seq:,
          hit_radius:,
        )
      case state.status, alive {
        Fighting(target:, ..), True if target == by ->
          chase(state:, fighter:, now_ms:)
        Fighting(..), _ | Resting, _ | Returning(..), _ -> #(state, [])
      }
    }
    StruckBy(
      by:,
      unit_id:,
      group_id:,
      place:,
      seq:,
      hit_radius:,
      striker_dead:,
      threat:,
    ) -> {
      use <- bool.guard(when: !set.contains(viewers, by), return: #(state, []))
      let state = sighted(state:, by:, unit_id:, place:, seq:, hit_radius:)
      case alive {
        False -> #(state, [])
        True ->
          threatened_by(
            state:,
            fighter:,
            by:,
            group_id:,
            striker_dead:,
            threat:,
            now_ms:,
          )
      }
    }
    Unseen(by:) -> fell(state: lost_sight(state:, by:), fighter:, by:, now_ms:)
    LastBlow(hit:) -> joined(state:, hit:)
    StrikeAnswered(answered:) ->
      answered_strike(state:, fighter:, answered:, now_ms:)
    TimerFired(timer: AttackTick(generation:)) ->
      case state.status, alive {
        Fighting(tick:, ..), True if tick == generation ->
          ticked(state:, fighter:, now_ms:)
        Fighting(..), _ | Resting, _ | Returning(..), _ -> #(state, [])
      }
    TimerFired(timer: StrikeDeadline(generation:)) ->
      case
        found_in_rounds(state:, find: deadline_entry(round: _, generation:))
      {
        Ok(#(round, entry)) -> {
          let unlisted = unlisted_of(entries: [entry], closing: GoWritten)
          let round =
            with_entry(round:, entry: GoRound(..entry, awaiting: Complete))
          let #(state, written, ticking) =
            settled(state:, fighter:, round:, now_ms:)
          #(state, list.flatten([unlisted, written, ticking]))
        }
        Error(Nil) -> #(state, [])
      }
    TimerFired(timer: CastEnds(generation:)) ->
      cast_ends(state:, fighter:, generation:, viewers:, now_ms:)
    TimerFired(timer: HomeArrival(generation:)) ->
      case state.status {
        Returning(home:) if home == generation -> {
          let #(state, arrived) = walk_ended(state:, fighter:, now_ms:)
          let #(state, turned) = faced(state:, fighter:, now_ms:)
          let #(state, fought) =
            aggro(
              state:,
              fighter:,
              viewers:,
              players: near_viewers(state:, viewers:),
              now_ms:,
            )
          #(state, list.flatten([arrived, turned, fought]))
        }
        Returning(..) | Resting | Fighting(..) -> #(state, [])
      }
    TimerFired(timer: ChaseArrival) ->
      case state.status, state.path {
        Fighting(..), Running(..) -> {
          let end = creature_path.end(path: state.path)
          #(State(..state, path: Standing(at: end)), [
            ToViewers(unit_news.CreaturePlaced(place: end, at_ms: now_ms)),
          ])
        }
        Fighting(..), Standing(..)
        | Fighting(..), Timed(..)
        | Fighting(..), Routed(..)
        | Resting, _
        | Returning(..), _
        -> #(state, [])
      }
    Killed -> killed(state:, fighter:, now_ms:)
    Despawned -> {
      let #(state, cleared) = untagged(state:)
      let #(state, ended) = killed(state:, fighter:, now_ms:)
      #(state, list.append(cleared, ended))
    }
    Reconsidered -> #(state, [])
    Controlled -> held(state:, fighter:, now_ms:)
    ControlEnded -> resumed(state:, fighter:, now_ms:)
    SpeedChanged -> speed_changed(state:, fighter:, now_ms:)
    Thrown(throw:) -> thrown(state:, fighter:, alive:, throw:, now_ms:)
    TimerFired(timer: FlightEnds(generation:)) ->
      flight_ended(state:, fighter:, generation:, now_ms:)
    RingAtStart(members:) -> {
      let state =
        list.fold(members, state, fn(state, member) { entered(state:, member:) })
      case alive {
        True -> {
          let #(state, foes) = at_start(state:, members:, viewers:)
          aggro(state:, fighter:, viewers:, players: foes, now_ms:)
        }
        False -> #(state, [])
      }
    }
  }
}

/// Whom a creature aggroes of the ring it starts with, the first its target. A ring of
/// brought units is an event's, which gives them in the order the creature is to go for
/// them, and it leashes from the first of them. Any other ring is the players', taken in the
/// order of their addresses.
fn at_start(
  state state: State,
  members members: List(RingMember),
  viewers viewers: Set(UnitAddress),
) -> #(State, List(UnitAddress)) {
  case members {
    [first, ..] ->
      case unit_address.brought_unit(address: first.by) {
        Ok(_) -> #(
          State(..state, leash_centre: first.place),
          list.map(members, fn(member) { member.by }),
        )
        Error(Nil) -> #(state, near_viewers(state:, viewers:))
      }
    [] -> #(state, near_viewers(state:, viewers:))
  }
}

/// The map has the creature go along `path`: one at rest takes it, any other drops it.
fn led(
  state state: State,
  alive alive: Bool,
  path path: Path,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case state.status, alive {
    Resting, True -> {
      let end = creature_path.end(path:)
      let #(state, left) = flight_cleared(state:)
      let news = case creature_path.rest_of(path:, now_ms:) {
        Standing(at:) -> unit_news.CreaturePlaced(place: at, at_ms: now_ms)
        Running(..) as rest | Timed(..) as rest | Routed(..) as rest ->
          unit_news.CreatureMoved(path: rest)
      }
      #(
        State(..state, path:, turn: Fixed(start_place.facing(end))),
        list.append(left, [ToViewers(news)]),
      )
    }
    Resting, False | Fighting(..), _ | Returning(..), _ -> #(state, [])
  }
}

/// A throw reaches the creature: dropped when it is dead, walking home or cannot be moved
/// (`can_be_moved`); else its path is built from where it is (`move_path`), an open charge is
/// broken as `held` does when the throw displaces the creature, and the creature takes the
/// path (`path_taken`).
fn thrown(
  state state: State,
  fighter fighter: Fighter,
  alive alive: Bool,
  throw throw: forced_move.Throw,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let walking_home = case state.status {
    Returning(..) -> True
    Resting | Fighting(..) -> False
  }
  use <- bool.guard(
    when: !alive || walking_home || !can_be_moved(fighter:),
    return: #(state, []),
  )
  let state = facing_kept_off_route(state:, now_ms:)
  let #(path, displaced) =
    move_path(
      state:,
      fighter:,
      move: throw.move,
      draws: throw.draws,
      reference: throw.reference,
      now_ms:,
    )
  let #(state, broken) = case displaced {
    True -> charge_broken(state:, fighter:, now_ms:)
    False -> #(state, [])
  }
  let #(state, taken) = path_taken(state:, path:, displaced:, now_ms:)
  #(state, list.append(broken, taken))
}

/// The go's forced move of the creature itself (`creature_combat.Go.move`): measured from the
/// cast's own target, at its newest sighting. Its draws are those of a seed of the cast id and
/// the go index (`forced_move.seeded_draws`), so one go of one cast always goes the same way and
/// the fight keeps no random state; a guess, as no client code draws a creature's own move. The
/// cast stays open and the creature takes the path (`path_taken`). Nothing moves when the go has
/// no move, the target is no longer a viewer (it left the world), the creature cannot be moved
/// (`can_be_moved`) or the path would not displace it.
fn self_moved(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  move move: Option(forced_move.Move),
  go go: Int,
  viewers viewers: Set(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case move, cast_target_in_world(round:, viewers:), can_be_moved(fighter:) {
    Some(move), Some(cast_target), True -> {
      let kept = facing_kept_off_route(state:, now_ms:)
      let #(path, displaced) =
        move_path(
          state: kept,
          fighter:,
          move:,
          draws: forced_move.seeded_draws(seed: <<
            round.cast_id:size(32),
            go:size(32),
          >>),
          reference: seen_target(state:, cast_target:),
          now_ms:,
        )
      case displaced {
        True -> path_taken(state: kept, path:, displaced:, now_ms:)
        False -> #(state, [])
      }
    }
    _, _, _ -> #(state, [])
  }
}

/// Whether a forced move moves the creature: one that cannot move (`cannot_move`) or does not
/// run (`creature_path.runs` of `Fighter.attack.run_speed`) stays where it is.
fn can_be_moved(fighter fighter: Fighter) -> Bool {
  !cannot_move(fighter:) && creature_path.runs(speed: fighter.attack.run_speed)
}

/// The path of a forced move from where the creature is at `now_ms` (`forced_move.path`,
/// clipped at the leash circle, its landing put on the ground by `landing_on_the_ground`), and
/// whether it displaces the creature: moves it, or stops a run.
fn move_path(
  state state: State,
  fighter fighter: Fighter,
  move move: forced_move.Move,
  draws draws: forced_move.Draws,
  reference reference: forced_move.Reference,
  now_ms now_ms: Int,
) -> #(Path, Bool) {
  let here = creature_path.place_at(path: state.path, now_ms:)
  let was_run = creature_path.arrives_ms(path: state.path, now_ms:) > now_ms
  let path =
    forced_move.path(
      move:,
      draws:,
      from: here,
      velocity: creature_path.velocity(path: state.path, now_ms:),
      radius: fighter.hit_radius,
      reference:,
      circle: circle_of(state:, fighter:, here:),
      now_ms:,
    )
    |> landing_on_the_ground(state:, fighter:, here:)
  let displaced = case path {
    Timed(..) -> True
    Standing(at:) -> at != here || was_run
    Running(..) | Routed(..) ->
      panic as "a forced move's path is Standing or Timed"
  }
  #(path, displaced)
}

/// The creature takes a forced move's `path`: any flight it was in ends, the path is kept (as
/// `Timed` with a `Flight` and its `FlightEnds` timer when it lasts) and the viewers are sent
/// it, or, for a move made at once, the creature's new place.
fn path_taken(
  state state: State,
  path path: Path,
  displaced displaced: Bool,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, left) = flight_cleared(state:)
  let turn = case path {
    Timed(turned_to: Some(facing), ..) -> Fixed(facing:)
    Timed(..) | Standing(..) | Running(..) | Routed(..) -> state.turn
  }
  let state = State(..state, path:, turn:)
  let #(state, moved) = case path {
    Timed(..) -> {
      let until_ms = creature_path.arrives_ms(path:, now_ms:)
      let news = [ToViewers(unit_news.CreatureMoved(path:))]
      case until_ms > now_ms {
        False -> #(state, news)
        True -> {
          let #(state, ends) = generation(state)
          #(
            State(..state, flight: Some(Flight(ends:, until_ms:))),
            list.append(news, [
              StartTimer(timer: FlightEnds(ends), after_ms: until_ms - now_ms),
            ]),
          )
        }
      }
    }
    Standing(at:) ->
      case displaced {
        True -> #(state, [
          ToViewers(unit_news.CreaturePlaced(place: at, at_ms: now_ms)),
        ])
        False -> #(state, [])
      }
    Running(..) | Routed(..) ->
      panic as "a forced move's path is Standing or Timed"
  }
  #(state, list.append(left, moved))
}

/// The flight the creature is in ends without its `FlightEnds`: the flight is cleared and
/// its timer cancelled. A creature in no flight is as it was.
fn flight_cleared(state state: State) -> #(State, List(Effect)) {
  case state.flight {
    Some(Flight(ends:, ..)) -> #(State(..state, flight: None), [
      CancelTimer(timer: FlightEnds(ends)),
    ])
    None -> #(state, [])
  }
}

/// `FlightEnds` fires: of the generation of the flight the fight holds, the creature
/// stands at the path's last point with no news for its viewers (a client holds a kind 3
/// path's last point), and chases again unless a state holds it; of any other generation
/// it does nothing.
fn flight_ended(
  state state: State,
  fighter fighter: Fighter,
  generation generation: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case state.flight {
    Some(Flight(ends:, ..)) if ends == generation -> {
      let state =
        State(
          ..state,
          flight: None,
          path: Standing(at: creature_path.end(path: state.path)),
        )
      case fighter.still {
        True -> #(state, [])
        False -> resumed(state:, fighter:, now_ms:)
      }
    }
    Some(..) | None -> #(state, [])
  }
}

/// Whether the creature takes a strike: a creature walking home refuses it.
pub fn refusal(state state: State) -> Result(Nil, strike_tell.Refusal) {
  case state.status {
    Returning(..) -> Error(strike_tell.Returning)
    Resting | Fighting(..) -> Ok(Nil)
  }
}

/// The ids of the casts the fight holds live: the open round's and its children's, which the
/// guard's casts take no id of (`cast_state.mint`); none with none open.
pub fn live_casts(state state: State) -> List(Int) {
  list.map(open_rounds(state:), fn(round) { round.cast_id })
}

/// The open rounds: the attack's, then the children's in the order they opened.
fn open_rounds(state state: State) -> List(Round) {
  case state.status {
    Fighting(round:, children:, ..) ->
      list.append(option.values([round]), children)
    Resting | Returning(..) -> []
  }
}

/// The first open round `find` finds something in, with what it found.
fn found_in_rounds(
  state state: State,
  find find: fn(Round) -> Result(found, Nil),
) -> Result(#(Round, found), Nil) {
  list.find_map(open_rounds(state:), fn(round) {
    result.map(find(round), fn(found) { #(round, found) })
  })
}

/// Whether the creature is in combat, as its combat flag (0x89a) tells its viewers: True
/// while Fighting, False at rest and on the way home.
pub fn in_combat(state state: State) -> Bool {
  case state.status {
    Fighting(..) -> True
    Resting | Returning(..) -> False
  }
}

/// The addresses of the players in the creature's ring that it holds as near, for a test.
pub fn near(state state: State) -> Set(UnitAddress) {
  state.near
}

/// The addresses on the threat list: none unless Fighting.
pub fn threatened(state state: State) -> Set(UnitAddress) {
  case state.status {
    Fighting(threat:, ..) -> set.from_list(dict.keys(threat))
    Resting | Returning(..) -> set.new()
  }
}

/// Where the creature stands at monotonic time `now_ms`, facing as its viewers' clients
/// show it (`facing_of`), for the 0x262 of a viewer that arrives while it runs and for the
/// yaw its gates and strikes read.
pub fn place_at(state state: State, now_ms now_ms: Int) -> Place {
  // Only a turn on itself moves the facing with time alone; `turned_place` works out the rest.
  let state = case state.turn {
    creature_turn.Spinning(..) -> shown_facing(state:, now_ms:)
    Fixed(..)
    | creature_turn.Home(..)
    | creature_turn.Unit(..)
    | creature_turn.Point(..) -> state
  }
  turned_place(state:, place: creature_path.place_at(path: state.path, now_ms:))
}

/// The place with the facing the creature's turn gives it there.
fn turned_place(state state: State, place place: Place) -> Place {
  start_place.turned(place:, facing: facing_of(state:, here: place))
}

/// The facing of the creature standing at `here`, by what its viewers' clients hold its
/// rotation to: a fixed facing, or the bearing to the unit it keeps facing by the newest
/// sighting of that unit, or to the point (`creature_turn.toward`). A target on its own ground
/// point, or a unit it has no sighting of, leaves the facing it showed last (`State.facing`),
/// as the client leaves its rotation.
fn facing_of(state state: State, here here: Place) -> Facing {
  let kept = state.facing
  use <- bool.guard(
    // A creature that walks its route faces the way it walks (the sampler's facing), whatever its turn says.
    when: case state.path {
      Routed(..) -> True
      Standing(..) | Running(..) | Timed(..) -> False
    },
    return: start_place.facing(here),
  )
  case state.turn {
    Fixed(facing:) | creature_turn.Home(facing:) -> facing
    // The yaw of a turn at the time of the input (`shown_facing`).
    creature_turn.Spinning(..) -> kept
    creature_turn.Point(place:) ->
      creature_turn.toward(from: here, target: place, kept:)
    creature_turn.Unit(unit_id:) ->
      case
        list.find(unit_address.sorted_entries(state.sightings), fn(entry) {
          { entry.1 }.unit_id == unit_id
        })
      {
        Ok(#(_, sighting)) ->
          creature_turn.toward(from: here, target: sighting.place, kept:)
        Error(Nil) -> kept
      }
  }
}

/// What the creature's rotation should be held to now (`faced` sends the change). A creature
/// that cannot move, or is thrown, keeps what it has. Resting, it faces its spawn's way (the
/// one change a fight leaves for it: from facing home). Fighting, it faces the unit of its
/// target, unless it is held (`Fighter.turn_held`: it stands as it faces) or a charge fixes it
/// to) or a child holds it (`child_holds`, at the facing it has, unless it is turning on
/// itself); Returning, it faces home, or stands as it faces when held. The hold after a special
/// turns it again, since it is no round. A creature that is home already takes its spawn's facing
/// as it leashes: a point under it would leave it as it was.
fn wanted(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> Face {
  use <- bool.guard(
    when: cannot_move(fighter:) || option.is_some(state.flight),
    return: state.turn,
  )
  let frozen = fn() {
    Fixed(facing: facing_of(
      state:,
      here: creature_path.place_at(path: state.path, now_ms:),
    ))
  }
  case state.status {
    Resting ->
      case state.turn {
        Fixed(..) | creature_turn.Home(..) | creature_turn.Spinning(..) ->
          state.turn
        creature_turn.Unit(..) | creature_turn.Point(..) ->
          creature_turn.Home(facing: start_place.facing(fighter.home))
      }
    Returning(..) -> {
      let here = creature_path.place_at(path: state.path, now_ms:)
      case
        fighter.turn_held,
        area.point_of(place: here)
        == area.point_of(place: walk_target(state:, fighter:))
      {
        True, _ -> frozen()
        False, True ->
          creature_turn.Home(facing: start_place.facing(fighter.home))
        False, False ->
          creature_turn.Point(place: walk_target(state:, fighter:))
      }
    }
    Fighting(threat:, target:, ..) -> {
      let spins = spinning(state:, now_ms:)
      case
        fighter.turn_held || { !spins && child_holds(state:, fighter:) },
        spins || round_fixes_the_turn(state:, fighter:)
      {
        True, _ -> frozen()
        False, True -> state.turn
        False, False -> {
          let assert Ok(entry) = dict.get(threat, target)
            as "the target is on the threat list"
          creature_turn.Unit(unit_id: entry.unit_id)
        }
      }
    }
  }
}

/// Whether the creature is in a turn on itself that has not run out.
fn spinning(state state: State, now_ms now_ms: Int) -> Bool {
  case state.turn {
    creature_turn.Spinning(duration_ms:, started_ms:, ..) ->
      now_ms < started_ms + duration_ms
    Fixed(..)
    | creature_turn.Home(..)
    | creature_turn.Unit(..)
    | creature_turn.Point(..) -> False
  }
}

/// A turn on itself that has not run out ends at the facing it has reached, and the viewers are
/// sent that facing: their clients turn the creature for the whole time the turn was sent with. A
/// creature in no such turn is as it was.
fn turn_stopped(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: !spinning(state:, now_ms:), return: #(state, []))
  let face = Fixed(facing: start_place.facing(place_at(state:, now_ms:)))
  #(State(..state, turn: face), [
    ToViewers(unit_news.CreatureFaces(face:, at_ms: now_ms)),
  ])
}

/// Whether a charge holds the creature's facing: while it is open, and while the strikes of a
/// charged round are out (the cone is fixed from the wind-up's start to the round's close).
fn round_fixes_the_turn(state state: State, fighter fighter: Fighter) -> Bool {
  case state.status {
    Fighting(round: Some(Round(stage: Charging(..), ..)), ..) -> True
    Fighting(round: Some(Round(stage: Striking, spell4_id:, ..)), ..) ->
      case attack_named(fighter:, spell4_id:).cast {
        Charged(..) | TargetAlone(..) -> True
        Instant | InCone(..) -> False
      }
    Fighting(..) | Resting | Returning(..) -> False
  }
}

/// The creature turns as `wanted` says: nothing when it is held to that already, else the
/// turn is kept and the viewers are sent it. Every step ends with it, and each place that
/// sends a path or a cast first (a fight's start, a new target, the leash, a resumed creature,
/// the arrival home) calls it before them, so the turn goes out before the path it goes with.
fn faced(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let face = wanted(state:, fighter:, now_ms:)
  case face == state.turn {
    True -> #(state, [])
    False -> #(State(..state, turn: face), [
      ToViewers(unit_news.CreatureFaces(face:, at_ms: now_ms)),
    ])
  }
}

/// What a viewer that arrives at monotonic time `now_ms` is sent after the
/// creature's 0x262, so its client shows what the others' do: in a fight, the
/// combat flag (0x89a), the target (0x908) and each other entry (0x90a); a charge that is
/// open, its 0x7ff again on the cast's own target (`Start.target`, not the 0x908 target of
/// now) with the entries of the start and its cast id, which the later go names, and the 0x7f4 of each go
/// already written, with no target (the viewer's cast bar runs from its arrival, not from the
/// cast's start; a go still open is written to every viewer when it closes); and on a path not
/// yet run, the rest of it from where the creature is now (0x638).
pub fn arrival_news(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> List(News) {
  let fight = case state.status {
    Fighting(threat:, target:, ..) -> {
      let others =
        unit_address.sorted_entries(threat)
        |> list.filter(fn(entry) { entry.0 != target })
        |> list.map(fn(entry) { threat_news(entry.1) })
      let assert Ok(top) = dict.get(threat, target)
        as "the target is on the threat list"
      [unit_news.CombatState(in_combat: True), targeting_news(top), ..others]
    }
    Resting | Returning(..) -> []
  }
  let turn = case state.turn {
    Fixed(..) | creature_turn.Home(..) -> []
    creature_turn.Unit(..) as face | creature_turn.Point(..) as face -> [
      unit_news.CreatureFaces(face:, at_ms: now_ms),
    ]
    creature_turn.Spinning(..) as face -> [
      unit_news.CreatureFaces(
        face: case spinning(state:, now_ms:) {
          True -> face
          False -> Fixed(facing: start_place.facing(place_at(state:, now_ms:)))
        },
        at_ms: now_ms,
      ),
    ]
  }
  let charge =
    list.flat_map(open_rounds(state:), round_news(
      state:,
      fighter:,
      round: _,
      now_ms:,
    ))
  let path = case state.path {
    Running(..) ->
      case creature_path.rest_of(path: state.path, now_ms:) {
        Standing(..) -> []
        Running(..) as rest | Timed(..) as rest | Routed(..) as rest -> [
          unit_news.CreatureMoved(path: rest),
        ]
      }
    Standing(..) -> []
    // The viewer's connection builds its own kind 5 at its own time from the route's clock.
    Routed(..) -> [unit_news.CreatureMoved(path: state.path)]
    Timed(..) ->
      case creature_path.arrives_ms(path: state.path, now_ms:) > now_ms {
        True -> [
          unit_news.CreatureMoved(path: creature_path.rest_of(
            path: state.path,
            now_ms:,
          )),
        ]
        False -> []
      }
  }
  list.flatten([fight, turn, charge, path])
}

/// What an arriving viewer is sent of one open round: the 0x7ff of a charge again, with the
/// entries of its start, and the 0x7f4 of each go already written, with no unit. Nothing for
/// the strike of an instant attack.
fn round_news(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  now_ms now_ms: Int,
) -> List(News) {
  let Round(cast_id:, stage:, go_rounds:, ..) = round
  let attack = round_attack(fighter:, round:)
  case attack.cast {
    Charged(..) | TargetAlone(..) -> {
      let gos = creature_combat.gos_of(cast: attack.cast)
      let place = place_at(state:, now_ms:)
      let reached = case stage {
        Charging(go:, ..) -> go
        Finishing(..) | Striking -> list.length(gos)
      }
      let gone = reached - list.length(go_rounds)
      let written =
        list.map(list.take(gos, gone), fn(go) {
          unit_news.CastWent(
            go: cast_frame.creature_went(
              cast_id:,
              phase: go.phase,
              place:,
              area_effects: attack.area_effects,
              struck: [],
            ),
          )
        })
      list.append(opened_news(fighter:, round:, place:), written)
    }
    Instant | InCone(..) -> []
  }
}

/// The unit a cast's 0x7ff names as its primary target: the unit it is cast on, the creature
/// itself for a cast on no one.
fn target_unit_of(fighter fighter: Fighter, start start: Start) -> Int {
  case start.target {
    Some(cast_target) -> cast_target.placed.unit_id
    None -> fighter.unit_id
  }
}

/// The field the attack's cast leaves, none for any other attack.
fn field_of(attack: Attack) -> Option(creature_combat.Field) {
  case attack.cast {
    Charged(field:, ..) -> field
    TargetAlone(..) | Instant | InCone(..) -> None
  }
}

/// The unit a field's cast lies at: none for any other attack, and for a field whose base
/// names none.
fn unit_of_field(attack: Attack) -> Option(FieldUnit) {
  option.then(field_of(attack), fn(field) { field.unit })
}

/// What a viewer is told of a cast as it opens, or as the viewer arrives during it: its 0x7ff
/// from `place`, after the unit a field's cast is on.
fn opened_news(
  fighter fighter: Fighter,
  round round: Round,
  place place: Place,
) -> List(News) {
  let Round(cast_id:, spell4_id:, ancestors:, start:, ..) = round
  let started =
    unit_news.CastStarted(start: cast_frame.creature_started(
      cast_id:,
      spell4_id: spell4_id.value,
      caster_unit_id: fighter.unit_id,
      target_unit_id: target_unit_of(fighter:, start:),
      place:,
      opening: start.opening,
      ancestors: list.map(ancestors, fn(above) { above.spell4_id }),
    ))
  case start.target {
    Some(CastSpot(placed:, unit:)) -> [
      unit_news.FieldStood(unit:, unit_id: placed.unit_id, place: placed.place),
      started,
    ]
    Some(CastUnit(..)) | None -> [started]
  }
}

/// What the viewers are told as a round closes: `ending`, then that its field's unit, if it
/// stands at one, is gone.
fn round_ended(round round: Round, ending ending: News) -> List(Effect) {
  case round.start.target {
    Some(CastSpot(placed:, ..)) -> [
      ToViewers(ending),
      ToViewers(unit_news.FieldGone(unit_id: placed.unit_id)),
    ]
    Some(CastUnit(..)) | None -> [ToViewers(ending)]
  }
}

/// The threat a landed strike adds: each blow's damage taken (to health), its extra hit's
/// with it, times its
/// effect's threatMultiplier (`Spell4Effects.threatMultiplier`), matched by effect. A server
/// guess: only the health a blow took counts, not the shield's share, so a shielded creature's
/// threat per blow is about half until its shield is gone.
pub fn threat_of(
  offence offence: Offence,
  descriptions descriptions: List(hit.Description),
) -> Float {
  list.fold(descriptions, 0.0, fn(sum, description) {
    let multiplier =
      list.find(offence.blows, fn(blow) {
        blow.spell4_effects_id == description.spell4_effects_id
      })
      |> result.map(fn(blow) { blow.threat_multiplier })
      |> result.unwrap(1.0)
    sum
    +. int.to_float(hit.health_damage_with_overkill(description.damage))
    *. multiplier
  })
}

/// The state with the player's newest place: a move of a lower sequence number than the
/// one held is older and dropped, and an equal one is the same move. A sighting of another place takes the
/// player's entry (`entries_held` searches it again); one of the same place keeps it.
fn sighted(
  state state: State,
  by by: UnitAddress,
  unit_id unit_id: Int,
  place place: Place,
  seq seq: Int,
  hit_radius hit_radius: Float,
) -> State {
  case dict.get(state.sightings, by) {
    Ok(held) if held.seq > seq -> state
    held -> {
      let unmoved = case held {
        Ok(held) -> same_spot(held.place, place)
        Error(Nil) -> False
      }
      State(
        ..state,
        entries: case unmoved {
          True -> state.entries
          False -> dict.delete(state.entries, by)
        },
        sightings: dict.insert(
          state.sightings,
          by,
          Sighting(unit_id:, place:, seq:, hit_radius:),
        ),
      )
    }
  }
}

/// Whether two places have the same position.
fn same_spot(first: Place, second: Place) -> Bool {
  start_place.x(first) == start_place.x(second)
  && start_place.y(first) == start_place.y(second)
  && start_place.z(first) == start_place.z(second)
}

/// A player of the ring is sighted where its `member` says and is near.
fn entered(state state: State, member member: RingMember) -> State {
  State(
    ..sighted(
      state:,
      by: member.by,
      unit_id: member.unit_id,
      place: member.place,
      seq: member.seq,
      hit_radius: member.hit_radius,
    ),
    near: set.insert(state.near, member.by),
  )
}

/// The unit id the creature last knew the unit's player as, 0 for none.
fn unit_of(state state: State, by by: UnitAddress) -> Int {
  case dict.get(state.sightings, by) {
    Ok(sighting) -> sighting.unit_id
    Error(Nil) -> 0
  }
}

/// The near players the creature sees now, in the order of `unit_address.compare` (the
/// joiners' connections): the first aggroed is the fight's first target, a server's choice that
/// the client holds no rule for.
fn near_viewers(
  state state: State,
  viewers viewers: Set(UnitAddress),
) -> List(UnitAddress) {
  unit_address.sorted(set.intersection(state.near, viewers))
}

/// A resting creature aggroes these players, each with the aggro threat
/// (`start_fight`). No player it has a place for that is a viewer, no fight, and a
/// creature that does not fight (`Fighter.fights`) aggroes no one. A creature that patrols
/// (`Fighter.patrols`) aggroes only the players within the aggro range of where it is
/// (`in_aggro_range`): the map tells it of every player in the gate around its whole route and
/// cannot know where on it the creature has walked to. The others are told by their ring and
/// aggro whoever they are told of, as they always did. A player whose held entry is still ahead, or who
/// never enters (`entries_held`), is out of range now and is not tested: a sighting of another place
/// deleted its entry (`sighted`), so it is. The creature's place is worked out once for all the players.
fn aggro(
  state state: State,
  fighter fighter: Fighter,
  viewers viewers: Set(UnitAddress),
  players players: List(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: !fighter.fights, return: #(state, []))
  let untested =
    list.filter(players, fn(player) {
      case dict.get(state.entries, player) {
        Ok(Some(due)) -> due <= now_ms
        Ok(None) -> False
        Error(Nil) -> True
      }
    })
  use <- bool.guard(when: untested == [], return: #(state, []))
  let here = creature_path.place_at(path: state.path, now_ms:)
  let entries =
    list.filter_map(untested, fn(player) {
      case dict.get(state.sightings, player) {
        Ok(sighting) ->
          case
            set.contains(viewers, player)
            && in_aggro_range(fighter:, sighting:, here:)
          {
            True ->
              Ok(#(
                player,
                Threat(
                  unit_id: sighting.unit_id,
                  amount: fighter.numbers.aggro_threat,
                ),
              ))
            False -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
  start_fight(state:, fighter:, entries:, now_ms:)
}

/// Whether the player of the sighting is within the creature's aggro range, in three dimensions, of the
/// place `here` the creature is at now (`creature_path.place_at` of its path, whatever the path is: a route,
/// or where it stands after a fight or a throw), by the map's own `sight.squared_distance`, inclusive.
/// Every creature that does not patrol (`Fighter.patrols`) is in range of whoever it was told of.
fn in_aggro_range(
  fighter fighter: Fighter,
  sighting sighting: Sighting,
  here here: Place,
) -> Bool {
  use <- bool.guard(when: !fighter.patrols, return: True)
  let range = fighter.numbers.aggro_range
  sight.squared_distance(first: sighting.place, second: here) <=. range *. range
}

/// A resting creature starts a fight with these entries: the first is the target
/// (0x908), each other is named in 0x90a, the creature is in combat (0x89a), each
/// player is told `Threatened`, the creature chases its target when it is out of
/// reach, and the attack tick starts.
fn start_fight(
  state state: State,
  fighter fighter: Fighter,
  entries entries: List(#(UnitAddress, Threat)),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case entries {
    [] -> #(state, [])
    [first, ..others] -> {
      let #(state, left) = leave_route(state:, fighter:, now_ms:)
      let #(state, tick) = generation(state)
      let state =
        State(
          ..state,
          ready_at: list.map(fighter.specials, fn(special) {
              #(special.attack.spell4_id.value, now_ms + special.first_ms)
            })
            |> dict.from_list,
          autos_struck: 0,
          status: Fighting(
            threat: dict.from_list(entries),
            target: first.0,
            round: None,
            tick:,
            hold: None,
            children: [],
            waiting: [],
            under: dict.new(),
          ),
        )
      let named = [
        targeting(first.1),
        ..list.map(others, fn(other) { ToViewers(threat_news(other.1)) })
      ]
      let told =
        list.map(entries, fn(entry) {
          ToPlayer(to: entry.0, told: threatened_told(fighter:))
        })
      let #(state, turned) = faced(state:, fighter:, now_ms:)
      let #(state, chased) = chase(state:, fighter:, now_ms:)
      #(
        state,
        list.flatten([
          left,
          named,
          [ToViewers(unit_news.CombatState(in_combat: True))],
          told,
          turned,
          chased,
          [StartTimer(timer: AttackTick(tick), after_ms: fighter.interval_ms)],
        ]),
      )
    }
  }
}

fn threatened_told(fighter fighter: Fighter) -> Told {
  case step.creature_of(address: fighter.address) {
    Ok(life) -> Threatened(unit_id: fighter.unit_id, life:)
    Error(Nil) -> panic as "a creature's address is a Creature address"
  }
}

/// A viewer's strike, and the hit it leaves when the creature fights after it or keeps its
/// hits without a fight (`Fighter.keeps_hits`), unless the player is dead as it tells the
/// strike (it threatens the creature all the same).
fn threatened_by(
  state state: State,
  fighter fighter: Fighter,
  by by: UnitAddress,
  group_id group_id: Int,
  striker_dead striker_dead: Bool,
  threat threat: Float,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, effects) = struck_at(state:, fighter:, by:, threat:, now_ms:)
  use <- bool.guard(when: striker_dead, return: #(state, effects))
  let keeps = case state.status {
    Fighting(..) -> True
    Resting | Returning(..) -> fighter.keeps_hits
  }
  use <- bool.guard(when: !keeps, return: #(state, effects))
  let hit =
    kill_share.Hit(
      address: by,
      unit_id: unit_of(state:, by:),
      group_id:,
      away: False,
    )
  let #(state, tagged) = joined(state:, hit:)
  #(state, list.append(effects, tagged))
}

/// The hits with this one: a player's first blow adds it after those before it, and a later one
/// takes the place of its entry, so it holds the group of that blow and is not away. The viewers
/// are told the tag when the first hitter or its group changed.
fn joined(
  state state: State,
  hit hit: kill_share.Hit,
) -> #(State, List(Effect)) {
  let same = fn(one: kill_share.Hit) { one.address == hit.address }
  let hits = case list.any(state.hits, same) {
    True ->
      list.map(state.hits, fn(one) {
        case same(one) {
          True -> hit
          False -> one
        }
      })
    False -> list.append(state.hits, [hit])
  }
  let joined = State(..state, hits:)
  let tagged = case tag_news(joined) == tag_news(state) {
    True -> []
    False -> [ToViewers(tag_news(joined))]
  }
  #(joined, tagged)
}

/// The news of 0x93e for the state's tag.
fn tag_news(state: State) -> News {
  unit_news.Tagged(
    tagger_unit_id: tagger_of(state:),
    group_id: tag_group_of(state:),
  )
}

/// The hits once the creature no longer sees the player of `by`: the first hitter is marked
/// away, and a later one leaves the list.
fn lost_sight(state state: State, by by: UnitAddress) -> State {
  let hits = case state.hits {
    [first, ..later] if first.address == by -> [
      kill_share.Hit(..first, away: True),
      ..later
    ]
    [first, ..later] -> [
      first,
      ..list.filter(later, fn(one) { one.address != by })
    ]
    [] -> []
  }
  State(..state, hits:)
}

/// The state with no hits, and the viewers told it has no tagger (0x93e with the tagger 0):
/// nothing when it had none.
fn untagged(state state: State) -> #(State, List(Effect)) {
  case state.hits {
    [] -> #(state, [])
    [_, ..] -> {
      let cleared = State(..state, hits: [])
      #(cleared, [ToViewers(tag_news(cleared))])
    }
  }
}

/// A viewer's strike adds its threat: a resting creature
/// starts a fight with it; a fighting one adds to its entry, naming a new top entry
/// as its target (0x908), and any other entry's new threat in 0x90a. A creature that does
/// not fight (`Fighter.fights`) takes the strike and starts no fight.
fn struck_at(
  state state: State,
  fighter fighter: Fighter,
  by by: UnitAddress,
  threat threat: Float,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: !fighter.fights, return: #(state, []))
  case state.status {
    Returning(..) -> #(state, [])
    Resting ->
      start_fight(
        state:,
        fighter:,
        entries: [
          #(by, Threat(unit_id: unit_of(state:, by:), amount: threat)),
        ],
        now_ms:,
      )
    Fighting(threat: entries, target:, ..) as fighting -> {
      let unit_id = unit_of(state:, by:)
      let is_new = !dict.has_key(entries, by)
      let entries =
        dict.upsert(entries, by, fn(found) {
          case found {
            Some(entry) -> Threat(..entry, amount: entry.amount +. threat)
            None -> Threat(unit_id:, amount: threat)
          }
        })
      let #(top, top_entry) = turned_to(target:, entries:)
      let state =
        State(
          ..state,
          status: Fighting(..fighting, threat: entries, target: top),
        )
      let told = case is_new {
        True -> [ToPlayer(to: by, told: threatened_told(fighter:))]
        False -> []
      }
      let named = case top != target || top == by {
        True -> [targeting(top_entry)]
        False -> {
          let assert Ok(entry) = dict.get(entries, by)
            as "the striker is on the list"
          [ToViewers(threat_news(entry))]
        }
      }
      #(state, list.append(named, told))
    }
  }
}

/// The entry a creature takes as its target when its list changed: the top of its list, except that a
/// brought unit is left only for more threat than it has, so a blow that takes no health
/// does not send an attacker on to another unit.
fn turned_to(
  target target: UnitAddress,
  entries entries: Dict(UnitAddress, Threat),
) -> #(UnitAddress, Threat) {
  let #(top, entry) = top_of(entries)
  case unit_address.brought_unit(address: target), dict.get(entries, target) {
    Ok(_), Ok(held) if entry.amount <=. held.amount -> #(target, held)
    _, _ -> #(top, entry)
  }
}

/// 0x908 naming the entry as the target, with its threat, to the viewers.
fn targeting(entry: Threat) -> Effect {
  ToViewers(targeting_news(entry))
}

/// The news of 0x908 naming the entry as the target, with its threat.
fn targeting_news(entry: Threat) -> News {
  unit_news.Targeting(
    target_unit_id: entry.unit_id,
    threat: whole(entry.amount),
  )
}

/// The news of 0x90a giving another entry's threat.
fn threat_news(entry: Threat) -> News {
  unit_news.Threat(other_unit_id: entry.unit_id, threat: whole(entry.amount))
}

/// The top entry of a threat list: the most threat, and on a tie the lowest by
/// `unit_address.compare`, which ranks by the joiner's connection as the creature did when it
/// named connections. The tie rule is a server's choice: the client holds no rule for which of
/// several equal threats a creature takes.
fn top_of(entries: Dict(UnitAddress, Threat)) -> #(UnitAddress, Threat) {
  let assert [top, ..] =
    dict.to_list(entries)
    |> list.sort(fn(first, second) {
      float.compare({ second.1 }.amount, { first.1 }.amount)
      |> order.break_tie(unit_address.compare(first: first.0, second: second.0))
    })
    as "a fight's threat list is never empty"
  top
}

/// A player that is no longer a foe of the creature leaves the near players and the
/// threat list, and is told `Released`: a viewer that no longer sees the creature
/// (`Unseen`), or a player that died (`PlayerDied`). The last one leashes the
/// creature, and a new top entry is named its target.
fn fell(
  state state: State,
  fighter fighter: Fighter,
  by by: UnitAddress,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  released(
    state: State(..state, near: set.delete(state.near, by)),
    fighter:,
    by:,
    now_ms:,
  )
}

/// The player of `by` leaves the threat list and is told `Released`: with no one
/// left the creature leashes, which tells it with the rest of the leash, else its
/// entry is erased (0x90a 0) and a new top entry is named its target (0x908). A
/// player no longer on the list (its `Unseen` came during the round) was
/// released then.
fn released(
  state state: State,
  fighter fighter: Fighter,
  by by: UnitAddress,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let entry = case state.status {
    Fighting(threat: entries, ..) ->
      dict.get(entries, by) |> result.map(fn(entry) { #(entries, entry) })
    _ -> Error(Nil)
  }
  case entry {
    Error(Nil) -> #(state, [])
    Ok(#(entries, entry)) -> {
      let gone = erased(entries: [#(by, entry)])
      let entries = dict.delete(entries, by)
      case dict.is_empty(entries) {
        True -> leash(state:, fighter:, now_ms:)
        False -> {
          let told = ToPlayer(to: by, told: Released(unit_id: fighter.unit_id))
          let #(state, named, chased) =
            retargeted(state:, fighter:, entries:, now_ms:)
          #(state, list.flatten([gone, named, [told], chased]))
        }
      }
    }
  }
}

/// A fight left with these entries: its target is the top entry, or the brought unit it has
/// while that lives (`turned_to`), named in 0x908 when it changed, and the creature chases it; the naming and the chase are given
/// apart, so the release goes between them.
fn retargeted(
  state state: State,
  fighter fighter: Fighter,
  entries entries: Dict(UnitAddress, Threat),
  now_ms now_ms: Int,
) -> #(State, List(Effect), List(Effect)) {
  let assert Fighting(target:, ..) as fighting = state.status
    as "a fight is retargeted only while Fighting"
  let #(top, top_entry) = turned_to(target:, entries:)
  let state =
    State(..state, status: Fighting(..fighting, threat: entries, target: top))
  let named = case top == target {
    True -> []
    False -> [targeting(top_entry)]
  }
  let #(state, turned) = faced(state:, fighter:, now_ms:)
  let #(state, chased) = chase(state:, fighter:, now_ms:)
  #(state, list.append(named, turned), chased)
}

/// The attack tick: with the target in reach and no round open the creature
/// strikes, or opens its charge when its attack has a cast time; out of reach at the
/// leash circle it leashes; else it chases. The next tick starts unless it leashed or
/// opened a charge, whose round's close starts it. A creature whose states refuse its
/// attack starts none (`attacks`), and one whose states stop its run starts no path
/// (`chase`) and does not leash while they hold: out of reach at its circle it only
/// starts the next tick, and the first tick after they end leashes or chases. A creature
/// that cannot move, or whose run speed is not above 0 (`creature_path.runs`), is at its
/// leash when its target is beyond the leash range from home, since it never walks to
/// the circle (a server's choice for the second: the client holds no creature rule). One
/// that cannot run and stands away from home holds like one held by a state (also a
/// server's choice): leashing would leave it Returning with no walk, until its speed is
/// above 0 again (`SpeedChanged`).
fn ticked(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let assert Fighting(target:, round:, ..) as fighting = state.status
    as "a tick is taken only while Fighting"
  use <- bool.lazy_guard(when: option.is_some(state.flight), return: fn() {
    next_tick(state:, fighter:, effects: [])
  })
  let state = State(..state, status: Fighting(..fighting, hold: None))
  let here = creature_path.place_at(path: state.path, now_ms:)
  case dict.get(state.sightings, target) {
    Error(Nil) -> next_tick(state:, fighter:, effects: [])
    Ok(sighting) -> {
      let distance = creature_path.distance(from: here, to: sighting.place)
      let attack = chosen(state:, fighter:, now_ms:)
      let in_reach = distance <=. reach_of(attack:, target: sighting)
      let in_attack_reach =
        distance <=. reach_of(attack: fighter.attack, target: sighting)
      let cannot_run = !creature_path.runs(speed: fighter.attack.run_speed)
      let centre = leash_centre_of(state:, fighter:, here:)
      let at_circle = case cannot_move(fighter:) || cannot_run {
        True ->
          creature_path.distance(from: centre, to: sighting.place)
          >. fighter.numbers.leash_range
        False ->
          creature_path.distance(from: here, to: centre)
          >=. fighter.numbers.leash_range -. circle_tolerance
      }
      // A creature that cannot run and stands away from home would leash into a walk
      // it cannot start, so it holds as a held one does.
      let held = fighter.still || { cannot_run && here != fighter.home }
      let waits_on_a_child = child_holds(state:, fighter:)
      case in_reach, round, at_circle {
        True, None, _ if !waits_on_a_child ->
          attacks(state:, fighter:, attack:, target:, sighting:, here:, now_ms:)
        True, _, _ -> next_tick(state:, fighter:, effects: [])
        False, _, True if held && !in_attack_reach ->
          next_tick(state:, fighter:, effects: [])
        False, _, True if !in_attack_reach -> leash(state:, fighter:, now_ms:)
        False, _, _ -> {
          let #(state, chased) = chase(state:, fighter:, now_ms:)
          next_tick(state:, fighter:, effects: chased)
        }
      }
    }
  }
}

/// The attack on a target in reach with no round open: the charge when the attack has
/// a cast time, else the strike, and the next tick for a strike. A charge starts only
/// while the creature holds no state, and a strike while none refuses the attack
/// (`Fighter`); otherwise the tick only starts the next.
fn attacks(
  state state: State,
  fighter fighter: Fighter,
  attack attack: Attack,
  target target: UnitAddress,
  sighting sighting: Sighting,
  here here: Place,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case attack.cast {
    Charged(..) | TargetAlone(..) if fighter.holds_a_state ->
      next_tick(state:, fighter:, effects: [])
    Instant | InCone(..) if fighter.attack_refused ->
      next_tick(state:, fighter:, effects: [])
    Charged(..) | TargetAlone(..) ->
      charges(state:, fighter:, attack:, sighting:, here:, now_ms:)
    Instant | InCone(..) -> {
      let #(state, struck) =
        strikes(state:, fighter:, attack:, target:, sighting:, here:, now_ms:)
      next_tick(
        state: State(..state, autos_struck: state.autos_struck + 1),
        fighter:,
        effects: struck,
      )
    }
  }
}

/// The centre of the circle the creature's paths stay inside and leashes at: its spawn, and for a creature that
/// patrols (`Fighter.patrols`) the place it was first hit while it fights, or where it stands (`here`) when
/// it is thrown before any fight, since a creature far along its route would otherwise be outside a
/// spawn-centred circle and `creature_path.clipped` would hold it at its start.
fn leash_centre_of(
  state state: State,
  fighter fighter: Fighter,
  here here: Place,
) -> Place {
  case fighter.patrols, state.status {
    False, _ | True, Fighting(..) -> state.leash_centre
    True, Resting | True, Returning(..) -> here
  }
}

/// The leash circle of the creature standing at `here`.
fn circle_of(
  state state: State,
  fighter fighter: Fighter,
  here here: Place,
) -> Circle {
  Circle(
    centre: leash_centre_of(state:, fighter:, here:),
    radius: fighter.numbers.leash_range,
  )
}

/// A creature that walked a route turned as the walk showed it: when it stops, is thrown or is struck its
/// rotation stays as it was (the client keeps it, and no news changes it), so `turn` and `facing` take the
/// facing of the place it is at. A creature on no route is as it was.
fn facing_kept_off_route(state state: State, now_ms now_ms: Int) -> State {
  case state.path {
    Routed(..) -> {
      let facing =
        start_place.facing(creature_path.place_at(path: state.path, now_ms:))
      State(..state, turn: Fixed(facing:), facing:)
    }
    Standing(..) | Running(..) | Timed(..) -> state
  }
}

/// A patrolling creature that is first struck leaves its route before anything else is decided: it stands
/// where it is (the viewers are placed there), and the circle of its fight is centred there. Every other
/// creature is as it was.
fn leave_route(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, placed) = case state.path {
    Routed(..) -> stand_still(state:, now_ms:)
    Standing(..) | Running(..) | Timed(..) -> #(state, [])
  }
  case fighter.patrols {
    True -> #(
      State(
        ..state,
        leash_centre: creature_path.place_at(path: state.path, now_ms:),
      ),
      placed,
    )
    False -> #(state, placed)
  }
}

/// Whether the creature never moves (`Fighter.can_move`).
fn cannot_move(fighter fighter: Fighter) -> Bool {
  !fighter.can_move
}

/// How near the leash circle a creature counts as at it: a path clipped at the
/// circle ends on it, give or take a float's rounding.
const circle_tolerance = 0.01

fn next_tick(
  state state: State,
  fighter fighter: Fighter,
  effects effects: List(Effect),
) -> #(State, List(Effect)) {
  tick_after(
    state:,
    effects:,
    after_ms: fighter.interval_ms,
    hold_until_ms: None,
  )
}

/// The one place an attack tick is started: a new generation, so the tick before it is
/// stale, started after `after_ms`. With `hold_until_ms` the creature stands in a hold
/// until that tick (`Hold`).
fn tick_after(
  state state: State,
  effects effects: List(Effect),
  after_ms after_ms: Int,
  hold_until_ms hold_until_ms: Option(Int),
) -> #(State, List(Effect)) {
  let assert Fighting(..) as fighting = state.status
    as "a tick is started only while Fighting"
  let #(state, tick) = generation(state)
  let hold =
    option.map(hold_until_ms, fn(until_ms) { Hold(ends: tick, until_ms:) })
  #(
    State(..state, status: Fighting(..fighting, tick:, hold:)),
    list.append(effects, [
      StartTimer(timer: AttackTick(tick), after_ms:),
    ]),
  )
}

/// The creature casts its attack on its target: 0x7ff to its viewers, the strike to
/// the target's address, and the round's deadline. An attack that strikes its cone
/// (`InCone`) also strikes each other fighter inside the cone drawn along the bearing to the
/// target; the target itself is struck wherever it stands in reach, inside the cone or not, as
/// the cone's inner radius (8 m for Grond's bite) holds a target that is near.
fn strikes(
  state state: State,
  fighter fighter: Fighter,
  attack attack: Attack,
  target target: UnitAddress,
  sighting sighting: Sighting,
  here here: Place,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let cast_id = minted(state:, fighter:)
  let assert Fighting(threat:, ..) as fighting = state.status
    as "a creature strikes only while Fighting"
  let others = case attack.cast {
    InCone(area: row, inside:) -> {
      let body = area.pose_of(place: place_at(state:, now_ms:))
      inside_rectangle(
        state:,
        row:,
        inside:,
        centre: facing_toward(body:, place: sighting.place),
        fighters: unit_address.sorted_entries(threat),
        seed: go_seed(cast_id:, go: 0),
      )
      |> list.filter_map(fn(found) {
        case found.0 == target {
          True -> Error(Nil)
          False -> Ok(#(found.0, found.2))
        }
      })
    }
    Instant | Charged(..) | TargetAlone(..) -> []
  }
  let struck =
    list.map([#(target, sighting), ..others], fn(found) {
      #(
        found.0,
        strike_tell.Key(
          cast_id:,
          occasion: strike_tell.AtGo(phase: 0),
          unit_id: { found.1 }.unit_id,
        ),
      )
    })
  let #(state, deadline) = generation(state)
  let spell4_id = attack.spell4_id
  // The strikes start no picture of their own, also for the spells with no cast time that
  // draw a telegraph (Spell4 37281), whose entries this start does not tell.
  let start =
    Start(
      aim: area.pose_of(place: here),
      target: None,
      opening: telegraph_entries.none,
    )
  let entry =
    GoRound(
      index: 0,
      phase: 0,
      place: here,
      awaiting: pending(
        deadline:,
        keys: dict.from_list(
          list.map(struck, fn(found) { #(found.1, found.0) }),
        ),
      ),
      struck: [],
      states: [],
    )
  let round =
    Round(
      cast_id:,
      spell4_id:,
      ancestors: [],
      start:,
      stage: Striking,
      go_rounds: [entry],
      selected: dict.new(),
      hold_dropped: False,
    )
  #(
    State(
      ..state,
      next_cast: cast_state.number_of(cast_id:) + 1,
      status: Fighting(..fighting, round: Some(round)),
    ),
    list.flatten([
      [
        ToViewers(
          unit_news.CastStarted(
            start: cast_frame.creature_started(
              cast_id:,
              spell4_id: spell4_id.value,
              caster_unit_id: fighter.unit_id,
              target_unit_id: sighting.unit_id,
              place: here,
              opening: start.opening,
              ancestors: [],
            ),
          ),
        ),
      ],
      list.map(struck, fn(found) {
        ToPlayer(
          to: found.0,
          told: Attacks(tell: strike_tell.Strike(
            key: found.1,
            from: fighter.address,
            striker: CreatureStriker(unit_id: fighter.unit_id, spell4_id:),
            offence: attack.offence,
            controls: [],
            gates: gates_of(attack:),
            stack: None,
          )),
        )
      }),
      [
        StartTimer(
          timer: StrikeDeadline(deadline),
          after_ms: strike_tell.deadline_ms,
        ),
      ],
    ]),
  )
}

/// The gates of the attack's damage rows as its strikes carry them.
fn gates_of(attack attack: Attack) -> List(strike_tell.Gate) {
  use #(effect_id, prerequisite) <- list.map(dict.to_list(attack.gates))
  strike_tell.Gate(effect_id:, prerequisite:)
}

/// The id of the creature's next cast, none of the ids its guard's casts or its open casts
/// hold.
fn minted(state state: State, fighter fighter: Fighter) -> Int {
  cast_state.mint(
    unit_id: fighter.unit_id,
    number: state.next_cast,
    live: list.append(fighter.guard_casts, live_casts(state:)),
  )
}

/// A fighter's answer to a strike of an open round: its go names what landed, and a
/// fighter the strike killed, or found dead, is released and leaves the near players, so
/// the creature's home timer does not aggro the body. An entry is written
/// when its last answer is in and every entry before it is written; the round closes with
/// its last entry, and a charging creature then starts its next attack tick.
fn answered_strike(
  state state: State,
  fighter fighter: Fighter,
  answered answered: Answered,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case
    found_in_rounds(state:, find: answered_entry(round: _, key: answered.key))
  {
    Ok(#(round, #(entry, target))) ->
      answer_taken(
        state:,
        fighter:,
        round:,
        entry:,
        target:,
        answered:,
        now_ms:,
      )
    Error(Nil) -> #(state, [])
  }
}

/// The entry of `round` that awaits the answer of `key`, with the address it went to.
fn answered_entry(
  round round: Round,
  key key: Key,
) -> Result(#(GoRound, UnitAddress), Nil) {
  list.find_map(round.go_rounds, fn(entry) {
    case entry.awaiting {
      Pending(keys:, ..) ->
        dict.get(keys, key) |> result.map(fn(target) { #(entry, target) })
      Complete -> Error(Nil)
    }
  })
}

/// The entry of `round` whose `StrikeDeadline` is of `generation` and still awaits an answer.
fn deadline_entry(
  round round: Round,
  generation generation: Int,
) -> Result(GoRound, Nil) {
  list.find(round.go_rounds, fn(entry) {
    case entry.awaiting {
      Pending(deadline:, ..) -> deadline == generation
      Complete -> False
    }
  })
}

/// The round with `entry` in place of its go's.
fn with_entry(round round: Round, entry entry: GoRound) -> Round {
  Round(
    ..round,
    go_rounds: list.map(round.go_rounds, fn(listed) {
      case listed.index == entry.index {
        True -> entry
        False -> listed
      }
    }),
  )
}

/// The answer of the fighter of `target`, to the strike of `entry`: it joins the go, the
/// entry's deadline is cancelled when no answer is awaited, and a fighter the answer ends is
/// released.
fn answer_taken(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  entry entry: GoRound,
  target target: UnitAddress,
  answered answered: Answered,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(struck, ends_target, target_dead) =
    answer_of(answered:, attack: round_attack(fighter:, round:))
  let was_awaiting = entry.awaiting
  let entry =
    GoRound(
      ..entry,
      awaiting: without_answer(awaiting: entry.awaiting, key: answered.key),
      struck: list.append(entry.struck, struck),
    )
  let round = with_entry(round:, entry:)
  let cancelled = case entry.awaiting, was_awaiting {
    Complete, Pending(deadline:, ..) -> [
      CancelTimer(timer: StrikeDeadline(deadline)),
    ]
    Complete, Complete | Pending(..), _ -> []
  }
  let #(state, written, ticking) = settled(state:, fighter:, round:, now_ms:)
  // The next tick and its hold are set before the target's entry ends, so the retarget that
  // follows a kill finds the hold and starts no path (`chase`). A leash after it leaves
  // `Fighting`, which drops the hold with the fight, and its tick is not started.
  let #(state, ended) = case ends_target, target_dead {
    False, _ -> #(state, [])
    True, True -> fell(state:, fighter:, by: target, now_ms:)
    True, False -> released(state:, fighter:, by: target, now_ms:)
  }
  let ticking = case state.status {
    Fighting(..) -> ticking
    Resting | Returning(..) -> []
  }
  #(state, list.flatten([cancelled, written, ended, ticking]))
}

/// The state holding `round` in place of the open round of its cast id.
fn with_round(state state: State, round round: Round) -> State {
  let assert Fighting(round: main, children:, ..) as fighting = state.status
    as "a round is held only while Fighting"
  let held = fn(listed: Round) {
    case listed.cast_id == round.cast_id {
      True -> round
      False -> listed
    }
  }
  State(
    ..state,
    status: Fighting(
      ..fighting,
      round: option.map(main, held),
      children: list.map(children, held),
    ),
  )
}

/// What the target's answer was: what struck for the round's go, whether the entry
/// ends (a kill or a refusal), and whether the target is dead (a kill or a `Dead`
/// refusal). A strike of a gated attack that landed nothing struck nobody.
fn answer_of(
  answered answered: Answered,
  attack attack: Attack,
) -> #(List(cast_state.Struck), Bool, Bool) {
  let unit_id = answered.key.unit_id
  let gated = !dict.is_empty(attack.gates)
  case answered.outcome {
    strike_tell.Landed(descriptions: [], controls: [], ..) if gated -> #(
      [],
      False,
      False,
    )
    strike_tell.Landed(descriptions:, controls:, ..) -> {
      let killed =
        list.any(descriptions, fn(description) {
          description.damage.killed == 1
        })
      #(
        [
          cast_state.Hit(
            unit_id:,
            unit: cast_state.HitPlayer,
            descriptions:,
            controls:,
            armor_removed: 0,
            ticking: [],
          ),
        ],
        killed,
        killed,
      )
    }
    // A player is never guarded; a unit an event defends answers so while its guard holds.
    strike_tell.Immune(..) -> #([], False, False)
    strike_tell.Deflected(..) -> #(
      [cast_state.Deflected(unit_id:)],
      False,
      False,
    )
    strike_tell.Refused(why: strike_tell.Dead) -> #([], True, True)
    strike_tell.Refused(why: strike_tell.Despawned) -> #([], True, True)
    strike_tell.Refused(why: strike_tell.Returning) -> #([], True, False)
    strike_tell.Refused(why: strike_tell.NotDueling) ->
      panic as "a creature is in no duel: only a duel opponent is told so"
    strike_tell.Refused(why: strike_tell.Defended) ->
      panic as "a defended unit takes a creature's strike: only a player is told so"
  }
}

/// Writes what is ready of the round `round`, which the state then holds: each complete entry
/// at the front of its list, in go order, is written (0x7f4 naming the units struck, the 0x7fb
/// any deflect); an entry waits for every entry before it. When every go is reached and the
/// last entry is written, the cast finishes (0x7fe) and the round is closed. The effects of
/// the writing, then the next attack tick's (the hold, else the interval: `ticking_again`),
/// which only a closed round has.
fn settled(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  now_ms now_ms: Int,
) -> #(State, List(Effect), List(Effect)) {
  let #(ready, waiting) =
    list.split_while(round.go_rounds, fn(entry) { entry.awaiting == Complete })
  let written = list.flat_map(ready, written_entry(fighter:, round:, entry: _))
  case round.stage, waiting {
    Striking, [] -> {
      let assert Fighting(round: main, children:, ..) as fighting = state.status
        as "a round closes only while Fighting"
      let finished =
        list.append(
          written,
          round_ended(
            round:,
            ending: unit_news.CastFinished(cast_id: round.cast_id),
          ),
        )
      // A child's close leaves the attack's round and its tick as they are.
      case main {
        Some(Round(cast_id:, ..)) if cast_id == round.cast_id -> {
          let state = State(..state, status: Fighting(..fighting, round: None))
          let #(state, ticking) =
            ticking_again(state:, fighter:, round:, now_ms:)
          #(state, finished, ticking)
        }
        Some(_) | None -> {
          let children =
            list.filter(children, fn(child) { child.cast_id != round.cast_id })
          #(
            State(..state, status: Fighting(..fighting, children:)),
            finished,
            [],
          )
        }
      }
    }
    Striking, [_, ..] | Charging(..), _ | Finishing(..), _ -> #(
      with_round(state:, round: Round(..round, go_rounds: waiting)),
      written,
      [],
    )
  }
}

/// The go of `entry` written to the viewers: its 0x7f4 naming the units struck, and the
/// 0x7fb when one was deflected.
fn written_entry(
  fighter fighter: Fighter,
  round round: Round,
  entry entry: GoRound,
) -> List(Effect) {
  let cast_id = round.cast_id
  let missed = case cast_frame.creature_missed(cast_id:, struck: entry.struck) {
    Some(missed) -> [ToViewers(unit_news.CastMissed(missed:))]
    None -> []
  }
  [
    ToViewers(
      unit_news.CastWent(go: cast_frame.creature_went(
        cast_id:,
        phase: entry.phase,
        place: entry.place,
        area_effects: round_attack(fighter:, round:).area_effects,
        struck: entry.struck,
      )),
    ),
    ..missed
  ]
}

/// The creature opens a charge on its target: it turns to face it (`turned_to_face`), round
/// `Charging` at go 0 with a `CastEnds` generation, the 0x7ff of the attack's spell to the
/// viewers, and `StartTimer(CastEnds)` for the first go. A special's cooldown starts here, at
/// the cast's start. The attack tick's generation moves on to one no timer carries, so the tick
/// that opened the charge, or a later copy of it, does nothing, and no attack tick starts: the
/// round's close starts it. A field (`Charged.field`) is a round beside the creature's casts,
/// in `children` with no parent: the next attack tick starts here, after the cast time, with
/// the hold it ends.
fn charges(
  state state: State,
  fighter fighter: Fighter,
  attack attack: Attack,
  sighting sighting: Sighting,
  here here: Place,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, turned) =
    turned_to_face(state:, fighter:, target: sighting, here:, now_ms:)
  let here = creature_path.place_at(path: state.path, now_ms:)
  let cast_id = minted(state:, fighter:)
  let #(state, ends) = generation(state)
  let assert Fighting(target:, children:, ..) as fighting = state.status
    as "a creature charges only while Fighting"
  let spell4_id = attack.spell4_id
  let #(round, opened) =
    cast_opened(
      fighter:,
      attack:,
      cast_id:,
      ancestors: [],
      aim: aim_of(state:, fighter:, target:, here:),
      target: Some(cast_target_of(unit: target, sighting:)),
      here:,
      ends:,
      now_ms:,
    )
  let ready_at = case special_named(fighter:, spell4_id:) {
    Ok(special) ->
      dict.insert(state.ready_at, spell4_id.value, now_ms + special.cooldown_ms)
    Error(Nil) -> state.ready_at
  }
  let state =
    State(..state, next_cast: cast_state.number_of(cast_id:) + 1, ready_at:)
  let effects = list.append(turned, opened)
  case attack.cast {
    Charged(field: Some(_), cast_ms:, ..) ->
      tick_after(
        state: State(
          ..state,
          status: Fighting(..fighting, children: list.append(children, [round])),
        ),
        effects:,
        after_ms: cast_ms,
        hold_until_ms: Some(now_ms + cast_ms),
      )
    Charged(field: None, ..) | TargetAlone(..) | Instant | InCone(..) -> {
      let #(state, tick) = generation(state)
      #(
        State(..state, status: Fighting(..fighting, round: Some(round), tick:)),
        effects,
      )
    }
  }
}

/// A cast with a timeline as it opens: its round, waiting for its first go on the `CastEnds`
/// generation `ends`, with the 0x7ff for the viewers and that go's timer.
fn cast_opened(
  fighter fighter: Fighter,
  attack attack: Attack,
  cast_id cast_id: Int,
  ancestors ancestors: List(Ancestor),
  aim aim: area.Pose,
  target target: Option(CastTarget),
  here here: Place,
  ends ends: Int,
  now_ms now_ms: Int,
) -> #(Round, List(Effect)) {
  let assert [first, ..] = creature_combat.gos_of(cast: attack.cast)
    as "a cast with a timeline has a go"
  let draws = case attack.cast {
    Charged(draws:, ..) -> draws
    TargetAlone(..) | Instant | InCone(..) -> []
  }
  let target = at_field_spot(fighter:, attack:, cast_id:, target:)
  let opening =
    opening_of(fighter:, draws:, aim:, here:, target: case target {
      Some(cast_target) -> cast_target.placed
      None -> caster_placed(fighter:, aim:, here:)
    })
  let round =
    Round(
      cast_id:,
      spell4_id: attack.spell4_id,
      ancestors:,
      start: Start(aim:, target:, opening:),
      stage: Charging(ends:, go: 0, started_ms: now_ms),
      go_rounds: [],
      selected: dict.new(),
      hold_dropped: False,
    )
  #(
    round,
    list.append(
      opened_news(fighter:, round:, place: here) |> list.map(ToViewers),
      [
        StartTimer(
          timer: CastEnds(ends),
          after_ms: due_in(started_ms: now_ms, at_ms: first.at_ms, now_ms:),
        ),
      ],
    ),
  )
}

/// What a cast of `attack` on `target` is cast on: the spot where the target stands for a
/// field with a unit of its own, under that unit's id, else the target.
fn at_field_spot(
  fighter fighter: Fighter,
  attack attack: Attack,
  cast_id cast_id: Int,
  target target: Option(CastTarget),
) -> Option(CastTarget) {
  case unit_of_field(attack), target {
    Some(unit), Some(cast_target) ->
      Some(CastSpot(
        unit:,
        placed: telegraph_entries.Placed(
          unit_id: unit_id_range.field_unit_id(
            creature: fighter.unit_id,
            cast_number: cast_state.number_of(cast_id:),
          ),
          place: cast_target.placed.place,
        ),
      ))
    Some(_), None | None, _ -> target
  }
}

/// The unit a cast is cast on, placed as its newest sighting has it.
fn cast_target_of(
  unit unit: UnitAddress,
  sighting sighting: Sighting,
) -> CastTarget {
  CastUnit(
    unit:,
    placed: telegraph_entries.Placed(
      unit_id: sighting.unit_id,
      place: sighting.place,
    ),
  )
}

/// The entries of a cast's 0x7ff: the creature at `here` pointed along `aim`, and the unit it
/// is cast on.
fn opening_of(
  fighter fighter: Fighter,
  draws draws: List(telegraph_entries.Draw),
  aim aim: area.Pose,
  here here: Place,
  target target: telegraph_entries.Placed,
) -> telegraph_entries.Opening {
  telegraph_entries.opening_of(
    draws:,
    caster: caster_placed(fighter:, aim:, here:),
    target: Some(target),
  )
}

/// The creature at `here`, pointed along `aim`, as a cast's 0x7ff places it.
fn caster_placed(
  fighter fighter: Fighter,
  aim aim: area.Pose,
  here here: Place,
) -> telegraph_entries.Placed {
  telegraph_entries.Placed(
    unit_id: fighter.unit_id,
    place: start_place.turned(
      place: here,
      facing: start_place.Facing(..start_place.facing(here), yaw: aim.yaw),
    ),
  )
}

/// Milliseconds from `now_ms` until a go counted `at_ms` from the cast's start at `started_ms`
/// is due, never below 0: a timer handled late does not push the gos after it.
fn due_in(
  started_ms started_ms: Int,
  at_ms at_ms: Int,
  now_ms now_ms: Int,
) -> Int {
  int.max(0, started_ms + at_ms - now_ms)
}

/// A `CastEnds` timer fired: the go of the open round that waits for this generation is
/// reached, or the field that waits for its finish is closed with its last answer, or the
/// child that waits for it is cast; any other generation is stale.
fn cast_ends(
  state state: State,
  fighter fighter: Fighter,
  generation generation: Int,
  viewers viewers: Set(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let waited_for =
    list.find(open_rounds(state:), fn(round) {
      case round.stage {
        Charging(ends:, ..) | Finishing(ends:) -> ends == generation
        Striking -> False
      }
    })
  case waited_for, state.status {
    Ok(Round(stage: Finishing(..), ..) as round), _ -> {
      let #(state, written, ticking) =
        settled(
          state:,
          fighter:,
          round: Round(..round, stage: Striking),
          now_ms:,
        )
      #(state, list.append(written, ticking))
    }
    Ok(round), _ -> go_reached(state:, fighter:, round:, viewers:, now_ms:)
    Error(Nil), Fighting(waiting:, ..) as fighting ->
      case list.partition(waiting, fn(child) { child.ends == generation }) {
        #([due], waiting) ->
          open_child(
            state: State(..state, status: Fighting(..fighting, waiting:)),
            fighter:,
            ancestors: due.ancestors,
            attack: chain_attack(
              fighter:,
              ancestors: due.ancestors,
              spell4_id: due.spell4_id,
            ),
            on: due.on,
            viewers:,
            now_ms:,
          )
        _ -> #(state, [])
      }
    Error(Nil), Resting | Error(Nil), Returning(..) -> #(state, [])
  }
}

/// A go of an open charge is due (`CastEnds` of the round's generation, C alive and Fighting).
/// The go joins the round's entries in go order (`GoRound`). A go that strikes selects the
/// fighters on the threat list inside the shapes of its own strike (`shared/spell/spell_area`,
/// `shared/combat/area` select), or, for a later go of a phase an earlier go had, takes the
/// fighters that go selected, and tells each to take the blows that name the go (`strikes_sent`);
/// a go with no strike, or whose strike finds no one inside, or no centre (`centre_of`: a row on
/// a target that is no longer a viewer), is an empty entry, complete at once. The `CastEnds` of
/// the next go is armed, of a new generation, for what is left of its due time; after the last
/// go the round is `Striking`, or `Finishing` with its finish timer armed when its field's
/// channel ends later. Whatever is ready is then written (`settled`), so a go is
/// written only after every go before it, and the cast finishes after its last entry. A go that
/// turns the creature starts the turn, and its children are cast or wait for their delay. A
/// state is held then only for a child with no cast bar, a field another cast started or a
/// field past its first go: one that took hold between the gos broke every other cast
/// (`charge_broken`), and its `CastEnds` is stale.
fn go_reached(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  viewers viewers: Set(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let attack = round_attack(fighter:, round:)
  let gos = creature_combat.gos_of(cast: attack.cast)
  let assert Charging(go: index, started_ms:, ..) = round.stage
    as "a go is reached only by a charging round"
  let assert Ok(this) = list.first(list.drop(gos, index))
    as "the round's go is one of the attack's gos"
  let here = creature_path.place_at(path: state.path, now_ms:)
  let #(state, round, entry, struck) = case this.strike {
    Some(strike) ->
      go_strikes(
        state:,
        fighter:,
        round:,
        attack:,
        strike:,
        index:,
        phase: this.phase,
        viewers:,
        here:,
        now_ms:,
      )
    None -> #(
      state,
      round,
      no_strike(index:, phase: this.phase, place: here),
      [],
    )
  }
  let #(state, stage, armed) = case list.first(list.drop(gos, index + 1)) {
    Ok(next) -> {
      let #(state, ends) = generation(state)
      #(state, Charging(ends:, go: index + 1, started_ms:), [
        StartTimer(
          timer: CastEnds(ends),
          after_ms: due_in(started_ms:, at_ms: next.at_ms, now_ms:),
        ),
      ])
    }
    Error(Nil) ->
      case attack.cast {
        Charged(
          field: Some(creature_combat.Field(finish_after_ms: Some(at_ms), ..)),
          ..,
        ) -> {
          let #(state, ends) = generation(state)
          #(state, Finishing(ends:), [
            StartTimer(
              timer: CastEnds(ends),
              after_ms: due_in(started_ms:, at_ms:, now_ms:),
            ),
          ])
        }
        Charged(..) | TargetAlone(..) | Instant | InCone(..) -> #(
          state,
          Striking,
          [],
        )
      }
  }
  let round =
    Round(..round, stage:, go_rounds: list.append(round.go_rounds, [entry]))
  // The move is made before the round is settled, so a cast that closes here starts no chase
  // in the flight; its news goes after the go's 0x7f4 (a guess).
  let #(state, moved) =
    self_moved(
      state:,
      fighter:,
      round:,
      move: this.move,
      go: index,
      viewers:,
      now_ms:,
    )
  let #(state, written, ticking) = settled(state:, fighter:, round:, now_ms:)
  let #(state, turned) = turning(state:, fighter:, turn: this.turn, now_ms:)
  let #(state, children) =
    started(
      state:,
      fighter:,
      round:,
      attack:,
      children: this.starts,
      selected: dict.get(round.selected, this.phase) |> result.unwrap([]),
      viewers:,
      now_ms:,
    )
  #(
    state,
    list.flatten([struck, armed, written, moved, turned, children, ticking]),
  )
}

/// The creature starts the go's turn on itself from the facing it has, when it can turn.
fn turning(
  state state: State,
  fighter fighter: Fighter,
  turn turn: Option(creature_combat.Turn),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case turn, cannot_move(fighter:), state.status {
    Some(creature_combat.Turn(turns:, duration_ms:)), False, Fighting(..) -> {
      let from =
        facing_of(
          state:,
          here: creature_path.place_at(path: state.path, now_ms:),
        )
      let face =
        creature_turn.Spinning(from:, turns:, duration_ms:, started_ms: now_ms)
      #(State(..state, turn: face, facing: from), [
        ToViewers(unit_news.CreatureFaces(face:, at_ms: now_ms)),
      ])
    }
    None, _, _
    | Some(_), True, _
    | Some(_), False, Resting
    | Some(_), False, Returning(..)
    -> #(state, [])
  }
}

/// The children a go of the round `round`, a cast of `attack`, starts, in their order: one on
/// the creature, one on each unit the go selected that passes the child's facing gate, or one at
/// the cast's target; each cast at once, or waiting for its delay.
fn started(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  attack attack: Attack,
  children children: List(creature_combat.Child),
  selected selected: List(UnitAddress),
  viewers viewers: Set(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let ancestors =
    list.append(round.ancestors, [
      Ancestor(cast_id: round.cast_id, spell4_id: round.spell4_id),
    ])
  let casts =
    list.flat_map(children, fn(child) {
      case child.on {
        creature_combat.OnBoss -> [#(child, OnCreature)]
        creature_combat.OnTarget ->
          case at_parents_target(round:, attack:) {
            Ok(on) -> [#(child, on)]
            Error(Nil) -> []
          }
        creature_combat.OnEachStruck(faced:) ->
          list.filter(selected, faces(state:, gate: faced, unit: _, now_ms:))
          |> list.map(fn(unit) { #(child, OnUnit(unit:)) })
      }
    })
  let #(state, effects) =
    list.map_fold(over: casts, from: state, with: fn(state, cast) {
      let #(child, on) = cast
      case child.after_ms, state.status {
        0, _ ->
          open_child(
            state:,
            fighter:,
            ancestors:,
            attack: child.attack,
            on:,
            viewers:,
            now_ms:,
          )
        after_ms, Fighting(waiting:, ..) as fighting -> {
          let #(state, ends) = generation(state)
          let due =
            Waiting(ends:, ancestors:, spell4_id: child.attack.spell4_id, on:)
          #(
            State(
              ..state,
              status: Fighting(..fighting, waiting: list.append(waiting, [due])),
            ),
            [StartTimer(timer: CastEnds(ends), after_ms:)],
          )
        }
        _, Resting | _, Returning(..) -> #(state, [])
      }
    })
  #(state, list.flatten(effects))
}

/// Where a child at its parent's target (`creature_combat.OnTarget`) is cast: where the
/// parent's picture lies when the parent's area is fixed at its target, else on the unit the
/// parent is cast on. None for a parent cast on no one.
fn at_parents_target(
  round round: Round,
  attack attack: Attack,
) -> Result(ChildTarget, Nil) {
  let fixed_at_target = case attack.cast {
    Charged(anchor:, ..) -> anchor == area.FixedAtTarget
    TargetAlone(..) | Instant | InCone(..) -> False
  }
  case round.start.target {
    None -> Error(Nil)
    Some(CastSpot(..)) ->
      panic as "a field starts no child at its target (creature_attack.FieldStartsAtTarget)"
    Some(CastUnit(unit:, ..) as cast_target) ->
      case fixed_at_target {
        True -> Ok(AtPicture(cast_target:))
        False -> Ok(OnUnit(unit:))
      }
  }
}

/// A child cast opens: nothing when the creature no longer fights, holds a state and the child
/// is no field, or the unit it is cast on is off the threat list or out of the world. It casts
/// from the creature's place now, along the creature's facing, or toward what it is cast on.
/// It starts no cooldown and no attack tick. One with a cast time and a cast bar holds the creature (`child_holds`).
fn open_child(
  state state: State,
  fighter fighter: Fighter,
  ancestors ancestors: List(Ancestor),
  attack attack: Attack,
  on on: ChildTarget,
  viewers viewers: Set(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let held = fighter.holds_a_state && option.is_none(field_of(attack))
  case state.status, held {
    Fighting(threat:, children:, ..) as fighting, False -> {
      let cast_target = case on {
        OnCreature -> Ok(None)
        AtPicture(cast_target:) -> Ok(Some(cast_target))
        OnUnit(unit:) ->
          case
            dict.has_key(threat, unit) && set.contains(viewers, unit),
            dict.get(state.sightings, unit)
          {
            True, Ok(sighting) -> Ok(Some(cast_target_of(unit:, sighting:)))
            _, _ -> Error(Nil)
          }
      }
      case cast_target {
        Error(Nil) -> #(state, [])
        Ok(cast_target) -> {
          let body = place_at(state:, now_ms:)
          let here = case cast_target {
            Some(cast_target) ->
              start_place.turned(
                place: body,
                facing: creature_turn.toward(
                  from: body,
                  target: cast_target.placed.place,
                  kept: start_place.facing(body),
                ),
              )
            None -> body
          }
          let cast_id = minted(state:, fighter:)
          let #(state, ends) = generation(state)
          let #(round, opened) =
            cast_opened(
              fighter:,
              attack:,
              cast_id:,
              ancestors:,
              aim: area.pose_of(place: here),
              target: cast_target,
              here:,
              ends:,
              now_ms:,
            )
          #(
            State(
              ..state,
              next_cast: cast_state.number_of(cast_id:) + 1,
              status: Fighting(
                ..fighting,
                children: list.append(children, [round]),
              ),
            ),
            opened,
          )
        }
      }
    }
    Fighting(..), True | Resting, _ | Returning(..), _ -> #(state, [])
  }
}

/// Whether the unit passes the facing gate, if any: the arc is judged from its newest place and
/// facing and the creature's, at `now_ms` (`Prerequisite` type 108).
fn faces(
  state state: State,
  gate gate: Option(prerequisite.Prerequisite),
  unit unit: UnitAddress,
  now_ms now_ms: Int,
) -> Bool {
  case gate, dict.get(state.sightings, unit) {
    None, _ -> True
    Some(_), Error(Nil) -> False
    Some(gate), Ok(sighting) ->
      prerequisite.check(
        prerequisite: gate,
        subject: prerequisite.Subject(
          ..prerequisite.of_world(),
          seen: prerequisite.PlaceOnly,
          positions: prerequisite.Placed(
            first: area.pose_of(place: sighting.place),
            second: area.pose_of(place: place_at(state:, now_ms:)),
          ),
        ),
      )
      == prerequisite.Passes
  }
}

/// The go that strikes: the fighters inside the shapes of its strike, less those the cast leaves
/// out, or for a later go of a phase those its first go selected that are still on the threat
/// list. Each is told to take the go's blows, only one that passes the strike's facing gate, and
/// its states. A go of a phase the round holds a selection for is a later go of it. The round
/// with the go's selection, the entry of the go and the strikes sent; an entry with nobody
/// awaited when no one is struck.
fn go_strikes(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  attack attack: Attack,
  strike strike: creature_combat.GoStrike,
  index index: Int,
  phase phase: Int,
  viewers viewers: Set(UnitAddress),
  here here: Place,
  now_ms now_ms: Int,
) -> #(State, Round, GoRound, List(Effect)) {
  let assert Fighting(threat:, target:, under:, ..) as fighting = state.status
    as "a go is reached only while Fighting"
  let earlier = dict.get(round.selected, phase)
  let found = case earlier, attack.cast {
    Ok(units), _ ->
      list.filter_map(units, fn(unit) {
        dict.get(threat, unit) |> result.map(pair.new(unit, _))
      })
      |> with_sightings(state:, fighters: _)
    Error(Nil), Charged(area: row, anchor:, aims_at_target:, ..) ->
      case
        centre_of(
          state:,
          fighter:,
          round:,
          anchor:,
          aims_at_target:,
          target:,
          viewers:,
          here:,
        )
      {
        Some(centre) ->
          inside_rectangle(
            state:,
            row:,
            inside: strike.inside,
            centre:,
            fighters: unit_address.sorted_entries(threat),
            seed: go_seed(cast_id: round.cast_id, go: index),
          )
        None -> []
      }
    Error(Nil), TargetAlone(..) ->
      cast_target_in_reach(state:, attack:, round:, threat:, viewers:, here:)
    Error(Nil), Instant | Error(Nil), InCone(..) ->
      panic as "a go is a go of a charged attack"
  }
  let found =
    list.filter(found, fn(one) {
      !list.any(attack.leaves_out, fn(spell4_id) {
        case dict.get(under, #(one.0, spell4_id.value)) {
          Ok(until_ms) -> until_ms > now_ms
          Error(Nil) -> False
        }
      })
    })
  let selected = list.map(found, fn(one) { one.0 })
  let under = case attack.holds_ms {
    0 -> under
    holds_ms ->
      list.fold(selected, under, fn(under, unit) {
        dict.insert(under, #(unit, attack.spell4_id.value), now_ms + holds_ms)
      })
  }
  let state = State(..state, status: Fighting(..fighting, under:))
  let round = case earlier {
    Ok(_) -> round
    Error(Nil) ->
      Round(..round, selected: dict.insert(round.selected, phase, selected))
  }
  let #(state, entry, sent) =
    strikes_sent(
      state:,
      fighter:,
      round:,
      attack:,
      strike:,
      index:,
      phase:,
      place: here,
      struck: found,
      now_ms:,
    )
  #(state, round, entry, sent)
}

/// The one fighter a cast with no area strikes: the unit it is cast on, while it is a viewer
/// (`cast_target_in_world`), on the threat list and in reach of the creature's place now
/// (`reach_of`: the spell's `targetMaxRange`, the creature's radius and the target's), by its
/// newest sighting. Nobody when it died, left the threat list, is out of the world or has moved
/// out of reach by the go; the cast still holds.
fn cast_target_in_reach(
  state state: State,
  attack attack: Attack,
  round round: Round,
  threat threat: Dict(UnitAddress, Threat),
  viewers viewers: Set(UnitAddress),
  here here: Place,
) -> List(#(UnitAddress, Threat, Sighting)) {
  case cast_target_in_world(round:, viewers:) {
    // A field's spot is no fighter: its cast strikes by its area.
    None | Some(CastSpot(..)) -> []
    Some(CastUnit(unit:, ..)) ->
      case dict.get(threat, unit), dict.get(state.sightings, unit) {
        Ok(entry), Ok(sighting) ->
          case
            creature_path.distance(from: here, to: sighting.place)
            <=. reach_of(attack:, target: sighting)
          {
            True -> [#(unit, entry, sighting)]
            False -> []
          }
        _, _ -> []
      }
  }
}

/// Each fighter gets the attack's strike for the go, keyed `AtGo(index)`, with
/// the blows that name the go (`creature_life.offence_of_go`) when it passes the strike's facing
/// gate, and the go's states, and the go's deadline starts. The go's entry awaits each of them.
/// A fighter with neither blow nor state is told nothing.
fn strikes_sent(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  attack attack: Attack,
  strike strike: creature_combat.GoStrike,
  index index: Int,
  phase phase: Int,
  place place: Place,
  struck struck: List(#(UnitAddress, Threat, Sighting)),
  now_ms now_ms: Int,
) -> #(State, GoRound, List(Effect)) {
  let offence = creature_life.offence_of_go(attack:, strike:)
  let blows = fn(unit) {
    case faces(state:, gate: strike.faced, unit:, now_ms:) {
      True -> offence
      False -> hit.Offence(..offence, blows: [])
    }
  }
  let struck =
    list.filter(struck, fn(found) {
      strike.states != [] || blows(found.0).blows != []
    })
  use <- bool.guard(
    when: struck == [],
    return: #(state, no_strike(index:, phase:, place:), []),
  )
  let #(state, deadline) = generation(state)
  let #(state, keyed) =
    list.map_fold(over: struck, from: state, with: fn(state, found) {
      let #(address, _, sighting) = found
      let #(state, controls) =
        controls_of(state:, fighter:, states: strike.states)
      #(
        state,
        #(
          address,
          strike_tell.Key(
            cast_id: round.cast_id,
            occasion: strike_tell.AtGo(phase: index),
            unit_id: sighting.unit_id,
          ),
          controls,
        ),
      )
    })
  let entry =
    GoRound(
      index:,
      phase:,
      place:,
      awaiting: pending(
        deadline:,
        keys: dict.from_list(list.map(keyed, fn(found) { #(found.1, found.0) })),
      ),
      struck: [],
      states: list.filter_map(keyed, fn(found) {
        case found.2 {
          [] -> Error(Nil)
          controls ->
            Ok(StatesTold(
              key: found.1,
              to: found.0,
              instance_ids: list.map(controls, fn(control) {
                control.instance_id
              }),
            ))
        }
      }),
    )
  let strikes =
    list.map(keyed, fn(found) {
      ToPlayer(
        to: found.0,
        told: Attacks(tell: strike_tell.Strike(
          key: found.1,
          from: fighter.address,
          striker: CreatureStriker(
            unit_id: fighter.unit_id,
            spell4_id: attack.spell4_id,
          ),
          offence: blows(found.0),
          controls: found.2,
          gates: list.filter(gates_of(attack:), fn(gate) {
            list.contains(strike.spell4_effects_ids, gate.effect_id)
          }),
          stack: None,
        )),
      )
    })
  #(
    state,
    entry,
    list.append(strikes, [
      StartTimer(
        timer: StrikeDeadline(deadline),
        after_ms: strike_tell.deadline_ms,
      ),
    ]),
  )
}

/// The states the go puts on one struck unit: a `ControlTell` for each of the go's state
/// rows, its instance id `crowd_control.instance_id(creature unit id, count)` of the
/// creature's own counter (`State.controls_told`), which runs on across rounds so no two
/// states of the creature share an id. The tell carries the row as it was loaded; the struck
/// unit decides the length. A forced-move row is not carried, so `throw` is `None`.
fn controls_of(
  state state: State,
  fighter fighter: Fighter,
  states states: List(creature_combat.GoState),
) -> #(State, List(strike_tell.ControlTell)) {
  let #(controls_told, controls) =
    list.map_fold(over: states, from: state.controls_told, with: fn(told, go) {
      let told = told + 1
      #(
        told,
        strike_tell.ControlTell(
          effect_id: go.effect_id,
          instance_id: crowd_control.instance_id(
            caster_unit_id: fighter.unit_id,
            count: told,
          ),
          row: go.row,
          keeps_full_length: go.keeps_full_length,
          throw: None,
        ),
      )
    })
  #(State(..state, controls_told:), controls)
}

/// A go that struck nobody: nothing is awaited and no state was told.
fn no_strike(
  index index: Int,
  phase phase: Int,
  place place: Place,
) -> GoRound {
  GoRound(index:, phase:, place:, awaiting: Complete, struck: [], states: [])
}

/// How a round ends, for what it tells of the states it put on other units: with the go of the
/// entry written (the deadline, the leash and a broken charge write the entries reached, and
/// a go lists the states of the answers that came in), or with no go written (the death
/// writes none, only the 0x7fe).
type Closing {
  GoWritten
  NoGoWritten
}

/// What the creature tells when its round ends at `closing`, for each state it told that no
/// written go names: `Unlisted` naming the instance ids of that strike, told to the address
/// the strike went to, so the unit ends the states it landed
/// (genesis_prime/unit/life/player_control `unlisted`) and the client's 0x87f is not left
/// waiting for a go that lists the id (`opcode.0x87f`). With `GoWritten` the go names the
/// states of the strikes answered, so only the strikes of `entries` still awaited are told;
/// with `NoGoWritten` none is named, so every strike of `entries` is told, answered or not.
/// A creature whose process crashes tells none: the unit's timer ends the state.
fn unlisted_of(
  entries entries: List(GoRound),
  closing closing: Closing,
) -> List(Effect) {
  list.flat_map(entries, fn(entry) {
    list.filter_map(entry.states, fn(told) {
      let named_by_no_go = case closing, entry.awaiting {
        NoGoWritten, _ -> True
        GoWritten, Pending(keys:, ..) -> dict.has_key(keys, told.key)
        GoWritten, Complete -> False
      }
      case named_by_no_go {
        True ->
          Ok(ToPlayer(
            to: told.to,
            told: strike_tell.Unlisted(
              key: told.key,
              instance_ids: told.instance_ids,
            ),
          ))
        False -> Error(Nil)
      }
    })
  })
}

/// Where the creature points now: the creature that cannot move is a turret, which turns
/// its aim toward its 0x908 target by itself, so it points from its place along the
/// bearing to that player, by the player's newest sighting (`area.bearing` with yaw 0 is the
/// yaw that faces the target, `movement_command.kind_14.facing`), or along its own facing when
/// it has no sighting of it. A creature that can move is turned only by the server
/// (`creature.facing`), and `turned_to_face` turned it when the cast began, so it points
/// along its own facing, as the client draws a telegraph on the caster by the caster's yaw.
fn aim_of(
  state state: State,
  fighter fighter: Fighter,
  target target: UnitAddress,
  here here: Place,
) -> area.Pose {
  let body = area.pose_of(place: turned_place(state:, place: here))
  case cannot_move(fighter:), dict.get(state.sightings, target) {
    True, Ok(sighting) -> facing_toward(body:, place: sighting.place)
    True, Error(Nil) | False, _ -> body
  }
}

/// The pose `body` turned to face the place.
fn facing_toward(body body: area.Pose, place place: Place) -> area.Pose {
  area.Pose(
    ..body,
    yaw: area.bearing(from: body.at, target: area.point_of(place:), yaw: 0.0),
  )
}

/// Where the strike go's area is centred, which is where the client draws it, or none when
/// the picture is gone and nobody is struck. A row the client drew at the 0x7ff's entries
/// (`FixedAtCaster`, `FixedAtTarget`) is centred on the pose the entry holds, the creature's
/// or the cast target's at the cast's start, so a creature that was thrown, a turret whose
/// target walked round it or a target that stepped out still strikes the picture. A row the
/// client draws on the caster each frame (`FollowsCaster`) is centred where the creature
/// points now (`aim_of`), except that a creature that cannot move holds the aim it had at the
/// start unless the spell's aim follows its 0x908 target (`0x14046cdc0.turret_cast_aim`). A
/// row the client draws on the cast's target each frame (`FollowsTarget`) is centred on the
/// target's newest sighting, with its facing.
///
/// A row on the cast's target, following or fixed, is bound to the target's unit: the client
/// drops a telegraph when it cannot find that unit in its world (`0x14054b1b0.unit_gone`,
/// which holds for a server-placed row too), not when the unit leaves the fight. So the row is struck while the target is a viewer, a target
/// that died or left the threat list still being in the world, and nobody is struck once
/// the target is no longer a viewer (`Unseen`: it left, logged out, camped or was
/// despawned). A field's spot holds its own unit, which its viewers keep, so its rows are
/// struck whoever has left.
fn centre_of(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  anchor anchor: area.Anchor,
  aims_at_target aims_at_target: Bool,
  target target: UnitAddress,
  viewers viewers: Set(UnitAddress),
  here here: Place,
) -> Option(area.Pose) {
  // A cast on no one unit is a child on the creature itself, which its 0x7ff names as its
  // primary target: a row on the target is on the creature.
  let anchor = case round.start.target {
    Some(_) -> anchor
    None ->
      case anchor {
        area.FixedAtTarget | area.FixedAtCaster -> area.FixedAtCaster
        area.FollowsTarget | area.FollowsCaster -> area.FollowsCaster
      }
  }
  case anchor, cannot_move(fighter:) && !aims_at_target {
    area.FixedAtCaster, _ | area.FollowsCaster, True -> Some(round.start.aim)
    area.FollowsCaster, False -> Some(aim_of(state:, fighter:, target:, here:))
    area.FixedAtTarget, _ ->
      option.map(cast_target_in_world(round:, viewers:), fn(cast_target) {
        area.pose_of(place: cast_target.placed.place)
      })
    area.FollowsTarget, _ ->
      option.map(cast_target_in_world(round:, viewers:), fn(cast_target) {
        area.pose_of(place: seen_target(state:, cast_target:).place)
      })
  }
}

/// Where what a charge is cast on is now: the newest sighting of the unit, or a field's spot,
/// which stays and has no radius.
fn seen_target(
  state state: State,
  cast_target cast_target: CastTarget,
) -> forced_move.Reference {
  case cast_target {
    CastUnit(unit:, ..) -> {
      let assert Ok(sighting) = dict.get(state.sightings, unit)
        as "a cast target was sighted, and a sighting is never dropped"
      forced_move.Reference(place: sighting.place, radius: sighting.hit_radius)
    }
    CastSpot(placed:, ..) ->
      forced_move.Reference(place: placed.place, radius: 0.0)
  }
}

/// What the round's charge is cast on while it is in the viewers' world: a player while its
/// address is a viewer of the creature, a field's spot whoever watches; none for a cast on
/// no one.
fn cast_target_in_world(
  round round: Round,
  viewers viewers: Set(UnitAddress),
) -> Option(CastTarget) {
  option.then(round.start.target, fn(cast_target) {
    case cast_target {
      CastSpot(..) -> Some(cast_target)
      CastUnit(unit:, ..) ->
        case set.contains(viewers, unit) {
          True -> Some(cast_target)
          False -> None
        }
    }
  })
}

/// The seed of a go's Random order: the cast and the go mixed, not added, so each go of a cast
/// selects anew and shares its order with no go of the next cast. A server choice: the client
/// names the order and ranks nothing (`Spell4AoeTargetConstraints.targetSelection` 3).
fn go_seed(cast_id cast_id: Int, go go: Int) -> Int {
  cast_id * 0x10000 + go
}

/// The fighters of the threat list, by their newest sightings, that the attack's area
/// selects around the pose `centre`, the unit the area is placed on and its facing, in the
/// area row's order and at most its target count; a Random order is by `seed` (`go_seed`), so
/// the same go of the same cast strikes the same fighters.
fn inside_rectangle(
  state state: State,
  row row: Row,
  inside inside: Inside,
  centre centre: area.Pose,
  fighters fighters: List(#(UnitAddress, Threat)),
  seed seed: Int,
) -> List(#(UnitAddress, Threat, Sighting)) {
  let seen = with_sightings(state:, fighters:)
  area.select_ordered(
    candidates: list.map(seen, fn(found) {
      area.Candidate(
        unit_id: { found.2 }.unit_id,
        at: area.point_of(place: { found.2 }.place),
        hit_radius: { found.2 }.hit_radius,
        health: 0,
        missing_health: 0,
      )
    }),
    centre:,
    row:,
    inside:,
    seed:,
  )
  |> list.filter_map(fn(unit_id) {
    list.find(seen, fn(found) { { found.2 }.unit_id == unit_id })
  })
}

/// The fighters with their newest sightings, less any the creature has none of.
fn with_sightings(
  state state: State,
  fighters fighters: List(#(UnitAddress, Threat)),
) -> List(#(UnitAddress, Threat, Sighting)) {
  list.filter_map(fighters, fn(entry) {
    dict.get(state.sightings, entry.0)
    |> result.map(fn(sighting) { #(entry.0, entry.1, sighting) })
  })
}

/// The one starter of the attack tick after a round of a charged attack: when the round of
/// `round` closes and the creature still fights, the next tick starts after the attack's hold
/// when it has one (`Charged.hold_ms`, standing in the `Hold` until the tick), else, and for
/// a round with `hold_dropped`, after the attack interval (`next_tick`). The attack tick of an attack with no cast time starts at its
/// strike (`attacks`), and a creature that left the fight has none, so no round has two ticks.
/// It reads the round's own attack (`attack_named`), not `fighter.attack`: an instant attack
/// and a charged special can alternate.
fn ticking_again(
  state state: State,
  fighter fighter: Fighter,
  round round: Round,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case state.status, attack_named(fighter:, spell4_id: round.spell4_id).cast {
    Fighting(..), Charged(hold_ms:, ..)
    | Fighting(..), TargetAlone(hold_ms:, ..)
      if hold_ms > 0 && !round.hold_dropped
    ->
      tick_after(
        state:,
        effects: [],
        after_ms: hold_ms,
        hold_until_ms: Some(now_ms + hold_ms),
      )
    Fighting(..), Charged(..) | Fighting(..), TargetAlone(..) ->
      next_tick(state:, fighter:, effects: [])
    Fighting(..), Instant
    | Fighting(..), InCone(..)
    | Resting, _
    | Returning(..), _
    -> #(state, [])
  }
}

/// The attack of the spell `spell4_id`: one of the fighter's auto-attacks, or the special that
/// casts it. A round names its spell by this id, so each go works its strike out from the
/// fighter as it is then.
fn attack_named(
  fighter fighter: Fighter,
  spell4_id spell4_id: Spell4Id,
) -> Attack {
  case
    list.find([fighter.attack, ..fighter.alternates], fn(candidate) {
      candidate.spell4_id == spell4_id
    })
  {
    Ok(found) -> found
    Error(Nil) ->
      case special_named(fighter:, spell4_id:) {
        Ok(special) -> special.attack
        Error(Nil) ->
          panic as "a round names one of the fighter's auto-attacks or specials"
      }
  }
}

/// The attack of an open round (`chain_attack`).
fn round_attack(fighter fighter: Fighter, round round: Round) -> Attack {
  chain_attack(fighter:, ancestors: round.ancestors, spell4_id: round.spell4_id)
}

/// The attack of the spell `spell4_id` cast below `ancestors`: with none, the fighter's own;
/// else the child reached from the first one's attack through the children each one's gos
/// start.
fn chain_attack(
  fighter fighter: Fighter,
  ancestors ancestors: List(Ancestor),
  spell4_id spell4_id: Spell4Id,
) -> Attack {
  case ancestors {
    [] -> attack_named(fighter:, spell4_id:)
    [first, ..below] ->
      list.fold(
        list.append(list.map(below, fn(above) { above.spell4_id }), [spell4_id]),
        attack_named(fighter:, spell4_id: first.spell4_id),
        child_attack,
      )
  }
}

/// The child that casts `spell4_id` among those the attack `parent` starts.
fn child_attack(parent: Attack, spell4_id: Spell4Id) -> Attack {
  let assert Ok(child) =
    creature_combat.gos_of(cast: parent.cast)
    |> list.flat_map(fn(go) { go.starts })
    |> list.find(fn(child) { child.attack.spell4_id == spell4_id })
    as "a child round names a child its parent starts"
  child.attack
}

/// The special of the fighter that casts the spell `spell4_id`.
fn special_named(
  fighter fighter: Fighter,
  spell4_id spell4_id: Spell4Id,
) -> Result(Special, Nil) {
  list.find(fighter.specials, fn(special) {
    special.attack.spell4_id == spell4_id
  })
}

/// The attack the creature goes for at `now_ms`: the first of `fighter.specials` whose `ready_at`
/// has passed (absent is ready) and whose health window holds the creature's health
/// (`in_window`); else the next auto-attack (`next_auto`). It is the next
/// auto-attack whenever the creature `holds_a_state` (a charge starts only while none is held).
/// The target's distance does not choose: a ready special whose reach the target is beyond is
/// gone for, so `ticked` and `chase` close to the special's reach even where the attack already
/// reaches, and to an alternate's reach when it is the next; the leash keeps the lead's reach.
fn chosen(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> Attack {
  use <- bool.guard(
    when: fighter.holds_a_state,
    return: next_auto(state:, fighter:),
  )
  let ready =
    list.find(fighter.specials, fn(special) {
      let due = case dict.get(state.ready_at, special.attack.spell4_id.value) {
        Ok(ready_at) -> now_ms >= ready_at
        Error(Nil) -> True
      }
      due && in_window(fighter:, special:)
    })
  case ready {
    Ok(special) -> special.attack
    Error(Nil) -> next_auto(state:, fighter:)
  }
}

/// Whether the creature's health, in percent of its maximum, is above the special's
/// `health_above` and at most its `health_at_most`. Health above the maximum counts as full.
fn in_window(fighter fighter: Fighter, special special: Special) -> Bool {
  let percent_of_maximum = int.min(fighter.health, fighter.max_health) * 100
  percent_of_maximum > special.health_above * fighter.max_health
  && percent_of_maximum <= special.health_at_most * fighter.max_health
}

/// The auto-attack whose turn it is: `fighter.attack` and `fighter.alternates` in order, at
/// the remainder of the auto-attacks struck this fight over their number. A special cast or
/// an attack a state refused does not move it.
fn next_auto(state state: State, fighter fighter: Fighter) -> Attack {
  let autos = [fighter.attack, ..fighter.alternates]
  let assert Ok(attack) =
    autos
    |> list.drop(state.autos_struck % list.length(autos))
    |> list.first
    as "the remainder is below the number of auto-attacks"
  attack
}

/// The creature that can move turns to face its target before the 0x7ff of a charge, and
/// stands still through the cast and the hold (`casting_or_holding`): one `CreatureMoved` of a
/// one-point timed path at its place now, turned along the bearing to the target
/// (`movement_command.kind_14`), which also stops a path it was running. The client never
/// turns a creature by itself (`creature.facing`), so the facing it holds when the 0x7ff
/// arrives is the yaw of the entries the 0x7ff carries (a cone with flag 0x4000 is drawn from
/// them and stays there, `0x14054b1b0.fixed_placement`) and the facing a cone drawn on the
/// caster each frame follows (`0x14054b1b0.follows_caster`); the strike go's area points along it
/// (`aim_of`). A creature that cannot move aims itself (a turret, `0x14046cdc0.turret_cast_aim`):
/// it sends none.
fn turned_to_face(
  state state: State,
  fighter fighter: Fighter,
  target target: Sighting,
  here here: Place,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: cannot_move(fighter:), return: #(state, []))
  let facing =
    creature_turn.toward(from: here, target: target.place, kept: state.facing)
  let path = Timed(first: #(now_ms, here), rest: [], turned_to: Some(facing))
  #(State(..state, path:, turn: Fixed(facing:)), [
    ToViewers(unit_news.CreatureMoved(path:)),
  ])
}

/// Every open round and waiting child ends at the leash: every timer a round waits on is
/// cancelled, every entry reached is written in go order with what was struck so far, then its
/// cast finishes (0x7fe); each waiting child's timer is cancelled and it is never cast.
fn rounds_ended(
  state state: State,
  fighter fighter: Fighter,
) -> #(State, List(Effect)) {
  case state.status {
    Fighting(waiting:, ..) as fighting -> {
      let ended =
        list.flat_map(open_rounds(state:), fn(round) {
          closed_round(
            fighter:,
            round:,
            ending: unit_news.CastFinished(cast_id: round.cast_id),
          )
        })
      #(
        State(
          ..state,
          status: Fighting(..fighting, round: None, children: [], waiting: []),
        ),
        list.append(ended, waiting_cancelled(waiting:)),
      )
    }
    Resting | Returning(..) -> #(state, [])
  }
}

fn waiting_cancelled(waiting waiting: List(Waiting)) -> List(Effect) {
  list.map(waiting, fn(child) { CancelTimer(timer: CastEnds(child.ends)) })
}

/// A round closed before its time: its timers are cancelled, every entry it reached is written,
/// and its viewers are told `ending`.
fn closed_round(
  fighter fighter: Fighter,
  round round: Round,
  ending ending: unit_news.News,
) -> List(Effect) {
  list.flatten([
    cancels_of(round:),
    unlisted_of(entries: round.go_rounds, closing: GoWritten),
    written_all(fighter:, round:),
    round_ended(round:, ending:),
  ])
}

/// Every entry the round reached and has not written, written in go order with what was
/// struck so far.
fn written_all(fighter fighter: Fighter, round round: Round) -> List(Effect) {
  list.flat_map(round.go_rounds, written_entry(fighter:, round:, entry: _))
}

/// The timers the round waits on, to cancel when it ends first: the pending `CastEnds`, then the
/// `StrikeDeadline` of each entry that still awaits an answer (a complete entry's is
/// cancelled or has fired).
fn cancels_of(round round: Round) -> List(Effect) {
  let pending = case round.stage {
    Charging(ends:, ..) | Finishing(ends:) -> [
      CancelTimer(timer: CastEnds(ends)),
    ]
    Striking -> []
  }
  let deadlines =
    list.filter_map(round.go_rounds, fn(entry) {
      case entry.awaiting {
        Pending(deadline:, ..) ->
          Ok(CancelTimer(timer: StrikeDeadline(deadline)))
        Complete -> Error(Nil)
      }
    })
  list.append(pending, deadlines)
}

/// The creature runs toward its target when the target is beyond reach of where its
/// path ends: a new path from where it is, stopping short of the target and clipped
/// at the leash circle, sent as 0x638. A creature whose states stop its run starts no path,
/// and one that cannot move never does.
fn chase(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(
    when: fighter.still
      || cannot_move(fighter:)
      || option.is_some(state.flight)
      || casting_or_holding(state:, fighter:),
    return: #(state, []),
  )
  let target = case state.status {
    Fighting(target:, ..) -> dict.get(state.sightings, target)
    _ -> Error(Nil)
  }
  case target {
    Error(Nil) -> #(state, [])
    Ok(target) -> {
      let #(state, turned) = faced(state:, fighter:, now_ms:)
      let #(state, chased) = chase_to(state:, fighter:, target:, now_ms:)
      #(state, list.append(turned, chased))
    }
  }
}

/// Whether a child with a cast time and a cast bar waits to be cast or is still charging. From
/// its parent's go until it goes off or is dropped, the creature walks nowhere, starts no
/// attack and does not turn after its target (`wanted`).
fn child_holds(state state: State, fighter fighter: Fighter) -> Bool {
  let shows_a_cast = fn(attack: Attack) {
    attack.cast_bar
    && case attack.cast {
      Charged(cast_ms:, ..) | TargetAlone(cast_ms:, ..) -> cast_ms > 0
      Instant | InCone(..) -> False
    }
  }
  case state.status {
    Fighting(children:, waiting:, ..) ->
      list.any(children, fn(round) {
        case round.stage {
          Charging(..) -> shows_a_cast(round_attack(fighter:, round:))
          Finishing(..) | Striking -> False
        }
      })
      || list.any(waiting, fn(child) {
        shows_a_cast(chain_attack(
          fighter:,
          ancestors: child.ancestors,
          spell4_id: child.spell4_id,
        ))
      })
    Resting | Returning(..) -> False
  }
}

/// Whether the creature casts a charged attack or stands in the hold after it: while a charge is
/// open, while the strikes of a charged round are out (`Striking` of an attack with a cast time),
/// in the hold and while a child holds it (`child_holds`), it starts no path. An instant
/// attack's round does not stop it.
fn casting_or_holding(state state: State, fighter fighter: Fighter) -> Bool {
  use <- bool.guard(when: child_holds(state:, fighter:), return: True)
  case state.status {
    Fighting(round: Some(Round(stage: Charging(..), ..)), ..) -> True
    Fighting(round: Some(Round(stage: Striking, spell4_id:, ..)), ..) ->
      case attack_named(fighter:, spell4_id:).cast {
        Charged(..) | TargetAlone(..) -> True
        Instant | InCone(..) -> False
      }
    Fighting(..) -> in_a_hold(state:)
    Resting | Returning(..) -> False
  }
}

/// Whether the hold the creature stands in is the one this field, still before its first go,
/// started: it lasts for the field's cast time.
fn holds_now(
  state state: State,
  fighter fighter: Fighter,
  field field: Round,
) -> Bool {
  case state.status {
    Fighting(hold: Some(Hold(until_ms:, ..)), ..) ->
      in_a_hold(state:)
      && case field.stage, round_attack(fighter:, round: field).cast {
        Charging(started_ms:, ..), Charged(cast_ms:, ..) ->
          until_ms == started_ms + cast_ms
        Charging(..), TargetAlone(..)
        | Charging(..), Instant
        | Charging(..), InCone(..)
        | Finishing(..), _
        | Striking, _
        -> False
      }
    Fighting(hold: None, ..) | Resting | Returning(..) -> False
  }
}

/// Whether the attack tick still to fire ends a hold (`Hold`).
fn in_a_hold(state state: State) -> Bool {
  case state.status {
    Fighting(tick:, hold: Some(Hold(ends:, ..)), ..) -> ends == tick
    Fighting(..) | Resting | Returning(..) -> False
  }
}

/// How far the attack reaches, from the creature's centre to the target's: its `reach`, and
/// the target's hit radius too when the attack adds it (`Attack.adds_target_radius`).
fn reach_of(attack attack: Attack, target target: Sighting) -> Float {
  case attack.adds_target_radius {
    True -> attack.reach +. target.hit_radius
    False -> attack.reach
  }
}

/// The chase toward the target's place, unless it is in reach of where the path
/// ends: the reach of the attack the creature goes for (`chosen`), so a ready special is
/// closed in on to its own reach.
fn chase_to(
  state state: State,
  fighter fighter: Fighter,
  target target: Sighting,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let reach = reach_of(attack: chosen(state:, fighter:, now_ms:), target:)
  let target_place = target.place
  use <- bool.guard(
    when: creature_path.distance(
      from: creature_path.end(path: state.path),
      to: target_place,
    )
      <=. reach,
    return: #(state, []),
  )
  let here = creature_path.place_at(path: state.path, now_ms:)
  let circle = circle_of(state:, fighter:, here:)
  let straight =
    creature_path.toward(
      from: here,
      target: target_place,
      stop_short: fighter.numbers.chase_stop_fraction *. reach,
      circle:,
      speed: fighter.attack.run_speed,
      now_ms:,
    )
  let path = case
    on_the_ground(
      path: ending_on_the_ground(path: straight, target: target_place, fighter:),
      fighter:,
    )
  {
    // A via point is on the ground, so it can lie outside a leash circle that the straight chord stays inside.
    Running(via: [_, ..] as via, ..) as followed ->
      case list.all(via, within(circle:, place: _)) {
        True -> followed
        False -> straight
      }
    Running(..) | Standing(..) | Timed(..) | Routed(..) -> straight
  }
  #(
    State(..state, path:),
    list.append(
      path_news(was: state.path, now: path, now_ms:),
      chase_arrival(path:, now_ms:),
    ),
  )
}

/// Whether the place is inside the circle.
fn within(circle circle: Circle, place place: Place) -> Bool {
  creature_path.distance(from: circle.centre, to: place) <=. circle.radius
}

/// A straight run whose end is put on the ground under it when the target stands on the
/// ground, so a chase down a slope or into a hollow, which stops short of the target on the
/// line to it, in the air over the ground, can follow the ground to a stop on it. Any other
/// path, a creature with no ground, and a target off the ground (a creature that flies to a
/// player in the air) are as they were.
fn ending_on_the_ground(
  path path: Path,
  target target: Place,
  fighter fighter: Fighter,
) -> Path {
  case path, fighter.ground {
    Running(from:, via: [], to:, started_ms:, speed:), Some(height) ->
      case creature_ground_path.on_the_ground(height:, place: target) {
        True ->
          Running(
            from:,
            via: [],
            to: creature_ground_path.put_on_the_ground(height:, place: to),
            started_ms:,
            speed:,
          )
        False -> path
      }
    Running(..), _ | Standing(..), _ | Timed(..), _ | Routed(..), _ -> path
  }
}

/// A forced move's path whose landing is put on the ground under it, for a creature that stands
/// on the ground at `here` or, in a flight, will land on it (the server's choice: the client
/// draws the points it is sent). The points of a flight rise or fall with it by their share of
/// the flight's time, so an arc keeps its height over the line to the landing. A move that goes
/// nowhere, a creature off the ground (a flyer), and a landing with no ground under it are as
/// they were.
fn landing_on_the_ground(
  path path: Path,
  state state: State,
  fighter fighter: Fighter,
  here here: Place,
) -> Path {
  let stands_at = case state.flight {
    Some(_) -> creature_path.end(path: state.path)
    None -> here
  }
  let landing = creature_path.end(path:)
  case fighter.ground {
    Some(height) if landing != here ->
      case creature_ground_path.on_the_ground(height:, place: stands_at) {
        True -> {
          let ground = creature_ground_path.put_on_the_ground(height:, place: _)
          let rise = start_place.y(ground(landing)) -. start_place.y(landing)
          case path {
            Standing(at:) -> Standing(at: ground(at))
            Timed(first: #(at_ms, at), rest: [], turned_to:) ->
              Timed(first: #(at_ms, ground(at)), rest: [], turned_to:)
            Timed(first:, rest:, turned_to:) -> {
              let span =
                creature_path.arrives_ms(path:, now_ms: first.0) - first.0
              let rest =
                list.map(rest, fn(point) {
                  let share =
                    int.to_float(point.0 - first.0) /. int.to_float(span)
                  #(point.0, raised(place: point.1, by: rise *. share))
                })
              Timed(first:, rest:, turned_to:)
            }
            Running(..) | Routed(..) -> path
          }
        }
        False -> path
      }
    Some(_) | None -> path
  }
}

fn raised(place place: Place, by by: Float) -> Place {
  start_place.moved(
    place:,
    x: start_place.x(place),
    y: start_place.y(place) +. by,
    z: start_place.z(place),
  )
}

/// A straight run that follows the ground instead: the same run through the via points of
/// `creature_ground_path`, at the same speed from the same start. A path that is not a straight run, a creature
/// with no ground, and a run that stays straight (an end off the ground, or too many points) are as they were.
fn on_the_ground(path path: Path, fighter fighter: Fighter) -> Path {
  case path, fighter.ground {
    Running(from:, via: [], to:, started_ms:, speed:), Some(height) ->
      creature_path.through(
        from:,
        via: creature_ground_path.via(height:, from:, to:),
        to:,
        speed:,
        now_ms: started_ms,
      )
      |> result.unwrap(path)
    Running(..), _ | Standing(..), _ | Timed(..), _ | Routed(..), _ -> path
  }
}

/// The timer that tells the viewers the creature stands when a chase path is run, started
/// after the path's own time and after a cancel of the one a path it replaces started (the
/// creature's shell ends a process that starts a timer whose id runs). A path that is not run
/// starts none.
fn chase_arrival(path path: Path, now_ms now_ms: Int) -> List(Effect) {
  case path {
    Running(..) -> [
      CancelTimer(timer: ChaseArrival),
      StartTimer(
        timer: ChaseArrival,
        after_ms: creature_path.arrives_ms(path:, now_ms:) - now_ms,
      ),
    ]
    Standing(..) | Timed(..) | Routed(..) -> []
  }
}

/// What the viewers are told of the creature's new path: a running path as 0x638 of
/// kind 4, and a standing one as 0x638 of kind 2 when the path they were last sent is a
/// run, which a client ends only by an explicit stop, or a flight still in the air. A
/// run's arrival timer sends its stop and sets the path standing, so a stand after that
/// says nothing, and a stand before it, though the run has ended, sends the stop.
fn path_news(was was: Path, now now: Path, now_ms now_ms: Int) -> List(Effect) {
  case now, was {
    Running(..), _ | Timed(..), _ | Routed(..), _ -> [
      ToViewers(unit_news.CreatureMoved(path: now)),
    ]
    Standing(at:), Running(..) | Standing(at:), Routed(..) -> [
      ToViewers(unit_news.CreaturePlaced(place: at, at_ms: now_ms)),
    ]
    Standing(at:), Timed(..) ->
      case creature_path.arrives_ms(path: was, now_ms:) > now_ms {
        True -> [
          ToViewers(unit_news.CreaturePlaced(place: at, at_ms: now_ms)),
        ]
        False -> []
      }
    Standing(..), Standing(..) -> []
  }
}

/// The leash: every threat entry erased (0x90a 0), out of combat (0x89a 0), full
/// health (0x937), the path home (0x638), each threatened player told `Released`,
/// an open round closed, and the home timer started. The creature takes no strike
/// until it is home. A creature whose states stop its run leashes in everything but the walk
/// and its timer, which `ControlEnded` (or `SpeedChanged`, when the creature stands
/// away from home and its speed is above 0 again) starts, and so does a creature in
/// flight, whose walk starts at the landing (`FlightEnds`). A creature that cannot move
/// has no walk: it rests where it stands. A creature that stands at home with a speed
/// not above 0 walks no distance: its home timer is due at once.
fn leash(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let entries = case state.status {
    Fighting(threat:, ..) -> unit_address.sorted_entries(threat)
    Resting | Returning(..) -> []
  }
  let #(state, closed) = rounds_ended(state:, fighter:)
  let #(state, walked) = case cannot_move(fighter:) {
    True -> #(State(..state, status: Resting), [])
    False -> {
      let #(state, home) = generation(state)
      let state = State(..state, status: Returning(home:), aim: None)
      case fighter.still || option.is_some(state.flight) {
        True -> #(state, [])
        False -> walk_home(state:, fighter:, home:, now_ms:)
      }
    }
  }
  let #(state, turned) = faced(state:, fighter:, now_ms:)
  let #(state, cleared) = untagged(state:)
  #(
    state,
    list.flatten([
      closed,
      erased(entries:),
      [
        ToViewers(unit_news.CombatState(in_combat: False)),
        RestoreHealth,
      ],
      cleared,
      turned,
      walked,
      list.map(entries, fn(entry) {
        ToPlayer(to: entry.0, told: Released(unit_id: fighter.unit_id))
      }),
    ]),
  )
}

/// The path back from where the creature stands, sent as 0x638 (or placed, when the path
/// it ran ends in standing), with the home timer of generation `home` for its arrival.
/// A patroller runs to where its route is when it gets there (`creature_path.rejoining`) and walks on from
/// there; one with no such place within a minute, and every other creature, walks to its spawn point [guess for the
/// first: the client has no rule for returning to a route]. A patroller already on the route's place is on its
/// route at once, with no timer. The leash starts the walk, or `ControlEnded` does when a state held the creature
/// at the leash. A creature that does not run (`creature_path.runs`) and stands away from home
/// has no walk and no timer: it goes on walking home when its speed is above 0 again
/// (`SpeedChanged`).
fn walk_home(
  state state: State,
  fighter fighter: Fighter,
  home home: Int,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let here = creature_path.place_at(path: state.path, now_ms:)
  let aim = case state.route {
    Some(KeptRoute(key:, base_ms:)) ->
      creature_path.rejoining(
        key:,
        home: fighter.home,
        base_ms:,
        from: here,
        speed: fighter.attack.run_speed,
        now_ms:,
      )
    None -> None
  }
  let #(target, speed) = case aim {
    Some(creature_path.Rejoining(place:, speed:, ..)) -> #(place, speed)
    None -> #(fighter.home, fighter.attack.run_speed)
  }
  let straight = creature_path.straight(from: here, to: target, speed:, now_ms:)
  let path = case aim {
    Some(creature_path.Rejoining(at_ms:, ..)) ->
      rejoined(straight:, fighter:, wait_ms: at_ms - now_ms, now_ms:)
    None -> on_the_ground(path: straight, fighter:)
  }
  let news = path_news(was: state.path, now: path, now_ms:)
  let on_route = case path, state.route, aim {
    Standing(..), Some(kept), Some(_) -> Some(kept)
    _, _, _ -> None
  }
  case on_route {
    Some(KeptRoute(key:, base_ms:)) -> {
      let routed =
        creature_path.routed_at(key:, home: fighter.home, base_ms:, now_ms:)
      #(
        // The turn is what a creature that starts on its route holds, so no turn follows the route command: the
        // client keeps a later point turn as its rotation and the patroller would walk its route facing the spawn.
        State(
          ..state,
          status: Resting,
          path: routed,
          aim: None,
          turn: Fixed(facing: start_place.facing(fighter.home)),
        ),
        path_news(was: state.path, now: routed, now_ms:),
      )
    }
    None -> #(
      State(..state, path:, aim:),
      list.append(news, home_timer(path:, target:, home:, now_ms:)),
    )
  }
}

/// The walk to the route's place along the ground. It must arrive when the route's walker does (`wait_ms` from
/// now), so it runs at its length over that wait: up to 25 percent faster than the straight run when the ground
/// is hilly [guess, marked: Jim, 2026-12-03]. Over that, the straight run is kept. The arrival is aimed half a
/// millisecond early, since a run's arrival is rounded up to the millisecond (`creature_path.arrives_ms`).
fn rejoined(
  straight straight: Path,
  fighter fighter: Fighter,
  wait_ms wait_ms: Int,
  now_ms now_ms: Int,
) -> Path {
  case on_the_ground(path: straight, fighter:) {
    Running(from:, via: [_, ..] as via, to:, ..) -> {
      let length = creature_path.total_length(from:, via:, to:)
      let in_time =
        wait_ms > 0
        && length <=. max_hill_ratio *. creature_path.distance(from:, to:)
      use <- bool.guard(when: !in_time, return: straight)
      Running(
        from:,
        via:,
        to:,
        started_ms: now_ms,
        speed: length /. { { int.to_float(wait_ms) -. 0.5 } /. 1000.0 },
      )
    }
    Running(..) | Standing(..) | Timed(..) | Routed(..) -> straight
  }
}

/// How much longer than the straight run a walk back along the ground may be and still rejoin the route on
/// time [guess, marked: Jim, 2026-12-03].
const max_hill_ratio = 1.25

/// The timer of generation `home` for the walk's arrival, none for a creature that
/// stands away from where it walks to (`target`).
fn home_timer(
  path path: Path,
  target target: Place,
  home home: Int,
  now_ms now_ms: Int,
) -> List(Effect) {
  case path {
    Standing(at:) if at != target -> []
    Standing(..) | Running(..) | Timed(..) | Routed(..) -> [
      StartTimer(
        timer: HomeArrival(home),
        after_ms: creature_path.arrives_ms(path:, now_ms:) - now_ms,
      ),
    ]
  }
}

/// The place a walk back ends at: the route's place it is aimed at, or the spawn point.
fn walk_target(state state: State, fighter fighter: Fighter) -> Place {
  case state.aim {
    Some(creature_path.Rejoining(place:, ..)) -> place
    None -> fighter.home
  }
}

/// The creature stands where it is: the path it runs stops, and its viewers are placed
/// there when they still run it (0x638 of kind 2). A death does it, and so does a state
/// that takes hold.
fn stand_still(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let in_flight = case state.path {
    Timed(..) -> creature_path.arrives_ms(path: state.path, now_ms:) > now_ms
    Running(..) | Standing(..) | Routed(..) -> False
  }
  use <- bool.guard(when: in_flight, return: #(state, []))
  let state = facing_kept_off_route(state:, now_ms:)
  let here = creature_path.place_at(path: state.path, now_ms:)
  let placed = path_news(was: state.path, now: Standing(at: here), now_ms:)
  #(State(..state, path: Standing(at: here)), placed)
}

/// A crowd-control state takes hold: the creature stands where it is when its states stop
/// its run (`Fighter.still`), and runs on under the others. An open charge is
/// broken whatever the state: `CancelTimer(CastEnds)`, 0x7f9 of result 11 and 0x7fe of its cast, the round closed
/// and the next attack tick started, then `ChargeInterrupted` with the charge's cast id for the guard. A charge already
/// gone (the go is out, round `Striking`) is not broken, and a second state of the same round finds
/// none.
fn held(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let #(state, placed) = case fighter.still {
    True -> stand_still(state:, now_ms:)
    False -> #(state, [])
  }
  // A walk home that stops where it stands has no arrival: its timer is cancelled, and the
  // walk the end of the state starts is of a new generation (`resumed`).
  let stopped = case state.status, fighter.still {
    Returning(home:), True -> [CancelTimer(timer: HomeArrival(home))]
    Returning(..), False | Resting, _ | Fighting(..), _ -> []
  }
  let state = case state.status, fighter.still {
    Returning(..), True -> State(..state, aim: None)
    Returning(..), False | Resting, _ | Fighting(..), _ -> state
  }
  let #(state, broken) = charge_broken(state:, fighter:, now_ms:)
  #(state, list.flatten([placed, stopped, broken]))
}

/// The open charges are broken, by a state or a throw, and no waiting child is cast but a
/// field. With the attack's charge open, it and every child it started that is no field are
/// broken. Of the children whose parent has closed, each still charging that shows a cast bar
/// (`Attack.cast_bar`) is broken, and one with none runs on. The creature's own field is broken
/// before its first go, and the hold it started, its cast time, ends; from that go on it runs
/// on. A field another cast started is never broken. A broken
/// charge: every timer it waits on is cancelled, the entries it reached are written at once in
/// go order with what was struck so far (the viewers' connections forget a cast at its 0x7f9,
/// so a go listed after it would be lost), then 0x7f9 of result 11 and 0x7fe of its cast. The
/// attack's broken charge starts the next attack tick, and so does the loss of the child that
/// held the creature after its attack's round closed, which ends the hold after that round;
/// one lost while that round still awaits an answer leaves it no hold (`hold_dropped`). A
/// turn on itself stops (`turn_stopped`).
/// One `ChargeInterrupted` names the first
/// broken cast. A round whose gos are all reached is as it was.
fn charge_broken(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case state.status {
    Fighting(round: main, children:, waiting:, ..) as fighting -> {
      let held_by_a_child = child_holds(state:, fighter:)
      let #(state, stopped) = turn_stopped(state:, now_ms:)
      let charging = fn(round: Round) {
        case round.stage {
          Charging(..) -> True
          Finishing(..) | Striking -> False
        }
      }
      // A field the creature cast itself, still before its first go: the one kind of round
      // beside its casts with no parent.
      let unstarted_field = fn(round: Round) {
        round.ancestors == []
        && case round.stage {
          Charging(go:, ..) -> go == 0
          Finishing(..) | Striking -> False
        }
      }
      let main_broken = case main {
        Some(round) -> charging(round)
        None -> False
      }
      // Every cast below the attack's broken one, a child's child too. A child of an earlier
      // cast of the same spell is not below it.
      let parent_broken = fn(child: Round) {
        case main, main_broken {
          Some(main), True ->
            list.any(child.ancestors, fn(above) {
              above.cast_id == main.cast_id
            })
            && option.is_none(field_of(round_attack(fighter:, round: child)))
          _, _ -> False
        }
      }
      let #(fields_waiting, dropped) =
        list.partition(waiting, fn(child) {
          chain_attack(
            fighter:,
            ancestors: child.ancestors,
            spell4_id: child.spell4_id,
          )
          |> field_of
          |> option.is_some
        })
      let #(broken, kept) =
        list.partition(children, fn(child) {
          parent_broken(child)
          || unstarted_field(child)
          || {
            charging(child) && round_attack(fighter:, round: child).cast_bar
          }
        })
      // The hold goes with the broken field that started it, and stays when a later cast did.
      let hold_dropped =
        list.any(broken, fn(round) {
          unstarted_field(round) && holds_now(state:, fighter:, field: round)
        })
      let left = case main_broken {
        True -> None
        False ->
          option.map(main, fn(round) {
            Round(..round, hold_dropped: round.hold_dropped || held_by_a_child)
          })
      }
      let state =
        State(
          ..state,
          status: Fighting(
            ..fighting,
            round: left,
            children: kept,
            waiting: fields_waiting,
          ),
        )
      let #(state, broken, ticked) = case main, main_broken {
        Some(round), True -> {
          let #(state, ticked) = next_tick(state:, fighter:, effects: [])
          #(state, [round, ..broken], ticked)
        }
        None, _ if held_by_a_child || hold_dropped -> {
          let #(state, ticked) = next_tick(state:, fighter:, effects: [])
          #(state, broken, ticked)
        }
        None, _ | Some(_), False -> #(state, broken, [])
      }
      let ended =
        list.flat_map(broken, fn(round) {
          let ending = unit_news.CastInterrupted(cast_id: round.cast_id)
          closed_round(fighter:, round:, ending:)
        })
      let interrupted = case broken {
        [first, ..] -> [
          ChargeInterrupted(cast_id: first.cast_id, spell4_id: first.spell4_id),
        ]
        [] -> []
      }
      #(
        state,
        list.flatten([
          stopped,
          waiting_cancelled(waiting: dropped),
          ended,
          ticked,
          interrupted,
        ]),
      )
    }
    Resting | Returning(..) -> #(state, [])
  }
}

/// The creature died: its path frozen where it fell and its viewers placed there
/// when they still run it, each threat entry erased (0x90a 0), out of combat (0x89a 0),
/// each threatened player told `Released`, and an open round's cast finished.
fn killed(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  // A creature that walked its route keeps the facing the walk showed: no turn news undoes it.
  let state = facing_kept_off_route(state:, now_ms:)
  let frozen = case cannot_move(fighter:), state.turn {
    True, _ | False, Fixed(..) | False, creature_turn.Home(..) -> state.turn
    False, creature_turn.Unit(..)
    | False, creature_turn.Point(..)
    | False, creature_turn.Spinning(..)
    ->
      Fixed(facing: facing_of(
        state:,
        here: creature_path.place_at(path: state.path, now_ms:),
      ))
  }
  let #(state, placed) = stand_still(state:, now_ms:)
  let #(state, landed) = flight_cleared(state:)
  let turned = case frozen == state.turn {
    True -> []
    False -> [
      ToViewers(unit_news.CreatureFaces(face: frozen, at_ms: now_ms)),
    ]
  }
  let state = State(..state, turn: frozen)
  let placed = list.flatten([landed, placed, turned])
  case state.status {
    Fighting(threat:, waiting:, ..) -> {
      let entries = unit_address.sorted_entries(threat)
      let finished =
        list.flat_map(open_rounds(state:), fn(round) {
          list.flatten([
            cancels_of(round:),
            unlisted_of(entries: round.go_rounds, closing: NoGoWritten),
            round_ended(
              round:,
              ending: unit_news.CastFinished(cast_id: round.cast_id),
            ),
          ])
        })
        |> list.append(waiting_cancelled(waiting:))
      #(
        State(..state, status: Resting),
        list.flatten([
          placed,
          finished,
          erased(entries:),
          [ToViewers(unit_news.CombatState(in_combat: False))],
          list.map(entries, fn(entry) {
            ToPlayer(to: entry.0, told: Released(unit_id: fighter.unit_id))
          }),
        ]),
      )
    }
    Resting | Returning(..) -> #(State(..state, status: Resting), placed)
  }
}

/// Each threat entry erased for every viewer (0x90a with a threat of 0: the client erases an
/// entry only so, `0x14045bdc0`, and shows the unit Hostile while an entry holds the player
/// with a non-zero threat, `0x14045a950`), in the order of the entries. A release, the leash
/// and the death send them, each before the creature's combat flag goes out.
fn erased(entries entries: List(#(UnitAddress, Threat))) -> List(Effect) {
  list.map(entries, fn(entry) {
    ToViewers(unit_news.Threat(other_unit_id: { entry.1 }.unit_id, threat: 0))
  })
}

/// What stopped the creature's run is over (the last state that held it ended, or its
/// run speed is above 0 again): a Fighting creature chases its target again from where it
/// stands (its attack tick went on), and a Returning one starts the walk its leash could
/// not, with its home timer. A creature in flight waits for its landing.
fn resumed(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: option.is_some(state.flight), return: #(state, []))
  case state.status {
    Fighting(..) -> {
      let #(state, turned) = faced(state:, fighter:, now_ms:)
      let #(state, chased) = chase(state:, fighter:, now_ms:)
      #(state, list.append(turned, chased))
    }
    Returning(home: old) -> {
      let #(state, home) = generation(state)
      let state = State(..state, status: Returning(home:))
      let #(state, walked) = walk_home(state:, fighter:, home:, now_ms:)
      let #(state, turned) = faced(state:, fighter:, now_ms:)
      #(state, [
        CancelTimer(timer: HomeArrival(old)),
        ..list.append(turned, walked)
      ])
    }
    Resting -> #(state, [])
  }
}

/// The creature's run speed changed: a path still being run at another speed is
/// run on from where the creature stands, to the same end, at the new speed, and sent
/// as 0x638. A walk home gets a new home timer for the new arrival, and its old one is
/// cancelled. A speed that is not above 0 (`creature_path.runs`) stops the run where the
/// creature stands, and a walk home then has no timer. A creature that stands starts
/// again from where it stands when its speed is above 0: a fight chases and a walk home
/// goes on, unless a state holds it (`ControlEnded` starts it then). A creature whose
/// path is run has nothing to replan, and neither has one at rest: its run is a walk of the
/// map's (`Led`), whose rule reckons with the speed it gave.
fn speed_changed(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  use <- bool.guard(when: state.status == Resting, return: #(state, []))
  let still_run = creature_path.arrives_ms(path: state.path, now_ms:) > now_ms
  case state.path {
    Running(speed:, ..) as was
      if still_run && speed != fighter.attack.run_speed
    -> {
      replanned(state:, fighter:, was:, now_ms:)
    }
    Standing(at:) -> {
      use <- bool.guard(
        when: fighter.still
          || !creature_path.runs(speed: fighter.attack.run_speed),
        return: #(state, []),
      )
      let arrived = at == walk_target(state:, fighter:)
      case state.status {
        Returning(..) if arrived -> #(state, [])
        Fighting(..) | Returning(..) | Resting ->
          resumed(state:, fighter:, now_ms:)
      }
    }
    Running(..) | Timed(..) | Routed(..) -> #(state, [])
  }
}

/// A run whose speed changed, taken up again at the speed it has now. A walk to the route's place is aimed again:
/// the place the route is at when the slower or faster runner gets there is not the one the old speed meets.
/// Any other run keeps its legs and its `to`, at the new speed.
fn replanned(
  state state: State,
  fighter fighter: Fighter,
  was was: Path,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  let path =
    creature_path.with_speed(
      path: was,
      speed: fighter.attack.run_speed,
      now_ms:,
    )
  let moved = path_news(was:, now: path, now_ms:)
  case state.status, state.aim {
    Returning(home: old), Some(_) -> {
      let #(state, home) = generation(state)
      let state = State(..state, status: Returning(home:))
      let #(state, walked) = walk_home(state:, fighter:, home:, now_ms:)
      #(state, [CancelTimer(timer: HomeArrival(old)), ..walked])
    }
    Returning(home: old), None -> {
      let #(state, home) = generation(State(..state, path:))
      #(
        State(..state, status: Returning(home:)),
        list.flatten([
          [CancelTimer(timer: HomeArrival(old))],
          moved,
          home_timer(path:, target: fighter.home, home:, now_ms:),
        ]),
      )
    }
    Fighting(..), _ -> #(
      State(..state, path:),
      list.append(moved, chase_arrival(path:, now_ms:)),
    )
    Resting, _ -> #(State(..state, path:), moved)
  }
}

/// A walk back ends. A walk to the route's place ends on the route, its passes counted at the arrival; any other
/// walk ends standing at the spawn point.
fn walk_ended(
  state state: State,
  fighter fighter: Fighter,
  now_ms now_ms: Int,
) -> #(State, List(Effect)) {
  case state.aim, state.route {
    Some(_), Some(KeptRoute(key:, base_ms:)) -> {
      let routed =
        creature_path.routed_at(key:, home: fighter.home, base_ms:, now_ms:)
      #(
        // The turn is what a creature that starts on its route holds, so no turn follows the route command: the
        // client keeps a later point turn as its rotation and the patroller would walk its route facing the spawn.
        State(
          ..state,
          status: Resting,
          path: routed,
          aim: None,
          turn: Fixed(facing: start_place.facing(fighter.home)),
        ),
        path_news(was: state.path, now: routed, now_ms:),
      )
    }
    Some(_), None | None, _ -> {
      let placed = case state.path {
        Running(..) -> [
          ToViewers(unit_news.CreaturePlaced(place: fighter.home, at_ms: now_ms)),
        ]
        Standing(..) | Timed(..) | Routed(..) -> []
      }
      #(
        State(
          ..state,
          status: Resting,
          path: Standing(at: fighter.home),
          aim: None,
        ),
        placed,
      )
    }
  }
}

fn generation(state: State) -> #(State, Int) {
  #(
    State(..state, next_generation: state.next_generation + 1),
    state.next_generation,
  )
}

/// A threat as the client's 32-bit field holds it: rounded half away from zero.
fn whole(threat: Float) -> Int {
  float.round(threat)
}

/// What a creature's fight does that the client's rules ask differently.
pub fn gaps() -> List(gap.Entry) {
  [
    gap.Entry(
      area: "Creature fights",
      missing: "a viewer that arrives in the middle of a cast with several hits is sent the gos already written with no target, so it does not see the hits taken before it arrived",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a strike's answer that arrives after a state broke the cast, or after the leash, is left out of that go's 0x7f4; the hit stands on the player",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a viewer that arrives mid-cast on a target row whose client does not know the cast's target (it is not in the viewer's picture): the client draws no entry for it, while the creature's hit still lands; the turn a client-placed cone follows is the target's newest sighting, not the client's current yaw",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "the tag viewers are shown stays with the first hitter when that player is unseen or dies while others still fight the creature, though the kill may then go to the next hitter: no client rule or retail record says who is tagger then (a guess)",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "the tag names the group the first hitter was in at its last strike, so until it strikes again a player who has since joined that hitter's group is shown another's creature (0x140482450), though the kill pays it, and one who has left the group is shown its own, though the kill does not",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a later hitter of a creature open to everyone that the creature stops seeing is forgotten, so the members of its party that struck nothing get nothing for the kill",
    ),
    gap.Entry(
      area: "Groups",
      missing: "a quest collect item owed to a member of a dungeon copy that did not hit the creature and is dead or far from the kill goes to its bags, and is lost when they are full",
    ),
    gap.Entry(
      area: "Groups",
      missing: "no path experience is shared with a party: the client has a text for it, and no source gives the amount",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a creature that does not fight (`Fighter.fights`), but for a plant (`Fighter.keeps_hits`), is tagged only by the blow that kills it and only that blow's player is a hitter; whether the client expects a tag on it before its death is not read",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "what else sets the unit field the client keeps its tagged-by-me mark in (0x130; SetUnitTagger 0x14045bcd0 only clears it) is not read, so the server sends no mark",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a creature whose spawn is on a bridge or an object is put on the ground below it when it walks home or chases: only the terrain is read, so a creature that strikes from a bridge walks down to the ground and is drawn there",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a patroller's walk back to its route runs at most 25 percent faster than its run speed on a hilly way [guess: Jim, 2026-12-03]; a way whose ground is more than 1.25 times its straight distance keeps the straight line through the air, so the client draws that creature above the ground",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a chase whose path along the ground has a point outside the leash circle stays a straight line, which the circle clips: a chase cut at the circle's edge on a slope runs through the air over it",
    ),
    gap.Entry(
      area: "Creature fights",
      missing: "a patroller whose route has no meeting place within a minute walks to its spawn point and stands there; it does not take up its route again",
    ),
  ]
}
