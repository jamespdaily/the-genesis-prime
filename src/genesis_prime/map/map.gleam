//// One map: a world of the client's World table and one instance of it, with
//// the players and the creatures in it. It builds the unit of each player that
//// joins, with the next unit id, the body of the character's look and the Novice set it wears, keeps it,
//// and forgets the player and its unit when the player's connection ends. It has
//// a creature started at a spawn of its world when a player first sees the spawn
//// and stopped after no player has seen it for the idle stop, and watches it. It
//// owns who sees whom: a player and another player, or a player
//// and a creature, see each other when they are within
//// `genesis_prime/shared/unit/sight.range`; two creatures never do. It decides
//// sight and tells it; it sends the client no unit and carries no move. Each
//// player's connection sends everything about its own unit to the connections of
//// the players who see it (genesis_prime/connection/connection), and each creature's
//// process everything about its own unit (genesis_prime/unit/creature/creature), so
//// the work of a move is spread over the movers' processes, and the map's is one
//// sight check per other player and creature. It owns its players' duels too, since it
//// holds both players' places, lives and departures (genesis_prime/map/duel).
////
//// This is the rule of a map's service shell (genesis_prime/platform/service/shell),
//// started without a name by the map supervisor when Maps is first asked for
//// it (genesis_prime/map/registry). Its players and their units live only
//// in the process: a restart loses them, and each player's unit, which watches its
//// map, ends with `MapLost`; its connection stays and joins the map Maps starts
//// again (genesis_prime/connection/world).
////
//// Join, from the map's side, and what the players in sight are told:
////
//// ```
//// connection c1                      map                                      shell
////   Join(c1, character, place, alive, hidden) ─▶ Asked ─▶ loadout of its class and faction
////                                          a unit of c1 in the map already (a scan of `players` by
////                                            joiner) is removed as a Leave removes it, then c1 joins
////                                          unit id u = next unit id; next + 1
////                                          address a1 = the next address of this run (`issue_address`)
////                                          unit = the character at place as unit u,
////                                                 with the body visuals of its look and its loadout
////                                          player = (c1 as joiner, a1, unit, watch w1, sees, hidden)
////                                          StartUnit(w1, a1, launch)           ─▶ the unit's process starts, joins Unit(a1),
////                                                                               and the map watches it as w1
////                                          UnitStarted(w1)                     ◀─ the unit runs: the join goes on
////   ◀─ Joined(0x262's record of unit, loadout, a1, run, the map's clock origin)
////                                ◀─ OwnEffect(Reply(caller, Joined(..)))
////   ◀─ UnitFailedToStart(reason) when UnitNotStarted(w1, reason) comes instead:
////                                    an error line, no player kept, nothing watched
////   ◀─ NotJoined(reason)         when the class and faction have no Novice set:
////                                    no unit id is given, no player kept, no unit started
////                                          for each player a2 in sight, in the same step:
////   ◀─ Noticed(SeenBy(a2, a2's unit id, g(a2 sees a1)))                 ─▶ Send(Unit(a1), ..)
////                                          Noticed(SeenBy(a1, a1's unit id, g(a1 sees a2))) ─▶ Send(Unit(a2), ..)
//// ```
////
//// Leave, from the map's side, for a player whose connection goes on after its
//// camp (genesis_prime/unit/player/camp):
////
//// ```
//// connection c1                      map                                      shell
////   Leave(a1)                  ─▶ Asked ─▶ player of a1 removed with its unit
////                                          its watch w1 forgotten
////                                          Send(Unit(a1), Left)                ─▶ the unit takes its leave and ends
////                                          Unwatch(w1)                         ─▶ drops the watch on the unit
////                                          to each player a2 who saw a1:
////                                          UnseenBy(a1, g(a1 sees a2))         ─▶ Send(Unit(a2), ..)
////   ◀─ Left                    ◀─ OwnEffect(Reply(caller, Left))
//// ```
////
//// A visibility change, a tell with no answer: the connection's end-of-step check
//// (genesis_prime/unit/sight/visibility_check) found that the visibility
//// prerequisites failing for its player are now a different set, and the map shows
//// or hides the units that set names, in the player's sight, with the same unit ids:
////
//// ```
//// connection c1                      map                                      shell
////   VisibilityChanged(c1, hidden) ─▶ Told ─▶ player of c1 holds hidden already: nothing
////                                          for each object and spawn in c1's sight whose
////                                          visibility prerequisite left the set (shown):
////                                            ObjectsSeen(its spawn, its 0x262) ─▶ send to c1
////                                            Seen(c1, g) to its creature     ─▶ (a creature is started
////                                                                               if none lives)
////                                          for each whose prerequisite entered the set (hidden):
////                                            ObjectsUnseen(its unit id)      ─▶ send to c1
////                                            Unseen(c1, g) to its creature, the unit's 0x355 to c1,
////                                            and Withdrew if c1 stood in its ring
////                                          units out of c1's sight: nothing sent
//// ```
////
//// A static object or a spawn with no visibility prerequisite (0), or one the server
//// does not read (`Verdict.NotRead`), is never hidden: only a prerequisite that
//// `Fails` for the player is in `hidden`.
////
//// A move, a tell with no answer, which decides sight only:
////
//// ```
//// connection B                       map                                      connection A
////   Moved(B, place)            ─▶ Told ─▶ B's unit at place; each pair decided on that place:
////                                         in sight before and after: nothing
////                                         into sight, in one step:
////                                           SeenBy(A, g) ─▶ B        SeenBy(B, g') ─▶ A
////                                         out of sight, in one step:
////                                           UnseenBy(A, g) ─▶ B      UnseenBy(B, g') ─▶ A
//// A connection's end (its watch's DOWN)   ─▶ to each player c2 who saw it: UnseenBy(it, g)
////                                           to every player in the map: Gone(its unit)
//// (every notice to a player goes as Send(Unit(its address), Noticed(notice)))
//// ```
////
//// The relation of one player with another, kept once, in the viewer's `Player.sees` under
//// the owner's address (`Relation`), with the generation of the sight the viewer has of the
//// owner, as the creature's is; the owner finds its viewers among its own `sees`, whose
//// sights are symmetric. A pair that comes into sight begins it awaiting the owner's
//// snapshot; the owner's news is relayed only through a relation that relays, in the order
//// the map takes it; the pair that leaves sight ends it by `PlayerUnseen`, whether or not
//// the viewer took the snapshot. The owner's moves are not news: the owner tells its viewers
//// itself, stamped with the generation (`genesis_prime/shared/unit/move_stamp`), and the map only
//// decides sight from the place a move ends at.
////
//// ```
//// owner's unit C                      map                                        viewer's unit V
////   SeenBy(V, unit, g) ◀────────── pair comes into sight: g new; (V, g) AwaitingSnapshot
////   PlayerSnapshot(C, V, g, burst) ─▶ (V, g) awaited, C and V units of the run:
////                                     Relayed(News(item)) ─▶ Unit(V), each item in order; Relaying
////   PlayerBroadcast(C, news) ───────▶ Relayed(News(news)) to Unit(V) of each Relaying viewer, in
////                                     the order of the addresses; none to an awaiting or departed one
////   TellLanding(C, T, landing) ─────▶ the kind's checks (`relay.landing_kind_of`); Relayed(
////                                     Landed(landing)) ─▶ Unit(T)
////   Say(C, line) ───────────────────▶ Relayed(Said(line)) to Unit(V) of each Relaying viewer, in
////                                     the order of the addresses
////   the pair leaves sight ──────────▶ UnseenBy(V, g) ─▶ C   and   PlayerUnseen(unit, g) ─▶ V;
////                                     the relation is dropped, and a snapshot of g is dropped
//// ```
////
//// - A local chat line is relayed as a broadcast is: to the units of the viewers whose
////   relation relays, so a line that reaches a viewer after it camped and entered again
////   finds no unit at the earlier address in the unit registry and is dropped.
////
//// The map's start, from the map's side, and the creatures a player's sight starts
//// and stops. A spawn that no player sees has no process and no state, only its unit
//// id when it has had one: it is dormant.
////
//// ```
//// supervisor                map                                         shell
////   starts the map ─▶ Started ─▶ the sweep timer TimerId(0), every sweep_ms
////                                 (no creature starts)
//// Join / Moved: the spawns the player sees now (spawn_cell.near, then exact sight)
////   a dormant spawn, seen now:   unit id u = the spawn's own, else next unit id
////                                 life w = next watch
////                                 StartCreature(w, spawn, u, life w, viewers [c]) ─▶ the creature supervisor starts it;
////                                                                       the shell watches Creature(map, run, u, w) as w;
////                                                                       the creature answers c with its snapshot as it starts
////   a live spawn, seen now:      Seen(by: a, a new generation) ─▶ Creature(.., u, w); idle ends;
////                                 the creature answers with its snapshot
////   a live spawn, no longer:     Unseen(by: c, g) ─▶ Creature(.., u, w), and c is sent the notice that the
////                                 unit is unseen, which writes c's 0x355
////                                 the last viewer gone: idle since now
////   a retiring or respawning spawn, seen now:
////                                nothing is sent, nothing starts: c is found among the seers at its end
//// the sweep fires ─▶ for each live spawn idle for idle_stop_ms or more:
////                                 Send(Creature(.., u, w), Retire)     the spawn is retiring
////                                 StartServiceTimer(TimerId(0), sweep_ms)
//// WatchEnded(w) of a retiring creature (or one that crashed while retiring)
////                              ─▶ dormant, with u kept; no Gone: the 0x355s went when its viewers did
////                                 players who see the spawn now: StartCreature(u, life w', viewers them)
//// Expired(u, w) of a live creature (its corpse timer; it sent every viewer its 0x355 already)
////                              ─▶ the spawn is Respawning(u, w): its relations end, no one is sent anything
//// WatchEnded(w) of a Respawning creature (it stopped after Expired)
////                              ─▶ players who see the spawn now: StartCreature(u, life w', viewers them, ring)
////                                 fresh relations, AwaitingSnapshot under generations never given before;
////                                 ring: each ready, living, unstealthed player in the spawn's ring (`ring_of`),
////                                 so the new creature aggroes them in one step and gets no Approached;
////                                 none see it now: dormant, with u kept
//// WatchEnded(w) of a live creature (a crash)
////                              ─▶ Gone(u) to every player in the map (the creature that ended sent nothing)
////                                 StartServiceTimer(the spawn's number, its kind's respawn time); u is given up
//// the spawn's timer fires      ─▶ players see the spawn now: a new unit id, a creature as for a dormant spawn
////                                 none: dormant
//// CreatureNotStarted(w)        ─▶ error line; the spawn stays empty for the run, or until a dungeon's
////                                 copy is fresh (after a respawn's removal too: the viewers saw it
////                                 removed and see no new unit)
//// Slain(u, w, shared) of the creature that runs
////                              ─▶ not shared (no player hit it): the event that uses the unit is
////                                 told it was slain; shared: the events take the kill from the
////                                 `KillShared` that follows. In a
////                                 dungeon's copy (genesis_prime/map/dungeon_copy) no start above
////                                 happens for the spawn until the copy has stood empty for its
////                                 reset time; the events are told the copy's dead
////                                 A join into the fresh copy: new events, and a spawn that did
////                                 not start is tried again
////                                 A copy made new sends `Retire` to each live stored
////                                 creature, and a `Slain` of a life started before changes
////                                 nothing
//// ```
////
//// A creature that lay dead until its corpse timer and the next life the map starts, in the
//// order the map takes them (the creature's sends and its end are one sender's, in order):
////
//// ```
//// creature (dead, corpse timer fires)          map                                    next life
////   Broadcast(Removed)  ─▶ relayed to each Relaying viewer (none for a despawned creature)
////   Expired(unit, life) ─▶ Live ─▶ Respawning(unit, life): relations end (no Unseen, no Gone)
////   Stop                    WatchEnded(life) ─▶ Respawning: players_seeing ─▶ start_creature:
////                             fresh relations (g', new life, AwaitingSnapshot), ring = ring_of(inside now)
////                             StartCreature(viewers (a, g'), ring) ─────────▶ Started: Watch(run),
////                                                                                   Snapshot(c, g', burst) for each
////                                                                                   viewer, then one aggro over the
////                                                                                   ring players who are viewers
////                           Snapshot relayed in order; later Broadcast relayed ◀────
//// ```
////
//// A creature told `Retire` while dead stops at its corpse timer with no `Expired`: its
//// spawn is `Retiring`, and its end restarts the spawn as for any retire. A creature that
//// stops with its run, or a run-only creature at its corpse timer, sends no `Expired`.
////
//// A use releases a unit, a tell with no answer: the connection's count of the use
//// counted a unit new to an objective that counts each unit once, and the map ends the
//// creature of the unit and the creatures at its x and z through the stop path of
//// an idle one, then keeps the spawns waiting for the release time:
////
//// ```
//// connection c1                 map                                         creature
////   a use counted a unit new to an objective (genesis_prime/character/quest/objective `ReleaseUnit`)
////   Released(u)               ─▶ Told ─▶ u is a live creature's unit, spawn s:
////                                         s and each spawn in `spawn.captives` of s, live:
////                                           s becomes Releasing(u, life, release time)
////                                           Send(Creature(.., u, life), Retire) ─────▶ Stop
////                                         s or a captive Respawning (its creature expired and stops by
////                                         itself): Releasing(u, life, release time) with no relations,
////                                         and no Retire
////                                         s a static object, not yet released: it joins `released_objects`;
////                                         each player's objects are decided again (ObjectsUnseen of s's unit
////                                         to those who saw it); StartServiceTimer(s's number, the release time)
////                                         u is no live creature's and no unreleased object's unit (a second
////                                         release, or a unit the map does not hold): nothing
////                                         a static object in `spawn.captives` of s: the same as s
//// WatchEnded(life) of a Releasing creature
////                              ─▶ Gone(u) to every player in the map; u is given up
////                                 s becomes WaitingForRestart; StartServiceTimer(s's number, the release time)
//// a released object's timer   ─▶ the spawn leaves `released_objects`; each player's objects are decided
////                                 again (ObjectsSeen of the unit, under its first id, to those in sight)
//// the spawn's timer fires      ─▶ restart_due: players see the spawn now: a new unit id, a creature
////                                 as for a dormant spawn; none: dormant
//// the new creature dies        ─▶ its kind's respawn time, as every creature's: the release time is
////                                 spent with the one restart
//// a map that restarts          ─▶ rebuilt from storage: every spawn starts at once, the release is lost
//// ```
////
//// The release time runs from the moment the unit leaves sight: at the release for a static
//// object, at the end of the creature's process for a live creature, and, for a creature
//// already dead, after its corpse timer. A creature already retiring ignores a release.
////
//// The rings: which ready players stand within a hostile creature's aggro range, so
//// the creature can fight them (genesis_prime/unit/creature/creature_fight). Decided on
//// each `Moved` beside the spawns in sight (the diagrams below are for a point spawn; the next
//// section is a spawn that walks a route):
////
//// ```
//// connection c                  map                                          creature
////   Ready(c) (its first 0xF2) ─▶ c ready; for each Live spawn whose ring holds c,
////                                hostile to c's faction:
////                                  Approached(c, unit, place, seq) ─────────▶ may aggro
////   Moved(c, place, seq)      ─▶ c's seq kept; c ready: the rings it stands in now
////                                (spawn_cell.near, the gate pad (aggro_range + leash_range), then exact 3D
////                                distance to the spawn's place), hostile spawns only
////                                  entered, Live: Approached(c, unit, place, seq) ─▶
////                                  left, Live:    Withdrew(c) ──────────────────▶
////                                  inside before and after, or outside: nothing
//// a creature starts             each ready, unstealthed, living player in its ring:
////                               Approached, after the start effects; a respawn's start carries
////                               them as `CreatureStart.ring` instead, and no Approached follows
////
//// connection c                  map                                          creature
////   StealthChanged(c, s)      ─▶ Told ─▶ c not in the map: error line, nothing changes
////                                         s as held: nothing
////                                         else c's stealth = s; c still loading: nothing more
////                                         c ready, s True: the rings it stands in are now none:
////                                           Withdrew(c), each Live spawn it was in, in spawn
////                                           order ─────────────────────────▶ near without c;
////                                                                            threat list kept
////                                         c ready, s False: the rings it stands in now:
////                                           Approached(a, unit, place, seq), each Live
////                                           spawn, in spawn order ─────────▶ may aggro, as a walk-in
//// ```
////
//// A creature that walks a route (genesis_prime/shared/creature/creature_route) has no fixed place for the
//// map to measure, and the map never computes one (the creature owns its place). Its ring is a gate: the
//// sphere that holds the route (`spawn.RouteBound`) padded by `aggro_range` and `leash_range`, in three
//// dimensions, inclusive, with the same hostile, shown and `noticeable_by_rings` tests as a point spawn's
//// ring, and the cell query takes the same pad. The gate is wide so that a player who could be within aggro
//// range of the creature, wherever on the route it has walked to, is told of. The creature, which knows where
//// it is, decides the distance (genesis_prime/unit/creature/creature_fight `aggro`). So a routed spawn is sent
//// `Approached` on every event of a ready player inside the gate (a move, a `Ready`, a stealth exit, a wake),
//// not once on entry, and `Withdrew` when the player leaves the gate:
////
//// ```
//// connection c                  map                                          routed creature
////   Moved(c, place, seq)      ─▶ c's gate set now, against `inside`:
////                                  entered, Live:       Approached(c, unit, place, seq) ─▶ near + sighting, and
////                                                         aggro if c is within aggro_range of where it is
////                                  still inside, Live:  Approached(c, unit, place, seq) ─▶ aggro only if c is
////                                                         within aggro_range of where the creature is
////                                  left, Live:          Withdrew(c) ──────────────────▶ near without c
////                                a point spawn's ring is as above: edge-triggered, no repeat
//// ```
////
//// - **A spawn with no Live creature** (Retiring, Respawning, Releasing, waiting for restart, Failed) is
////   sent nothing (`tell_live`) and keeps the gate in `inside`. The start of a `Respawning` spawn sends
////   `RingAtStart` (`ring_of`), so no `Approached` follows it; the start of a `Retiring` or a waiting-for-restart
////   spawn (a retired or a crashed life) sends an empty ring and then one `Approached` to each ready player in the
////   gate. `Failed` restarts only when a dungeon's copy is fresh. The creature's own distance rule picks whom
////   it aggroes.
//// - **A stale life**: `tell_creature` addresses the life the spawn holds, so an `Approached` for a creature
////   that died before it arrives is dropped (as for a point spawn, below) and never reaches the next life.
//// - **A map that crashes** loses `inside` with its players: it restarts from storage and every unit in it
////   ends with `MapLost`, and each player's connection joins the rebuilt map. A player that joins again has
////   no `inside`, so its first event is an entry.
//// - **A passed deadline**: the map adds no timer. The creature's route timer and its `HomeArrival` are its
////   own, and a gate `Approached` that starts a fight cancels the route timer in the same effects as its news,
////   after it (genesis_prime/unit/creature/creature `fought_breaking`).
//// - **A player who sends nothing** is still noticed by a patroller that walks up to it: the map decides only
////   on a player's event, and the creature's own `notice_timer` (genesis_prime/unit/creature/creature) fires at
////   the millisecond its route brings it within the aggro range of each player it holds an entry for.
////
//// Where a stealthed player's rings are decided, in order (the connection tells
//// `Moved`, `Ready` and `StealthChanged` from one process, so the map takes them in
//// the order the connection decided them):
////
//// ```
//// StealthChanged(c, True), then Moved into a ring   ─▶ no Approached: c stands in no ring
//// Moved into a ring, then StealthChanged(c, True)   ─▶ Approached, then Withdrew: the creature
////                                                      aggroed c first and keeps c on its threat list
//// StealthChanged(c, True), then Ready(c)            ─▶ nothing at Ready; leaving stealth then
////                                                      sends Approached to each ring c stands in
//// a creature starts, restarts or respawns, or a summon starts, with c stealthed in its ring
////                                                   ─▶ no Approached, and c is not in the start's ring:
////                                                      `inside` holds no ring for c
//// ```
////
//// connection c                  map                                          creature
////   LifeChanged(c, a)         ─▶ Told ─▶ c not in the map: error line, nothing changes
////                                         a as held: nothing
////                                         a False: c's life = Dead, `inside` emptied, no Withdrew:
////                                           PlayerDied(c), each Live spawn in c's `seen`, in
////                                           spawn order, whether or not c stood in its ring
////                                           ─────────────────────────────▶ c out of near and
////                                                                          the threat list
////                                         a True: c's life = Alive; c still loading: nothing more
////                                           (Ready decides); c ready: the rings it stands in now:
////                                           Approached(a, unit, place, seq), each Live
////                                           spawn, in spawn order ─────────▶ may aggro, as a walk-in
////
//// Where a dead player's rings are decided, in order (the connection tells `Join`, `Moved`,
//// `Ready`, `StealthChanged` and `LifeChanged` from one process, and tells `LifeChanged(c, False)`
//// before the `StealthChanged(c, False)` that ends a stealthed player's casts at its death):
////
//// ```
//// LifeChanged(c, False), then Moved into a ring     ─▶ no Approached: c stands in no ring
//// Moved into a ring, then LifeChanged(c, False)     ─▶ Approached, then PlayerDied: the creature
////                                                      aggroed c, then drops c from near and its list
//// LifeChanged(c, False), then StealthChanged(c, s)  ─▶ nothing: c is in no ring either way
//// Join(.., alive: False), Ready(c)                  ─▶ nothing at Ready; LifeChanged(c, True) then
////                                                      sends Approached to each ring c stands in
//// a creature starts, restarts or respawns, or a summon starts, with c dead in its ring
////                                                   ─▶ no Approached, and c is not in the start's ring:
////                                                      `inside` holds no ring for c
//// ```
////
//// - **A player is not ready until its client's first 0xF2 of the stay**
////   (`opcode.0xf2`), so no creature fights a loading player.
//// - **A ring** is a circle of `aggro_range` about the spawn's place, not the
////   creature's: a creature that runs keeps its spawn's ring and its spawn's sight.
////   The aggro range lies inside sight (genesis_prime/data/world/game_number), so a
////   player in a ring sees the creature, and its creature is Live or about to start.
//// - **Hostile** is a faction level of 0 to 2 toward the player's faction, worked out
////   at load (genesis_prime/unit/creature/creature_life `Hostile`); a Neutral or Friendly
////   creature has no ring. An attacker of a Soldier event has one for each participant of its
////   event whatever its faction, out to the leash (`RingReach`): its threat entry makes it
////   Hostile to the client (`0x14045a950.threat_entry`).
//// - **Only Live creatures are told.** A retiring, respawning, waiting or failed spawn's ring is
////   kept in `inside` and told when its creature starts: a respawn's in `CreatureStart.ring`,
////   read at the step that takes the creature's end (`ring_of`), so the creature aggroes every
////   player of it in one step.
//// - **A stealthed player stands in no ring** (server choice, `StealthChanged`; the
////   client holds no rule, `UnitProperty2.stealth_detection`). A creature is told
////   `Withdrew` when the player enters stealth and `Approached` when it leaves
////   stealth inside the ring, and a creature that is fighting the player keeps it on
////   its threat list, since `Withdrew` touches only the creature's `near`
////   (genesis_prime/unit/creature/creature_fight). A player's stealth is the connection's
////   to decide; the map holds a copy, told one way and in the connection's order.
//// - **A dead player stands in no ring and is told of to every creature it sees** (server
////   choice, `LifeChanged`; the client holds no creature rule, and a dead unit is struck
////   by nothing, `Spell4ValidTargets.targetBitmask`). The map sends `PlayerDied` to each
////   Live spawn in the player's `seen`, not only the rings it stood in, since a creature
////   that chased the player out of its ring, or whose `Threatened` was dropped by the dead
////   player, may still hold it (genesis_prime/unit/creature/creature_fight: a threat list is
////   within the viewers, and a viewer sees the spawn). A player that wakes inside a ring is
////   told to its creatures as `Approached`, as a walk-in or a stealth exit is. A player
////   that joins dead (`Join` with `alive` False: its saved health is 0,
////   genesis_prime/unit/life/player_life `entering`) is in no ring until it wakes. The
////   Holocrypt sends `Leave`, then a `Join` with `alive` True, and no `LifeChanged`.
//// - **A `LifeChanged` from a connection not in the map** changes nothing and is logged as
////   an error, as for a `Moved`; one of a value the map already holds sends nothing.
//// - **When a life tell is late, out of order or lost to a death:**
////   - A `LifeChanged` is decided on the state the connection had when it sent it, and
////     cannot cross a `Join`, `Moved`, `Ready` or `StealthChanged` of the same connection.
////   - A creature's home timer that fires before the `PlayerDied` reaches it aggroes the
////     body: the death tell is one hop behind. The strike is refused `Dead`, which releases
////     the player and drops it from `near` (genesis_prime/unit/creature/creature_fight).
////   - A death the map takes before it starts a creature's next life leaves the player out of
////     the start's ring, so the body is not aggroed; one it takes after the start reaches the
////     new life as `PlayerDied` and drops the player. A wake before the start puts the player in
////     the ring, which aggroes it on waking, and after the start it is an `Approached`
////     (`a_death_a_stealth_or_a_wake_decides_the_new_lifes_ring_by_whether_the_map_took_it_before_the_start_test`).
////   - A `PlayerDied` or `Approached` for a creature that died before it is dropped; the
////     spawn keeps `inside`, which holds no dead player, and `ring_of` reads it at the
////     creature's next start.
////   - A `PlayerDied` that reaches a creature after the player's `Unseen` finds the player
////     in neither `near` nor the threat list: nothing.
////   - A player whose connection ends while dead is removed as any player is: its creatures
////     are sent `Unseen`, and no `PlayerDied` follows.
////   - A map that dies ends every connection in it; no life copy outlives it.
//// - **A `StealthChanged` from a connection not in the map** changes nothing and is
////   logged as an error, as for a `Moved`; one of a value the map already holds sends
////   nothing. A player that left and joined again starts `NotStealthed`: its camp
////   clears its stealth with no `StealthChanged` (genesis_prime/unit/cast/tick `left`), and
////   its `Leave` removes the player with its copy.
//// - **When a stealth tell is late, out of order or lost to a death:**
////   - A `StealthChanged` is decided on the state the connection had when it sent it,
////     and cannot cross a `Moved` or a `Ready` of the same connection.
////   - A creature's home timer that fires before the `Withdrew` reaches it aggroes the
////     player: the stealth tell is one hop behind, as any move is. A stealth the map takes
////     before it starts the creature's next life leaves the player out of the start's ring;
////     one it takes after reaches the new life as `Withdrew`, which keeps the player on the
////     threat list as for any stealth after an aggro.
////   - A `Withdrew` or `Approached` for a creature that died before it is dropped; the
////     spawn keeps `inside`, which `ring_of` reads at the creature's next start.
////   - An `Approached` that reaches a creature after the player's `Unseen` is no
////     aggro: the player is not a viewer in that stay.
////   - A player whose connection ends while stealthed in a ring is removed as any
////     player is: its creatures are sent `Unseen`, and no `Withdrew` follows.
////   - A map that dies ends every connection in it; no stealth copy outlives it.
////
//// What a connection does with them is its own (genesis_prime/connection/connection):
//// told `SeenBy(v, unit_id, generation)`, it builds its snapshot of that sight (its 0x262
//// at its current place) and tells it to the map (`PlayerSnapshot`), which relays it to v; its
//// 0x638s go to v itself as it moves, each stamped with that generation; told
//// `UnseenBy(v, generation)`, it stops stamping moves for v. The 0x355 of its unit at v is the
//// map's `PlayerUnseen`, sent for a pair that leaves sight, a second join, a camp and an end.
//// A viewer's connection writes only what its client can take, from the units it has shown and
//// the ones the map reported `Gone`.
////
//// - **The unit** is a game-level value (genesis_prime/shared/unit/player_unit)
////   the map keeps for as long as the player is in it, standing where the
////   player's last `Moved` put it; the answer's 0x262 record is built from it
////   with the map's realm, and the answer carries the unit's typed loadout and
////   maximum health, which the player's connection keeps for its casts. The
////   `place` of a Join is the bounded place the client is told.
//// - **The incarnation** is in every `Joined`, so the joiner watches the run
////   of the map that holds its player, not a later one started after this
////   one ended.
//// - **The unit address** (genesis_prime/platform/address/unit_address) names a player's unit in every
////   message about it: the map issues one for each join from a counter that never goes back,
////   keeps `players` and every relation by it, and `Joined` carries it. The map starts the
////   unit's process (`StartUnit`) and watches it; the unit joins the unit registry
////   (genesis_prime/unit/registry) under the address, so a send to the address reaches that
////   unit while it runs, and no process once it ended.
//// - **The unit registry is the fence.** A send to an address of an earlier unit of the same
////   connection, before a camp or the Holocrypt, finds no process in the unit registry and is
////   dropped there.
//// - **A message from or for an address that is not a unit of this run** is dropped (the
////   failure table below): `in_run` finds a unit only while it is in the map.
//// - **Unit ids** start at 1 and are never given to two units at once, whoever
////   leaves or ends: the client refuses a 0x262 whose unit id it already holds
////   (opcode.0x262), and a 0x262 with unit id 0 makes the client's controlled unit
////   (0x1403d9760). A player's id is given once. A spawn has one id for the run, given
////   when its first creature starts and reused after a clean stop, since the client
////   holds no unit of that id then (its 0x355 went with the last viewer) and takes a
////   0x262 for an id it removed (`death.creature_respawn`, `opcode.0x262`); a creature
////   that crashed gave its id up with its `Gone`, and the spawn's next creature takes
////   a new one. A static object's spawn has one id for the run, given when a player
////   first sees it. The ids stay below 2^20, since a cast id is built from its
////   caster's unit id in the rest of the 32 bits (`0x140561c30`): a map that has given
////   them all crashes, and its players' connections end.
//// - **A second Join from a connection in the map** removes the first unit as a Leave
////   does, then joins a new unit under a new address, and logs nothing.
//// - **A Leave** removes the unit's player with its unit, its registration and its watch,
////   tells each player that saw it `UnseenBy` and `PlayerUnseen`, and is answered `Left`.
////   A Leave of an address that is no unit of the map changes nothing, logs an error and
////   is answered `Left`. A leave answered by `EndedBeforeAnswer` leaves the host a member
////   of the dead run's `Unit(a)` group until it ends: its fence drops what is sent there.
//// - **A player's connection ends.** Its watch comes back as `WatchEnded(w)`; the player
////   whose watch is `w` is removed as a Leave removes it, and every player in the map
////   is sent `Gone(unit)`: the ended connection cannot send its 0x355, so this is the
////   one case the map speaks of a unit. A watch that names no player is logged as an
////   error and changes nothing.
//// - **A caller that ended before its answer** is dropped by the shell; the
////   player stays until its connection's watch ends, which the joining
////   connection's end then gives.
//// - **The server stopping.** `Stopping` stops the rule at once. The map saves
////   nothing: the connection owns its player's place and saves it
////   (genesis_prime/connection/connection).
//// - **Sight** is `genesis_prime/shared/unit/sight`: one threshold, 1024 units. A
////   pair is in sight or not after each join, move, leave and end; the map keeps
////   each player's `sees`, and the relation is symmetric. A pair that comes into
////   sight is sent `SeenBy` both ways, a pair that leaves it `UnseenBy` both
////   ways, in one step, so a connection's viewers are exactly the players whose
////   `SeenBy` it was sent and not `UnseenBy`; each viewer is also told its own end of a
////   pair that leaves, `PlayerUnseen`.
//// - **A sight has a generation.** Each time a pair comes into sight the map gives each
////   direction a generation from its one counter (`issued`), keeps it in the seeing
////   player's `sees`, and names it in the `SeenBy` and the `UnseenBy` of that sight; a
////   second join of a connection gives each of its pairs two new ones.
//// - **A move is decided on the place it ends at.** At most one `SeenBy` or
////   `UnseenBy` per pair per `Moved`. The map sends no move: its `Moved` holds
////   the place and nothing else.
//// - **Server time** is the map's one clock, in milliseconds since the map
////   started, taken from the monotonic time of the input being handled
////   (`server_time`) mod 2^32 (the client's fields hold 32 bits, opcode.0x638).
////   `Joined` carries its origin, the monotonic time the map started at, so a
////   connection stamps its unit's 0x262 and 0x638s from the same clock
////   (`server_time`). One owner stamps both in the order it takes its inputs, so
////   for a viewer the times of one unit only go forward. The clock only goes
////   forward until the map is 49.7 days old, when it counts from 0 again: the client takes a sample only
////   when its signed 32-bit difference from the last is at least half the send
////   interval, so the wrap is a step forward in that difference; its fit across
////   the wrap is not read.
//// - **A `Moved` from a connection not in the map** changes nothing and is
////   logged as an error: the connection's rule tells only while joined. A
////   tell in the form of an ask, or an ask in the form of a tell, is a bug and
////   crashes the map.
//// - **Started** sets the map's clock, makes a dungeon's copy new and starts the sweep timer,
////   `TimerId(0)` (spawn numbers start at 1): a map starts with no player and no creature.
//// - **The spawns a player sees** are the spawns of the map's world within sight
////   (`sight.sees`, exact, 3D) of its place, found through the cell index
////   (`spawn_cell.near`) so a move reads only the spawns near it. The map keeps
////   them for each player (`seen`), and the players who see each live spawn
////   (`viewers`), so the two always agree.
//// - **A creature** is a process of its own (genesis_prime/unit/creature/creature):
////   the map keeps, for each spawn that is not dormant, whether its creature is
////   live, retiring, released, waiting for its restart or failed (`SpawnState`), and sends it
////   `Seen`, `Unseen` and `Retire`, so the creature tells its map the 0x262 and the
////   news of its own unit and decides nothing about its own life. Sight of
////   a creature is decided at its spawn's place, also while it runs (at most the
////   leash range plus its reach off), so a move of a player is the only change of
////   sight with it.
//// - **A creature starts** when its spawn gets its first viewer, with the spawn's
////   unit id, a new life (its watch id) and its first viewers in `CreatureStart`, so
////   it answers each with a snapshot as it starts and a burst of starts is followed by
////   no burst of `Seen`; the map's `Reply` of a Join comes first, then the starts. A
////   player's watch is taken before the starts, so no life is the player's watch.
//// - **A creature stops** when no player has seen it for `idle_stop_ms`: the sweep,
////   every `sweep_ms`, sends `Retire` to each live spawn idle that long, so a stop
////   comes between `idle_stop_ms` and `idle_stop_ms + sweep_ms` after the last
////   viewer left. A player that steps back within that time finds the same
////   creature, with its corpse and its health.
//// - **A spawn seen while its creature retires** waits: the creature has been
////   told to stop, so it cannot be shown to a viewer, and nothing starts until its
////   end. Then a creature starts there under the same unit id and a new life, with
////   the players who see the spawn from where they stand then as its first viewers. The registry drops a member when
////   it learns of the member's end, which can be after the map has, so the new
////   creature's address differs by its life: two members of one group would crash
////   the map's `find` (`group_registry`).
//// - **A creature that does not start** (`CreatureNotStarted`) is an error line
////   with the reason; its spawn stays empty for the rest of the run, or until a
////   dungeon's copy is fresh, with no later creature and no one told. The other
////   spawns are not affected.
//// - **A creature that ends** while live (its watch's `WatchEnded`, whatever the
////   reason) is removed, and every player in the map is sent `Gone` of its unit,
////   as for a player's end: the creature that ended sent nothing. Its spawn waits
////   its creature's kind's respawn time on a timer of the spawn's number, and nothing about
////   the spawn is started or told until it fires. Then, when a player sees the
////   spawn from where it stands, a creature is started there as a new unit under
////   the next unit id, and each player in sight is told to it `Seen`; when none
////   does, the spawn is dormant. A creature that crashes in a loop is so started at
////   most once in a respawn time.
//// - **A creature that ends while retiring** is a clean stop, whatever the reason:
////   no client shows the unit.
//// - **A map that ends** ends its creatures: each watches the run.
//// - **Static objects** (genesis_prime/shared/creature/static_object) are the map's own
////   units, with no process: their sight is decided with the creatures', from the
////   same `spawn_cell.near`, and kept for each player (`objects`). The decor's props and
////   the duels' flags are static objects too, not in the cells: each one the map holds is
////   checked. The objects a
////   join or a move brings into sight go to the player's connection in one
////   `ObjectsSeen`, in spawn order, each as its 0x262 stamped with the map's
////   server time; the ones it leaves, in one `ObjectsUnseen` of their ids. A
////   join's `ObjectsSeen` comes after its answer and before its creatures'
////   starts. A leave or an end sends the leaver nothing about them: the player's client
////   leaves the world. An owner's leave or end takes its props down, so each player left who
////   shows one is sent `ObjectsUnseen` of it. A second join sends the objects it sees again; the
////   connection writes none its client shows. A used object's release
////   (`Released`) takes it out of every player's sight until its timer fires: it
////   is `ObjectsUnseen` to those who saw it, left out of every later join and
////   move (`released_objects`), and `ObjectsSeen` again at its timer under the
////   unit id it had. It is never `Gone` and has no spawn state.
//// - **A dungeon's doors** are static objects. How each stands is worked out from the
////   event's run (genesis_prime/map/public_event `doors`) and never stored: an object's
////   0x262 is made with it, and a step of the events that changes it sends
////   `DoorStands` to each player shown the door. A map that starts again has a fresh run,
////   so its doors are closed, but those that stand open from the start.
//// - **A plot's buildings** are units of the player alone, made for its join's plugs and made
////   again for the plugs its character tells (`StandPlugs`): `ObjectsUnseen` of the units it
////   had, then `PlugsStood` of the new ones.
////
//// A decor's prop, told by the unit of any player on the plot; the static object has no
//// process, there is one for each decor id, and it stays until the last player leaves:
////
//// ```
//// unit a1                          map                                          shell
////   StandProp(a1, prop)        ─▶ Told ─▶ a1 not in the map, the id is gone, or a door of
////                                         another house than the standing one: nothing changes
////                                         the same placement stands: PropStood to a1 alone
////                                         else the id's earlier prop goes as by RemoveProp;
////                                         the object, next run-only id, unit id u
////                                         ObjectsSeen(its 0x262) ─▶ to each player who sees it
////   ◀─ ForCharacter(PropStood(decor, u)) ─▶ to every player on the plot
////   RemoveProp(a1, decor)      ─▶ Told ─▶ ObjectsUnseen(u) ─▶ to each player shown it; u is given up;
////                                         a claim of u as a chair ends with no news
////                                         a prop the map does not hold: nothing
////   PlotChanged(a1, change)    ─▶ Told ─▶ the units of the ids gone, and of each door of
////                                         another house than the standing one, go in one
////                                         ObjectsUnseen; the ids are held until placed again, and
////                                         the standing house until the last player leaves;
////                                         ForCharacter(PlotChanged) ─▶ to every other player
//// ```
////
//// A development summon (genesis_prime/character/chat/dev_command), asked by a connection that
//// has a player here:
////
//// ```
//// connection c                     map                                          shell
////   Summon(c, creature2 id, level) ─▶ Asked ─▶ place = c's player's place and facing
////                                      spawn.summoned(checks, Summoned(id s, creature2 id, level, place))
////                                      refused ─▶ Reply(NotSummoned(CreatureRefused(why))); nothing changes
////                                      s = next run-only id (-1, -2, ...); run_spawns[s] = the spawn
////                                      the players who see place (sight, exact) are its first viewers:
////                                      u = next unit id; life w = next watch
////                                      StartCreature(w, spawn: RunOnly(summoned), u, life w, viewers) ─▶ started
////                                      StartServiceTimer(TimerId(s), 0); c's caller held in `summoning[s]`
////                                      CreatureNotStarted(w, why) (the shell gives it before any timer's firing)
////   ◀─ NotSummoned(CreatureNotStarted(why)) ◀─ Reply; the timer cancelled; run_spawns[s], its state and its unit id dropped
////                                      ServiceTimerFired(TimerId(s)) (no failure came)
////   ◀─ Summoned(u)             ◀─ Reply(Summoned(u))
////   no player here for c       ─▶ Reply(NotSummoned(NoPlayerHere))
//// the creature ends (death's corpse timer, or a crash) ─▶ Gone(u) to every player; run_spawns[s], its
////                                      state and its unit id dropped; no restart timer
//// ```
////
//// - **A run-only spawn id is negative** (`spawn_source`): never a stored id, which is
////   above 0, nor the sweep timer's 0, so the spawn tables, the timers and the unit ids
////   never meet it. It counts down from -1 in `next_run_only_id` and is never given twice.
//// - **Sight and rings read `run_spawns` beside the stored spawns**, so the usual sight
////   rules show the creature and a hostile one attacks on sight, as any spawn does; the
////   cell index holds only stored spawns, so a move scans the few run spawns too.
//// - **A summon does not respawn**: its creature's end drops the spawn (a server choice, it
////   is a test tool). The creature's own corpse timer ends it after the kind's respawn time.
////   The sweep never retires a run-only creature, since a retired spawn goes dormant and a
////   creature would stand there again at full health.
//// - **A public event's creature** is a run-only spawn the event rule asks for, started for
////   the players who see its place, or for none, and retired when the event has no more use
////   for it; its corpse goes at its timer. A stored creature the event uses stays the world's,
////   and the sweep leaves it running while the event has it. A player is sent an event's unit's
////   mark (0x8BB) after what creates it or tells the player of the event.
//// - **The answer waits for the start's outcome**: the shell reports only a start that
////   failed, as the next input after the step (genesis_prime/platform/service/shell `take`), so the
////   summon's timer under its run-only id (0 ms, which no stored spawn or sweep uses)
////   is the first input that says it did not fail.
//// - **A called creature** (`CallCreature`, a guild perk's summon) is a run-only spawn at the
////   caller's place. A second timer, under a run-only id of its own held in `ending`, tells
////   it to retire when its time is over.
//// - **A map that ends or restarts** loses its run spawns; nothing is saved.
////
//// What a player hears about a creature comes from the map alone. The map keeps, for
//// each pair of a player and a live creature in sight, a relation: the generation the
//// pair's sight was given (`generation`, never given twice by a map) and whether the
//// creature's snapshot of that generation is awaited or relayed (`Relation`). The creature
//// tells only its map (`Snapshot`, `Broadcast`, `Relay`), and the map relays to the player's
//// connection (`Relayed`, and the notice `UnitUnseen`), so a player has one sender for a
//// creature and its order is the map's:
////
//// ```
//// join:   Join ─▶ Reply(Joined(.., a_V, ..)); start_creature: relation(V) = g1, AwaitingSnapshot
////         StartCreature(viewers [(a_V, g1)])
////         creature Started ─▶ Send(map, Snapshot(unit, life, a_V, g1, burst))
////         map: (V, g1, life) is current and AwaitingSnapshot ─▶ Relayed(News(item)) to Unit(a_V) per
////              burst item, in order; the relation is Relaying
//// later:  map ─▶ creature Seen(a_W, g2) ─▶ Snapshot(unit, life, a_W, g2, burst); the copy gains a_W
//// news:   creature ─▶ Broadcast(unit, life, news) ─▶ map: Relayed to Unit(a) of each Relaying
////         viewer, in the order of the addresses; an AwaitingSnapshot or departed viewer is sent none
//// tell:   creature ─▶ Relay(unit, life, to: a_P, payload) ─▶ map admits it (`admitted`: the
////         spawn is live, retiring, respawning or releasing under that life; then the destination
////         check of the payload's kind, `relay.kind_of`: a_P is a unit of this run) ─▶
////         Send(Unit(a_P), Relayed(payload)): the host takes it only while a_P is its player's own
//// told:   a player's connection P ─▶ TellCreature(a_P, unit, life, inbound) ─▶ map admits it
////         (`admitted_inbound`: the spawn check as above; then the source check of the inbound's
////         kind, `relay.inbound_kind_of`: a_P is a unit of this run, and a `Strike` names a_P
////         as its striker) ─▶ ToldCreature(a_P, inbound): a creature hears of a player from the map alone
//// leave sight, Leave, a viewer's end:
////         map: the relation is removed in one step ─▶ creature Unseen(V, g), V Noticed(UnitUnseen(unit, g))
////         creature: the copy and the threat entry of V go; its release of V is one Relay(Released)
//// expiry: creature ─▶ Broadcast(Removed), Expired(unit, life), Stop; map: Live becomes Respawning (the
////         relations end, no one is told); WatchEnded(life) starts the next life, as drawn above
//// crash:  WatchEnded(life) ─▶ Gone to every player; Live becomes WaitingForRestart; the relations go with Live
//// re-entry: a Leave and a Join: Seen(a', g') with an address and a g' never given before
//// second Join of a connection in the map: the first unit is removed as a Leave removes
////         it, then a new unit joins under a new address a'
//// ```
////
//// | Point | What happens |
//// |---|---|
//// | the creature is killed with a viewer `AwaitingSnapshot` | `WatchEnded` gives `Gone` to every player and the spawn waits the respawn time; the relations go with `Live`; a `Snapshot` it sent before it died reaches the map first (one sender's signals arrive in order) and is relayed, then `Gone` follows (`a_snapshot_in_the_maps_mailbox_when_its_creature_ends_is_relayed_and_gone_follows_test`) |
//// | the creature is killed after the map sent it `Unseen` and before it took it | the same, and `Gone` reaches V too, whose connection writes nothing for a unit it removed (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`, `a_viewer_writes_a_0x262_only_for_a_unit_its_client_does_not_hold_and_a_0x638_or_0x355_only_for_one_it_holds_test`, `an_unseen_and_the_creatures_news_write_nothing_after_the_unit_is_removed_in_every_legal_order_test`) |
//// | the creature is killed while a relay of its is in flight | the relay was sent before the creature died, so it reaches the map before the end does and is admitted (the spawn is still live, retiring, respawning or releasing under that life); one taken after the end is dropped (`a_relay_from_a_live_retiring_or_releasing_creature_is_admitted_and_one_from_an_ended_creature_or_an_earlier_life_is_dropped_test`) |
//// | a viewer's connection is killed | the watch ends, the map removes the player and sends each creature it had a relation with `Unseen(g)`; the creature drops the entry and its threat; relays to the dead connection are dropped by the registry (`a_failed_write_while_a_viewer_takes_a_relayed_burst_ends_the_connection_and_the_map_unsees_the_creature_test`, `a_leave_and_a_connections_end_tell_every_running_creature_that_the_caster_is_gone_and_no_other_test`, `unwatched_drops_the_player_from_the_threat_list_and_the_next_entry_is_the_target_test`, `a_tell_to_a_connection_is_delivered_with_no_watch_and_one_that_is_gone_is_dropped_with_no_warning_test`) |
//// | the map is killed | creatures stop with their run watch and connections end with the run; relations and relays in flight are lost with it (`a_map_run_that_ends_ends_its_creatures_test`, `the_save_rows_test`) |
//// | `Seen(V, g)` reaches a creature twice | answered twice; the map relays the first snapshot and drops the second (`a_seen_a_snapshot_and_an_unseen_taken_twice_change_nothing_the_second_time_test`) |
//// | `Snapshot` reaches the map twice, or after `Unseen`, or of an earlier generation or life | dropped; the old life's snapshot cannot follow its `Expired`, which the creature sends after it in one queue, and the next life starts only at its end (`a_snapshot_of_an_earlier_generation_relays_nothing_and_leaves_the_relation_awaiting_its_own_test`, `a_snapshot_a_broadcast_and_a_relay_of_the_life_that_expired_are_dropped_in_each_state_the_spawn_goes_through_test`) |
//// | the creature is killed after its `Removed` and before its `Expired` | `WatchEnded` of a `Live` spawn: the crash path, `Gone` to every player, the spawn waits the respawn time and the unit id is given up; the viewers wrote the 0x355 already (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`) |
//// | the creature is killed after its `Expired` and before it stops | the same as the clean end: the spawn is `Respawning`, and the next life starts at once (`a_spawn_whose_creature_expired_is_respawning_and_each_later_event_has_one_result_for_each_state_test`) |
//// | the next life is killed before its snapshot | `WatchEnded` of a `Live` spawn with an `AwaitingSnapshot` relation: the crash path; no viewer was shown a unit, and `Gone` is sent once (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`) |
//// | the next life's start fails | `CreatureNotStarted`: the spawn is `Failed` for the run, or until a dungeon's copy is fresh, with one error line, and no player is told anything; the viewers saw `Removed` and no new unit (`a_respawn_that_does_not_start_leaves_the_spawn_failed_for_the_run_and_tells_no_player_anything_test`) |
//// | a child starts and exits before the map's watch | `WatchEnded` as the step's next input: taken as a creature that ended while `Live` (`a_creature_that_exits_before_the_shell_watches_it_comes_back_as_watch_ended_test`, `a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`) |
//// | `Expired` is taken twice, or of an earlier life or unit | the map ignores an `Expired` for a spawn that is not `Live` under that unit and life; the creature sends one and stops (`a_spawn_whose_creature_expired_is_respawning_and_each_later_event_has_one_result_for_each_state_test`) |
//// | `Expired` is taken while the spawn is `Retiring` or `Releasing` | ignored: the creature's end restarts a retiring spawn, and a releasing one waits the release time (`a_spawn_whose_creature_expired_is_respawning_and_each_later_event_has_one_result_for_each_state_test`) |
//// | `Released` reaches a `Respawning` spawn, or twice | `Releasing` with no relations; at the creature's end `Gone` to every player and the release time; the second finds `Releasing` and changes nothing (`a_spawn_whose_creature_expired_is_respawning_and_each_later_event_has_one_result_for_each_state_test`) |
//// | the map is killed while a spawn is `Respawning` | creatures stop with the run and the spawn is rebuilt from storage with it (`a_map_run_that_ends_ends_its_creatures_test`, `a_map_that_ended_is_started_again_with_a_new_incarnation_and_the_old_run_is_not_found_test`); no test kills the map while a spawn is `Respawning`: they end it with creatures live |
//// | `Expired` waits past a deadline, or the next life's start waits behind a burst | it waits its turn in the map's one queue and the respawn is late by the queue's length; the creature that expired is dead and nothing can reach it; the shell's 5000 ms initialisation timeout decides a start that does not finish (`a_run_that_showed_fewer_players_than_pairs_a_map_that_falls_behind_and_a_delay_past_its_guard_each_fail_and_a_run_that_holds_all_three_passes_test`, `a_tell_to_the_life_that_ended_is_dropped_and_the_same_tell_to_the_life_that_replaced_it_is_taken_for_every_kind_of_tell_test`, `a_respawn_that_does_not_start_leaves_the_spawn_failed_for_the_run_and_tells_no_player_anything_test`) |
//// | a tell is addressed to the life that ended | dropped by the registry, which finds no creature at that life's address (`a_tell_to_the_life_that_ended_is_dropped_and_the_same_tell_to_the_life_that_replaced_it_is_taken_for_every_kind_of_tell_test`, `a_creature_that_expired_is_removed_and_created_again_by_a_new_life_under_the_same_unit_id_and_the_old_address_finds_no_creature_test`) |
//// | `Unseen(V, g)` reaches a creature twice | the second finds no entry and changes nothing (`a_seen_a_snapshot_and_an_unseen_taken_twice_change_nothing_the_second_time_test`) |
//// | a `Broadcast` is sent twice | cannot happen: a creature sends each news once in its step and a mailbox delivers a message once; a `Broadcast` has no id, so the map does not guard a repeat |
//// | a `Relay` comes from a creature that ended, or of an earlier life | dropped by `admitted`; a creature that is releasing, retiring or respawning is still admitted until it ends (`a_relay_from_a_live_retiring_or_releasing_creature_is_admitted_and_one_from_an_ended_creature_or_an_earlier_life_is_dropped_test`) |
//// | a relay waits in the map's queue past `strike_tell.deadline_ms` | delivered unchanged; the caster's round decides that it is late; the map keeps no deadline (`the_map_delivers_a_relay_held_past_the_strike_deadline_unchanged_and_the_round_decides_that_it_is_late_test`) |
//// | a player leaves or its connection ends | every running creature (live, retiring, respawning or releasing) is told `CasterGone` of the connection, once and in spawn order, after the removal's other sends; its sources and views of that connection end, the property news once; a control it landed that has a timer stands until its timer, and one that lasts until removed ends with its 0x880 (`a_leave_and_a_connections_end_tell_every_running_creature_that_the_caster_is_gone_and_no_other_test`, `a_creature_drops_the_sources_and_views_of_a_gone_caster_keeps_its_controls_sends_the_property_news_once_and_watches_only_its_run_test`, `a_map_telling_caster_gone_makes_the_creature_end_that_casters_until_removed_states_test`, `a_connection_that_ends_holding_a_modifier_a_view_and_a_control_on_a_creature_leaves_no_source_no_view_and_no_watch_of_it_test`) |
//// | a connection leaves, then its process ends | the leave dropped the connection's watch, so the end reaches the map as nothing (`a_normal_leave_then_the_connections_death_holds_no_source_or_view_of_it_and_the_second_end_changes_nothing_test`) |
//// | a leave while the connection's ends are in flight | the ends were told to the map first, in the connection's order: they are delivered, then `CasterGone` (`a_camp_tells_the_creatures_the_ends_of_its_holdings_in_the_step_that_starts_its_save_before_any_ask_test`) |
//// | a creature lies dead and retiring and holds a caster's view | dropped at the caster's leave or its connection's end, before the corpse expires (`a_dead_retiring_creature_holding_a_view_of_a_caster_drops_it_when_the_casters_connection_ends_before_its_corpse_expires_test`) |
//// | `CasterGone` is for a creature that ended or was replaced | dropped by the registry (`a_tell_to_the_life_that_ended_is_dropped_and_the_same_tell_to_the_life_that_replaced_it_is_taken_for_every_kind_of_tell_test`) |
//// | a `TellCreature` is for a creature that ended, or of an earlier life | dropped by `admitted_inbound`, with no line; the player's round closes by its deadline (`a_players_tell_is_delivered_to_a_running_creature_unchanged_and_dropped_for_an_ended_one_or_an_earlier_life_test`) |
//// | a `Relay` names an address that ended, one of an earlier run of the map, or one the map never issued | dropped by `admitted` (`DestinationRefused`): `in_run` finds no unit (`a_relay_from_an_address_that_ended_is_not_admitted_by_the_map_test`) |
//// | a `Snapshot` names such an address | dropped, as a snapshot of a pair that ended is (`a_relay_from_an_address_that_ended_is_not_admitted_by_the_map_test`) |
//// | a creature takes `Unseen` of a joiner's earlier address after `Seen` of its later one | the later viewer stays: viewers are keyed by address (`a_creature_names_a_viewer_by_its_address_and_an_unseen_of_an_earlier_address_keeps_the_later_viewer_test`) |
//// | a creature is told `Seen` of a joiner's new address while it charges a telegraph at the first | the row bound to the first address is gone and the new unit, never its target, is struck by nothing: the client drops a telegraph when its unit is gone (`0x14054b1b0.unit_gone`) and the 0xAD of the new join removes every unit (`a_telegraph_whose_target_left_and_joined_again_during_the_charge_strikes_nobody_test`) |
//// | a creature picks among players that tie (the first target, a tie of threat) | the lowest connection of the joiners, as it did when it named connections: a server's choice, the client holds no rule (`a_creature_that_ranks_players_ties_by_their_connection_and_not_by_the_order_they_joined_test`) |
//// | two runs of a map both issue the connection the number 1 | the run is part of the address, so the unit registry finds no process at the first run's address and drops its notice (`the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test`) |
//// | a creature relays to an address of the run | the map sends it to `Unit(a)`, which the unit registry delivers to the unit while it runs (`a_creature_relay_is_sent_to_the_unit_address_it_names_test`) |
//// | a join is answered with an address | the next of the run, never one a join of the run had, a restarted run's apart (`a_map_run_never_issues_one_address_twice_over_any_sequence_of_joins_leaves_and_ends_test`, `a_restarted_run_that_reuses_a_wire_unit_id_names_another_address_test`, `a_join_issues_the_next_address_and_sends_the_notices_to_each_units_address_test`) |
//// | a `TargetMoved`, `ModifierStarts` or `CastViewSet` is from an address that is not a unit of this run | dropped (`SourceRefused`), with no line: a start or a view told after its connection's leave holds nothing on the creature (`a_start_told_after_its_casters_leave_holds_nothing_on_the_creature_test`) |
//// | a `Strike` or a `StrikeAnswered` is from a sender that left | delivered: the damage applies and the answer closes its round (`a_strike_or_an_answer_of_an_address_that_ended_still_lands_and_a_move_or_a_holding_is_taken_only_from_a_unit_of_the_run_test`) |
//// | a `Strike` names another address or a creature as its striker | dropped (`StrikerRefused`), with one error line (`a_strike_that_names_another_striker_than_the_connection_that_told_it_is_dropped_with_an_error_line_test`) |
//// | an answer waits in the map's queue past the strike deadline | delivered unchanged to the creature, whose round closed by its deadline and takes it as no change (the creature's side: `an_answer_that_reaches_the_creature_after_its_round_closed_changes_nothing_test`; the map's wait is the load gate's planted run, `behind`) |
//// | a player's strike and its move out of the creature's sight reach the map | in the order the player's connection told them: a strike told first is taken while the player is a viewer (threat, then the release of `Unseen`), one told after it is taken after the `Unseen` (the damage and no threat) (`a_strike_and_the_senders_move_out_of_sight_are_taken_in_the_order_the_sender_told_them_and_each_order_has_its_own_result_test`) |
//// | a connection ends with tells to a creature in the map's mailbox | its tells precede the map's end signal for it and are delivered, then the player is removed and the creature told `Unseen` (`the_map_relays_a_players_killing_answer_its_death_and_its_wake_to_a_creature_in_the_order_the_connection_told_them_test`) |
//// | a tell to a `Respawning` creature that has stopped | admitted by the map (the spawn is still running under that life), dropped by the registry, which finds no creature at that address (`a_players_tell_is_delivered_to_a_running_creature_unchanged_and_dropped_for_an_ended_one_or_an_earlier_life_test`, `a_tell_to_the_life_that_ended_is_dropped_and_the_same_tell_to_the_life_that_replaced_it_is_taken_for_every_kind_of_tell_test`) |
//// | a rule tells a creature directly, and not through the map | the connection's shell writes an error line and sends nothing (`a_rule_that_tells_a_creature_directly_is_logged_and_sends_nothing_test`) |
//// | an ask (`Join`, `Leave`, `Summon`) waits behind relays | the asker's own `ask_deadline_ms` decides; the load gate keeps the queue near zero (`a_store_a_maps_or_a_map_that_gives_no_answer_ends_the_play_with_0x036a_reason_8_and_a_warning_test`, `a_save_or_a_leave_that_got_no_answer_or_the_wrong_one_ends_by_its_row_test`, `chat_rows_2_test`, `a_run_that_showed_fewer_players_than_pairs_a_map_that_falls_behind_and_a_delay_past_its_guard_each_fail_and_a_run_that_holds_all_three_passes_test`) |
//// | a creature never answers `Seen` | the viewer stays `AwaitingSnapshot` and shown nothing until the creature ends (then `Gone`); no deadline, since a creature answers every `Seen` in its step (`a_creature_answers_a_seen_with_a_snapshot_of_its_burst_live_dead_or_despawned_test`, `a_broadcast_is_relayed_to_each_relaying_viewer_in_the_order_of_their_addresses_and_to_no_awaiting_or_departed_viewer_test`, `a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`) |
//// | a viewer's connection fails a write while it takes a relayed burst | the connection ends (nothing after the failed write is written), its watch ends and the map sends each creature `Unseen` (`a_failed_write_while_a_viewer_takes_a_relayed_burst_ends_the_connection_and_the_map_unsees_the_creature_test`) |
//// | a creature is released while a viewer awaits its snapshot | the relations are kept by `Releasing` as they were: the snapshot and the news still reach the viewer until the creature ends, and none reaches a player that left and joined again in another stay meanwhile (`a_broadcast_is_relayed_to_each_relaying_viewer_in_the_order_of_their_addresses_and_to_no_awaiting_or_departed_viewer_test`) |
//// | a `Relay` is taken twice | cannot happen: a creature sends each relay once and a mailbox delivers a message once; a relay of a creature that ended or of an earlier life is dropped by `admitted` |
//// | `WatchEnded` of a creature's watch is taken twice, or after `CreatureNotStarted` | a second `WatchEnded` finds no creature watch, is read as a player's end, finds no player and changes nothing but one error line (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`); after `CreatureNotStarted` the shell opens no watch (`a_creature_that_does_not_start_comes_back_as_not_started_and_no_watch_is_opened_test`) |
//// | the map's end (its process stops) is taken twice | cannot happen: a process stops once; a restarted map is a new process with no relations, and every creature stopped with the run it watched |
//// | `Unseen` waits past a deadline | the creature has none for it: it drops the copy and the threat entry when it takes the message; the viewer's 0x355 comes from the map's notice, not from the creature (`an_unseen_and_the_creatures_news_write_nothing_after_the_unit_is_removed_in_every_legal_order_test`, `a_seen_a_snapshot_and_an_unseen_taken_twice_change_nothing_the_second_time_test`, `the_map_numbers_each_creature_relation_through_join_move_leave_crash_re_entry_and_hide_test`) |
//// | the creature's end waits past a deadline | `Gone` goes to every player when the map takes `WatchEnded`, and the respawn time counts from then; the map keeps no deadline for it (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`) |
//// | the map's end waits past a deadline | the shell's `shutdown_ms` bounds it, after which the supervisor kills the map and its relations are lost with it (`started_starts_the_sweep_timer_and_stopping_stops_the_rule_test`, `the_trees_stop_arrives_as_stopping_with_the_childs_shutdown_time_from_its_arrival_test`) |
//// | a map dies | its players and their relations live only in its process, and every connection in it ends; no relation, hold or tombstone outlives it, since holds end with the stay (as in the creature row `the map is killed`) (`a_map_that_ended_keeps_no_player_so_the_same_connection_joins_the_new_run_as_unit_1_test`, `the_save_rows_test`) |
//// | an owner's snapshot of an earlier generation, a second one, one after the pair's `PlayerUnseen`, or from or for an address that is no unit of the run | dropped; the relation is as it was (`a_players_snapshot_is_relayed_only_for_the_generation_and_stay_the_relation_awaits_and_news_while_awaiting_is_dropped_test`) |
//// | an owner's snapshot does not begin with its own 0x262 of the relation's generation | one error line, nothing relayed, the relation still awaits (`a_players_snapshot_is_relayed_only_for_the_generation_and_stay_the_relation_awaits_and_news_while_awaiting_is_dropped_test`) |
//// | an owner's news reaches the map while a viewer awaits its snapshot, after the pair left sight, or from an address that is no unit of the run | not relayed to that viewer, or dropped (`a_players_news_is_relayed_to_each_relaying_viewer_in_the_order_of_their_addresses_and_to_no_awaiting_or_departed_viewer_and_news_naming_another_unit_is_dropped_test`) |
//// | an owner's news names another unit than the owner's | dropped with one error line (`a_players_news_is_relayed_to_each_relaying_viewer_in_the_order_of_their_addresses_and_to_no_awaiting_or_departed_viewer_and_news_naming_another_unit_is_dropped_test`) |
//// | a pair leaves sight while its snapshot is awaited | `PlayerUnseen` to the viewer, and the late snapshot is dropped (`a_pair_that_leaves_while_its_snapshot_is_awaited_tells_the_viewer_its_unseen_and_the_late_snapshot_is_dropped_test`) |
//// | a connection joins a second time | its first unit is removed as a `Leave` removes it and a new unit joins under a new address, so each pair's sight ends under the generation it held and begins again under a new one, the viewer's end for the stay it had, and each creature is told `Unseen` and `CasterGone` of the old address and `Seen` of the new (`a_second_join_of_one_joiner_removes_its_first_unit_as_a_leave_does_and_joins_a_new_unit_test`) |
//// | a connection ends with news in flight | its tells reach the map in its order, before its watch's end, and are relayed; then `PlayerUnseen` and `Gone` to each viewer, `UnseenBy` to each owner (`the_news_a_connection_sent_before_it_ended_is_relayed_before_its_removal_test`) |
//// | a move takes a viewer out of sight | the map sends the sight notices and no move (`a_move_told_to_the_map_makes_it_decide_sight_and_send_no_move_test`); the move reaches the viewer from the mover, before or after its `PlayerUnseen` |
////
//// The tells of a player's connection to a creature, in one stream because the connection is
//// their one sender to the map (the answer of a killing blow, then the death, then the wake):
////
//// ```
//// player's connection P         map                                           creature (running)
//// TellCreature(a_P, unit, life, StrikeAnswered)
//// LifeChanged(P, False)
//// LifeChanged(P, True)       ─▶ ToldCreature(a_P, StrikeAnswered), PlayerDied(a_P), Approached(a_P)
////                                  in that order, `PlayerDied` and `Approached` as above
//// ```
////
//// Order, in short: every 0x262, 0x638 and 0x355 about a player's unit comes from its
//// connection and about a static object from the map, so for one viewer they are one
//// sender's messages and arrive in the order sent (the BEAM orders signals of one sender to
//// one receiver); the map's `SeenBy` and `UnseenBy` to one owner are one sender's, so the
//// owner's view of its viewers changes in order. The one case two senders speak of a
//// player's unit is `Gone` after its owner's end, which a viewer filters
//// (genesis_prime/connection/connection). About a creature's unit every 0x262, 0x638 and 0x355
//// comes from the map: the creature tells its map, which relays in the order it takes the
//// tells, and the map takes a creature's end after everything it sent and starts the next
//// life only then, so the 0x355 of one life and the 0x262 of the next are one sender's, in
//// that order. The map's `Gone` of a creature that crashed is the same sender's.
////
//// What happens at each failure point of seeing:
////
//// | Point | What happens |
//// |---|---|
//// | the map dies | every connection in it ends (genesis_prime/connection/connection), so no one is left seeing a unit with no owner (`the_save_rows_test`) |
//// | a viewer's connection is gone | its watch ends, and the map sends each player who saw it `UnseenBy`, so the owner stops stamping moves for it (`a_connection_ending_tells_each_player_who_saw_it_unwatched_and_gone_once_test`) |
//// | an owner's connection ends (a crash, a close, a takeover) | it sends nothing; the map sends each viewer `PlayerUnseen` and every player in the map `Gone`, and a player writes the 0x355 if its client shows the unit (one that stopped seeing the owner just before may never have been sent it, since an end saves the place first) (`a_connection_ending_tells_gone_to_every_player_in_the_map_even_one_that_no_longer_sees_it_test`) |
//// | an owner's 0x262 lands after the map's `Gone` of it | the viewer drops it: the unit is no ghost (`the_maps_gone_before_the_owners_notice_drops_what_is_held_for_the_unit_with_one_warning_that_names_it_and_counts_the_chunks_test`) |
//// | an owner's 0x638 reaches a viewer before the owner's 0x262 of it, or after its 0x355 | not possible from one sender; one that lands after `Gone` is dropped, since the viewer shows no such unit (`a_viewer_writes_a_0x262_only_for_a_unit_its_client_does_not_hold_and_a_0x638_or_0x355_only_for_one_it_holds_test`) |
//// | a 0x262, 0x638 or 0x355 for a unit of another run of the map, or another map | dropped by the viewer's connection: it was sent to an earlier address of its connection (`the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test`) |
//// | `Moved` reaches the map after that connection's `Leave` | ignored, with an error line (`a_moved_after_the_connections_leave_is_ignored_with_an_error_test`) |
//// | a connection's `SeenBy` or `UnseenBy` reaches it with no player in the world, or as a later unit | dropped: a player that enters again starts with no viewers and is sent a `SeenBy` for each player in sight by its new join (`after_the_players_own_leave_nothing_more_is_written_for_other_units_test`, `the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test`) |
//// | the same pair crosses sight twice in one `Moved` batch | the map decides on the final place: at most one `SeenBy` or `UnseenBy` per pair per `Moved` (`a_pair_that_crosses_sight_twice_in_one_batch_is_decided_on_the_final_place_test`) |
//// | a creature does not start | an error line with the supervisor's reason; the spawn stays empty for the run; the burst's other spawns start (`a_creature_that_does_not_start_leaves_its_spawn_empty_for_the_run_and_the_others_appear_test`) |
//// | the map crashes in the middle of a burst of starts | every creature started sees the run end and stops; the players' connections end with the run (`a_map_that_ends_while_its_burst_of_starts_runs_ends_every_creature_it_started_test`, `the_save_rows_test`) |
//// | a Leave or an end is queued behind a burst of starts | taken next: `Unseen` to each of the player's creatures, each stopped after the idle stop (`a_leave_right_after_a_burst_sends_unwatched_to_each_creature_of_the_player_test`) |
//// | a spawn is seen while its creature retires or has expired | waits; a creature starts at its end, with the same unit id and a new life, if a player still sees it, and the viewers are the players who see the spawn then (`a_spawn_seen_while_its_creature_retires_restarts_only_after_the_creatures_end_test`) |
//// | a creature crashes while retiring | taken as retired: the spawn is dormant, or a new creature starts if a player sees it (`a_creature_that_crashes_while_retiring_is_taken_as_retired_test`) |
//// | a creature crashes while live | every player is sent `Gone`; the spawn waits the respawn time, then a new unit is started there if a player sees it, and it is dormant if none does (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`, `a_spawn_whose_creature_crashes_waits_the_respawn_time_of_its_creatures_kind_test`) |
//// | the respawn timer fires with no one in sight | the spawn is dormant (`a_restart_timer_that_fires_with_no_one_in_sight_leaves_the_spawn_dormant_test`) |
//// | a summoned creature does not start | the asker is answered `NotSummoned(CreatureNotStarted(why))`, an error line is written, and the run-only spawn, its state and its unit id are dropped (`a_creature_that_does_not_start_answers_not_summoned_and_drops_the_run_spawn_test`) |
//// | a summoned creature ends before the answer | the run-only spawn is dropped as at any end; the asker is answered `Summoned` when the summon's timer fires, since the start did not fail (`a_creature_that_ends_before_the_answer_is_still_answered_summoned_test`) |
//// | a summon names a level with no CreatureLevel row, or the last row, 101, which holds the properties from 100 up and is no level | answered `NotSummoned(CreatureRefused(why))` at once, naming the level; nothing changes (`a_level_with_no_creature_level_row_is_refused_naming_it_and_starts_nothing_test`, `a_summon_at_level_101_the_row_of_the_properties_from_100_up_is_refused_naming_it_test`) |
//// | a summon is asked for a connection with no player here | answered `NotSummoned(NoPlayerHere)`; nothing changes (`a_connection_with_no_player_here_is_answered_no_player_here_and_nothing_starts_test`) |
//// | a creature an event asks for does not start | the event's run is dropped: each player is told the leave, the other creatures retire, and an error line is written for the creature and for the run (`a_creature_that_fails_to_start_is_no_summon_test`) |
//// | an event ends while its creatures' corpses lie | each goes at its own timer and nothing starts it again (`a_removed_event_creature_stays_gone_test`) |
//// | two summons are asked at once | each takes the next run-only id and unit id, and each caller is held under its own id, so the answers are told apart (`two_summons_get_two_distinct_negative_run_only_ids_never_a_stored_one_test`) |
//// | a creature crashes as soon as it is told of a player | the same, once for each respawn time: no creature is started or told anything before the timer fires (`a_creature_that_crashes_while_seen_is_gone_to_every_player_and_returns_under_a_new_unit_id_if_seen_test`, `a_creature_that_crashes_with_a_despawn_pending_is_gone_and_returns_new_test`) |
//// | the respawn timer fires after the map ended | cannot happen: the timer lives in the process |
//// | a joining character's class and faction have no Novice set | the join is answered `NotJoined`, with an error line, no unit id given and no player kept: the player's connection tells its client the server failed, and the map does not crash on one character's data (`a_character_whose_class_and_faction_have_no_novice_set_is_refused_and_takes_no_unit_id_test`) |
//// | the map has given every unit id | a join, a spawn's first creature or object, a summoned spawn and a crash replacement (after the kind's respawn time) each take one id, so a busy map can use all 2^20 of them; the map crashes, which ends its run and its players' connections, and the next run starts from 1 (`a_map_started_at_the_last_unit_id_crashes_naming_the_limit_on_the_next_join_test`) |
//// | the map run ends | each creature's watch on the run ends and it stops; the players' connections end with the run (`a_creature_stops_when_its_run_ends_and_when_the_server_stops_test`, `a_map_run_that_ends_ends_its_creatures_test`, `the_save_rows_test`) |
//// | the creature supervisor or the creature registry restarts | every creature and every map ends (genesis_prime/root/server) (`the_tree_starts_the_pool_the_store_the_writers_the_hand_off_sessions_the_world_the_two_subtrees_and_the_closer_last_in_that_order_each_with_its_settings_stated_test`, `a_restart_of_maps_ends_every_map_and_the_map_supervisor_restarts_with_it_test`); the first shows the tree's shape and the second kills Maps: no test kills the creature supervisor or the registry |
//// | the sweep timer fires after a restart of the map | cannot happen: the timer lives in the process, and a restarted map starts its own |
//// | a `Moved` comes before the player's `Ready` | sight is decided; no ring is, and no creature is told (`no_approached_before_ready_and_at_ready_one_for_each_ring_the_player_stands_in_test`) |
//// | a `Ready` comes twice in one stay | the second changes nothing (the connection sends one a stay) (`a_second_ready_in_one_stay_changes_nothing_test`) |
//// | a player in a ring leaves, camps or its connection ends | its creatures are told `Unseen`, which drops it from their threat lists; no `Withdrew` follows (`a_ready_player_in_a_ring_that_leaves_or_whose_connection_ends_alive_or_dead_sends_its_creature_unseen_and_caster_gone_and_no_withdrew_test`, `unwatched_drops_the_player_from_the_threat_list_and_the_next_entry_is_the_target_test`) |
//// | a `LifeChanged` reaches the map after that connection's `Leave`, or from a connection never in it | ignored, with an error line (`a_life_changed_of_the_value_held_sends_nothing_and_one_from_a_connection_not_in_the_map_writes_one_error_line_test`) |
//// | a `LifeChanged` of the value the map holds | nothing is sent (`a_life_changed_of_the_value_held_sends_nothing_and_one_from_a_connection_not_in_the_map_writes_one_error_line_test`) |
//// | the player dies in a creature's ring, and its killing answer and the map's `PlayerDied` both reach the creature | one sender, in the order the connection told them: the answer, `PlayerDied`, then a wake's `Approached`; each finds the state the one before left (`the_map_relays_a_players_killing_answer_its_death_and_its_wake_to_a_creature_in_the_order_the_connection_told_them_test`) |
//// | a player that joins dead sends `Ready` | no ring is decided; its `LifeChanged(True)` decides them (`a_player_that_joins_dead_is_sent_to_no_creature_at_ready_and_waking_then_sends_approached_to_each_ring_test`) |
//// | a `LifeChanged(True)` reaches the map before the player's first `Ready` (Wake Here before the first 0xF2) | the player is only marked alive; its `Ready` decides its rings (`a_player_that_wakes_before_its_ready_is_only_marked_and_ready_sends_approached_to_each_ring_test`) |
//// | a dead player's connection ends or camps | its creatures are told `Unseen`; the next entry's `Join` names `alive` False from its saved health 0 (`a_ready_player_in_a_ring_that_leaves_or_whose_connection_ends_alive_or_dead_sends_its_creature_unseen_and_caster_gone_and_no_withdrew_test`, `an_entry_at_a_saved_health_of_0_joins_its_map_dead_and_any_other_entry_and_the_holocrypts_join_alive_test`, `a_player_dead_at_camp_enters_again_dead_at_the_body_and_a_character_never_saved_enters_alive_and_full_test`) |
//// | the Holocrypt's `Leave`, then its `Join` | `alive` True; the old map sent no `LifeChanged(True)`, so no ring creature aggroes the player for one step before the leave (`the_holocrypt_comes_back_as_wake_here_then_leaves_the_map_and_joins_at_the_start_of_the_race_and_faction_in_its_world_test`) |
//// | an `ObjectsSeen` or `ObjectsUnseen` reaches a later unit of its connection | dropped by the unit registry, which finds no process at the earlier address (`the_map_issues_each_address_once_and_the_unit_registry_holds_no_member_of_an_earlier_one_test`) |
//// | the map crashes and restarts | the player's connection's watch of the map ends: it saves the place, writes 0x036A reason 8 (LostUserServer) and ends, so no rejoin happens and the hidden set dies with the connection (`the_save_rows_test`); the next play's `Join` carries the set worked out from the store |
//// | the connection ends | the existing path: the map removes the player and sends `UnseenBy`, `PlayerUnseen` and `Gone` (`a_players_connection_ending_removes_the_player_so_its_next_join_is_a_new_unit_test`, `a_connection_ending_tells_each_player_who_saw_it_unwatched_and_gone_once_test`, `the_news_a_connection_sent_before_it_ended_is_relayed_before_its_removal_test`) |
//// | a `VisibilityChanged` reaches a map the player has left, or from a connection never in it | dropped, like `Moved`, with an error line (`a_late_or_unchanged_visibility_changed_gives_no_effect_test`) |
//// | a `VisibilityChanged` with the set the map already holds | no effect (`a_late_or_unchanged_visibility_changed_gives_no_effect_test`) |
//// | an `ObjectsSeen` while a hiding `VisibilityChanged` is still on its way | the client gets the 0x262, then the 0x355 (`visibility_changed_shows_and_hides_the_units_in_sight_test`, `objects_seen_writes_a_0x262_for_each_object_not_shown_and_not_gone_and_nothing_twice_test`, `objects_unseen_writes_a_0x355_for_each_shown_object_and_none_for_one_not_shown_test`) |
//// | a creature is hidden in the middle of a fight | `Unseen` and `Withdrew`, as when a player leaves its sight (`a_hidden_hostile_spawn_takes_no_player_into_its_ring_test`, `unwatched_drops_the_player_from_the_threat_list_and_the_next_entry_is_the_target_test`) |
//// | two players ask each other to a duel at once | the map takes one first, and the other is told it has a request pending (`two_requests_at_once_make_one_test`) |
//// | a player in a challenge dies, leaves or its connection ends or crashes | the challenge is cancelled; a player gone from the map is sent nothing, and its move to another world clears its client's duel (`a_cancel_reaches_only_the_two_test`, `a_request_ends_once_with_its_reason_test`, `0x1403b6de0.duel`) |
//// | a duellist dies, leaves, crashes or enters a Sanctuary after the start | its forfeit, told to the one who stays and to whoever sees both, before the unit of one that left is removed from their clients (`the_result_reaches_the_one_who_stays_before_the_leaver_is_removed_test`, `a_duel_ends_once_with_its_reason_test`) |
//// | both duellists leave in one moment | the first leave the map takes ends the duel; the second finds none (`a_duel_ends_once_with_its_reason_test`) |
//// | a give-up and a death meet | whichever the map takes first gives the reason (`a_duel_ends_once_with_its_reason_test`) |
//// | a yes and the end of the 30 s meet | whichever the map takes first; the other changes nothing (`an_accept_counts_down_five_seconds_and_starts_test`) |
//// | the target left between the asker's click and the ask | the asker is told the target is invalid (`a_cancel_reaches_only_the_two_test`) |
//// | a no and the end of the 30 s meet | whichever the map takes first ends the challenge; the other changes nothing (`a_request_ends_after_thirty_seconds_test`) |
//// | the map crashes with a challenge or a duel open | it is gone with the map; the connection joins the rebuilt map, and the 0xad of that entry clears the client's duel (`0x1403b6de0.duel`); the rebuilt map holds nothing of the old run (`a_map_that_ended_is_started_again_with_a_new_incarnation_and_the_old_run_is_not_found_test`); no test kills a map that holds a challenge or a duel |
//// | a move crosses an object's sight twice in one `Moved` batch | cannot happen: a `Moved` names one place, so an object is in sight or out of it after one (`a_move_that_changes_no_objects_sight_sends_no_object_notice_test`) |
//// | a map restarts while a static object is released | `new` holds an empty `released_objects` and no timer: the object shows at once to whoever joins after, which only shortens the wait (`a_map_that_starts_again_shows_a_released_static_object_at_once_test`) |
//// | a second `Released` for a released static object | the spawn is already in `released_objects`: no effect, no second timer; the return stays at the first release plus the release time (`a_second_release_of_a_released_static_object_changes_nothing_and_leaves_the_return_at_the_first_time_test`) |
//// | a released object's timer fires after its viewer left, or with no player in the map | the set and the timer are the map's: the spawn leaves the set and the players in the map are decided; one that left gets nothing (`a_return_after_the_viewer_left_sends_nothing_and_a_rejoin_after_it_sees_the_object_test`) |
//// | a player joins, or moves into sight of, a static object mid-release | `stored_in_sight` leaves it out: other objects show, this one at the return (`a_player_who_joins_or_moves_into_sight_of_a_released_static_object_is_shown_it_only_at_the_return_test`) |
//// | a player moves out of sight of a static object mid-release | its `objects` already lacks the object: nothing at the move, nothing at the return (`a_player_who_moved_out_of_sight_during_the_release_gets_nothing_at_the_return_and_sees_the_object_on_entering_later_test`) |
//// | a released static object also has a visibility prerequisite the player fails | the return decides with the player's `hidden`: it stays hidden (`a_released_static_object_hidden_from_a_viewer_by_its_visibility_prerequisite_stays_hidden_at_the_return_test`) |
//// | a released object has a creature or a static object at its x and z | the creature takes 856's path (`Retire`, `Gone`, a restart after the wait); the static object is released with it, on its own timer (`a_released_creature_takes_the_creature_at_its_x_and_z_with_it_test`, `a_creature_keyed_release_also_unsees_a_static_captive_at_its_x_and_z_test`) |
//// | a creature captive of a released object is not live at the release (dormant, waiting for a restart or failed) | it is not held out: a captive that is waiting or dormant may start during the release time, a failed one stays failed; the player who used the object stands in sight of it, so its captive is normally live (`a_captive_creature_that_is_waiting_failed_or_dormant_when_its_object_is_released_is_left_as_it_is_test`, `a_creature_captive_of_a_released_static_object_is_released_with_it_test`) |
//// | the holder of a chair leaves, camps or its connection ends | its claims end with it: each chair it held is free, and each connection that still shows the chair is told `ChairInUse` False, in ascending unit id (`camp_frees_held_chairs_and_notifies_test`, `ended_watch_frees_held_chairs_and_notifies_test`) |
//// | a chair leaves the map by a use (`released_objects`) | the claim of a static chair ends with it, silently: the chair is shown again at the return with its bit 0 (`chair_released_from_the_map_frees_its_claim_test`) |
//// | a prop that is a claimed chair is taken down (`RemoveProp`, `PlotChanged` or the last player's leave) | its claim ends with it, silently: the sitter's client stands itself when the unit is destroyed (`0x1404550d0`) (`a_chair_prop_that_goes_frees_its_claim_test`) |
//// | the holder's own `ReleaseChair`, or one from a player that is not the holder, or for a chair nobody holds | the holder's frees the chair and tells each viewer; the others change nothing and send nothing (`release_by_holder_frees_and_notifies_each_viewer_test`, `release_carries_the_sender_and_a_non_holder_release_changes_nothing_test`) |
//// | a `ClaimChair` for a chair the map holds, or one the claimer does not show (its camp or its `ObjectsUnseen` came first), or one from a unit not in the map | `ForCharacter(ChairRefused)` to the claimer only; the held chair logs nothing, the others one info line, never an error, since the click can outrun the map (`claim_taken_chair_tells_taken_and_keeps_holder_test`, `claim_by_the_holder_is_taken_test`, `claim_of_a_chair_not_shown_to_the_claimer_is_taken_test`, `claim_from_a_unit_not_in_the_map_is_refused_with_a_log_line_test`, `claim_arriving_after_camp_or_unseen_is_refused_at_info_level_test`) |
//// | a player comes into sight of a claimed static chair, or of a claimed creature chair | the step that shows the chair ends with `ChairInUse(chair, True)` to that player alone: for a static chair right after its `ObjectsSeen`, for a creature chair right after its snapshot burst (`late_viewer_of_a_claimed_chair_is_told_in_use_after_objects_seen_test`, `late_viewer_of_a_held_creature_chair_is_told_in_use_after_the_burst_test`) |
//// | a creature that is a claimed chair ends (`waiting_for_restart`, a run-only end) or expires | its claim ends with it, silently: its viewers get `Gone` or already lost the unit, and a next life of the spawn is a new chair at bit 0, so a claim in flight finds none and is refused (`creature_ending_frees_its_claim_test`) |
//// | the map crashes and restarts while a chair is claimed | the claims are held in the map's state and never saved, so a restarted map starts with none; every connection of the run ended with it, and a player enters again with its seat cleared (`map_lost_rejoin_clears_seat_and_claiming_test`) |

import genesis_prime/data/message/unit_create_plug.{type UnitCreatePlug}
import genesis_prime/data/table/id.{
  type Creature2Id, type Faction2Id, type PathSoldierEventId, type PublicEventId,
  Faction2Id,
}
import genesis_prime/data/table/loader/store as table_store
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/game_number.{type GameNumbers}
import genesis_prime/data/world/public_event as event_rows
import genesis_prime/data/world/soldier_event as soldier_rows
import genesis_prime/data/world/spawn_id.{type SpawnId, SpawnId}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/data/world/target_group
import genesis_prime/map/duel
import genesis_prime/map/dungeon_copy
import genesis_prime/map/message.{
  type CharacterTold, type DuelTerms, type Inbound, type Landing, type Message,
  type NotJoined, type Notice, type Outgoing, type Payload, type Prop,
  type SpawnLookState, type StandsFor, type Told, Approached, Broadcast,
  CallCreature, CasterGone, ChairInUse, ClaimChair, CreatureNotStarted,
  CreatureRefused, DoorOf, DoorStands, DuelTermsSet, Expired, ForCharacter,
  FromCharacter, Gone, Join, Joined, Leave, Left, LifeChanged, Look, Looked,
  MapLook, Moved, NoLoadout, NoPlayerHere, NotJoined, NotSummoned, Noticed,
  ObjectsSeen, ObjectsUnseen, OwnedNews, PlayerBroadcast, PlayerDied, PlayerLook,
  PlayerSnapshot, PlayerUnseen, PlotChanged, PlugsStood, Ready, Relay, Relayed,
  ReleaseChair, Released, RemoveProp, Retire, Say, Seen, SeenBy, Snapshot,
  SpawnFailed, SpawnLive, SpawnLook, SpawnReleasing, SpawnRespawning,
  SpawnRetiring, SpawnWaitingForRestart, StandPlugs, StandProp, StartsUnit,
  StealthChanged, StoredAt, Summon, Summoned, TalkedInCopy, TellCreature,
  TellLanding, Tells, ToldCreature, UnitFailedToStart, UnitUnseen, Unseen,
  UnseenBy, VisibilityChanged, Withdrew, WorldLink,
} as map_message
import genesis_prime/map/public_event.{type Removal, Camped, Ended}
import genesis_prime/map/relay
import genesis_prime/map/soldier_event as soldier
import genesis_prime/platform/address/generation.{type Generation}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/spawn_source
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/recording/writer.{type Writer}
import genesis_prime/platform/step/step.{
  type CallerId, type ConnectionId, type Effect, type Now,
  type QuietServiceInput, type QuietServiceRule, type QuietServiceStep,
  type RingMember, type ServiceEffect, type TimerId, type WatchId, Asked,
  CancelServiceTimer, ConnectionId, CreatureStart, Effects, Log, LogDebug,
  LogError, LogInfo, LogLine, OwnEffect, OwnEvent, Reply, RingMember, Send,
  ServiceTimerFired, StartCreature, StartServiceTimer, StartUnit, Started, Stop,
  Stopping, TimerId, Told, Unit, Unwatch, WatchEnded, WatchId,
}
import genesis_prime/platform/store/store.{type Character}
import genesis_prime/shared/chat/chat_tell.{type Said as ChatSaid}
import genesis_prime/shared/combat/hit_radius
import genesis_prime/shared/combat/kill_credit.{type Credit, Credit}
import genesis_prime/shared/combat/kill_share.{type Hit}
import genesis_prime/shared/combat/strike_tell
import genesis_prime/shared/creature/creature_combat.{type Hostile}
import genesis_prime/shared/creature/creature_kind.{type Kinds}
import genesis_prime/shared/creature/creature_path
import genesis_prime/shared/creature/creature_set
import genesis_prime/shared/creature/creature_spawn.{type Spawn}
import genesis_prime/shared/creature/first_hit
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/creature/killed_unit
import genesis_prime/shared/creature/spawn.{type WorldSpawns}
import genesis_prime/shared/creature/spawn_cell
import genesis_prime/shared/creature/static_object.{
  type StaticObject, StaticObject,
}
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/item/appearance
import genesis_prime/shared/item/loadout.{type Loadout}
import genesis_prime/shared/player/map_answer.{type HouseChange, type PlotChange}
import genesis_prime/shared/player/zone_pvp
import genesis_prime/shared/public_event/news as public_event_news
import genesis_prime/shared/quest/visibility.{type SightKey}
import genesis_prime/shared/server_clock
import genesis_prime/shared/unit/faction_level
import genesis_prime/shared/unit/player_faction
import genesis_prime/shared/unit/player_unit.{type PlayerUnit}
import genesis_prime/shared/unit/sight
import genesis_prime/shared/unit/unit_id_range
import genesis_prime/shared/unit/unit_news.{type PeerNews, Appeared, PeerNews}
import genesis_prime/unit/start.{type UnitStart, Placement, UnitLaunch}
import gleam/bool
import gleam/dict.{type Dict}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/set.{type Set}

/// The rule's name: its module path.
const rule_name = "genesis_prime/map/map"

/// The sweep timer: it fires every `sweep_ms` and retires the creatures idle for
/// `idle_stop_ms`. A spawn's restart timer is the spawn's number, which starts at
/// 1, so this id is never one.
pub const sweep_timer = TimerId(0)

/// What a map is started with: which map it is, the incarnation Maps gave this
/// run of it, unique in the node's life, the realm its players' units are
/// created in, the client's game tables, which give a unit's body, the spawns
/// that start in its world (the world's persistent term, read by the map's start and
/// never copied: genesis_prime/root/content/spawn), how long a spawn whose
/// creature crashed waits before a creature is started there again, how long a
/// creature that no player sees keeps running, and how often the map looks for
/// one. The two times are the server's choice, settings so a test can shorten
/// them: 60 s and 10 s. `summons` is what a development summon is checked with
/// (genesis_prime/shared/creature/spawn `SummonChecks`), the content load's term.
pub type Settings {
  Settings(
    map: MapId,
    incarnation: Int,
    realm_id: Int,
    tables: table_store.Tables,
    spawns: WorldSpawns,
    summons: spawn.SummonChecks,
    kinds: Kinds,
    numbers: GameNumbers,
    idle_stop_ms: Int,
    sweep_ms: Int,
    /// The creature-set value of each creature that has one: a kill's unit carries it.
    creature_sets: creature_set.Sets,
    /// How each open-world event runs (content tables), for every world's events.
    event_records: List(event_rows.Record),
  )
}

/// A map's players, its spawns that have a creature or a failure, the spawns'
/// unit ids and what it gives next: the players by their connection, the
/// connection each open watch was opened for, the state of each spawn that is not
/// dormant, the spawn each creature watch was opened for, the unit id each spawn
/// has had this run, the next unit id and the next watch id, neither of which goes
/// back, and the monotonic time the map started at, which its clock counts from
/// (`Joined` carries it). A dormant spawn is a spawn with no entry in `spawns`.
/// `next_generation` is the generation the next sight of a player and a creature gets
/// (`issued`), which never goes back. `captives` are the spawns that go with a used
/// object's spawn
/// (`spawn.captives`), found once when the map is built. `released_objects` are
/// the static objects a player's use released, each away until its timer fires:
/// no player sees one. `events` are the world's public events
/// (genesis_prime/map/public_event), told of each player's arrival, moves, removal and
/// kills, and of the uses a player finishes in a copy. `holdable` are the stored spawns a
/// goal of one holds back, until it opens or once it has spent them: while it does, no player
/// sees the object and no creature starts at the spawn; a run made new holds the unopened again,
/// tells a live creature of those to retire and lets the spent go. `copy` is what a dungeon's copy remembers as killed
/// (genesis_prime/map/dungeon_copy).
pub opaque type State {
  State(
    settings: Settings,
    players: Dict(UnitAddress, Player),
    watches: Dict(WatchId, UnitAddress),
    spawns: Dict(SpawnId, SpawnState),
    creature_watches: Dict(WatchId, SpawnId),
    unit_of_spawn: Dict(SpawnId, Int),
    captives: Dict(SpawnId, List(SpawnId)),
    released_objects: Set(SpawnId),
    chairs: Dict(Int, UnitAddress),
    run_spawns: Dict(SpawnId, Spawn),
    props: Dict(SpawnId, StandingProp),
    /// The spawn of each standing prop by its decor id, one for each id on the plot, so a plot
    /// of 1,000 props is not walked for each one that stands or goes.
    prop_spawns: Dict(Int, SpawnId),
    /// The decor ids the owner took away (`PlotChanged`), which a report does not bring back
    /// until one is placed again or the last player leaves.
    gone_props: Set(Int),
    /// The house the owner's last saved plug left on the house plot (`PlotChanged`), whose
    /// doors alone may stand; `SameHouse` while none was told or since the last player left.
    house: HouseChange,
    summoning: Dict(SpawnId, Summoning),
    /// The called creature each end timer retires, by the timer's run-only id.
    ending: Dict(SpawnId, SpawnId),
    starting: Dict(WatchId, StartingJoin),
    next_run_only_id: SpawnId,
    events: public_event.State,
    holdable: Dict(SpawnId, target_group.Unit),
    /// The spawn of each unit a running event has, and the unit of each such spawn.
    event_spawns: Dict(public_event.Key, SpawnId),
    event_keys: Dict(SpawnId, public_event.Key),
    /// The stored spawn of each record's stored unit, by event and unit number, and back.
    event_stored: Dict(#(PublicEventId, Int), SpawnId),
    event_stored_of: Dict(SpawnId, #(PublicEventId, Int)),
    event_timer: RunTimer,
    /// The Soldier events, from the press to the end (genesis_prime/map/soldier_event), their
    /// one timer, and the run-only spawn of each attacker a wave brought, both ways.
    soldiers: soldier.Runs,
    soldier_timer: RunTimer,
    soldier_spawns: Dict(soldier.Key, SpawnId),
    soldier_keys: Dict(SpawnId, soldier.Key),
    /// The duels, from the challenge to the end (genesis_prime/map/duel), and their one timer.
    duels: duel.Duels,
    duel_timer: RunTimer,
    /// The flag of each accepted duel, a static object of this run, and each duel's flag by
    /// its challenger.
    duel_flags: Dict(SpawnId, StaticObject),
    flag_of_duel: Dict(UnitAddress, SpawnId),
    copy: dungeon_copy.Copy,
    next_unit_id: Int,
    next_address: Int,
    next_watch: Int,
    next_generation: Generation,
    started_ms: Int,
  )
}

/// A decor's prop that stands: the decor it is the prop of, what it stands for and its object.
/// It has no process and belongs to the plot, not to the player who reported it.
type StandingProp {
  StandingProp(decor_id: Int, stands_for: StandsFor, object: StaticObject)
}

/// What a spawn that is not dormant has: a creature running, a creature told to
/// stop, a wait for its restart, or a start that failed. A dormant spawn has
/// none of these and no entry in the map's state.
pub type SpawnState {
  /// A creature runs as `unit_id` under `life` (its watch's number). `relations` are
  /// the players who see it, each with the generation of its sight and whether its
  /// snapshot is awaited or relayed, and `idle_since_ms` is the monotonic time the
  /// last one stopped seeing it, `None` while any does: the sweep retires it when
  /// `idle_stop_ms` has passed.
  Live(
    unit_id: Int,
    life: Int,
    relations: Dict(UnitAddress, Relation),
    idle_since_ms: Option(Int),
  )
  /// The creature was told `Retire` and has not ended. The players who see the
  /// spawn meanwhile are the players whose `seen` holds it, found when it ends.
  Retiring(unit_id: Int, life: Int)
  /// The creature lay dead or despawned until its corpse timer, told the map it expired
  /// (`Expired`) and is stopping: when it ends, the map starts the spawn's next life
  /// under the same unit id for the players who see the spawn then. It holds no
  /// relations, since the creature removed its unit from every viewer before it
  /// expired, and the creature's news and answers meanwhile are dropped, but a relay of
  /// the life that expired is admitted until its end.
  Respawning(unit_id: Int, life: Int)
  /// The creature was told `Retire` because a player's use released its unit
  /// (`Released`) and has not ended. When it ends, every player is sent `Gone` and
  /// the spawn waits `wait_ms`, the release time, in place of its kind's respawn
  /// time: the override lasts this one restart, since the spawn's next creature
  /// is `Live` with no override. The relations it held are kept as they were, so
  /// that its news and its answers reach the players until it ends, and are not
  /// changed by a player's move meanwhile (the creature is told no more of sight).
  Releasing(
    unit_id: Int,
    life: Int,
    wait_ms: Int,
    relations: Dict(UnitAddress, Relation),
  )
  /// The creature crashed: the unit was sent `Gone`, and the spawn's restart
  /// timer runs.
  WaitingForRestart
  /// The creature did not start: the spawn stays empty for the run, or until a dungeon's
  /// copy is fresh.
  Failed
}

/// One sight of a creature or of a player by a player: the generation the map gave it when the
/// pair came into sight, the stay the player was in then (a relation relays only
/// while the player is still in that stay, so a player that left and joined again
/// while the creature lies released hears nothing of the earlier stay), and whether the creature's snapshot of that generation is
/// awaited or has been relayed. The map relays a creature's news only to a viewer that
/// is `Relaying`.
pub type Relation {
  Relation(generation: Generation, state: RelationState)
}

/// Where a relation is in the creature's first picture for the viewer.
pub type RelationState {
  /// The map sent the creature `Seen` and has not taken its `Snapshot` of this
  /// generation: news is dropped, since the snapshot is built after everything the
  /// creature sent earlier.
  AwaitingSnapshot
  /// The snapshot was relayed: the viewer holds the creature's picture, and the
  /// creature's news follows it in the order the map takes it.
  Relaying
}

/// One player in the map: the stay its connection's Join named, its unit, the
/// watch on its connection, the players
/// it sees, each as a `Relation` holding the generation of that sight, which the map gave when
/// the pair came into sight, this player's stay then and the state of the owner's snapshot
/// (the sight is symmetric, so a pair is in one
/// player's `sees` exactly when it is in the other's, each way with its own relation), the spawns of the
/// map's world it sees, whatever their creature's state (a spawn is in `seen`
/// exactly when it is within sight of the player's place), the static objects
/// it sees (`objects`, likewise), whether it is ready,
/// the move sequence number of its place, the hostile spawns whose ring it
/// stands in, empty until it is ready and while it is stealthed or dead, and whether it
/// is stealthed and whether it is alive, as its connection last told, and the
/// visibility prerequisites that fail for it, as its join or its connection last
/// told (`Join`, `VisibilityChanged`): a static object or a spawn whose creature's
/// visibility prerequisite is in `hidden` is in neither `objects` nor `seen`.
/// `group_id` is the group its unit last told (`GroupChanged`), 0 for none, which a creature's
/// death reads to pick who the kill is owed to.
/// `owned` are the unit ids of its bots, as its unit told them (`OwnedNews`): a viewer
/// that loses sight of the player is told each is removed.
/// `buildings` are the unit ids of its plot's buildings, the player's alone to see: its
/// join's plugs, or those it last told (`StandPlugs`).
type Player {
  Player(
    joiner: ConnectionId,
    address: UnitAddress,
    unit: PlayerUnit,
    watch: WatchId,
    sees: Dict(UnitAddress, Relation),
    seen: Set(SpawnId),
    objects: Set(SpawnId),
    readiness: Readiness,
    seq: Int,
    inside: Set(SpawnId),
    stealth: Stealth,
    life: Life,
    hidden: Set(SightKey),
    group_id: Int,
    buildings: List(Int),
    owned: Set(Int),
    /// What it takes of duel requests, as its character last told (`DuelTermsSet`).
    duel_terms: DuelTerms,
  )
}

/// Whether a player is stealthed, as its connection last told (`StealthChanged`):
/// a connection that never told is `NotStealthed`, as a new cast state is.
type Stealth {
  NotStealthed
  Stealthed
}

/// Whether a player is alive, as its join or its connection last told (`Join`,
/// `LifeChanged`): a player that enters dead is `Dead`.
type Life {
  Alive
  Dead
}

/// A summon whose creature's start has no outcome yet: the connection that asked
/// and the unit id the creature started under, held under the run-only spawn id
/// until the timer started with the creature fires or its start is found to have
/// failed.
type Summoning {
  Summoning(caller: CallerId, unit_id: Int)
}

/// A join whose unit is being started, held under the unit's watch until the start's outcome
/// is the next input (`step.StartUnit`): the asker, the place the player joined at and the
/// player, built and not yet in `players`. The player enters `players`, sees and is seen
/// (`joined_with`) and the asker is answered `Joined` in the step that takes `UnitStarted`;
/// a start that failed (`UnitNotStarted`) answers `UnitFailedToStart` and changes nothing else,
/// since no other player was told anything. No input comes between the step that starts the unit
/// and its outcome, so the map as the join left it is the map the outcome meets.
type StartingJoin {
  StartingJoin(
    caller: CallerId,
    place: Place,
    player: Player,
    buildings: List(UnitCreatePlug),
  )
}

/// Whether a player's client has finished loading the world: a creature fights
/// only a ready player.
type Readiness {
  /// Its client has sent no 0xF2 in this stay.
  StillLoading
  /// Its client sent the stay's first 0xF2.
  Loaded
}

/// A timer for the earliest of several deadlines, one for the map's events and one for its
/// duels: its id, taken from the run-only ids at the first deadline, and the deadline the
/// running timer is set for, none when none runs.
type RunTimer {
  RunTimer(timer: Option(TimerId), set_for: Option(Int))
}

/// The state of the spawn, or `Error(Nil)` for a dormant one.
pub fn spawn_state(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(SpawnState, Nil) {
  dict.get(state.spawns, spawn)
}

/// The run-only spawn the map keeps under the id, or `Error(Nil)`, for a test.
pub fn run_spawn(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(Spawn, Nil) {
  dict.get(state.run_spawns, spawn)
}

/// The unit id the map holds for the spawn this run, or `Error(Nil)`, for a test.
pub fn unit_id_of(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(Int, Nil) {
  dict.get(state.unit_of_spawn, spawn)
}

/// The unit address of the player that holds the chair that is the unit `chair_unit_id`, or
/// `Error(Nil)` when nobody holds it, for a test.
pub fn chair_holder(
  state state: State,
  chair_unit_id chair_unit_id: Int,
) -> Result(UnitAddress, Nil) {
  dict.get(state.chairs, chair_unit_id)
}

/// The map's rule, as its service shell runs it.
pub fn rule(
  map map: MapId,
  incarnation incarnation: Int,
  realm_id realm_id: Int,
  tables tables: table_store.Tables,
  spawns spawns: WorldSpawns,
  summons summons: spawn.SummonChecks,
  kinds kinds: Kinds,
  numbers numbers: GameNumbers,
  idle_stop_ms idle_stop_ms: Int,
  sweep_ms sweep_ms: Int,
  creature_sets creature_sets: creature_set.Sets,
  event_records event_records: List(event_rows.Record),
) -> QuietServiceRule(Settings, State, Message, Outgoing) {
  step.Rule(
    name: rule_name,
    settings: Settings(
      map:,
      incarnation:,
      realm_id:,
      tables:,
      spawns:,
      summons:,
      kinds:,
      numbers:,
      idle_stop_ms:,
      sweep_ms:,
      creature_sets:,
      event_records:,
    ),
    new:,
    step:,
  )
}

/// A map's first state: no players and every spawn dormant; unit id 1 and watch
/// 1 are next.
pub fn new(settings: Settings) -> State {
  let events =
    event_rows.of_world(
      tables: settings.tables,
      world_id: settings.map.world_id,
    )
  let stored = case
    public_event.reads_stored(tables: settings.tables, events:)
  {
    True -> stored_units(settings)
    False -> []
  }
  let records =
    list.filter(settings.event_records, fn(record) {
      list.any(events, fn(event) { event.id == record.event_id })
    })
  let event_stored = event_stored_spawns(settings:, records:)
  let found = set.from_list(dict.keys(event_stored))
  let events_state =
    public_event.new(
      tables: settings.tables,
      events:,
      records:,
      stored:,
      found:,
    )
    |> public_event.walking(settings.spawns.walks)
  State(
    settings:,
    players: dict.new(),
    watches: dict.new(),
    spawns: dict.new(),
    creature_watches: dict.new(),
    unit_of_spawn: dict.new(),
    captives: spawn.captives(world: settings.spawns, tables: settings.tables),
    released_objects: set.new(),
    chairs: dict.new(),
    run_spawns: dict.new(),
    props: dict.new(),
    prop_spawns: dict.new(),
    gone_props: set.new(),
    house: map_answer.SameHouse,
    summoning: dict.new(),
    ending: dict.new(),
    starting: dict.new(),
    next_run_only_id: spawn_source.first_run_only_id,
    events: events_state,
    holdable: holdable_spawns(settings:, events: events_state),
    event_spawns: dict.new(),
    event_keys: dict.new(),
    event_stored:,
    event_stored_of: dict.fold(event_stored, dict.new(), fn(of, unit, spawn) {
      dict.insert(of, spawn, unit)
    }),
    copy: dungeon_copy.new(
      tables: settings.tables,
      world_id: settings.map.world_id,
    ),
    event_timer: RunTimer(timer: None, set_for: None),
    soldiers: soldier.new(),
    soldier_timer: RunTimer(timer: None, set_for: None),
    soldier_spawns: dict.new(),
    soldier_keys: dict.new(),
    duels: duel.new(),
    duel_timer: RunTimer(timer: None, set_for: None),
    duel_flags: dict.new(),
    flag_of_duel: dict.new(),
    next_unit_id: 1,
    next_address: 1,
    next_watch: 1,
    next_generation: generation.first(),
    started_ms: 0,
  )
}

/// The map as it stands when the next unit id it gives is `next_unit_id`, as if it had given
/// the ids before: a map that starts near the limit, for a test of the crash at the limit.
pub fn with_next_unit_id(
  state state: State,
  next_unit_id next_unit_id: Int,
) -> State {
  State(..state, next_unit_id:)
}

/// One input in, the new state and what the shell must do out, as the
/// sequences above give. An input a service's shell never gives is a bug, and
/// crashes the process.
pub fn step(
  state state: State,
  input input: QuietServiceInput(Message),
) -> #(State, QuietServiceStep(Outgoing)) {
  case input.event {
    OwnEvent(step.ServiceAnswered(..)) ->
      panic as "a map makes no ask, so no outcome comes to it"
    OwnEvent(Started) -> {
      let copy =
        dungeon_copy.reset(
          copy: state.copy,
          now: input.now,
          next_life: state.next_watch,
        )
      started(State(..state, copy:, started_ms: input.now.monotonic_ms))
    }
    Stopping(..) -> #(state, Effects([Stop]))
    OwnEvent(step.CreatureNotStarted(watch:, reason:)) ->
      creature_not_started(
        state:,
        watch:,
        reason:,
        now_ms: input.now.monotonic_ms,
      )
    OwnEvent(step.UnitStarted(watch:)) ->
      unit_started(state:, watch:, now_ms: input.now.monotonic_ms)
    OwnEvent(step.UnitNotStarted(watch:, reason:)) ->
      unit_not_started(state:, watch:, reason:)
    OwnEvent(ServiceTimerFired(timer:)) ->
      timer_fired(state:, timer:, now_ms: input.now.monotonic_ms)
    OwnEvent(Asked(
      caller:,
      message: Join(
        joiner:,
        character:,
        place:,
        alive:,
        hidden:,
        start:,
        ordinal:,
        stamp:,
        writer:,
        plugs:,
      ),
    )) ->
      joined(
        state:,
        plugs:,
        caller:,
        joiner:,
        character:,
        place:,
        alive:,
        hidden:,
        start:,
        ordinal:,
        stamp:,
        writer:,
        now: input.now,
      )
    OwnEvent(Asked(caller:, message: Leave(unit:))) ->
      left(state:, caller:, unit:, now_ms: input.now.monotonic_ms)
    OwnEvent(Asked(caller:, message: Summon(unit:, creature_id:, level:))) ->
      summoned(state:, caller:, unit:, creature_id:, level:)
    OwnEvent(Asked(caller:, message: Look)) -> looked(state:, caller:)
    OwnEvent(Asked(caller:, message: map_message.InUse(saved_at_unix_ms:))) ->
      use_asked(
        state:,
        caller:,
        saved_at_unix_ms:,
        now_ms: input.now.monotonic_ms,
      )
    OwnEvent(Asked(
      caller:,
      message: map_message.ResetCopy(unless_made_since_unix_ms:),
    )) ->
      reset_asked(state:, caller:, unless_made_since_unix_ms:, now: input.now)
    OwnEvent(Told(message: Tells(told:))) ->
      told_by(state:, told:, now_ms: input.now.monotonic_ms)
    OwnEvent(Asked(message: Tells(..), ..))
    | OwnEvent(Told(message: Join(..)))
    | OwnEvent(Told(message: Leave(..)))
    | OwnEvent(Told(message: Summon(..)))
    | OwnEvent(Told(message: Look))
    | OwnEvent(Told(message: map_message.InUse(..)))
    | OwnEvent(Told(message: map_message.ResetCopy(..))) ->
      panic as "a map is asked Join, Leave, Summon, Look, InUse and ResetCopy and told Tells only"
    WatchEnded(watch:, ..) ->
      case dict.get(state.creature_watches, watch) {
        Ok(spawn) ->
          creature_ended(state:, spawn:, watch:, now_ms: input.now.monotonic_ms)
        Error(Nil) -> ended(state:, watch:, now_ms: input.now.monotonic_ms)
      }
  }
}

/// A tell of the map's inbox, taken by the handler of its kind.
fn told_by(
  state state: State,
  told told: Told,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case told {
    Moved(unit:, place:, seq:) -> moved(state:, unit:, place:, seq:, now_ms:)
    Ready(unit:, seq:) -> ready(state:, unit:, seq:, now_ms:)
    StealthChanged(unit:, stealthed:) ->
      stealth_changed(state:, unit:, stealthed:)
    LifeChanged(unit:, alive:) -> life_changed(state:, unit:, alive:, now_ms:)
    map_message.GroupChanged(unit:, group_id:) ->
      group_changed(state:, unit:, group_id:)
    map_message.DuelAsked(from:, target:, in_combat:, target_in_combat:) ->
      duel_asked(state:, from:, target:, in_combat:, target_in_combat:, now_ms:)
    map_message.DuelDeclined(from:, challenger_unit_id:) ->
      duel_answered(
        state:,
        input: duel.Declined(from:, challenger_unit_id:),
        now_ms:,
      )
    map_message.DuelAccepted(from:, challenger_unit_id:) ->
      duel_answered(
        state:,
        input: duel.Accepted(
          from:,
          challenger_unit_id:,
          countdown_ms: duel.countdown_ms(tables: state.settings.tables),
          left_area_ms: duel.left_area_ms(tables: state.settings.tables),
        ),
        now_ms:,
      )
    map_message.DuelForfeited(from:) ->
      duel_answered(state:, input: duel.Forfeited(from:), now_ms:)
    map_message.DuelYielded(from:) ->
      duel_answered(state:, input: duel.Yielded(player: from), now_ms:)
    VisibilityChanged(unit:, hidden:) ->
      visibility_changed(state:, unit:, hidden:, now_ms:)
    Snapshot(unit_id:, life:, by:, generation:, burst:) ->
      snapshot_taken(state:, unit_id:, life:, by:, generation:, burst:)
    Broadcast(unit_id:, life:, news:) ->
      broadcast(state:, unit_id:, life:, news:)
    Relay(unit_id:, life:, to:, payload:) ->
      relayed(state:, unit_id:, life:, to:, payload:)
    Expired(unit_id:, life:) -> expired(state:, unit_id:, life:)
    map_message.Slain(unit_id:, life:, shared:) ->
      killed(state:, unit_id:, life:, shared:, now_ms:)
    map_message.AnswerCreature(
      unit_id:,
      life:,
      to_unit_id:,
      to_life:,
      spell4_id:,
      answered:,
    ) ->
      blow_answered(
        state:,
        unit_id:,
        life:,
        to_unit_id:,
        to_life:,
        spell4_id:,
        answered:,
      )
    map_message.KillShared(life:, credit:, hits:, fights:) ->
      kill_shared(state:, life:, credit:, hits:, fights:, now_ms:)
    TellCreature(from:, unit_id:, life:, payload:) ->
      told_creature(state:, from:, unit_id:, life:, payload:, now_ms:)
    PlayerSnapshot(by:, viewer:, generation:, burst:) ->
      player_snapshot_taken(state:, by:, viewer:, generation:, burst:)
    PlayerBroadcast(from:, news:) -> player_broadcast(state:, from:, news:)
    OwnedNews(from:, news:) -> owned_news(state:, from:, news:)
    TellLanding(from:, to:, landing:) ->
      landing_told(state:, from:, to:, landing:)
    map_message.UsedInCopy(from:, spawn:) ->
      used_in_copy(state:, from:, spawn:, now_ms:)
    map_message.SoldierPressed(from:, event_id:, starter:) ->
      soldier_pressed(state:, from:, event_id:, starter:, now_ms:)
    FromCharacter(told:) -> character_told(state:, told:, now_ms:)
  }
}

/// A tell of a player's character, taken by the handler of its kind.
fn character_told(
  state state: State,
  told told: CharacterTold,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case told {
    Released(unit_id:) -> released(state:, unit_id:, now_ms:)
    TalkedInCopy(unit:, unit_id:) ->
      talked_in_copy(state:, unit:, unit_id:, now_ms:)
    ClaimChair(unit:, chair_unit_id:) ->
      chair_claimed(state:, unit:, chair_unit_id:)
    StandProp(unit:, prop:) -> prop_stood(state:, unit:, prop:, now_ms:)
    RemoveProp(unit:, decor_id:) ->
      prop_removed(state:, unit:, decor_id:, now_ms:)
    StandPlugs(unit:, plugs:) -> plugs_stood(state:, unit:, plugs:, now_ms:)
    PlotChanged(unit:, change:) -> plot_changed(state:, unit:, change:, now_ms:)
    ReleaseChair(unit:, chair_unit_id:) ->
      chair_released(state:, unit:, chair_unit_id:)
    Say(from:, said:) -> line_said(state:, from:, said:)
    CallCreature(unit:, creature_id:, lasts_ms:) ->
      creature_called(state:, unit:, creature_id:, lasts_ms:)
    DuelTermsSet(unit:, terms:) -> duel_terms_set(state:, unit:, terms:)
  }
}

/// A look: the map and the run it is, each player at the place its last move gave it, in the
/// order of their addresses, and each spawn that is not dormant at its home place with the word for
/// its state, in the order the map holds them (the order of the look file is made where the look
/// is assembled, outside the map). A read: no creature is asked and the state is as it was.
fn looked(
  state state: State,
  caller caller: CallerId,
) -> #(State, QuietServiceStep(Outgoing)) {
  let players =
    list.map(players_in_order(state), fn(entry) {
      PlayerLook(address: entry.0, place: player_unit.place({ entry.1 }.unit))
    })
  let spawns =
    dict.to_list(state.spawns)
    |> list.map(fn(entry) {
      SpawnLook(
        spawn: entry.0,
        place: home_place(state:, spawn: entry.0),
        state: look_state(entry.1),
      )
    })
  let look =
    MapLook(
      map: state.settings.map,
      incarnation: state.settings.incarnation,
      players:,
      spawns:,
    )
  #(state, Effects([OwnEffect(Reply(caller, Looked(look)))]))
}

/// The place a spawn stands at when its creature is at home: the run-only spawn's, else the
/// stored spawn's.
fn home_place(state state: State, spawn spawn: SpawnId) -> Place {
  case
    dict.get(state.run_spawns, spawn),
    dict.get(state.settings.spawns.by_id, spawn)
  {
    Ok(run_spawn), _ -> run_spawn.place
    Error(Nil), Ok(stored) -> stored.place
    Error(Nil), Error(Nil) ->
      panic as "the map holds a state for a spawn that is neither in its world nor a run-only spawn"
  }
}

/// The word a look gives a spawn's state.
fn look_state(state: SpawnState) -> SpawnLookState {
  case state {
    Live(..) -> SpawnLive
    Retiring(..) -> SpawnRetiring
    Respawning(..) -> SpawnRespawning
    Releasing(..) -> SpawnReleasing
    WaitingForRestart -> SpawnWaitingForRestart
    Failed -> SpawnFailed
  }
}

/// A development summon: the creature is made a run-only spawn at the place and
/// facing the map holds for the unit's player, under the next run-only id
/// (`spawn_source.run_only_id_after`, so never a stored id), checked as a spawn
/// is (`spawn.summoned`), and started for the players who see that place under a
/// new life, as a dormant spawn is started when its first viewer comes; the
/// answer waits for the start's outcome (`summon_settled`, `summon_not_started`):
/// the asker is held in `summoning`, and a timer of 0 ms under the run-only id is
/// started with the creature, which the shell fires after the start's failure, if
/// there was one. A creature that fails the checks, or a unit that is not a player
/// here, is `NotSummoned` at once and changes nothing: no id is taken and no
/// creature starts. The spawn is kept in `run_spawns` for as long as its creature
/// lives: sight and rings read it beside the stored spawns, and the creature's
/// end, a corpse's timer included, drops it with no restart timer, since a
/// run-only spawn does not respawn (a server choice: it is a test tool). A map
/// that ends or restarts loses its run-only spawns.
fn summoned(
  state state: State,
  caller caller: CallerId,
  unit unit: UnitAddress,
  creature_id creature_id: Creature2Id,
  level level: Option(Int),
) -> #(State, QuietServiceStep(Outgoing)) {
  let refused = fn(reason) {
    #(state, Effects([OwnEffect(Reply(caller, NotSummoned(reason:)))]))
  }
  case dict.get(state.players, unit) {
    Error(Nil) -> refused(NoPlayerHere)
    Ok(summoner) ->
      case
        brought_to(
          state:,
          player: summoner,
          creature_id:,
          level:,
          check: spawn.summoned,
        )
      {
        Error(refusal) -> refused(CreatureRefused(refusal:))
        Ok(#(state, id, started_effects)) -> {
          let assert Ok(unit_id) = dict.get(state.unit_of_spawn, id)
            as "the summoner sees the place, so the creature started"
          let SpawnId(number) = id
          #(
            State(
              ..state,
              summoning: dict.insert(
                state.summoning,
                id,
                Summoning(caller:, unit_id:),
              ),
            ),
            Effects(
              list.append(started_effects, [
                OwnEffect(StartServiceTimer(timer: TimerId(number), after_ms: 0)),
              ]),
            ),
          )
        }
      }
  }
}

/// A run-only spawn made where `player` stands and facing as they face, under the next
/// run-only id, and started for the players who see that place: the state, its id and what
/// the start asks of the shell.
fn brought_to(
  state state: State,
  player player: Player,
  creature_id creature_id: Creature2Id,
  level level: Option(Int),
  check check: SummonCheck,
) -> Result(
  #(State, SpawnId, List(Effect(ServiceEffect(Outgoing)))),
  spawn.SummonRefusal,
) {
  let id = state.next_run_only_id
  let place = player_unit.place(player.unit)
  use #(state, run_spawn) <- result.map(run_spawn_made(
    state:,
    summoned: spawn_source.Summoned(id:, creature_id:, level:, place:),
    check:,
  ))
  let state = standing_for_players(state:, spawn: id, run_spawn:)
  let #(state, started) = started_for_those_who_see(state:, spawn: id, ring: [])
  let assert Effects(started_effects) = started
    as "a service rule's step makes no ask"
  #(state, id, started_effects)
}

/// A player's call for a creature (`CallCreature`): it stands where the player stands until
/// its time is over, when `call_ended` retires it. The end's timer has its own run-only id,
/// held in `ending`, so it is not the creature's corpse timer. Nothing stands for a creature
/// that fails a spawn's checks, an error line, or for a unit that is not a player here, as
/// one that left before the call came, an info line.
fn creature_called(
  state state: State,
  unit unit: UnitAddress,
  creature_id creature_id: Creature2Id,
  lasts_ms lasts_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let not_called = fn(why) {
    #(
      state,
      Effects([
        log_error(
          state:,
          about: step.no_one,
          text: "the creature "
            <> int.to_string(creature_id.value)
            <> " called by a player was not made: "
            <> why,
        ),
      ]),
    )
  }
  case dict.get(state.players, unit) {
    Error(Nil) -> #(
      state,
      Effects([
        log_info(
          state:,
          about: about_unit(state:, address: unit),
          text: "a player called a creature, but it is not in the map",
        ),
      ]),
    )
    Ok(caller) ->
      case
        brought_to(
          state:,
          player: caller,
          creature_id:,
          level: None,
          check: spawn.called,
        )
      {
        Error(refusal) -> not_called(spawn.describe_refusal(refusal:))
        Ok(#(state, called, started_effects)) -> {
          let id = state.next_run_only_id
          let SpawnId(number) = id
          #(
            State(
              ..state,
              ending: dict.insert(state.ending, id, called),
              next_run_only_id: spawn_source.run_only_id_after(id:),
            ),
            Effects(
              list.append(started_effects, [
                OwnEffect(StartServiceTimer(
                  timer: TimerId(number),
                  after_ms: lasts_ms,
                )),
              ]),
            ),
          )
        }
      }
  }
}

/// A called creature's time is over: a live one is told to retire and is dropped when it has
/// ended, as an event's brought unit is; a corpse goes at its own timer.
fn call_ended(
  state state: State,
  timer timer: SpawnId,
  called called: SpawnId,
) -> #(State, QuietServiceStep(Outgoing)) {
  let effects = retire_told(state, called)
  #(State(..state, ending: dict.delete(state.ending, timer)), Effects(effects))
}

/// The word to the spawn's creature to retire, none unless the spawn is live.
fn retire_told(
  state: State,
  spawn: SpawnId,
) -> List(Effect(ServiceEffect(Outgoing))) {
  case dict.get(state.spawns, spawn) {
    Ok(Live(unit_id:, life:, ..)) -> [
      tell_creature(state:, unit_id:, life:, message: Retire),
    ]
    _ -> []
  }
}

/// How a run-only creature spawn is checked: `spawn.summoned`, `spawn.called`, or
/// `spawn.brought` with its duty.
type SummonCheck =
  fn(spawn.SummonChecks, spawn_source.Summoned) ->
    Result(creature_spawn.Spawn, spawn.SummonRefusal)

/// The run-only spawn of the summon, checked by `check` and kept under its id, which is the
/// next run-only id.
fn run_spawn_made(
  state state: State,
  summoned summoned: spawn_source.Summoned,
  check check: SummonCheck,
) -> Result(#(State, creature_spawn.Spawn), spawn.SummonRefusal) {
  use run_spawn <- result.map(check(state.settings.summons, summoned))
  #(
    State(
      ..state,
      run_spawns: dict.insert(state.run_spawns, summoned.id, run_spawn),
      next_run_only_id: spawn_source.run_only_id_after(id: summoned.id),
    ),
    run_spawn,
  )
}

/// The state with each player who sees the new run-only spawn's place having it in
/// `seen`, and each ready, unstealthed one that stands in its ring having it in
/// `inside` (`noticeable_by_rings`, as `rings_holding` reads it), as a move into that
/// place would have left them: the cell index does not hold the spawn, so no later move
/// finds it entered.
fn standing_for_players(
  state state: State,
  spawn spawn: SpawnId,
  run_spawn run_spawn: creature_spawn.Spawn,
) -> State {
  State(
    ..state,
    players: dict.map_values(state.players, fn(_connection, player) {
      let reach = ring_reach(state:, spawn:, player: player.address)
      let place = player_unit.place(player.unit)
      let seen = case sight.sees(place, run_spawn.place) {
        True -> set.insert(player.seen, spawn)
        False -> player.seen
      }
      let inside = case
        noticeable_by_rings(player:)
        && in_ring(
          spawn: run_spawn,
          place:,
          faction_id: player_unit.faction_id(player.unit),
          centre: run_spawn.place,
          reach:,
        )
      {
        True -> set.insert(player.inside, spawn)
        False -> player.inside
      }
      Player(..player, seen:, inside:)
    }),
  )
}

/// A summon's timer fired: the shell has carried out the start, and gave the
/// rule its failure before this input, so the start did not fail and the asker is
/// answered `Summoned` with the unit id the creature started under, whatever has
/// become of the creature since.
fn summon_settled(
  state state: State,
  spawn spawn: SpawnId,
) -> #(State, QuietServiceStep(Outgoing)) {
  let assert Ok(Summoning(caller:, unit_id:)) = dict.get(state.summoning, spawn)
    as "a summon's timer fires only for a summon that waits for it"
  #(
    State(..state, summoning: dict.delete(state.summoning, spawn)),
    Effects([OwnEffect(Reply(caller, Summoned(unit_id:)))]),
  )
}

/// The address of the unit the joiner's connection has in the map now, for a test.
pub fn address_of_joiner(
  state state: State,
  joiner joiner: ConnectionId,
) -> Result(UnitAddress, Nil) {
  list.find(unit_address.sorted_entries(state.players), fn(entry) {
    { entry.1 }.joiner == joiner
  })
  |> result.map(fn(entry) { entry.0 })
}

/// The relation the map holds with the unit `viewer` as a viewer of the unit `owner`, for a
/// test.
pub fn player_relation(
  state state: State,
  owner owner: UnitAddress,
  viewer viewer: UnitAddress,
) -> Option(Relation) {
  dict.get(state.players, viewer)
  |> result.try(fn(player) { dict.get(player.sees, owner) })
  |> option.from_result
}

/// The send of an owner's news to the unit of a viewer: what the map relays of a creature's
/// or a player's snapshot and news.
fn news_relayed(
  to to: UnitAddress,
  news news: PeerNews,
) -> Effect(ServiceEffect(Outgoing)) {
  delivered_to(to:, delivered: map_message.News(news:))
}

/// What the map relays, sent to the unit of one player.
fn delivered_to(
  to to: UnitAddress,
  delivered delivered: map_message.Delivered,
) -> Effect(ServiceEffect(Outgoing)) {
  OwnEffect(Send(to: Unit(to), message: Relayed(delivered:)))
}

/// An owner's snapshot of a sight of its unit: relayed to the viewer's unit, each item as
/// `Relayed(News(item))` in the order the owner built it, when the owner and the viewer are
/// units of this run, the viewer holds a relation of exactly that generation with the owner
/// and the relation awaits its snapshot; the relation is then `Relaying`. Any other snapshot
/// is dropped, as a creature's is (`snapshot_taken`): one of an earlier generation (the pair
/// left and came back), one taken twice, one after the pair's `PlayerUnseen`, one from or for
/// an address that is no unit of this run (it left, or is an earlier unit of its connection).
/// A burst that does not begin with the owner's
/// `Appeared` of that generation is an error line and is not relayed, since the viewer
/// releases the moves it holds by the generation that 0x262 names.
fn player_snapshot_taken(
  state state: State,
  by by: UnitAddress,
  viewer viewer: UnitAddress,
  generation generation: Generation,
  burst burst: List(PeerNews),
) -> #(State, QuietServiceStep(Outgoing)) {
  let awaited = {
    use owner <- result.try(dict.get(state.players, by))
    use viewing <- result.try(dict.get(state.players, viewer))
    use relation <- result.try(dict.get(viewing.sees, by))
    case relation {
      Relation(generation: held, state: AwaitingSnapshot)
        if held == generation
      -> Ok(#(player_unit.unit_id(unit: owner.unit), viewing))
      _ -> Error(Nil)
    }
  }
  case awaited {
    Error(Nil) -> #(state, Effects([]))
    Ok(#(owner_unit_id, viewing)) ->
      case burst {
        [PeerNews(unit_id:, news: Appeared(generation: shown, ..)), ..]
          if unit_id == owner_unit_id && shown == generation
        -> #(
          State(
            ..state,
            players: dict.insert(
              state.players,
              viewer,
              Player(
                ..viewing,
                sees: dict.insert(
                  viewing.sees,
                  by,
                  Relation(generation:, state: Relaying),
                ),
              ),
            ),
          ),
          Effects(list.map(burst, news_relayed(to: viewer, news: _))),
        )
        _ -> #(
          state,
          Effects([
            log_error(
              state:,
              about: about_unit(state:, address: by),
              text: "the snapshot of the sight "
                <> int.to_string(generation.number(generation:))
                <> " that unit "
                <> int.to_string(unit_address.number(address: viewer))
                <> " has of this player does not begin with the player's own 0x262 of that sight, so it is not relayed",
            ),
          ]),
        )
      }
  }
}

/// News of a player's own unit: relayed to each viewer whose relation relays, in the
/// order of their addresses, as `Relayed(News(news))` to the viewer's unit, and to no viewer
/// awaiting its snapshot or gone from the relations (`broadcast`). News from an address that
/// is no unit of this run (it left, or ended, while the news was on its way) is dropped; news
/// that names another unit than the sender's is dropped with an error line.
fn player_broadcast(
  state state: State,
  from from: UnitAddress,
  news news: PeerNews,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, from) {
    Ok(owner) ->
      case news.unit_id == player_unit.unit_id(unit: owner.unit) {
        True -> #(state, relayed_to_viewers(state:, from:, owner:, news:))
        False -> #(
          state,
          Effects([
            log_error(
              state:,
              about: about_unit(state:, address: from),
              text: "the player told news of unit "
                <> int.to_string(news.unit_id)
                <> ", which is not its unit "
                <> int.to_string(player_unit.unit_id(unit: owner.unit))
                <> ", so it is not relayed",
            ),
          ]),
        )
      }
    Error(Nil) -> #(state, Effects([]))
  }
}

/// News of a bot of a player: relayed as the player's own news is (`player_broadcast`), and
/// the bot kept among the player's until the news that removes it. News from an address that
/// is no unit of this run is dropped; news of a unit whose id is not one of the sender's
/// bots' (`unit_id_range.bot_owner`) is dropped with an error line.
fn owned_news(
  state state: State,
  from from: UnitAddress,
  news news: PeerNews,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, from) {
    Error(Nil) -> #(state, Effects([]))
    Ok(owner) -> {
      let owner_unit_id = player_unit.unit_id(unit: owner.unit)
      case unit_id_range.bot_owner(unit_id: news.unit_id) == Ok(owner_unit_id) {
        True -> {
          let owned = case news.news == unit_news.Removed {
            True -> set.delete(owner.owned, news.unit_id)
            False -> set.insert(owner.owned, news.unit_id)
          }
          // Most news is of a bot the map holds already, so the set stays as it is.
          let players = case owned == owner.owned {
            True -> state.players
            False -> dict.insert(state.players, from, Player(..owner, owned:))
          }
          #(
            State(..state, players:),
            relayed_to_viewers(state:, from:, owner:, news:),
          )
        }
        False -> #(
          state,
          Effects([
            log_error(
              state:,
              about: about_unit(state:, address: from),
              text: "the player of unit "
                <> int.to_string(owner_unit_id)
                <> " told news of the unit "
                <> int.to_string(news.unit_id)
                <> " as its bot, whose id is none of its bots', so it is not relayed",
            ),
          ]),
        )
      }
    }
  }
}

/// The news of the player `from` sent to each viewer its relation relays to.
fn relayed_to_viewers(
  state state: State,
  from from: UnitAddress,
  owner owner: Player,
  news news: PeerNews,
) -> QuietServiceStep(Outgoing) {
  Effects(
    list.map(relaying_viewers(state:, from:, owner:), fn(viewer) {
      news_relayed(to: viewer, news:)
    }),
  )
}

/// The viewers of the player `from` whose relation with it relays, in the order of their
/// addresses: the viewers a news or a line of the player reaches. A viewer awaiting its
/// snapshot or gone from the relations is not one.
fn relaying_viewers(
  state state: State,
  from from: UnitAddress,
  owner owner: Player,
) -> List(UnitAddress) {
  list.filter_map(unit_address.sorted_entries(owner.sees), fn(entry) {
    use viewing <- result.try(dict.get(state.players, entry.0))
    use relation <- result.try(dict.get(viewing.sees, from))
    case relation {
      Relation(state: Relaying, ..) -> Ok(entry.0)
      Relation(state: AwaitingSnapshot, ..) -> Error(Nil)
    }
  })
}

/// One player's landing on another: admitted by the kind's destination and source checks
/// (`relay.landing_kind_of`) and sent as `Relayed(Landed(landing))` to the told unit; a
/// tell that fails a check is dropped. A blow dropped so is refused to its striker, whose
/// go waits for an answer.
fn landing_told(
  state state: State,
  from from: UnitAddress,
  to to: UnitAddress,
  landing landing: Landing,
) -> #(State, QuietServiceStep(Outgoing)) {
  let relay.Kind(destination: relay.UnitOfRun, source:) =
    relay.landing_kind_of(landing:)
  let destination_admits = in_run(state:, address: to)
  let source_admits = case source {
    relay.NoSourceCheck -> True
    relay.SenderUnitOfRun -> in_run(state:, address: from)
    relay.SenderOpponent ->
      duel.fighting(duels: state.duels, first: from, second: to)
  }
  case destination_admits && source_admits, source {
    True, _ -> #(
      state,
      Effects([
        delivered_to(to:, delivered: map_message.Landed(landing:)),
      ]),
    )
    False, relay.SenderOpponent -> #(
      state,
      Effects([
        log_line(
          state:,
          level: LogDebug,
          about: about_unit(state:, address: from),
          text: "a blow on a player who is not the striker's duel opponent was dropped",
        ),
        ..blow_refused(state:, striker: from, landing:)
      ]),
    )
    False, relay.NoSourceCheck | False, relay.SenderUnitOfRun -> #(
      state,
      Effects([]),
    )
  }
}

/// The answer the struck player would give to a blow outside a duel, told to the unit
/// `striker` while it is in the run: its cast's go lists the other units at once instead of
/// at its deadline (`strike_tell.deadline_ms`).
fn blow_refused(
  state state: State,
  striker striker: UnitAddress,
  landing landing: Landing,
) -> List(Effect(ServiceEffect(Outgoing))) {
  case landing, in_run(state:, address: striker) {
    map_message.FoeStrike(tell:), True -> [
      delivered_to(
        to: striker,
        delivered: map_message.Landed(
          landing: map_message.FoeAnswer(answered: strike_tell.Answered(
            key: tell.key,
            outcome: strike_tell.Refused(why: strike_tell.NotDueling),
          )),
        ),
      ),
    ]
    map_message.FoeStrike(..), False
    | map_message.FoeAnswer(..), _
    | map_message.HealStrike(..), _
    | map_message.HealAnswer(..), _
    | map_message.ChangeStart(..), _
    | map_message.ChangeEnd(..), _
    | map_message.CastWent(..), _
    | map_message.AllyEvent(..), _
    -> []
  }
}

/// A local chat line of a player: relayed to each relaying viewer of the speaker, in the
/// order of their addresses, as `Relayed(Said(said))` to the viewer's unit, and to no viewer
/// awaiting its snapshot or gone from the relations. A line from an address that is no unit
/// of this run is dropped; one whose speaker names another unit
/// than the sender's is dropped with an error line.
fn line_said(
  state state: State,
  from from: UnitAddress,
  said said: ChatSaid,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, from) {
    Ok(owner) ->
      case said.speaker.unit_id == player_unit.unit_id(unit: owner.unit) {
        True -> #(
          state,
          Effects(
            list.map(relaying_viewers(state:, from:, owner:), fn(viewer) {
              delivered_to(to: viewer, delivered: map_message.Said(said:))
            }),
          ),
        )
        False -> #(
          state,
          Effects([
            log_error(
              state:,
              about: about_unit(state:, address: from),
              text: "the player told a line spoken by unit "
                <> int.to_string(said.speaker.unit_id)
                <> ", which is not its unit "
                <> int.to_string(player_unit.unit_id(unit: owner.unit))
                <> ", so it is not relayed",
            ),
          ]),
        )
      }
    Error(Nil) -> #(state, Effects([]))
  }
}

/// A creature's snapshot of the sight `generation` of the unit `by`: when the creature
/// `unit_id` of life `life` is running, `by` is a unit of this run and holds a relation
/// with it of exactly that generation that awaits its snapshot, the burst is relayed to
/// the unit in the order the creature built it, each item as `Relayed(News(item))`, then
/// `ChairInUse(unit_id, True)` when a player holds the creature as its chair, and the
/// relation is `Relaying`. Any other snapshot is dropped: one of an earlier generation
/// (the pair left and came back), one taken twice, one after the player's `Unseen`, one
/// of an earlier life, one for an address that is no unit of this run.
fn snapshot_taken(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  by by: UnitAddress,
  generation generation: Generation,
  burst burst: List(PeerNews),
) -> #(State, QuietServiceStep(Outgoing)) {
  let awaited = {
    use #(spawn, spawn_state) <- result.try(running(state:, unit_id:, life:))
    use relations <- result.try(relations_of(spawn_state:))
    use <- bool.guard(when: !in_run(state:, address: by), return: Error(Nil))
    use _ <- result.try(case dict.get(relations, by) {
      Ok(Relation(generation: held, state: AwaitingSnapshot))
        if held == generation
      -> Ok(Nil)
      _ -> Error(Nil)
    })
    Ok(#(spawn, spawn_state, relations))
  }
  case awaited {
    Ok(#(spawn, spawn_state, relations)) -> #(
      State(
        ..state,
        spawns: dict.insert(
          state.spawns,
          spawn,
          with_relations(
            spawn_state:,
            relations: dict.insert(
              relations,
              by,
              Relation(generation:, state: Relaying),
            ),
          ),
        ),
      ),
      Effects(
        list.flatten([
          list.map(burst, news_relayed(to: by, news: _)),
          case dict.has_key(state.chairs, unit_id) {
            True -> [
              notice_to(
                address: by,
                notice: ChairInUse(chair_unit_id: unit_id, in_use: True),
              ),
            ]
            False -> []
          },
          marked(state:, spawn:, unit_id:, to: by),
        ]),
      ),
    )
    Error(Nil) -> #(state, Effects([]))
  }
}

/// News the creature `unit_id` of life `life` tells every viewer: it is relayed to
/// each unit whose relation with the creature is `Relaying` and that is still a unit of
/// this run, in the order of their addresses, as `Relayed(News(news))`; a player whose
/// relation awaits its snapshot is sent none, since the snapshot
/// comes after everything the creature sent earlier, and a player that is not in the
/// relations is sent none.
fn broadcast(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  news news: PeerNews,
) -> #(State, QuietServiceStep(Outgoing)) {
  let relaying = {
    use #(_, spawn_state) <- result.try(running(state:, unit_id:, life:))
    use relations <- result.try(relations_of(spawn_state:))
    Ok(
      list.filter_map(unit_address.sorted_entries(relations), fn(entry) {
        case entry.1 {
          Relation(state: Relaying, ..) ->
            case in_run(state:, address: entry.0) {
              True -> Ok(news_relayed(to: entry.0, news:))
              False -> Error(Nil)
            }
          Relation(state: AwaitingSnapshot, ..) -> Error(Nil)
        }
      }),
    )
  }
  #(state, Effects(result.unwrap(relaying, [])))
}

/// A creature's tell to one player: sent as `Relayed(Tell(payload))` to `Unit(to)` when
/// `admitted` finds the creature running and `to` a unit of this run, and dropped otherwise.
/// One whose `to` is a brought unit of this run goes to that unit's creature (`blow_passed_on`).
fn relayed(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  to to: UnitAddress,
  payload payload: Payload,
) -> #(State, QuietServiceStep(Outgoing)) {
  let brought = case
    unit_address.issued_by(
      address: to,
      map: state.settings.map,
      incarnation: state.settings.incarnation,
    )
  {
    True -> unit_address.brought_unit(address: to)
    False -> Error(Nil)
  }
  case brought {
    Ok(to_unit_id) -> #(
      state,
      Effects(blow_passed_on(
        state:,
        unit_id:,
        life:,
        to_unit_id:,
        to:,
        payload:,
      )),
    )
    Error(Nil) ->
      case admitted(state:, unit_id:, life:, to:, payload:) {
        Ok(payload) -> #(
          state,
          Effects([delivered_to(to:, delivered: map_message.Tell(payload:))]),
        )
        Error(CreatureEnded) | Error(DestinationRefused) -> #(
          state,
          Effects([]),
        )
      }
  }
}

/// A defended unit's answer to an attacker's blow, passed to the attacker as a player's
/// answer is when the two may be so (`a_blow_between`), and dropped otherwise.
fn blow_answered(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  to_unit_id to_unit_id: Int,
  to_life to_life: Int,
  spell4_id spell4_id: id.Spell4Id,
  answered answered: strike_tell.Answered,
) -> #(State, QuietServiceStep(Outgoing)) {
  case
    a_blow_between(state:, attacker: #(to_unit_id, to_life), defended: #(
      unit_id,
      life,
    ))
  {
    True -> #(
      state,
      Effects([
        tell_creature(
          state:,
          unit_id: to_unit_id,
          life: to_life,
          message: ToldCreature(
            by: brought_address(state, unit_id),
            payload: map_message.StrikeAnswered(answered:, spell4_id:),
          ),
        ),
      ]),
    )
    False -> #(state, Effects([]))
  }
}

/// A creature's death with the players that hit it: each player the kill is owed to
/// (genesis_prime/shared/combat/kill_share) is sent its credit, a plant's the quest credit
/// alone (`harvest_node.is_plant`), then the map's events take
/// the kill once, by every hitter still in the map and every player paid in full, and owed to
/// those paid in full. Dropped for a creature the map no longer runs, and for one of a life
/// started before the dungeon's copy was made new.
fn kill_shared(
  state state: State,
  life life: Int,
  credit credit: Credit,
  hits hits: List(Hit),
  fights fights: Bool,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let unit_id = credit.unit_id
  use <- bool.guard(
    when: result.is_error(running(state:, unit_id:, life:))
      || !dungeon_copy.of_this_run(copy: state.copy, life:),
    return: #(state, Effects([])),
  )
  let members =
    dict.values(state.players)
    |> list.map(fn(player) {
      kill_share.Member(
        address: player.address,
        place: player_unit.place(player.unit),
        alive: player.life == Alive,
        group_id: player.group_id,
      )
    })
  let plant =
    harvest_node.is_plant(
      tables: state.settings.tables,
      creature: spawn.row_of_spawned(
        tables: state.settings.tables,
        creature_id: credit.creature_id,
      ),
    )
  // A creature that does not fight has no first hitter to belong to, but for a plant: each
  // strike on it joins its hits, and the client shows it as its first hitter's.
  let rule = case fights || plant {
    True ->
      first_hit.rule_of(
        tables: state.settings.tables,
        creature_id: credit.creature_id,
      )
    False -> first_hit.OpenToAll
  }
  let owed =
    kill_share.recipients(
      hits:,
      members:,
      corpse: credit.place,
      rule:,
      dungeon: dungeon.is_dungeon(
        tables: state.settings.tables,
        world_id: state.settings.map.world_id,
      ),
    )
  // A broken plant gives its quests their count and nothing else.
  let owed = case plant {
    True -> list.map(owed, fn(one) { #(one.0, kill_credit.QuestOnly) })
    False -> owed
  }
  let sent =
    list.map(owed, fn(one) {
      let #(to, share) = one
      let payload = map_message.KillCredit(credit: Credit(..credit, share:))
      delivered_to(to:, delivered: map_message.Tell(payload:))
    })
  // A Soldier event needs no public event in the map.
  let #(state, soldiered) =
    soldier_kill(state:, unit_id:, life:, hits:, now_ms:)
  let sent = list.append(sent, soldiered)
  use <- bool.guard(when: public_event.is_empty(state.events), return: #(
    state,
    Effects(sent),
  ))
  let strikers =
    list.map(hits, fn(hit) { hit.address })
    |> list.filter(in_run(state:, address: _))
  let paid =
    list.filter_map(owed, fn(one) {
      case one.1 {
        kill_credit.Full(..) -> Ok(one.0)
        kill_credit.QuestOnly -> Error(Nil)
      }
    })
  let #(state, told) =
    events_step(
      state:,
      input: public_event.Killed(
        by: list.unique(list.append(strikers, paid)),
        owed: paid,
        unit: target_unit(
          settings: state.settings,
          creature_id: credit.creature_id,
          faction_id: credit.faction_id,
        ),
        key: event_key(state:, unit_id:, life:),
      ),
      now_ms:,
    )
  #(state, Effects(list.append(sent, told)))
}

/// The unit a creature of the faction is to the events' TargetGroups.
fn target_unit(
  settings settings: Settings,
  creature_id creature_id: Creature2Id,
  faction_id faction_id: Faction2Id,
) -> target_group.Unit {
  killed_unit.of(
    sets: settings.creature_sets,
    creature_id:,
    faction_id:,
    row: spawn.row_of_spawned(tables: settings.tables, creature_id:),
  )
}

/// Each stored spawn of the world, creature or static object, with the Creature2 row and
/// faction it is to a TargetGroup.
fn stored_kinds(
  settings: Settings,
) -> List(#(SpawnId, #(Creature2Id, Faction2Id))) {
  list.append(
    list.map(dict.to_list(settings.spawns.by_id), fn(entry) {
      let #(id, spawn) = entry
      #(id, #(spawn.creature_id, Faction2Id(spawn.faction_id)))
    }),
    list.map(dict.to_list(settings.spawns.objects), fn(entry) {
      let #(id, object) = entry
      #(id, #(object.creature_id, Faction2Id(object.faction_id)))
    }),
  )
}

/// The units the world's stored spawns make, each kind once with how many spawns make it, so
/// that a large world's events are checked against a short list.
fn stored_units(settings: Settings) -> List(public_event.Stored) {
  stored_kinds(settings)
  |> list.group(fn(stored) { stored.1 })
  |> dict.to_list
  |> list.map(fn(kind) {
    let #(#(creature_id, faction_id), spawns) = kind
    public_event.Stored(
      unit: target_unit(settings:, creature_id:, faction_id:),
      spawns: list.length(spawns),
    )
  })
}

/// The stored spawns a goal of the map's events holds back, until it opens or once it has spent
/// them, each as its unit.
fn holdable_spawns(
  settings settings: Settings,
  events events: public_event.State,
) -> Dict(SpawnId, target_group.Unit) {
  // Most worlds' events hold nothing back, so their stored spawns are not read.
  use <- bool.guard(when: !public_event.holds_any(events), return: dict.new())
  list.fold(stored_kinds(settings), dict.new(), fn(held, stored) {
    let #(spawn, #(creature_id, faction_id)) = stored
    let unit = target_unit(settings:, creature_id:, faction_id:)
    case public_event.holdable(state: events, unit:) {
      True -> dict.insert(held, spawn, unit)
      False -> held
    }
  })
}

/// Whether a goal of the events, as they are in `events`, holds the spawn back now.
fn held_back(
  state state: State,
  events events: public_event.State,
  spawn spawn: SpawnId,
) -> Bool {
  case dict.get(state.holdable, spawn) {
    Ok(unit) -> public_event.held(state: events, unit:, spawn:)
    Error(Nil) -> False
  }
}

/// Whether no creature starts at the spawn now: it was killed in a dungeon's copy, or a
/// goal holds it back.
fn stays_away(state state: State, spawn spawn: SpawnId) -> Bool {
  dungeon_copy.stays_dead(copy: state.copy, spawn:)
  || held_back(state:, events: state.events, spawn:)
}

/// What the spawn rows say of a unit a player can use, a creature or a static object.
type StoredUnit {
  StoredUnit(
    creature_id: Creature2Id,
    faction_id: Int,
    index: Int,
    place: Place,
  )
}

/// The stored unit of the spawn, which the world holds among its objects or its creatures.
fn stored_unit(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(StoredUnit, Nil) {
  case
    dict.get(state.settings.spawns.objects, spawn),
    dict.get(state.settings.spawns.by_id, spawn)
  {
    Ok(object), _ ->
      Ok(StoredUnit(
        creature_id: object.creature_id,
        faction_id: object.faction_id,
        index: object.checklist_index,
        place: object.place,
      ))
    Error(Nil), Ok(creature) ->
      Ok(StoredUnit(
        creature_id: creature.creature_id,
        faction_id: creature.faction_id,
        index: creature.checklist_index,
        place: creature.place,
      ))
    Error(Nil), Error(Nil) -> Error(Nil)
  }
}

/// A player of this run of the map finished a use of the stored unit at `spawn`, a creature
/// or an object: the events are told of it. The player may have left since.
fn used_in_copy(
  state state: State,
  from from: UnitAddress,
  spawn spawn: SpawnId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let ran_here =
    unit_address.issued_by(
      address: from,
      map: state.settings.map,
      incarnation: state.settings.incarnation,
    )
  case ran_here, stored_unit(state:, spawn:) {
    True, Ok(StoredUnit(creature_id:, faction_id:, index:, place: _)) -> {
      let unit =
        target_unit(
          settings: state.settings,
          creature_id:,
          faction_id: Faction2Id(faction_id),
        )
      let #(state, effects) =
        events_step(
          state:,
          input: public_event.UsedUnit(spawn:, unit:, index:),
          now_ms:,
        )
      #(state, Effects(effects))
    }
    True, Error(Nil) | False, _ -> #(state, Effects([]))
  }
}

/// A player of this run of the map talked to the unit `unit_id`: a talk goal counts it as a use
/// of the unit's spawn, and a talk with a starter that a talk starts is its press. A unit id no
/// spawn holds now tells nothing.
fn talked_in_copy(
  state state: State,
  unit unit: UnitAddress,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case spawn_of_unit(state:, unit_id:) {
    Ok(spawn) -> {
      let #(state, counted) = used_in_copy(state:, from: unit, spawn:, now_ms:)
      let #(state, started) = talk_pressed(state:, from: unit, spawn:, now_ms:)
      #(state, Effects(list.append(counted.effects, started)))
    }
    Error(Nil) -> #(state, Effects([]))
  }
}

/// The press of each event a talk with the unit at `spawn` starts. The unit marks such a
/// starter for a talk only while the player's goal of its event is open. A dead player's talk
/// starts none, as a dead player can press nothing.
fn talk_pressed(
  state state: State,
  from from: UnitAddress,
  spawn spawn: SpawnId,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let events = case dict.get(state.players, from), stored_unit(state:, spawn:) {
    Ok(Player(life: Alive, ..)), Ok(StoredUnit(creature_id:, ..)) ->
      soldier_rows.started_by_talk(tables: state.settings.tables, creature_id:)
    Ok(Player(life: Dead, ..)), Ok(_) | Error(Nil), _ | _, Error(Nil) -> []
  }
  list.fold(events, #(state, []), fn(done, event_id) {
    let #(state, pressed) =
      soldier_pressed(state: done.0, from:, event_id:, starter: spawn, now_ms:)
    #(state, list.append(done.1, pressed.effects))
  })
}

/// Put `input` to the map's events, carry out what they answer, and set their timer to
/// their earliest deadline. A creature the map cannot make is told back to them in the same
/// step, and each unit a player now sees as an event's is marked after what tells it.
fn events_step(
  state state: State,
  input input: public_event.Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let before = state.events
  let keyed = state.event_spawns
  let #(state, done, told) = events_carried(state:, input:, now_ms:)
  let marks = marks_owed(state:, keyed:, joined: told)
  let #(state, timed) = event_timer_moved(state:, now_ms:)
  let doors = doors_changed(state:, before:)
  // Before what is held: a creature started there is told its walk as it starts.
  let walked = walks_changed(state:, before:)
  let #(state, held) = holding_changed(state:, before:, now_ms:)
  #(state, list.flatten([done, doors, walked, held, marks, timed]))
}

/// Carry out what changed in the walks of the events since they were `before`: the live
/// creature of each walker whose path differs is sent it. A walk goes only with a run made
/// new, which has retired the walker by then (`started_again`).
fn walks_changed(
  state state: State,
  before before: public_event.State,
) -> List(Effect(ServiceEffect(Outgoing))) {
  // Every move of a player steps the events, and most change nothing.
  use <- bool.guard(when: state.events == before, return: [])
  let was = public_event.walks(before)
  let now = public_event.walks(state.events)
  use <- bool.guard(when: was == now, return: [])
  let changed =
    dict.filter(state.settings.spawns.by_id, fn(_, stored) {
      dict.get(was, stored.creature_id) != dict.get(now, stored.creature_id)
    })
  dict.to_list(changed)
  |> list.sort(fn(one, other) { spawn_id.compare(one.0, other.0) })
  |> list.filter_map(fn(entry) {
    let #(spawn, stored) = entry
    case dict.get(state.spawns, spawn), dict.get(now, stored.creature_id) {
      Ok(Live(unit_id:, life:, ..)), Ok(path) ->
        Ok(tell_creature(
          state:,
          unit_id:,
          life:,
          message: map_message.Walk(path:),
        ))
      _, _ -> Error(Nil)
    }
  })
}

/// The state with the live creature of `spawn` on its way out, the end of each viewer's sight
/// of it, and the tell that ends it. A retiring creature sends nothing as it ends, so without
/// the first it would stand on its viewers' screens for good.
fn retired(
  state state: State,
  spawn spawn: SpawnId,
  unit_id unit_id: Int,
  life life: Int,
  relations relations: Dict(UnitAddress, Relation),
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let unseen =
    list.flat_map(unit_address.sorted_entries(relations), fn(entry) {
      let #(address, relation) = entry
      unseen_sends(state:, unit_id:, life:, address:, relation: Ok(relation))
    })
  #(
    State(
      ..state,
      spawns: dict.insert(state.spawns, spawn, Retiring(unit_id:, life:)),
    ),
    list.append(unseen, [
      tell_creature(state:, unit_id:, life:, message: Retire),
    ]),
  )
}

/// The path the events have the creature of a stored spawn walk, `Error` for one that walks
/// none.
fn walk_of(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(creature_path.Path, Nil) {
  use stored <- result.try(dict.get(state.settings.spawns.by_id, spawn))
  dict.get(public_event.walks(state.events), stored.creature_id)
}

/// Carry out what changed in which spawns the events hold back since they were `before`:
/// the players' objects are decided again, a creature starts at each spawn let go of for
/// those who see it, and a live one held back again, by a window that shuts or a run made new,
/// leaves its viewers' sight and is told to retire.
fn holding_changed(
  state state: State,
  before before: public_event.State,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  // Every move of a player steps the events, and most change nothing.
  use <- bool.guard(when: state.events == before, return: #(state, []))
  let changed =
    dict.keys(state.holdable)
    |> list.filter(fn(spawn) {
      held_back(state:, events: before, spawn:)
      != held_back(state:, events: state.events, spawn:)
    })
    |> list.sort(spawn_id.compare)
  use <- bool.guard(when: changed == [], return: #(state, []))
  let #(state, objects) = objects_redecided(state:, now_ms:)
  list.fold(changed, #(state, objects), fn(taken, spawn) {
    let #(state, done) = taken
    let is_creature = dict.has_key(state.settings.spawns.by_id, spawn)
    case dict.get(state.spawns, spawn), stays_away(state:, spawn:) {
      Error(Nil), False if is_creature ->
        case players_seeing(state:, spawn:) {
          [] -> taken
          viewers -> {
            let #(state, started) =
              started_for(state:, spawn:, viewers:, ring: [])
            #(state, list.append(done, started))
          }
        }
      Ok(Live(unit_id:, life:, relations:, ..)), True -> {
        let #(state, told) =
          retired(state:, spawn:, unit_id:, life:, relations:)
        #(state, list.append(done, told))
      }
      _, _ -> taken
    }
  })
}

/// The events' answers to `input` carried out, with each player told it takes part in an
/// event. A creature the map cannot make drops its run: the run's later creatures are not
/// made and nobody is told it joined, then the events are told, which removes the ones
/// already made.
fn events_carried(
  state state: State,
  input input: public_event.Input,
  now_ms now_ms: Int,
) -> #(
  State,
  List(Effect(ServiceEffect(Outgoing))),
  List(#(UnitAddress, PublicEventId)),
) {
  let #(events, answers) =
    public_event.step(state: state.events, input:, now_ms:)
  let #(state, done, joined, refused) =
    list.fold(
      answers,
      #(State(..state, events:), [], [], dict.new()),
      fn(taken, answer) {
        let #(state, done, joined, refused) = taken
        case answer {
          public_event.Tell(to:, news:) ->
            case news {
              public_event_news.Joined(snapshot:) ->
                case dict.has_key(refused, snapshot.event_id) {
                  True -> taken
                  False -> #(
                    state,
                    list.append(done, [news_noticed(to, news)]),
                    list.append(joined, [#(to, snapshot.event_id)]),
                    refused,
                  )
                }
              public_event_news.Left(..)
              | public_event_news.ObjectiveChanged(..)
              | public_event_news.Ended(..)
              | public_event_news.PointsChanged(..)
              | public_event_news.Marked(..) -> #(
                state,
                list.append(done, [news_noticed(to, news)]),
                joined,
                refused,
              )
            }
          public_event.SpawnUnit(key:, unit:, world_zone_id:) -> {
            use <- bool.guard(
              when: dict.has_key(refused, key.event_id),
              return: taken,
            )
            case event_creature(state:, key:, unit:, world_zone_id:) {
              Ok(#(state, started)) -> #(
                state,
                list.append(done, started),
                joined,
                refused,
              )
              Error(why) -> #(
                state,
                list.append(done, [not_made_line(state, key, why)]),
                joined,
                dict.insert(refused, key.event_id, key),
              )
            }
          }
          public_event.UseStored(key:) ->
            case dict.get(state.event_stored, #(key.event_id, key.unit)) {
              Ok(spawn) -> #(keyed_to(state, key, spawn), done, joined, refused)
              Error(Nil) ->
                panic as "an event uses only a stored creature the map found"
            }
          public_event.RemoveUnit(key:) -> {
            let #(state, removed) = event_unit_removed(state:, key:)
            #(state, list.append(done, removed), joined, refused)
          }
          public_event.RunDropped(event_id:, why:) -> {
            let line =
              log_error(
                state:,
                about: step.no_one,
                text: "the run of public event "
                  <> int.to_string(event_id.value)
                  <> " was dropped: "
                  <> why,
              )
            #(state, list.append(done, [line]), joined, refused)
          }
        }
      },
    )
  list.fold(dict.values(refused), #(state, done, joined), fn(taken, key) {
    let #(state, done, joined) = taken
    let #(state, more, also) =
      events_carried(state:, input: public_event.UnitNotStarted(key:), now_ms:)
    #(state, list.append(done, more), list.append(joined, also))
  })
}

fn news_noticed(
  to: UnitAddress,
  news: public_event_news.News,
) -> Effect(ServiceEffect(Outgoing)) {
  notice_to(address: to, notice: map_message.PublicEvent(news:))
}

/// The error line for an event's creature that could not be made.
fn not_made_line(
  state: State,
  key: public_event.Key,
  why: NotMade,
) -> Effect(ServiceEffect(Outgoing)) {
  log_error(
    state:,
    about: step.no_one,
    text: "a creature of public event "
      <> int.to_string(key.event_id.value)
      <> " could not be made: "
      <> case why {
      MapOfNoWorld -> "the map is of no world"
      SummonRefused(refusal:) -> spawn.describe_refusal(refusal:)
    },
  )
}

fn keyed_to(state: State, key: public_event.Key, spawn: SpawnId) -> State {
  State(
    ..state,
    event_spawns: dict.insert(state.event_spawns, key, spawn),
    event_keys: dict.insert(state.event_keys, spawn, key),
  )
}

/// The state with the unit `key` and its spawn `spawn` out of both of `keyed_to`'s maps.
fn unkeyed(state: State, key: public_event.Key, spawn: SpawnId) -> State {
  State(
    ..state,
    event_spawns: dict.delete(state.event_spawns, key),
    event_keys: dict.delete(state.event_keys, spawn),
  )
}

/// Why an event's creature is not made.
type NotMade {
  MapOfNoWorld
  SummonRefused(refusal: spawn.SummonRefusal)
}

/// A creature an event brings: a run-only spawn made and started as a summon's is, under the
/// next run-only id, at the unit's place, for the players who see it, or for none.
fn event_creature(
  state state: State,
  key key: public_event.Key,
  unit unit: event_rows.UnitRecord,
  world_zone_id world_zone_id: Int,
) -> Result(#(State, List(Effect(ServiceEffect(Outgoing)))), NotMade) {
  let id = state.next_run_only_id
  use place <- result.try(
    start_place.place(
      world_id: state.settings.map.world_id,
      world_zone_id:,
      x: unit.x,
      y: unit.y,
      z: unit.z,
      facing: start_place.Facing(yaw: unit.facing, pitch: 0.0, roll: 0.0),
    )
    |> result.replace_error(MapOfNoWorld),
  )
  use #(state, run_spawn) <- result.map(
    run_spawn_made(
      state:,
      summoned: spawn_source.Summoned(
        id:,
        creature_id: unit.creature_id,
        level: unit.level,
        place:,
      ),
      check: spawn.summoned,
    )
    |> result.map_error(SummonRefused),
  )
  let state = keyed_to(state, key, id)
  let state = standing_for_players(state:, spawn: id, run_spawn:)
  started_for(
    state:,
    spawn: id,
    viewers: players_seeing(state:, spawn: id),
    ring: [],
  )
}

/// An event has no more use for the unit. A stored creature only loses its name. A brought
/// one is told to retire; it stays a run-only spawn until it has ended, as a corpse does at
/// its timer, and is then dropped like a summon's, so nothing starts it again.
fn event_unit_removed(
  state state: State,
  key key: public_event.Key,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  case dict.get(state.event_spawns, key) {
    Error(Nil) -> #(state, [])
    Ok(spawn) -> {
      let state = unkeyed(state, key, spawn)
      case dict.has_key(state.run_spawns, spawn) {
        True -> #(state, retire_told(state, spawn))
        False -> #(state, [])
      }
    }
  }
}

/// The key of the unit the creature `unit_id` of life `life` is to an event.
fn event_key(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
) -> Option(public_event.Key) {
  running(state:, unit_id:, life:)
  |> result.try(fn(found) { dict.get(state.event_keys, found.0) })
  |> option.from_result
}

/// The mark of the spawn's unit for one player, when it is an event's.
fn marked(
  state state: State,
  spawn spawn: SpawnId,
  unit_id unit_id: Int,
  to to: UnitAddress,
) -> List(Effect(ServiceEffect(Outgoing))) {
  let marks = {
    use key <- result.try(dict.get(state.event_keys, spawn))
    public_event.marks(state: state.events, key:)
  }
  case marks {
    Ok(#(event_id, objectives)) -> [
      notice_to(
        address: to,
        notice: map_message.PublicEvent(news: public_event_news.Marked(
          unit_id:,
          event_id:,
          objectives:,
        )),
      ),
    ]
    Error(Nil) -> []
  }
}

/// The marks a step owes, for units whose 0x262 the map has already relayed: each player
/// that joined an event, for the event's units it sees, since the client puts a unit into an
/// event's list only once it holds the event; and each player that sees a unit the step gave
/// to an event. A unit whose snapshot is on its way is marked when it comes.
fn marks_owed(
  state state: State,
  keyed keyed: Dict(public_event.Key, SpawnId),
  joined joined: List(#(UnitAddress, PublicEventId)),
) -> List(Effect(ServiceEffect(Outgoing))) {
  // Most steps, a player's move among them, join nobody and give no event a unit.
  use <- bool.guard(
    when: list.is_empty(joined) && state.event_spawns == keyed,
    return: [],
  )
  dict.to_list(state.event_keys)
  |> list.sort(fn(one, other) { spawn_id.compare(one.0, other.0) })
  |> list.flat_map(fn(entry) {
    let #(spawn, key) = entry
    case dict.get(state.spawns, spawn) {
      Ok(Live(unit_id:, relations:, ..)) -> {
        let new = !dict.has_key(keyed, key)
        unit_address.sorted_entries(relations)
        |> list.flat_map(fn(relation) {
          let #(viewer, held) = relation
          let owed = new || list.contains(joined, #(viewer, key.event_id))
          case held.state {
            Relaying if owed -> marked(state:, spawn:, unit_id:, to: viewer)
            Relaying | AwaitingSnapshot -> []
          }
        })
      }
      _ -> []
    }
  })
}

/// The stored spawn of each record's stored unit: the lowest spawn id of the unit's creature
/// at its place (`event_rows.stands_at`) that no other unit took.
fn event_stored_spawns(
  settings settings: Settings,
  records records: List(event_rows.Record),
) -> Dict(#(PublicEventId, Int), SpawnId) {
  let wanted =
    list.flat_map(records, fn(record) { record.units })
    |> list.filter(fn(unit) { unit.origin != event_rows.Brought })
    |> list.map(fn(unit) { unit.creature_id })
    |> set.from_list
  use <- bool.guard(when: set.is_empty(wanted), return: dict.new())
  let by_creature =
    dict.filter(settings.spawns.by_id, fn(_id, stored) {
      set.contains(wanted, stored.creature_id)
    })
    |> dict.to_list
    |> list.sort(fn(one, other) { spawn_id.compare(one.0, other.0) })
    |> list.group(fn(entry) { { entry.1 }.creature_id })
  let #(found, _) =
    list.fold(records, #(dict.new(), set.new()), fn(taken, record) {
      list.fold(record.units, taken, fn(taken, unit) {
        let #(found, used) = taken
        use <- bool.guard(
          when: unit.origin == event_rows.Brought,
          return: taken,
        )
        // `list.group` gives each group in reverse order.
        let spawns =
          dict.get(by_creature, unit.creature_id)
          |> result.unwrap([])
          |> list.reverse
        case
          list.find(spawns, fn(entry) {
            let #(id, stored) = entry
            !set.contains(used, id)
            && event_rows.stands_at(unit:, place: stored.place)
          })
        {
          Ok(#(id, _)) -> #(
            dict.insert(found, #(record.event_id, unit.number), id),
            set.insert(used, id),
          )
          Error(Nil) -> taken
        }
      })
    })
  found
}

/// Note for the events a stored creature their records name that was killed (`down`), or
/// that stands again.
fn stored_noted(
  state state: State,
  spawn spawn: SpawnId,
  down down: Bool,
) -> State {
  case dict.get(state.event_stored_of, spawn) {
    Ok(#(event_id, unit)) ->
      State(
        ..state,
        events: public_event.stored(
          state: state.events,
          event_id:,
          unit:,
          down:,
        ),
      )
    Error(Nil) -> state
  }
}

/// Tell each player of each door it was shown whose stand is no longer what it was
/// with the events as they were `before`.
fn doors_changed(
  state state: State,
  before before: public_event.State,
) -> List(Effect(ServiceEffect(Outgoing))) {
  // Every move of a player steps the events, and most change nothing.
  use <- bool.guard(when: state.events == before, return: [])
  let stood = public_event.doors(before)
  let changed =
    public_event.doors(state.events)
    |> dict.filter(fn(creature, stand) {
      dict.get(stood, creature) != Ok(stand)
    })
  use <- bool.guard(when: dict.is_empty(changed), return: [])
  use entry <- list.flat_map(players_in_order(state))
  use spawn <- list.filter_map(in_order({ entry.1 }.objects))
  use object <- result.try(object_at(state:, spawn:))
  use stand <- result.try(public_event.door_stand(
    doors: changed,
    creature: object.creature_id,
    prop: object.world_object_id,
  ))
  use unit_id <- result.map(dict.get(state.unit_of_spawn, spawn))
  notify(to: entry, notice: DoorStands(unit_id:, stand:))
}

fn event_timer_moved(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let #(state, event_timer, effects) =
    timer_moved(
      state:,
      held: state.event_timer,
      after: public_event.next_deadline(state.events),
      now_ms:,
    )
  #(State(..state, event_timer:), effects)
}

/// The timer `held` moved to the earliest deadline `after`, with the effects that move it;
/// the state has a new run-only id taken when the timer had none.
fn timer_moved(
  state state: State,
  held held: RunTimer,
  after after: Option(Int),
  now_ms now_ms: Int,
) -> #(State, RunTimer, List(Effect(ServiceEffect(Outgoing)))) {
  let RunTimer(timer:, set_for:) = held
  case deadline_timer.moved(before: set_for, after:, now_ms:) {
    [] -> #(state, held, [])
    moves -> {
      let #(state, timer) = case timer {
        Some(timer) -> #(state, timer)
        None -> {
          let id = state.next_run_only_id
          let SpawnId(number) = id
          #(
            State(
              ..state,
              next_run_only_id: spawn_source.run_only_id_after(id:),
            ),
            TimerId(number),
          )
        }
      }
      let effects =
        list.map(moves, fn(move) {
          case move {
            deadline_timer.StartDeadlineTimer(after_ms:) ->
              OwnEffect(StartServiceTimer(timer:, after_ms:))
            deadline_timer.CancelDeadlineTimer ->
              OwnEffect(CancelServiceTimer(timer:))
          }
        })
      #(state, RunTimer(timer: Some(timer), set_for: after), effects)
    }
  }
}

/// A player asks the player of the unit `target` to a duel. An address that is no unit of
/// the map is an error line and changes nothing, as for `Moved`; a target that is no player
/// of the map is told to the duels as none.
fn duel_asked(
  state state: State,
  from from: UnitAddress,
  target target: Option(Int),
  in_combat in_combat: Bool,
  target_in_combat target_in_combat: Bool,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, from) {
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: from),
          text: "a unit asked for a duel in the map, but it is not in it",
        ),
      ]),
    )
    Ok(challenger) -> {
      let target =
        option.then(target, fn(unit_id) {
          dict.values(state.players)
          |> list.find(fn(player) {
            player_unit.unit_id(unit: player.unit) == unit_id
          })
          |> option.from_result
        })
      let #(state, effects) =
        duel_step(
          state:,
          input: duel.Asked(
            challenger: duellist(state:, player: challenger),
            target: option.map(target, duellist(state:, player: _)),
            in_combat:,
            target_in_combat:,
          ),
          now_ms:,
        )
      #(state, Effects(effects))
    }
  }
}

/// An input that is all of its step: a player's yes, no or give-up, and the duels' timer.
fn duel_answered(
  state state: State,
  input input: duel.Input,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let #(state, effects) = duel_step(state:, input:, now_ms:)
  #(state, Effects(effects))
}

/// What the duels read of the player.
fn duellist(state state: State, player player: Player) -> duel.Duellist {
  let place = player_unit.place(player.unit)
  duel.Duellist(
    address: player.address,
    unit_id: player_unit.unit_id(unit: player.unit),
    faction_id: player_unit.faction_id(player.unit),
    character_id: player_unit.character_number(player.unit),
    terms: player.duel_terms,
    place:,
    alive: player.life == Alive,
    loaded: player.readiness == Loaded,
    sanctuary: zone_pvp.rule(
      tables: state.settings.tables,
      world_zone_id: start_place.world_zone_id(place),
    )
      == zone_pvp.Sanctuary,
  )
}

/// Whom a spawn's ring takes, and how far from its centre.
type RingReach {
  /// An attacker of the Soldier event the player is in takes the player whatever its faction
  /// says, out to `range`.
  OfParticipant(range: Float)
  /// Any other spawn takes a player whose faction it is Hostile to, out to `range`.
  ByFaction(range: Float)
}

/// The reach of the spawn's ring for the player: for an attacker of the Soldier event the
/// player is in, the leash, so that the attacker takes it wherever in the event it stands, and
/// else the aggro range.
fn ring_reach(
  state state: State,
  spawn spawn: SpawnId,
  player player: UnitAddress,
) -> RingReach {
  let numbers = state.settings.numbers
  let attacker_of_player = {
    use key <- result.try(dict.get(state.soldier_keys, spawn))
    use duty <- result.map(soldier.duty_of(runs: state.soldiers, key:))
    duty == spawn_source.Attacker
    && soldier.participates(runs: state.soldiers, key:, player:)
  }
  case attacker_of_player {
    Ok(True) -> OfParticipant(range: numbers.leash_range)
    Ok(False) | Error(Nil) -> ByFaction(range: numbers.aggro_range)
  }
}

/// A player pressed a Soldier event's starter with the event's goal open: the event starts, or
/// the player joins the one that runs.
fn soldier_pressed(
  state state: State,
  from from: UnitAddress,
  event_id event_id: PathSoldierEventId,
  starter starter: SpawnId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let found = {
    use _ <- result.try(dict.get(state.players, from))
    use event <- result.try(soldier_rows.of_event(
      tables: state.settings.tables,
      event_id:,
    ))
    use unit_id <- result.try(dict.get(state.unit_of_spawn, starter))
    use unit <- result.map(stored_unit(state:, spawn: starter))
    soldier.Pressed(
      player: from,
      event:,
      starter_unit_id: unit_id,
      centre: unit.place,
    )
  }
  case found {
    Ok(input) -> {
      let #(state, effects) = soldier_step(state:, input:, now_ms:)
      #(state, Effects(effects))
    }
    Error(Nil) -> #(
      state,
      Effects([
        log_info(
          state:,
          about: about_unit(state:, address: from),
          text: "a press starts no Soldier event: the player, the event or the starter is not in the map",
        ),
      ]),
    )
  }
}

/// The Soldier events' timer fired.
fn soldiers_due(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let fired = RunTimer(..state.soldier_timer, set_for: None)
  let #(state, effects) =
    soldier_step(
      state: State(..state, soldier_timer: fired),
      input: soldier.Due,
      now_ms:,
    )
  #(state, Effects(effects))
}

/// The word of a creature's death to the Soldier events, none unless an event brought it: the
/// players who hit it, as they stand in the map.
fn soldier_kill(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  hits hits: List(Hit),
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let brought =
    running(state:, unit_id:, life:)
    |> result.try(fn(found) { dict.get(state.soldier_keys, found.0) })
  case brought {
    Error(Nil) -> #(state, [])
    Ok(key) -> {
      let hitters =
        list.filter_map(hits, fn(hit) {
          use player <- result.map(dict.get(state.players, hit.address))
          soldier.Hitter(
            player: player.address,
            place: player_unit.place(player.unit),
            alive: player.life == Alive,
          )
        })
      soldier_step(state:, input: soldier.Killed(key:, hitters:), now_ms:)
    }
  }
}

/// Put `input` to the map's Soldier events, set their timer to their earliest deadline and
/// carry out what they answer.
fn soldier_step(
  state state: State,
  input input: soldier.Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let #(soldiers, effects) = soldier.step(runs: state.soldiers, input:, now_ms:)
  let #(state, soldier_timer, timed) =
    timer_moved(
      state: State(..state, soldiers:),
      held: state.soldier_timer,
      after: soldier.next_deadline(soldiers),
      now_ms:,
    )
  let #(state, sent) =
    list.fold(effects, #(State(..state, soldier_timer:), []), fn(done, effect) {
      let #(state, sent) = done
      let #(state, more) = soldier_carried_out(state:, effect:, now_ms:)
      #(state, list.append(sent, more))
    })
  // A creature refused on the way put its own input to the events, whose timer is the later.
  #(state, list.append(timed, sent))
}

/// The status as the players of the event are sent it: a defence's names the units that
/// live, and `Error(Nil)` is one of a defence that no longer runs, such as the first status
/// of one whose unit could not be made.
fn soldier_news(
  state state: State,
  news news: map_message.SoldierNews,
) -> Result(map_message.SoldierNews, Nil) {
  case news {
    map_message.SoldierStatus(event_id:, ..) ->
      case soldier_rows.of_event(tables: state.settings.tables, event_id:) {
        Ok(soldier_rows.Event(defended: [_, ..], ..)) -> {
          use keys <- result.map(soldier.standing(
            runs: state.soldiers,
            event_id:,
          ))
          map_message.SoldierStatus(
            ..news,
            units: list.filter_map(keys, brought_unit_id(state, _)),
          )
        }
        Ok(soldier_rows.Event(defended: [], ..)) | Error(Nil) -> Ok(news)
      }
    map_message.SoldierNextWave(..)
    | map_message.SoldierDeath(..)
    | map_message.SoldierEnded(..) -> Ok(news)
  }
}

/// The unit id of the creature the key names, while the map holds it.
fn brought_unit_id(state: State, key: soldier.Key) -> Result(Int, Nil) {
  dict.get(state.soldier_spawns, key)
  |> result.try(dict.get(state.unit_of_spawn, _))
}

/// The address a creature fights the brought unit of `unit_id` by.
fn brought_address(state: State, unit_id: Int) -> UnitAddress {
  unit_address.of_brought(
    map: state.settings.map,
    incarnation: state.settings.incarnation,
    unit_id:,
  )
}

/// The spawn of the creature of `unit_id` that a Soldier event brought, dead or alive.
fn brought_spawn(state: State, unit_id: Int) -> Result(SpawnId, Nil) {
  list.find(dict.values(state.soldier_spawns), fn(spawn) {
    dict.get(state.unit_of_spawn, spawn) == Ok(unit_id)
  })
}

/// The running creature of the unit and life that a Soldier event brought: its key and what
/// it is there for.
fn brought_creature(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
) -> Result(#(soldier.Key, spawn_source.Duty), Nil) {
  use <- bool.guard(when: dict.is_empty(state.soldier_keys), return: Error(Nil))
  use #(spawn, _) <- result.try(running(state:, unit_id:, life:))
  use key <- result.try(dict.get(state.soldier_keys, spawn))
  use duty <- result.map(soldier.duty_of(runs: state.soldiers, key:))
  #(key, duty)
}

/// Whether a blow and its answer may pass between the two creatures, each named by its unit
/// and life: both run, and one run of an event brought them, the first to attack and the
/// second to be defended. No other creature strikes another.
fn a_blow_between(
  state state: State,
  attacker attacker: #(Int, Int),
  defended defended: #(Int, Int),
) -> Bool {
  case
    brought_creature(state:, unit_id: attacker.0, life: attacker.1),
    brought_creature(state:, unit_id: defended.0, life: defended.1)
  {
    Ok(#(from, spawn_source.Attacker)), Ok(#(to, spawn_source.Defended(..))) ->
      from.event_id == to.event_id && from.run == to.run
    _, _ -> False
  }
}

/// A fight tell of the creature to the brought unit `to_unit_id`: the strike of an attacker
/// of its run goes to it as a player's does, and every other tell ends here, since a unit
/// that fights no one holds no threat.
fn blow_passed_on(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  to_unit_id to_unit_id: Int,
  to to: UnitAddress,
  payload payload: Payload,
) -> List(Effect(ServiceEffect(Outgoing))) {
  case payload {
    map_message.Fight(told: strike_tell.Attacks(tell:)) ->
      case
        brought_spawn(state, to_unit_id)
        |> result.try(dict.get(state.spawns, _))
        |> result.try(fn(found) { running_creature(spawn_state: found) })
      {
        Ok(#(_, to_life)) ->
          case
            a_blow_between(state:, attacker: #(unit_id, life), defended: #(
              to_unit_id,
              to_life,
            ))
          {
            True -> [
              tell_creature(
                state:,
                unit_id: to_unit_id,
                life: to_life,
                message: ToldCreature(
                  by: to,
                  payload: map_message.Strike(tell:),
                ),
              ),
            ]
            False -> []
          }
        Error(Nil) -> []
      }
    map_message.Fight(told: strike_tell.Threatened(..))
    | map_message.Fight(told: strike_tell.Released(..))
    | map_message.Fight(told: strike_tell.Unlisted(..))
    | map_message.Struck(..)
    | map_message.KillCredit(..)
    | map_message.Gathered(..)
    | map_message.PushedOff(..) -> []
  }
}

/// One effect of the Soldier events carried out. A player that left the map is sent nothing.
fn soldier_carried_out(
  state state: State,
  effect effect: soldier.Effect,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  case effect {
    soldier.Tell(to:, news:) ->
      case in_run(state:, address: to), soldier_news(state:, news:) {
        True, Ok(news) -> #(state, [
          notice_to(address: to, notice: map_message.SoldierEvent(news:)),
        ])
        True, Error(Nil) | False, _ -> #(state, [])
      }
    // A creature brought before this one that was refused has ended the event.
    soldier.Bring(key:, brought:) ->
      case soldier.runs_on(runs: state.soldiers, key:) {
        True -> soldier_brought(state:, key:, brought:, now_ms:)
        False -> #(state, [])
      }
    // The attackers take the dead unit out as they take a dead player.
    soldier.FoeDied(foe:, attackers:) ->
      case brought_unit_id(state, foe) {
        Ok(foe_unit_id) -> {
          let died =
            map_message.PlayerDied(by: brought_address(state, foe_unit_id))
          #(
            state,
            list.filter_map(attackers, fn(key) {
              use spawn <- result.try(dict.get(state.soldier_spawns, key))
              use spawn_state <- result.try(dict.get(state.spawns, spawn))
              use #(unit_id, life) <- result.map(running_creature(spawn_state:))
              tell_creature(state:, unit_id:, life:, message: died)
            }),
          )
        }
        Error(Nil) -> #(state, [])
      }
    soldier.Retire(key:) ->
      case dict.get(state.soldier_spawns, key) {
        Ok(spawn) -> #(
          soldier_unkeyed(state, key, spawn),
          retire_told(state, spawn),
        )
        Error(Nil) -> #(state, [])
      }
    soldier.Rering(player:) ->
      case dict.get(state.players, player) {
        Ok(Player(readiness: Loaded, life: Alive, ..) as found) -> {
          let #(found, effects) = rings_decided(state:, player: found)
          #(
            State(..state, players: dict.insert(state.players, player, found)),
            effects,
          )
        }
        _ -> #(state, [])
      }
    soldier.Log(about:, text:) -> #(state, [
      log_info(
        state:,
        about: case about {
          Some(address) -> about_unit(state:, address:)
          None -> step.no_one
        },
        text:,
      ),
    ])
  }
}

/// A creature of a Soldier event: a run-only spawn made and started under the next run-only
/// id, at its place, an attacker or a defended unit. An attacker with defended units to go for
/// has them in its ring, in that order, and is told of the players near it as any creature
/// just started is; any other has the players of its ring, so that an attacker attacks them
/// at once.
fn soldier_brought(
  state state: State,
  key key: soldier.Key,
  brought brought: soldier.Brought,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let id = state.next_run_only_id
  let #(creature_id, level, place, duty, foes) = case brought {
    soldier.Attacking(attacker:, foes:) -> #(
      attacker.creature_id,
      attacker.level,
      attacker.place,
      spawn_source.Attacker,
      foes,
    )
    soldier.Defending(unit:) -> #(
      unit.creature_id,
      unit.level,
      unit.place,
      spawn_source.Defended(health_share: unit.health_share),
      [],
    )
  }
  let summoned =
    spawn_source.Summoned(id:, creature_id:, level: Some(level), place:)
  let check = fn(checks, summoned) { spawn.brought(checks:, summoned:, duty:) }
  case run_spawn_made(state:, summoned:, check:) {
    Error(refusal) -> {
      let line =
        log_error(
          state:,
          about: step.no_one,
          text: "a Soldier event's creature was not made: "
            <> spawn.describe_refusal(refusal:),
        )
      let #(state, effects) =
        soldier_step(state:, input: soldier.NotStarted(key:), now_ms:)
      #(state, [line, ..effects])
    }
    Ok(#(state, run_spawn)) -> {
      let state =
        State(
          ..state,
          soldier_spawns: dict.insert(state.soldier_spawns, key, id),
          soldier_keys: dict.insert(state.soldier_keys, id, key),
        )
      let state = standing_for_players(state:, spawn: id, run_spawn:)
      let viewers = players_seeing(state:, spawn: id)
      case list.filter_map(foes, defended_member(state, _)) {
        [] ->
          started_for(
            state:,
            spawn: id,
            viewers:,
            ring: ring_of(state:, spawn: id),
          )
        ring -> {
          let #(state, started) =
            started_for(state:, spawn: id, viewers:, ring:)
          #(state, list.append(started, approaches_at_start(state:, spawn: id)))
        }
      }
    }
  }
}

/// The defended unit of the key as the ring of an attacker names it: it never moves, so this
/// one sighting of it does.
fn defended_member(state: State, key: soldier.Key) -> Result(RingMember, Nil) {
  use spawn <- result.try(dict.get(state.soldier_spawns, key))
  use unit_id <- result.try(dict.get(state.unit_of_spawn, spawn))
  use run_spawn <- result.map(dict.get(state.run_spawns, spawn))
  RingMember(
    by: brought_address(state, unit_id),
    unit_id:,
    place: run_spawn.place,
    seq: 0,
    hit_radius: run_spawn.combat.hit_radius,
  )
}

/// The state with the brought creature `key` and its spawn `spawn` out of both maps.
fn soldier_unkeyed(state: State, key: soldier.Key, spawn: SpawnId) -> State {
  State(
    ..state,
    soldier_spawns: dict.delete(state.soldier_spawns, key),
    soldier_keys: dict.delete(state.soldier_keys, spawn),
  )
}

/// Put `input` to the map's duels, send what they answer to the players who are in the map,
/// and set their timer to their earliest deadline. A player that leaves is still among the
/// map's players here, so that its onlookers are found, and is sent nothing.
fn duel_step(
  state state: State,
  input input: duel.Input,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let #(duels, effects) = duel.step(duels: state.duels, input:, now_ms:)
  let #(state, duel_timer, timed) =
    timer_moved(
      state: State(..state, duels:),
      held: state.duel_timer,
      after: duel.next_deadline(duels),
      now_ms:,
    )
  let #(state, sent) =
    list.fold(effects, #(State(..state, duel_timer:), []), fn(done, effect) {
      let #(state, sent) = done
      let #(state, more) = duel_carried_out(state:, input:, effect:, now_ms:)
      #(state, list.append(sent, more))
    })
  #(state, list.append(sent, timed))
}

/// One effect of the duels carried out: its sends, and its flag that stands or goes. A
/// player that left the map, the one `input` names among them, is sent nothing: the move to
/// another world clears its client's duel (`0x1403b6de0.duel`).
fn duel_carried_out(
  state state: State,
  input input: duel.Input,
  effect effect: duel.Effect,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let left = case input {
    duel.Left(player:) -> Some(player)
    _ -> None
  }
  let told = fn(addresses, news) {
    list.filter(addresses, fn(address) {
      in_run(state:, address:) && left != Some(address)
    })
    |> list.map(notice_to(address: _, notice: map_message.Duel(news:)))
  }
  case effect {
    duel.Tell(to:, news:) -> #(state, told([to], news))
    duel.Announce(first:, second:, news:) -> #(
      state,
      told([first, second, ..seeing_both(state:, first:, second:)], news),
    )
    duel.StandFlag(of:, creature_id:, place:) ->
      flag_stood(state:, of:, creature_id:, place:, now_ms:)
    duel.TakeFlag(of:) -> flag_taken(state:, of:, left:, now_ms:)
    duel.NoDuel(from:) -> #(state, [
      log_line(
        state:,
        level: LogDebug,
        about: about_unit(state:, address: from),
        text: "a duel was given up with no duel of that player under way",
      ),
    ])
    duel.NoChallenge(from:) -> #(state, [
      log_line(
        state:,
        level: LogDebug,
        about: about_unit(state:, address: from),
        text: "a duel was answered with no challenge of that player waiting",
      ),
    ])
  }
}

/// The flag of the duel `of` its challenger stands at `place`: a static object of the
/// Creature2 `creature_id`, made as a decor's prop is, under the next run-only id.
fn flag_stood(
  state state: State,
  of of: UnitAddress,
  creature_id creature_id: Creature2Id,
  place place: Place,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let id = state.next_run_only_id
  case
    spawn.prop_object(checks: state.settings.summons, id:, creature_id:, place:)
  {
    // The load checks that the two rows exist, and not what they hold: the duel has no flag
    // and goes on.
    Error(error) -> #(state, [
      log_error(
        state:,
        about: about_unit(state:, address: of),
        text: "a duel's flag makes no unit: " <> spawn.describe(error:),
      ),
    ])
    Ok(object) -> {
      let state =
        State(
          ..state,
          duel_flags: dict.insert(state.duel_flags, id, object),
          flag_of_duel: dict.insert(state.flag_of_duel, of, id),
          next_run_only_id: spawn_source.run_only_id_after(id:),
        )
      let #(state, _, seen) = object_stood(state:, id:, object:, now_ms:)
      #(state, seen)
    }
  }
}

/// The flag of the duel `of` its challenger is taken down, the player who `left` sent
/// nothing.
fn flag_taken(
  state state: State,
  of of: UnitAddress,
  left left: Option(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  case dict.get(state.flag_of_duel, of) {
    // A flag that made no unit stands nowhere.
    Error(Nil) -> #(state, [])
    Ok(id) -> {
      let #(state, unseen) =
        objects_taken_down(state:, ids: set.from_list([id]), left:, now_ms:)
      #(
        State(
          ..state,
          duel_flags: dict.delete(state.duel_flags, id),
          flag_of_duel: dict.delete(state.flag_of_duel, of),
        ),
        unseen,
      )
    }
  }
}

/// The players other than the two that see both, in the order of their addresses.
fn seeing_both(
  state state: State,
  first first: UnitAddress,
  second second: UnitAddress,
) -> List(UnitAddress) {
  case dict.get(state.players, first), dict.get(state.players, second) {
    Ok(one), Ok(other) ->
      dict.keys(one.sees)
      |> list.filter(dict.has_key(other.sees, _))
      |> list.sort(unit_address.compare)
    Ok(_), Error(Nil) | Error(Nil), Ok(_) | Error(Nil), Error(Nil) -> []
  }
}

/// The duels' timer fired: each challenge whose time is over ends, each countdown that is
/// over starts its duel, and a player whose time beyond the circle is over loses.
fn duels_due(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let fired = RunTimer(..state.duel_timer, set_for: None)
  duel_answered(
    state: State(..state, duel_timer: fired),
    input: duel.Due,
    now_ms:,
  )
}

/// The events' timer fired: each player whose client is ready is named where it stands when
/// an event's rest has ended or a walk's tick is due, and at a tick where the living stand.
fn events_due(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let standing = case
    public_event.standing_wanted(state: state.events, now_ms:)
  {
    True ->
      list.filter_map(unit_address.sorted_entries(state.players), fn(entry) {
        let #(address, player) = entry
        case player.readiness {
          Loaded -> Ok(#(address, player_unit.place(player.unit)))
          StillLoading -> Error(Nil)
        }
      })
    False -> []
  }
  let input = case public_event.ticking(state: state.events, now_ms:) {
    True -> public_event.Ticked(standing:, living: living_places(state:))
    False -> public_event.Due(standing:)
  }
  let fired = RunTimer(..state.event_timer, set_for: None)
  let #(state, effects) =
    events_step(state: State(..state, event_timer: fired), input:, now_ms:)
  #(state, Effects(effects))
}

/// Where each living player whose client is ready stands.
fn living_places(state state: State) -> List(Place) {
  use entry <- list.filter_map(unit_address.sorted_entries(state.players))
  let player = entry.1
  case player.readiness, player.life {
    Loaded, Alive -> Ok(player_unit.place(player.unit))
    Loaded, _ | StillLoading, _ -> Error(Nil)
  }
}

/// Why the map dropped a relay.
pub type Dropped {
  /// The spawn of the creature is not running under that unit id and life: it
  /// ended, or the relay is of an earlier life.
  CreatureEnded
  /// The destination check of the payload's kind failed: the unit the relay names is not
  /// a unit of this run, as one that left or ended is not (`relay.kind_of`).
  DestinationRefused
}

/// The payload of a relay of the creature `unit_id` of life `life`, when it is delivered:
/// the spawn of that unit must be live, retiring, respawning or releasing under that life (a
/// creature that has been told to end, or has expired, may still answer its last strikes), and
/// then the destination check of the payload's kind must pass (`relay.kind_of`): the unit
/// `to` is a unit of this run.
pub fn admitted(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  to to: UnitAddress,
  payload payload: Payload,
) -> Result(Payload, Dropped) {
  use _ <- result.try(result.replace_error(
    running(state:, unit_id:, life:),
    CreatureEnded,
  ))
  case relay.kind_of(payload:) {
    relay.Kind(destination: relay.UnitOfRun, source: relay.NoSourceCheck) ->
      case in_run(state:, address: to) {
        True -> Ok(payload)
        False -> Error(DestinationRefused)
      }
    relay.Kind(destination: relay.UnitOfRun, source: relay.SenderUnitOfRun)
    | relay.Kind(destination: relay.UnitOfRun, source: relay.SenderOpponent) ->
      panic as "a creature's payload has no sender to check"
  }
}

/// Whether the unit `address` is in this run of the map now: issued by it and neither
/// left nor ended. An address of another run, or one the map never issued, is not.
fn in_run(state state: State, address address: UnitAddress) -> Bool {
  dict.has_key(state.players, address)
}

/// What a log line about the unit `address` is about: the connection that hosts it while the
/// unit is in the map, nothing else when it is not.
fn about_unit(state state: State, address address: UnitAddress) -> step.About {
  case dict.get(state.players, address) {
    Ok(player) ->
      step.About(
        ..step.no_one,
        connection: Some(player.joiner),
        unit: Some(address),
      )
    Error(Nil) -> step.About(..step.no_one, unit: Some(address))
  }
}

/// A player's tell to a creature: sent as `ToldCreature(by, payload)` when
/// `admitted_inbound` finds the creature running and the payload's source check passed,
/// and dropped otherwise; a strike that names another striker than the relay's is
/// dropped with an error line. A blow the events watch for is told to them whether or not
/// the creature still runs (`strike_heard`). Nothing a player tells a unit an event defends
/// reaches it: no player can hurt it, and a strike is answered so (`strike_turned_away`).
fn told_creature(
  state state: State,
  from from: UnitAddress,
  unit_id unit_id: Int,
  life life: Int,
  payload payload: Inbound,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  use <- bool.lazy_guard(
    when: case brought_creature(state:, unit_id:, life:) {
      Ok(#(_, spawn_source.Defended(..))) -> True
      Ok(#(_, spawn_source.Attacker)) | Error(Nil) -> False
    },
    return: fn() {
      #(state, Effects(strike_turned_away(state:, from:, payload:)))
    },
  )
  let #(state, heard) = strike_heard(state:, life:, payload:, now_ms:)
  case admitted_inbound(state:, unit_id:, life:, from:, payload:) {
    Ok(delivery) -> #(
      state,
      Effects([
        OwnEffect(Send(
          to: step.Creature(
            map: state.settings.map,
            incarnation: state.settings.incarnation,
            unit_id: delivery.unit_id,
            life: delivery.life,
          ),
          message: ToldCreature(by: delivery.by, payload: delivery.payload),
        )),
        ..heard
      ]),
    )
    Error(NotRunning) | Error(SourceRefused) -> #(state, Effects(heard))
    Error(StrikerRefused) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: from),
          text: "a connection told a creature a strike that names another striker than the unit the tell came from",
        ),
      ]),
    )
  }
}

/// The answer to a player's strike on a unit an event defends, which takes none of a player:
/// its cast's go then lists the other units at once and not at its deadline
/// (`strike_tell.deadline_ms`). A strike that names another sender has no one to answer.
fn strike_turned_away(
  state state: State,
  from from: UnitAddress,
  payload payload: Inbound,
) -> List(Effect(ServiceEffect(Outgoing))) {
  case payload {
    map_message.Strike(tell:) ->
      case
        strike_tell.player_sender(tell:) == Ok(from)
        && in_run(state:, address: from)
      {
        True -> [
          delivered_to(
            to: from,
            delivered: map_message.Tell(
              payload: map_message.Struck(answered: strike_tell.Answered(
                key: tell.key,
                outcome: strike_tell.Refused(why: strike_tell.Defended),
              )),
            ),
          ),
        ]
        False -> []
      }
    map_message.StrikeAnswered(..)
    | map_message.TargetMoved(..)
    | map_message.ModifierStarts(..)
    | map_message.ModifierEnds(..)
    | map_message.Thrown(..)
    | map_message.Despawn(..)
    | map_message.UnitStates(..)
    | map_message.CastViewSet(..)
    | map_message.CastViewEnds(..)
    | map_message.ControlsEnd(..) -> []
  }
}

/// A player's answer to a creature's strike, told to the map's events where a goal watches
/// its spell, at least one blow landed and the creature of life `life` is of the copy's run.
fn strike_heard(
  state state: State,
  life life: Int,
  payload payload: Inbound,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  case payload {
    map_message.StrikeAnswered(answered:, spell4_id:) ->
      case
        blow_go(answered),
        public_event.watches(state: state.events, spell4_id:)
        && dungeon_copy.of_this_run(copy: state.copy, life:)
      {
        Ok(go), True ->
          events_step(state:, input: public_event.Hit(spell4_id:, go:), now_ms:)
        Ok(_), False | Error(Nil), _ -> #(state, [])
      }
    map_message.Strike(..)
    | map_message.TargetMoved(..)
    | map_message.ModifierStarts(..)
    | map_message.ModifierEnds(..)
    | map_message.Thrown(..)
    | map_message.Despawn(..)
    | map_message.UnitStates(..)
    | map_message.CastViewSet(..)
    | map_message.CastViewEnds(..)
    | map_message.ControlsEnd(..) -> #(state, [])
  }
}

/// The go of an answered strike of which at least one blow landed, `Error(Nil)` for any
/// other answer. A tick's blow is no creature's cast.
fn blow_go(answered: strike_tell.Answered) -> Result(Int, Nil) {
  let took = case answered.outcome {
    strike_tell.Landed(descriptions: [_, ..], ..) -> True
    strike_tell.Landed(descriptions: [], ..)
    | strike_tell.Immune(..)
    | strike_tell.Deflected(..)
    | strike_tell.Refused(..) -> False
  }
  case answered.key.occasion {
    strike_tell.AtGo(phase:) if took -> Ok(phase)
    strike_tell.AtGo(..) | strike_tell.AtTick(..) | strike_tell.AtBot ->
      Error(Nil)
  }
}

/// A player's tell the map delivers to a creature: the creature's address, and what it
/// is told, with the sender's unit address the relay named.
pub type InboundDelivery {
  InboundDelivery(unit_id: Int, life: Int, by: UnitAddress, payload: Inbound)
}

/// Why the map dropped a player's tell to a creature.
pub type InboundDropped {
  /// The spawn of the creature is not running under that unit id and life: it ended,
  /// or the tell is of an earlier life.
  NotRunning
  /// The source check of the payload's kind failed: the sender is not a unit of this run
  /// (`relay.inbound_kind_of`).
  SourceRefused
  /// A strike names another unit or a creature as its striker than the relay's sender.
  StrikerRefused
}

/// Whether a tell of the player of the unit `from` to the creature `unit_id` of life
/// `life` is delivered: the spawn of that unit must be live, retiring, respawning or
/// releasing under that life, the payload's source check must pass
/// (`relay.inbound_kind_of`), and a strike must name the relay's sender as its striker. Whatever the sender sees does not matter, and a sender that left may still
/// strike or answer.
pub fn admitted_inbound(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  from from: UnitAddress,
  payload payload: Inbound,
) -> Result(InboundDelivery, InboundDropped) {
  use _ <- result.try(result.replace_error(
    running(state:, unit_id:, life:),
    NotRunning,
  ))
  let relay.InboundKind(destination: relay.RunningCreature, source:) =
    relay.inbound_kind_of(inbound: payload)
  use _ <- result.try(case source {
    relay.NoSourceCheck -> Ok(Nil)
    relay.SenderOpponent -> panic as "no payload to a creature is a duel's"
    relay.SenderUnitOfRun ->
      case in_run(state:, address: from) {
        True -> Ok(Nil)
        False -> Error(SourceRefused)
      }
  })
  use _ <- result.try(case payload {
    map_message.Strike(tell:) ->
      case strike_tell.player_sender(tell:) == Ok(from) {
        True -> Ok(Nil)
        False -> Error(StrikerRefused)
      }
    map_message.TargetMoved(..)
    | map_message.StrikeAnswered(..)
    | map_message.ModifierStarts(..)
    | map_message.ModifierEnds(..)
    | map_message.Thrown(..)
    | map_message.Despawn(..)
    | map_message.UnitStates(..)
    | map_message.CastViewSet(..)
    | map_message.CastViewEnds(..)
    | map_message.ControlsEnd(..) -> Ok(Nil)
  })
  Ok(InboundDelivery(unit_id:, life:, by: from, payload:))
}

/// The spawn whose creature runs as `unit_id` under `life`, with its state, while the
/// spawn is live, retiring, respawning or releasing; the creature's watch names the spawn, and
/// the watch goes when the creature ends.
fn running(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
) -> Result(#(SpawnId, SpawnState), Nil) {
  use spawn <- result.try(dict.get(state.creature_watches, WatchId(life)))
  use spawn_state <- result.try(dict.get(state.spawns, spawn))
  use #(held, held_life) <- result.try(running_creature(spawn_state:))
  case held == unit_id && held_life == life {
    True -> Ok(#(spawn, spawn_state))
    False -> Error(Nil)
  }
}

/// The unit id and life of the creature a spawn's state runs: live, retiring, respawning
/// or releasing. A spawn waiting for its restart or failed has none.
fn running_creature(
  spawn_state spawn_state: SpawnState,
) -> Result(#(Int, Int), Nil) {
  case spawn_state {
    Live(unit_id:, life:, ..)
    | Retiring(unit_id:, life:)
    | Respawning(unit_id:, life:)
    | Releasing(unit_id:, life:, ..) -> Ok(#(unit_id, life))
    WaitingForRestart | Failed -> Error(Nil)
  }
}

/// The relations a spawn holds: a live creature's, and a releasing one's as they were
/// when it was released. A retiring creature has none, since the sweep retires only a
/// spawn no one sees.
fn relations_of(
  spawn_state spawn_state: SpawnState,
) -> Result(Dict(UnitAddress, Relation), Nil) {
  case spawn_state {
    Live(relations:, ..) | Releasing(relations:, ..) -> Ok(relations)
    Retiring(..) | Respawning(..) | WaitingForRestart | Failed -> Error(Nil)
  }
}

/// The spawn's state with these relations, for a state that holds relations.
fn with_relations(
  spawn_state spawn_state: SpawnState,
  relations relations: Dict(UnitAddress, Relation),
) -> SpawnState {
  case spawn_state {
    Live(..) -> Live(..spawn_state, relations:)
    Releasing(..) -> Releasing(..spawn_state, relations:)
    Retiring(..) | Respawning(..) | WaitingForRestart | Failed -> spawn_state
  }
}

/// A map's start: its clock is set and the sweep timer starts. No creature
/// starts: a spawn gets one when a player first sees it.
fn started(state: State) -> #(State, QuietServiceStep(Outgoing)) {
  let #(state, begun) =
    events_step(state:, input: public_event.Began, now_ms: state.started_ms)
  #(
    state,
    Effects([
      OwnEffect(StartServiceTimer(
        timer: sweep_timer,
        after_ms: state.settings.sweep_ms,
      )),
      ..begun
    ]),
  )
}

/// The next unit id, and the map that has given it. Ids start at 1 and go up to
/// `unit_id_limit` less one, about a million, one for each player that joins,
/// each plot building a join names, each spawn that first has a creature or object,
/// each summoned spawn and each
/// creature that crashed and is replaced (after its kind's respawn time). A busy
/// map can reach the limit: 1,000 joins an hour give all of them in about 44
/// days. A map that has given them all crashes, which ends its run and its
/// players' connections; the next run starts from 1.
fn take_unit_id(state: State) -> #(State, Int) {
  let unit_id = state.next_unit_id
  case unit_id < unit_id_range.unit_id_limit {
    True -> #(State(..state, next_unit_id: unit_id + 1), unit_id)
    False -> panic as "a map has given every unit id below 2^20"
  }
}

/// The next unit address, and the map that has issued it: the map, its run and the next
/// number, which only grows, so no join of a run is given an address another join had
/// (`unit_address`).
fn issue_address(
  state state: State,
  joiner joiner: ConnectionId,
) -> #(State, UnitAddress) {
  let ConnectionId(joiner_number) = joiner
  #(
    State(..state, next_address: state.next_address + 1),
    unit_address.issue(
      map: state.settings.map,
      incarnation: state.settings.incarnation,
      number: state.next_address,
      rank: joiner_number,
    ),
  )
}

/// A creature told it expired: a live spawn of that unit and life becomes `Respawning`,
/// holding no relations, with no one told, since the creature removed its unit from every
/// viewer before it expired. A spawn in any other state, or of another life, is left as it
/// is: the creature was told to retire or the player's use released it, and its end is
/// handled as that one's.
fn expired(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case running(state:, unit_id:, life:) {
    Ok(#(spawn, Live(..))) -> #(
      State(
        ..state,
        spawns: dict.insert(state.spawns, spawn, Respawning(unit_id:, life:)),
        chairs: dict.delete(state.chairs, unit_id),
      ),
      Effects([]),
    )
    Ok(#(_, Retiring(..)))
    | Ok(#(_, Respawning(..)))
    | Ok(#(_, Releasing(..)))
    | Ok(#(_, WaitingForRestart))
    | Ok(#(_, Failed))
    | Error(Nil) -> #(state, Effects([]))
  }
}

/// A creature told it was killed: the spawn of that unit and life, in any state that runs
/// one, is killed for a dungeon's copy, and the events are told the copy's dead in the same
/// step. With no `KillShared` to follow (not `shared`), the event that uses the unit is told
/// it was slain. A `Slain` of another life changes nothing, and neither does one of a life
/// started before the dungeon's copy was made new, or of a spawn a goal holds back, whose
/// window has shut.
fn killed(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  shared shared: Bool,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case running(state:, unit_id:, life:) {
    Ok(#(spawn, _)) -> {
      use <- bool.guard(
        when: !dungeon_copy.of_this_run(copy: state.copy, life:)
          || held_back(state:, events: state.events, spawn:),
        return: #(state, Effects([])),
      )
      let state =
        State(..state, copy: dungeon_copy.killed(copy: state.copy, spawn:))
      let #(state, told) = dead_told(state:, now_ms:)
      let #(state, slain) = case shared, dict.get(state.event_keys, spawn) {
        False, Ok(key) ->
          events_step(state:, input: public_event.UnitSlain(key:), now_ms:)
        False, Error(Nil) | True, _ -> #(state, [])
      }
      // A death no player shares is told by `Slain` alone.
      let #(state, slain) = case shared {
        False -> {
          let #(state, soldiered) =
            soldier_kill(state:, unit_id:, life:, hits: [], now_ms:)
          #(state, list.append(slain, soldiered))
        }
        True -> #(state, slain)
      }
      let state = stored_noted(state:, spawn:, down: True)
      #(state, Effects(list.append(told, slain)))
    }
    Error(Nil) -> #(state, Effects([]))
  }
}

/// Tell the map's events the copy's dead, when it holds any and some event can run: each
/// event's progress is worked out from them.
fn dead_told(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  use <- bool.guard(
    when: public_event.is_empty(state.events),
    return: #(state, []),
  )
  let dead = dead_units(state)
  use <- bool.guard(when: dead == [], return: #(state, []))
  events_step(state:, input: public_event.Dead(units: dead), now_ms:)
}

/// The unit of each stored spawn the dungeon's copy holds as killed. A run-only spawn is
/// no stored one, so it never counts.
fn dead_units(state: State) -> List(target_group.Unit) {
  use spawn <- list.filter_map(dungeon_copy.slain(state.copy))
  use spawn <- result.map(dict.get(state.settings.spawns.by_id, spawn))
  target_unit(
    settings: state.settings,
    creature_id: spawn.creature_id,
    faction_id: Faction2Id(spawn.faction_id),
  )
}

/// The unit of a join is running and watched under `watch`: the player enters the map
/// (`joined_with`), and the step ends with the answer `Joined`, then the pairs' sends and the
/// objects' and spawns' sends (the unit's watch is open already).
fn unit_started(
  state state: State,
  watch watch: WatchId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.starting, watch) {
    Ok(StartingJoin(caller:, place:, player:, buildings:)) ->
      joined_with(
        state: State(..state, starting: dict.delete(state.starting, watch)),
        caller:,
        buildings:,
        place:,
        now_ms:,
        player:,
      )
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: step.no_one,
          text: "a unit started that no join of the map waits for",
        ),
      ]),
    )
  }
}

/// The unit of a join did not start: an error line naming the character and the supervisor's
/// `reason`, the held join dropped, and the asker answered `UnitFailedToStart`. No viewer was told
/// of the player and no player's sight changed, so nothing is removed.
fn unit_not_started(
  state state: State,
  watch watch: WatchId,
  reason reason: String,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.starting, watch) {
    Ok(StartingJoin(caller:, player:, ..)) -> #(
      State(..state, starting: dict.delete(state.starting, watch)),
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: player.address),
          text: "the unit of a join did not start: " <> reason,
        ),
        OwnEffect(Reply(caller, UnitFailedToStart(reason:))),
      ]),
    )
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: step.no_one,
          text: "a unit did not start that no join of the map waits for: "
            <> reason,
        ),
      ]),
    )
  }
}

/// A creature that did not start: an error line, and its spawn stays empty for
/// the rest of the run, or until a dungeon's copy is fresh, with no later
/// creature and no one told. A summon's is answered (`summon_not_started`); one an
/// event names is told to the event, and a run-only one is dropped.
fn creature_not_started(
  state state: State,
  watch watch: WatchId,
  reason reason: String,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.creature_watches, watch) {
    Ok(spawn) -> {
      let SpawnId(number) = spawn
      use <- bool.lazy_guard(
        when: dict.has_key(state.summoning, spawn),
        return: fn() { summon_not_started(state:, spawn:, watch:, reason:) },
      )
      let key = dict.get(state.event_keys, spawn)
      let brought = dict.get(state.soldier_keys, spawn)
      let run_only = dict.has_key(state.run_spawns, spawn)
      // A run-only spawn is dropped as if it had never been made; a stored one stays empty,
      // and is down for the event that uses it.
      let state = case run_only {
        True -> without_run_spawn(state:, spawn:)
        False ->
          State(..state, spawns: dict.insert(state.spawns, spawn, Failed))
          |> stored_noted(spawn:, down: True)
      }
      let state =
        State(
          ..state,
          creature_watches: dict.delete(state.creature_watches, watch),
        )
      let text = case key, run_only {
        Error(Nil), False ->
          "the creature of spawn "
          <> int.to_string(number)
          <> " did not start, so its spawn stays empty: "
        Ok(_), _ | Error(Nil), True ->
          "the creature an event or a call brought, spawn "
          <> int.to_string(number)
          <> ", did not start: "
      }
      let line = log_error(state:, about: step.no_one, text: text <> reason)
      // The event that has the unit is told it was refused.
      let #(state, refused) = case key {
        Ok(key) ->
          events_step(state:, input: public_event.UnitNotStarted(key:), now_ms:)
        Error(Nil) -> #(state, [])
      }
      let #(state, cancelled) = case brought {
        Ok(key) ->
          soldier_step(
            state: soldier_unkeyed(state, key, spawn),
            input: soldier.NotStarted(key:),
            now_ms:,
          )
        Error(Nil) -> #(state, [])
      }
      #(state, Effects([line, ..list.append(refused, cancelled)]))
    }
    Error(Nil) -> panic as "a creature that did not start was never started"
  }
}

/// A summoned creature that did not start: an error line, the asker is answered
/// `NotSummoned` with the reason, the timer that would have answered it is
/// cancelled, and the run-only spawn is dropped as if it had never been made.
fn summon_not_started(
  state state: State,
  spawn spawn: SpawnId,
  watch watch: WatchId,
  reason reason: String,
) -> #(State, QuietServiceStep(Outgoing)) {
  let SpawnId(number) = spawn
  let assert Ok(Summoning(caller:, ..)) = dict.get(state.summoning, spawn)
    as "a run-only creature is started for a summon whose asker waits"
  let state =
    State(
      ..without_run_spawn(state:, spawn:),
      creature_watches: dict.delete(state.creature_watches, watch),
      summoning: dict.delete(state.summoning, spawn),
    )
  #(
    state,
    Effects([
      log_error(
        state:,
        about: step.no_one,
        text: "the creature summoned as run-only spawn "
          <> int.to_string(number)
          <> " did not start: "
          <> reason,
      ),
      OwnEffect(CancelServiceTimer(timer: TimerId(number))),
      OwnEffect(Reply(caller, NotSummoned(reason: CreatureNotStarted(reason:)))),
    ]),
  )
}

/// The state with the spawn's unit id given up, and a claim of its unit as a chair ended with
/// it.
fn unit_given_up(state state: State, spawn spawn: SpawnId) -> State {
  State(
    ..state,
    chairs: case dict.get(state.unit_of_spawn, spawn) {
      Ok(unit_id) -> dict.delete(state.chairs, unit_id)
      Error(Nil) -> state.chairs
    },
    unit_of_spawn: dict.delete(state.unit_of_spawn, spawn),
  )
}

/// The state with the run-only spawn, its spawn state and its unit id dropped,
/// and the spawn out of every player's `seen` and `inside`.
fn without_run_spawn(state state: State, spawn spawn: SpawnId) -> State {
  let state = unit_given_up(state:, spawn:)
  State(
    ..state,
    run_spawns: dict.delete(state.run_spawns, spawn),
    spawns: dict.delete(state.spawns, spawn),
    players: dict.map_values(state.players, fn(_connection, player) {
      Player(
        ..player,
        seen: set.delete(player.seen, spawn),
        inside: set.delete(player.inside, spawn),
      )
    }),
  )
}

/// The sweep: every live spawn idle for `idle_stop_ms` or more is sent `Retire`
/// and becomes retiring, in the order of the spawns, and the sweep timer starts
/// again. A run-only spawn is never retired: its spawn would go dormant and a
/// creature would stand there again at full health, which is a respawn.
fn swept(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let idle =
    dict.to_list(state.spawns)
    |> list.filter_map(fn(entry) {
      case entry.1 {
        Live(unit_id:, life:, idle_since_ms: Some(since_ms), ..)
          if now_ms - since_ms >= state.settings.idle_stop_ms
        -> Ok(#(entry.0, unit_id, life))
        _ -> Error(Nil)
      }
    })
    |> list.filter(fn(idle) {
      // A stored creature an event uses stands while its run needs it.
      !dict.has_key(state.run_spawns, idle.0)
      && !dict.has_key(state.event_keys, idle.0)
    })
    |> list.sort(fn(first, second) { spawn_id.compare(first.0, second.0) })
  let spawns =
    list.fold(idle, state.spawns, fn(spawns, retired) {
      dict.insert(
        spawns,
        retired.0,
        Retiring(unit_id: retired.1, life: retired.2),
      )
    })
  #(
    State(..state, spawns:),
    Effects(
      list.append(
        list.map(idle, fn(retired) {
          tell_creature(
            state:,
            unit_id: retired.1,
            life: retired.2,
            message: Retire,
          )
        }),
        [
          OwnEffect(StartServiceTimer(
            timer: sweep_timer,
            after_ms: state.settings.sweep_ms,
          )),
        ],
      ),
    ),
  )
}

/// A creature's watch ended. A live creature crashed: every player is sent
/// `Gone` of its unit, the unit id is given up, and the spawn's restart timer
/// starts. A live run-only creature ended, by its corpse timer or a crash: every
/// player is sent `Gone`, and the run-only spawn is dropped with no timer. A retiring one ended cleanly, whatever the reason: the spawn is
/// dormant with its unit id kept, or, when a player sees it now, a creature
/// starts at once under the same unit id and a new life, with those players as
/// its first viewers. A respawning one (its creature told `Expired`) starts the same
/// way, and the players of the spawn's ring (`ring_of`) go in the start for the creature to
/// aggro in one step. A releasing one gives `Gone` to every player and waits the release time.
fn creature_ended(
  state state: State,
  spawn spawn: SpawnId,
  watch watch: WatchId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let state =
    State(..state, creature_watches: dict.delete(state.creature_watches, watch))
  case dict.get(state.spawns, spawn) {
    Ok(Live(unit_id:, ..)) -> {
      use <- bool.lazy_guard(
        when: dict.has_key(state.run_spawns, spawn),
        return: fn() { run_spawn_ended(state:, spawn:, unit_id:, now_ms:) },
      )
      waiting_for_restart(
        state:,
        spawn:,
        unit_id:,
        after_ms: restart_ms(state:, spawn:),
      )
    }
    Ok(Retiring(..)) -> started_for_those_who_see(state:, spawn:, ring: [])
    Ok(Respawning(..)) ->
      started_for_those_who_see(state:, spawn:, ring: ring_of(state:, spawn:))
    Ok(Releasing(unit_id:, wait_ms:, ..)) ->
      waiting_for_restart(state:, spawn:, unit_id:, after_ms: wait_ms)
    Ok(WaitingForRestart) | Ok(Failed) | Error(Nil) ->
      panic as "a watch ended for a creature the map holds no live, retiring, respawning or released spawn for"
  }
}

/// A run-only creature ended: every player is sent `Gone` of its unit and the spawn is
/// dropped. One that an event still names ended without the event letting it go, so the
/// event is told it was lost, which a slain unit's corpse timer is too and changes nothing.
fn run_spawn_ended(
  state state: State,
  spawn spawn: SpawnId,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let key = dict.get(state.event_keys, spawn)
  let brought = dict.get(state.soldier_keys, spawn)
  let gone = gone_to_every_player(state:, unit_id:)
  let state = without_run_spawn(state:, spawn:)
  let #(state, lost) = case key {
    Ok(key) ->
      events_step(
        state: unkeyed(state, key, spawn),
        input: public_event.UnitLost(key:),
        now_ms:,
      )
    Error(Nil) -> #(state, [])
  }
  let #(state, lost_brought) = case brought {
    Ok(key) ->
      soldier_step(
        state: soldier_unkeyed(state, key, spawn),
        input: soldier.Lost(key:),
        now_ms:,
      )
    Error(Nil) -> #(state, [])
  }
  #(state, Effects(list.flatten([gone, lost, lost_brought])))
}

/// How long a spawn whose creature crashed waits before a creature starts there
/// again: the respawn time of its creature's kind (genesis_prime/shared/creature/creature_kind).
fn restart_ms(state state: State, spawn spawn: SpawnId) -> Int {
  case dict.get(state.settings.spawns.by_id, spawn) {
    Ok(found) ->
      creature_kind.kind_of(
        kinds: state.settings.kinds,
        creature2_id: { found.creature_id }.value,
      ).respawn_ms
    Error(Nil) ->
      panic as "a creature crashed for a spawn the map's world does not hold"
  }
}

/// A timer fired: the sweep's, the events', the duels', the Soldier events', a run-only spawn's summon settling,
/// a released static object's return, or a creature spawn's restart, told apart by the
/// timer's number (the sweep's own, the ones the events and the duels took, then the
/// spawn's).
fn timer_fired(
  state state: State,
  timer timer: TimerId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let TimerId(number) = timer
  let spawn = SpawnId(number)
  use <- bool.lazy_guard(when: timer == sweep_timer, return: fn() {
    swept(state:, now_ms:)
  })
  use <- bool.lazy_guard(
    when: state.event_timer.timer == Some(timer),
    return: fn() { events_due(state:, now_ms:) },
  )
  use <- bool.lazy_guard(
    when: state.duel_timer.timer == Some(timer),
    return: fn() { duels_due(state:, now_ms:) },
  )
  use <- bool.lazy_guard(
    when: state.soldier_timer.timer == Some(timer),
    return: fn() { soldiers_due(state:, now_ms:) },
  )
  // A released prop's id is a run-only one too, so the released objects are asked first.
  use <- bool.lazy_guard(
    when: set.contains(state.released_objects, spawn),
    return: fn() { object_returned(state:, spawn:, now_ms:) },
  )
  case dict.get(state.ending, spawn), spawn_source.is_run_only_id(id: spawn) {
    Ok(called), _ -> call_ended(state:, timer: spawn, called:)
    Error(Nil), True -> summon_settled(state:, spawn:)
    Error(Nil), False -> restart_due(state:, spawn:)
  }
}

/// A spawn's restart timer fired: when a player sees the spawn from where it
/// stands, a creature starts there under the next unit id with those players as
/// its first viewers; when none does, the spawn is dormant.
fn restart_due(
  state state: State,
  spawn spawn: SpawnId,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.spawns, spawn) {
    Ok(WaitingForRestart) -> started_for_those_who_see(state:, spawn:, ring: [])
    Ok(Live(..))
    | Ok(Retiring(..))
    | Ok(Respawning(..))
    | Ok(Releasing(..))
    | Ok(Failed)
    | Error(Nil) ->
      panic as "a restart timer fired for a spawn that does not wait for one"
  }
}

/// A spawn whose creature a release can end, with that creature's unit and life.
type Releasable {
  /// A live creature: it is told `Retire`, and its relations stay as they were.
  LiveReleasable(
    spawn: SpawnId,
    unit_id: Int,
    life: Int,
    relations: Dict(UnitAddress, Relation),
  )
  /// A creature that expired and has not ended: it stops by itself, so it is told
  /// nothing, and it holds no relations.
  ExpiredReleasable(spawn: SpawnId, unit_id: Int, life: Int)
}

/// The spawn's creature when a release can end it: live or expired, and not one of a
/// fight's run spawns.
fn releasable(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(Releasable, Nil) {
  use <- bool.guard(
    when: dict.has_key(state.run_spawns, spawn),
    return: Error(Nil),
  )
  case dict.get(state.spawns, spawn) {
    Ok(Live(unit_id:, life:, relations:, ..)) ->
      Ok(LiveReleasable(spawn:, unit_id:, life:, relations:))
    Ok(Respawning(unit_id:, life:)) ->
      Ok(ExpiredReleasable(spawn:, unit_id:, life:))
    Ok(Retiring(..))
    | Ok(Releasing(..))
    | Ok(WaitingForRestart)
    | Ok(Failed)
    | Error(Nil) -> Error(Nil)
  }
}

/// A player's use released the unit `unit_id` (`Released`). The release goes
/// ahead only when the unit's own spawn is a live creature, a creature that expired
/// and has not ended, or a static object not yet released; any other spawn (a retiring or releasing creature, a second
/// release of an object, a unit the map no longer holds) changes nothing. Then the
/// unit's spawn and the spawns that stand at its x and z (`spawn.captives`, found
/// when the map was built) go, each by its kind. A live creature's spawn becomes
/// `Releasing` with the release time as its wait and its creature is told
/// `Retire`, as the sweep tells an idle one; `creature_ended` then sends everyone
/// `Gone`. One that expired becomes `Releasing` with no relations and is told nothing, since it
/// stops by itself, and `creature_ended` does the same. A static object not yet released joins `released_objects`, every
/// player's objects are decided again so each who saw it is sent `ObjectsUnseen`,
/// and its timer starts for the release time. A captive of neither kind, or
/// already released, is left as it is.
fn released(
  state state: State,
  unit_id unit_id: Int,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let held = fn(spawn) {
    case dict.get(state.spawns, spawn) {
      Ok(Live(..)) | Ok(Respawning(..)) -> True
      Ok(Retiring(..))
      | Ok(Releasing(..))
      | Ok(WaitingForRestart)
      | Ok(Failed) -> False
      Error(Nil) -> releasable_object(state:, spawn:)
    }
  }
  case spawn_of_unit(state:, unit_id:) {
    Ok(spawn) -> {
      use <- bool.guard(when: !held(spawn), return: #(state, Effects([])))
      let group = [
        spawn,
        ..dict.get(state.captives, spawn)
        |> result.unwrap([])
      ]
      let creatures =
        list.filter_map(group, fn(spawn) { releasable(state:, spawn:) })
      let objects =
        list.filter(group, fn(spawn) { releasable_object(state:, spawn:) })
      let wait_ms = state.settings.numbers.used_object_release_ms
      let state =
        State(
          ..state,
          spawns: list.fold(creatures, state.spawns, fn(spawns, found) {
            dict.insert(
              spawns,
              found.spawn,
              Releasing(
                unit_id: found.unit_id,
                life: found.life,
                wait_ms:,
                relations: case found {
                  LiveReleasable(relations:, ..) -> relations
                  ExpiredReleasable(..) -> dict.new()
                },
              ),
            )
          }),
          released_objects: list.fold(
            objects,
            state.released_objects,
            set.insert,
          ),
          chairs: list.fold(objects, state.chairs, fn(chairs, spawn) {
            case dict.get(state.unit_of_spawn, spawn) {
              Ok(unit_id) -> dict.delete(chairs, unit_id)
              Error(Nil) -> chairs
            }
          }),
        )
      let #(state, unseen) = case objects {
        [] -> #(state, [])
        [_, ..] -> objects_redecided(state:, now_ms:)
      }
      #(
        state,
        Effects(
          list.flatten([
            list.filter_map(creatures, fn(found) {
              case found {
                LiveReleasable(unit_id:, life:, ..) ->
                  Ok(tell_creature(state:, unit_id:, life:, message: Retire))
                ExpiredReleasable(..) -> Error(Nil)
              }
            }),
            unseen,
            list.map(objects, fn(spawn) {
              let SpawnId(number) = spawn
              OwnEffect(StartServiceTimer(
                timer: TimerId(number),
                after_ms: wait_ms,
              ))
            }),
          ]),
        ),
      )
    }
    Error(Nil) -> #(state, Effects([]))
  }
}

/// The player of `unit` asks to sit in the chair that is the unit `chair_unit_id` (`ClaimChair`).
/// The claim is recorded and the unit is sent `ForCharacter(ChairClaimed)`, then each player that shows the
/// chair, the holder included, `ChairInUse(chair_unit_id, True)` in the order of their addresses.
/// The unit is sent `ForCharacter(ChairRefused)` and nothing else when the chair is not shown to it (a use that
/// released a static chair took it from every player's sight, and a camp or an unseen can reach
/// the map after the click) or has a holder, the unit itself too. A unit that is not a player of
/// the map is sent it as well. A refusal for a chair that is not shown or a unit that is not in
/// the map is logged at info level: the client's click can outrun the map's own answer, so these
/// are no fault of either side. A refusal for a held chair is the ordinary answer and logs nothing.
fn chair_claimed(
  state state: State,
  unit unit: UnitAddress,
  chair_unit_id chair_unit_id: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let refused =
    notice_to(
      address: unit,
      notice: ForCharacter(map_answer.ChairRefused(chair_unit_id:)),
    )
  case dict.get(state.players, unit) {
    Error(Nil) -> #(
      state,
      Effects([
        log_info(
          state:,
          about: about_unit(state:, address: unit),
          text: "a unit claimed a chair, but it is not in the map",
        ),
        refused,
      ]),
    )
    Ok(player) ->
      case
        shows_chair(state:, player:, chair_unit_id:),
        dict.has_key(state.chairs, chair_unit_id)
      {
        False, _ -> #(
          state,
          Effects([
            log_info(
              state:,
              about: about_unit(state:, address: unit),
              text: "a unit claimed a chair that is not shown to it",
            ),
            refused,
          ]),
        )
        True, True -> #(state, Effects([refused]))
        True, False -> #(
          State(..state, chairs: dict.insert(state.chairs, chair_unit_id, unit)),
          Effects([
            notice_to(
              address: unit,
              notice: ForCharacter(map_answer.ChairClaimed(chair_unit_id:)),
            ),
            ..chair_in_use_to_viewers(state:, chair_unit_id:, in_use: True)
          ]),
        )
      }
  }
}

/// The player of `unit` leaves the chair `chair_unit_id` (`ReleaseChair`): the claim is freed
/// and each player that shows the chair, the leaver included, is sent
/// `ChairInUse(chair_unit_id, False)`. A unit that does not hold the claim, or a chair nobody
/// holds, changes nothing and logs nothing: the map frees a claim by itself (a camp, an end, a
/// use that releases the chair), so a stand that comes after finds it freed.
fn chair_released(
  state state: State,
  unit unit: UnitAddress,
  chair_unit_id chair_unit_id: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.chairs, chair_unit_id) {
    Ok(holder) if holder == unit -> #(
      State(..state, chairs: dict.delete(state.chairs, chair_unit_id)),
      Effects(chair_in_use_to_viewers(state:, chair_unit_id:, in_use: False)),
    )
    Ok(_) | Error(Nil) -> #(state, Effects([]))
  }
}

/// Whether the player's client shows the chair that is the unit `chair_unit_id`: its spawn is
/// among the static objects the player shows or the creature spawns the player sees. A unit
/// that is no spawn of the map is shown to nobody.
fn shows_chair(
  state state: State,
  player player: Player,
  chair_unit_id chair_unit_id: Int,
) -> Bool {
  case spawn_of_unit(state:, unit_id: chair_unit_id) {
    Ok(spawn) ->
      set.contains(player.objects, spawn) || set.contains(player.seen, spawn)
    Error(Nil) -> False
  }
}

/// `ChairInUse` to each player that shows the chair, in the order of their addresses.
fn chair_in_use_to_viewers(
  state state: State,
  chair_unit_id chair_unit_id: Int,
  in_use in_use: Bool,
) -> List(Effect(ServiceEffect(Outgoing))) {
  list.filter_map(players_in_order(state), fn(entry) {
    case shows_chair(state:, player: entry.1, chair_unit_id:) {
      True -> Ok(notify(to: entry, notice: ChairInUse(chair_unit_id:, in_use:)))
      False -> Error(Nil)
    }
  })
}

/// The chairs the unit `address` holds are freed: each is sent to the players of `state`, which
/// no longer holds the unit's own player, as `ChairInUse(chair, False)`, in the order of the
/// chairs' unit ids.
fn chairs_freed_of(
  state state: State,
  address address: UnitAddress,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let held =
    dict.to_list(state.chairs)
    |> list.filter(fn(entry) { entry.1 == address })
    |> list.map(fn(entry) { entry.0 })
    |> list.sort(int.compare)
  let state = State(..state, chairs: list.fold(held, state.chairs, dict.delete))
  #(
    state,
    list.flat_map(held, fn(chair_unit_id) {
      chair_in_use_to_viewers(state:, chair_unit_id:, in_use: False)
    }),
  )
}

/// Whether `spawn` is a static object of the map (`object_at`) that a use has not
/// released.
fn releasable_object(state state: State, spawn spawn: SpawnId) -> Bool {
  result.is_ok(object_at(state:, spawn:))
  && !set.contains(state.released_objects, spawn)
}

/// A released static object's timer fired: the spawn leaves `released_objects`
/// and every player's objects are decided again, so each who is in sight of it is
/// sent `ObjectsSeen` under its unit id. No timer is started.
fn object_returned(
  state state: State,
  spawn spawn: SpawnId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let #(state, effects) =
    objects_redecided(
      state: State(
        ..state,
        released_objects: set.delete(state.released_objects, spawn),
      ),
      now_ms:,
    )
  #(state, Effects(effects))
}

/// Every player's objects decided again after `released_objects`, or which spawns the
/// events hold back, changed: the static objects each sees from where it stands, without
/// the released and the held ones (`objects_decided_for_all`).
fn objects_redecided(
  state state: State,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  objects_decided_for_all(state:, now_ms:, part: fn(state, player) {
    #(
      player.objects,
      stored_in_sight(
        state:,
        place: player_unit.place(player.unit),
        hidden: player.hidden,
      ).1,
    )
  })
}

/// Each player's static objects decided again for a part of the map's, in the order of their
/// addresses: `part` gives those of the part the player was shown, and those of it that it sees
/// (`objects_decided`). What it was shown outside the part stands, so a change of one prop
/// walks none of the others.
fn objects_decided_for_all(
  state state: State,
  now_ms now_ms: Int,
  part part: fn(State, Player) -> #(Set(SpawnId), Set(SpawnId)),
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  list.fold(players_in_order(state), #(state, []), fn(held, entry) {
    let #(state, effects) = held
    let #(address, player) = entry
    let #(was, now) = part(state, player)
    let #(state, decided) =
      objects_decided(state:, to: entry, was:, now:, now_ms:)
    let objects = set.union(set.difference(player.objects, was), now)
    #(
      State(
        ..state,
        players: dict.insert(state.players, address, Player(..player, objects:)),
      ),
      list.append(effects, decided),
    )
  })
}

/// The spawn whose creature or static object has the unit id `unit_id` this run,
/// the one `unit_of_spawn` holds it for.
fn spawn_of_unit(
  state state: State,
  unit_id unit_id: Int,
) -> Result(SpawnId, Nil) {
  dict.to_list(state.unit_of_spawn)
  |> list.find(fn(entry) { entry.1 == unit_id })
  |> result.map(fn(entry) { entry.0 })
}

/// Every player is sent `Gone` of the unit `unit_id`, the unit id is given up, and
/// the spawn waits `after_ms` for its restart timer.
fn waiting_for_restart(
  state state: State,
  spawn spawn: SpawnId,
  unit_id unit_id: Int,
  after_ms after_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let SpawnId(number) = spawn
  #(
    State(
      ..state,
      spawns: dict.insert(state.spawns, spawn, WaitingForRestart),
      unit_of_spawn: dict.delete(state.unit_of_spawn, spawn),
      chairs: dict.delete(state.chairs, unit_id),
    ),
    Effects(
      list.append(gone_to_every_player(state:, unit_id:), [
        OwnEffect(StartServiceTimer(timer: TimerId(number), after_ms:)),
      ]),
    ),
  )
}

/// `Gone` of the unit `unit_id` to each player in the map, in connection order.
fn gone_to_every_player(
  state state: State,
  unit_id unit_id: Int,
) -> List(Effect(ServiceEffect(Outgoing))) {
  list.map(players_in_order(state), fn(player) {
    notify(to: player, notice: Gone(unit_id:))
  })
}

/// The spawn is dormant when it was killed in a dungeon's copy, a goal holds it back
/// (`stays_away`) or no player sees it from where it stands, and otherwise a creature starts there with those players as its
/// first viewers. A respawn passes the `ring` of the start, which the creature takes in one step; every
/// other start passes none and sends the creature an `Approached` for each player of
/// the ring after its start (`approaches_at_start`).
fn started_for_those_who_see(
  state state: State,
  spawn spawn: SpawnId,
  ring ring: List(RingMember),
) -> #(State, QuietServiceStep(Outgoing)) {
  // A stored creature an event uses that had been killed stands again, or waits to be seen.
  let state = stored_noted(state:, spawn:, down: False)
  case stays_away(state:, spawn:), players_seeing(state:, spawn:) {
    True, _ | False, [] -> #(
      State(..state, spawns: dict.delete(state.spawns, spawn)),
      Effects([]),
    )
    False, viewers -> {
      let #(state, effects) = started_for(state:, spawn:, viewers:, ring:)
      #(state, Effects(effects))
    }
  }
}

/// A creature started at the spawn for `viewers` (`start_creature`), followed, for a start
/// with no ring, by an `Approached` from each player of the spawn's ring.
fn started_for(
  state state: State,
  spawn spawn: SpawnId,
  viewers viewers: List(UnitAddress),
  ring ring: List(RingMember),
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let #(state, started) = start_creature(state:, spawn:, viewers:, ring:)
  let approaches = case ring {
    [] -> approaches_at_start(state:, spawn:)
    [_, ..] -> []
  }
  #(state, list.append(started, approaches))
}

/// The players in the ring of the spawn that a creature starting there is told of: each
/// ready player whose `inside` holds the spawn, in the order of their connections. The
/// ring was kept while no creature stood there to tell, and `inside` holds no dead and
/// no stealthed player (`noticeable_by_rings`).
fn ring_of(state state: State, spawn spawn: SpawnId) -> List(RingMember) {
  players_in_order(state)
  |> list.filter(fn(player) {
    { player.1 }.readiness == Loaded && set.contains({ player.1 }.inside, spawn)
  })
  |> list.map(fn(player) { ring_member(state:, player: player.1) })
}

/// `Approached` to the creature just started at the spawn from each player of its ring
/// (`ring_of`).
fn approaches_at_start(
  state state: State,
  spawn spawn: SpawnId,
) -> List(Effect(ServiceEffect(Outgoing))) {
  case dict.get(state.spawns, spawn) {
    Ok(Live(unit_id:, life:, ..)) ->
      list.map(ring_of(state:, spawn:), fn(member) {
        tell_creature(state:, unit_id:, life:, message: Approached(member:))
      })
    Ok(Retiring(..))
    | Ok(Respawning(..))
    | Ok(Releasing(..))
    | Ok(WaitingForRestart)
    | Ok(Failed)
    | Error(Nil) -> []
  }
}

/// What a creature is told of a player in its ring (`step.RingMember`).
fn ring_member(state state: State, player player: Player) -> RingMember {
  RingMember(
    by: player.address,
    unit_id: player_unit.unit_id(player.unit),
    place: player_unit.place(player.unit),
    seq: player.seq,
    hit_radius: hit_radius.of_playing(
      tables: state.settings.tables,
      race_id: player_unit.race_id(player.unit),
    ),
  )
}

/// The addresses of the players who see the spawn from where they stand, in the order of
/// `unit_address.compare`.
fn players_seeing(
  state state: State,
  spawn spawn: SpawnId,
) -> List(UnitAddress) {
  players_in_order(state)
  |> list.filter(fn(player) { set.contains({ player.1 }.seen, spawn) })
  |> list.map(fn(player) { player.0 })
}

/// The players in the order of their addresses (`unit_address.compare`), so what is sent
/// to each is the same on every run.
fn players_in_order(state: State) -> List(#(UnitAddress, Player)) {
  unit_address.sorted_entries(state.players)
}

/// Where the spawn's creature is started from: the run-only spawn the map keeps,
/// carried whole, with what it is there for when a Soldier event brought it, or the stored
/// spawn by its id.
fn source_of(
  state state: State,
  spawn spawn: SpawnId,
) -> spawn_source.SpawnSource {
  case dict.get(state.run_spawns, spawn) {
    Ok(run_spawn) -> {
      let summoned =
        spawn_source.Summoned(
          id: spawn,
          creature_id: run_spawn.creature_id,
          level: Some(run_spawn.level),
          place: run_spawn.place,
        )
      let duty =
        dict.get(state.soldier_keys, spawn)
        |> result.try(soldier.duty_of(runs: state.soldiers, key: _))
      case duty {
        Ok(duty) -> spawn_source.OfEvent(summoned:, duty:)
        Error(Nil) -> spawn_source.RunOnly(summoned:)
      }
    }
    Error(Nil) -> spawn_source.Stored(id: spawn)
  }
}

/// Starts a creature at the spawn with these players as its first viewers, each
/// by its address: under the spawn's unit id for the run, taken
/// from the counter when the spawn has had none (the first creature there, or the
/// first after a crash gave its id up), and a new life, the number of the watch it
/// is started under. The spawn is then live with those viewers, each in a relation of
/// a generation of its own that awaits the creature's snapshot, which the creature
/// answers the start with (`CreatureStart.viewers`).
///
/// A walker whose walk has set out is started with no viewer, then sent its path and then a
/// `Seen` for each, so the first create a viewer gets shows it on its way.
fn start_creature(
  state state: State,
  spawn spawn: SpawnId,
  viewers viewers: List(UnitAddress),
  ring ring: List(RingMember),
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let #(state, unit_id) = unit_of(state:, spawn:)
  let #(state, viewers) =
    list.map_fold(viewers, state, fn(state, viewer) {
      let #(state, generation) = issued(state:)
      #(state, #(viewer, generation))
    })
  let watch = WatchId(state.next_watch)
  let WatchId(life) = watch
  let start = fn(first_viewers) {
    OwnEffect(StartCreature(
      watch:,
      creature: CreatureStart(
        map: state.settings.map,
        incarnation: state.settings.incarnation,
        unit_id:,
        life:,
        spawn: source_of(state:, spawn:),
        clock_origin_ms: state.started_ms,
        viewers: first_viewers,
        ring:,
      ),
    ))
  }
  let started = case walk_of(state:, spawn:) {
    Error(Nil) -> [start(viewers)]
    Ok(path) -> [
      start([]),
      tell_creature(state:, unit_id:, life:, message: map_message.Walk(path:)),
      ..list.map(viewers, fn(viewer) {
        tell_creature(
          state:,
          unit_id:,
          life:,
          message: Seen(by: viewer.0, generation: viewer.1),
        )
      })
    ]
  }
  #(
    State(
      ..state,
      spawns: dict.insert(
        state.spawns,
        spawn,
        Live(
          unit_id:,
          life:,
          relations: dict.from_list(
            list.map(viewers, fn(viewer) {
              #(viewer.0, sight_begun(generation: viewer.1))
            }),
          ),
          idle_since_ms: option.None,
        ),
      ),
      creature_watches: dict.insert(state.creature_watches, watch, spawn),
      next_watch: state.next_watch + 1,
    ),
    started,
  )
}

/// The next generation, and the map that has given it.
fn issued(state state: State) -> #(State, Generation) {
  let given = state.next_generation
  #(State(..state, next_generation: generation.after(given)), given)
}

/// What the player at `place` sees of the map's world: the creatures' spawns and
/// the static objects the cell index finds near it, with one `near`, that are
/// within sight, exactly, and the run-only spawns in sight, which the cell index
/// does not hold.
fn world_in_sight(
  state state: State,
  place place: Place,
  hidden hidden: Set(SightKey),
) -> #(Set(SpawnId), Set(SpawnId)) {
  let #(creatures, objects) = stored_in_sight(state:, place:, hidden:)
  #(
    dict.fold(state.run_spawns, creatures, fn(found, id, run_spawn) {
      case sight.sees(place, run_spawn.place) {
        True -> set.insert(found, id)
        False -> found
      }
    }),
    objects,
  )
}

/// The stored creature spawns of the map's world within sight of `place`, through the cell
/// index, but those whose visibility prerequisite is in `hidden` (`shown`), and the static
/// objects in sight (`object_in_sight`): the stored ones through the cell index, and the
/// props and duel flags, which it does not hold. A run-only spawn names no creature here.
fn stored_in_sight(
  state state: State,
  place place: Place,
  hidden hidden: Set(SightKey),
) -> #(Set(SpawnId), Set(SpawnId)) {
  let spawns = state.settings.spawns
  let #(creatures, objects) =
    spawn_cell.near(
      cells: spawns.cells,
      x: start_place.x(place),
      z: start_place.z(place),
      range: sight.range,
    )
    |> list.fold(#(set.new(), set.new()), fn(found, id) {
      let #(creatures, objects) = found
      case dict.get(spawns.by_id, id), dict.get(spawns.objects, id) {
        Ok(spawn), _ ->
          case
            in_sight_of_spawn(spawns:, id:, spawn:, place:)
            && shown(visibility: spawn.visibility, hidden:)
          {
            True -> #(set.insert(creatures, id), objects)
            False -> found
          }
        Error(Nil), Ok(object) ->
          case object_in_sight(state:, id:, object:, place:, hidden:) {
            True -> #(creatures, set.insert(objects, id))
            False -> found
          }
        Error(Nil), Error(Nil) -> found
      }
    })
  let added = fn(objects, id, object) {
    case object_in_sight(state:, id:, object:, place:, hidden:) {
      True -> set.insert(objects, id)
      False -> objects
    }
  }
  let objects =
    dict.fold(state.props, objects, fn(objects, id, standing) {
      added(objects, id, standing.object)
    })
  #(creatures, dict.fold(state.duel_flags, objects, added))
}

/// Whether the player at `place` sees the static object: it is within sight, its
/// visibility prerequisite is not in `hidden` (`shown`), no use released it
/// (`released_objects`) and no goal holds it back (`held_back`).
fn object_in_sight(
  state state: State,
  id id: SpawnId,
  object object: StaticObject,
  place place: Place,
  hidden hidden: Set(SightKey),
) -> Bool {
  sight.sees(place, object.place)
  && shown(visibility: object.visibility, hidden:)
  && !set.contains(state.released_objects, id)
  && !held_back(state:, events: state.events, spawn: id)
}

/// The static object of the spawn: a prop's, a duel's flag, or the map's world's.
fn object_at(
  state state: State,
  spawn spawn: SpawnId,
) -> Result(StaticObject, Nil) {
  case dict.get(state.props, spawn) {
    Ok(standing) -> Ok(standing.object)
    Error(Nil) ->
      dict.get(state.duel_flags, spawn)
      |> result.lazy_or(fn() { dict.get(state.settings.spawns.objects, spawn) })
  }
}

/// The plot of the unit's player holds these plugs now: the units of the buildings it had go,
/// then a unit of each plug stands under a new id. The client loads nothing for a plug unit
/// while its socket holds one (`opcode.0x262.plug`), so the removal is sent first. A tell of a
/// unit that is not in the map changes nothing.
fn plugs_stood(
  state state: State,
  unit unit: UnitAddress,
  plugs plugs: List(static_object.Plug),
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, unit) {
    Error(Nil) -> #(state, Effects([]))
    Ok(player) -> {
      let #(state, buildings) = buildings_made(state:, plugs:, now_ms:)
      let gone = case player.buildings {
        [] -> []
        unit_ids -> [
          notify(to: #(unit, player), notice: ObjectsUnseen(unit_ids:)),
        ]
      }
      let player =
        Player(
          ..player,
          buildings: list.map(buildings, fn(building) { building.unit_id }),
        )
      #(
        State(..state, players: dict.insert(state.players, unit, player)),
        Effects(
          list.append(gone, [
            notify(to: #(unit, player), notice: PlugsStood(buildings:)),
          ]),
        ),
      )
    }
  }
}

/// A decor's prop, as a player's client reports it. A plot has one unit for each decor id: with
/// none, its object is made (`spawn.prop_object`) under the next run-only id, linked to the
/// decor's model when the character names one, each player who sees it is sent `ObjectsSeen`
/// and every player is told the unit id (`PropStood`). A report of what already stands keeps the
/// unit and tells the teller alone. A report of another placement, or of another house's door,
/// puts a new unit in the old one's place. A report of an id the owner took away, of a door of
/// another house than the one the owner last saved, or of a unit that is not in the map, changes
/// nothing: the last one's `Leave` or end outran it.
fn prop_stood(
  state state: State,
  unit unit: UnitAddress,
  prop prop: Prop,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  use <- bool.guard(
    when: !dict.has_key(state.players, unit)
      || set.contains(state.gone_props, prop.decor_id)
      || of_another_house(house: state.house, stands_for: prop.stands_for),
    return: #(state, Effects([])),
  )
  let standing = prop_of(state:, decor_id: prop.decor_id)
  case standing {
    [#(id, held)] if held.stands_for == prop.stands_for -> {
      let #(state, unit_id) = unit_of(state:, spawn: id)
      #(state, Effects([prop_stood_told(to: unit, prop:, unit_id:)]))
    }
    _ -> prop_made(state:, unit:, prop:, replacing: standing, now_ms:)
  }
}

/// The `PropStood` of the prop's unit to the player of the unit `to`.
fn prop_stood_told(
  to to: UnitAddress,
  prop prop: Prop,
  unit_id unit_id: Int,
) -> Effect(ServiceEffect(Outgoing)) {
  notice_to(
    address: to,
    notice: ForCharacter(map_answer.PropStood(decor_id: prop.decor_id, unit_id:)),
  )
}

/// A new unit for the prop, after the units `replacing` are taken down.
fn prop_made(
  state state: State,
  unit unit: UnitAddress,
  prop prop: Prop,
  replacing replacing: List(#(SpawnId, StandingProp)),
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let id = state.next_run_only_id
  case
    spawn.prop_object(
      checks: state.settings.summons,
      id:,
      creature_id: prop.creature_id,
      place: prop.place,
    )
  {
    // Every class the character stands makes its unit, so this is a bug of the tables'
    // checks: the decor stands nothing and the map goes on.
    Error(error) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: unit),
          text: "a decor's prop makes no unit: " <> spawn.describe(error:),
        ),
      ]),
    )
    Ok(object) -> {
      let object = case prop.link {
        Some(WorldLink(world_object_id:, world_socket_id:)) ->
          StaticObject(..object, world_object_id:, world_socket_id:)
        None -> object
      }
      let #(state, replaced) = props_removed(state:, now_ms:, gone: replacing)
      let state =
        State(
          ..state,
          props: dict.insert(
            state.props,
            id,
            StandingProp(
              decor_id: prop.decor_id,
              stands_for: prop.stands_for,
              object:,
            ),
          ),
          prop_spawns: dict.insert(state.prop_spawns, prop.decor_id, id),
          next_run_only_id: spawn_source.run_only_id_after(id:),
        )
      let #(state, unit_id, seen) = object_stood(state:, id:, object:, now_ms:)
      let stood =
        list.map(players_in_order(state), fn(entry) {
          prop_stood_told(to: entry.0, prop:, unit_id:)
        })
      #(state, Effects(list.flatten([replaced, seen, stood])))
    }
  }
}

/// The static object made this run as `id` stands: it takes its unit id, and each player
/// who sees it is sent it.
fn object_stood(
  state state: State,
  id id: SpawnId,
  object object: StaticObject,
  now_ms now_ms: Int,
) -> #(State, Int, List(Effect(ServiceEffect(Outgoing)))) {
  let #(state, unit_id) = unit_of(state:, spawn: id)
  let #(state, seen) =
    objects_decided_for_all(state:, now_ms:, part: fn(state, player) {
      let sees =
        object_in_sight(
          state:,
          id:,
          object:,
          place: player_unit.place(player.unit),
          hidden: player.hidden,
        )
      #(set.new(), only(id, when: sees))
    })
  #(state, unit_id, seen)
}

/// The static objects of this run `ids` are taken down: each player who shows any is sent
/// one `ObjectsUnseen` of their units, but the one who `left` the map, the unit ids are
/// given up, and a claim of one as a chair ends with no news.
fn objects_taken_down(
  state state: State,
  ids ids: Set(SpawnId),
  left left: Option(UnitAddress),
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let #(state, unseen) =
    objects_decided_for_all(state:, now_ms:, part: fn(_, player) {
      case left == Some(player.address) {
        True -> #(set.new(), set.new())
        False -> #(set.intersection(player.objects, ids), set.new())
      }
    })
  let state =
    set.fold(ids, state, fn(state, id) { unit_given_up(state:, spawn: id) })
  #(state, unseen)
}

/// The prop of the decor `decor_id` is taken down (`props_removed`) for the owner's character,
/// the only one that asks; one the map does not hold, or a unit that is not in the map, changes
/// nothing.
fn prop_removed(
  state state: State,
  unit unit: UnitAddress,
  decor_id decor_id: Int,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  use <- bool.guard(when: !dict.has_key(state.players, unit), return: #(
    state,
    Effects([]),
  ))
  let #(state, effects) =
    props_removed(state:, now_ms:, gone: prop_of(state:, decor_id:))
  #(state, Effects(effects))
}

/// The owner's saved change of the plot: the units of the decor that is gone, and of the doors
/// of another house than the standing one, go in one pass. The ids gone are held, a decor
/// placed again is let back, the standing house is held, and every other player is told. One
/// from a unit that is not in the map changes nothing.
fn plot_changed(
  state state: State,
  unit unit: UnitAddress,
  change change: PlotChange,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  use <- bool.guard(when: !dict.has_key(state.players, unit), return: #(
    state,
    Effects([]),
  ))
  let house = case change.house {
    map_answer.SameHouse -> state.house
    map_answer.HouseNow(..) -> change.house
  }
  // Only a saved plug can leave a door of another house, so no other change walks the props.
  let doors = case change.house {
    map_answer.SameHouse -> []
    map_answer.HouseNow(..) ->
      dict.to_list(state.props)
      |> list.filter(fn(prop) {
        of_another_house(house:, stands_for: { prop.1 }.stands_for)
      })
  }
  let #(state, removed) =
    props_removed(
      state:,
      now_ms:,
      gone: list.append(
        list.flat_map(change.gone, prop_of(state:, decor_id: _)),
        doors,
      ),
    )
  let gone_props =
    list.fold(change.gone, state.gone_props, set.insert)
    |> set.drop(change.placed)
  let told =
    players_in_order(state)
    |> list.filter(fn(entry) { entry.0 != unit })
    |> list.map(fn(entry) {
      notify(to: entry, notice: ForCharacter(map_answer.PlotChanged(change:)))
    })
  #(State(..state, gone_props:, house:), Effects(list.append(removed, told)))
}

/// Whether a prop is a door of another house than the one the owner last saved.
fn of_another_house(
  house house: HouseChange,
  stands_for stands_for: StandsFor,
) -> Bool {
  case house, stands_for {
    map_answer.HouseNow(plug_item_id: standing), DoorOf(plug_item_id:) ->
      standing != Some(plug_item_id)
    map_answer.HouseNow(..), StoredAt(..)
    | map_answer.SameHouse, DoorOf(..)
    | map_answer.SameHouse, StoredAt(..)
    -> False
  }
}

/// The standing prop of the decor `decor_id`, or none.
fn prop_of(
  state state: State,
  decor_id decor_id: Int,
) -> List(#(SpawnId, StandingProp)) {
  dict.get(state.prop_spawns, decor_id)
  |> result.try(fn(id) {
    dict.get(state.props, id) |> result.map(fn(standing) { #(id, standing) })
  })
  |> result.map(list.wrap)
  |> result.unwrap([])
}

/// The set of `spawn` alone, or the empty set when not `held`.
fn only(spawn: SpawnId, when held: Bool) -> Set(SpawnId) {
  case held {
    True -> set.from_list([spawn])
    False -> set.new()
  }
}

/// The props of `gone` are taken down: each player who shows any is sent one `ObjectsUnseen` of
/// their units, the unit ids are given up, and a claim of one as a chair ends with no news,
/// since the client that sat in it stands itself when the unit is destroyed (`0x1404550d0`).
fn props_removed(
  state state: State,
  now_ms now_ms: Int,
  gone gone: List(#(SpawnId, StandingProp)),
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  // Most reports and changes take nothing down, so no player's sight is decided for them.
  use <- bool.guard(when: list.is_empty(gone), return: #(state, []))
  let ids = set.from_list(list.map(gone, fn(prop) { prop.0 }))
  let #(state, unseen) = objects_taken_down(state:, ids:, left: None, now_ms:)
  let state =
    list.fold(gone, state, fn(state, prop) {
      let #(id, standing) = prop
      State(
        ..state,
        props: dict.delete(state.props, id),
        prop_spawns: dict.delete(state.prop_spawns, standing.decor_id),
      )
    })
  #(state, unseen)
}

/// Whether the player at `place` sees the stored creature spawn: it is within sight of the spawn's place, or, for a
/// creature that walks a route, within sight of the sphere that holds the route (`spawn.RouteBound`), whatever
/// part of it the creature is at.
fn in_sight_of_spawn(
  spawns spawns: WorldSpawns,
  id id: SpawnId,
  spawn spawn: creature_spawn.Spawn,
  place place: Place,
) -> Bool {
  case dict.get(spawns.bounds, id) {
    Ok(bound) ->
      sight.sees_within(place:, centre: bound.centre, radius: bound.radius)
    Error(Nil) -> sight.sees(place, spawn.place)
  }
}

/// Whether a unit with this visibility prerequisite is shown to a player whose
/// failing prerequisites are `hidden`: it is unless its prerequisite is one of them.
fn shown(
  visibility visibility: Option(SightKey),
  hidden hidden: Set(SightKey),
) -> Bool {
  case visibility {
    Some(key) ->
      !list.any(set.to_list(hidden), fn(other) {
        other.prerequisite_id == key.prerequisite_id
      })
    option.None -> True
  }
}

/// The notices of the static objects the player of `to` comes to see (`now`) and
/// stops seeing after it saw `was`, at monotonic time `now_ms`: one
/// `ObjectsSeen` of the objects entered, each as its 0x262 under its spawn's unit
/// id for the run (taken from the counter the first time), stamped with the map's
/// server time, and one `ObjectsUnseen` of the ids of the objects left, each in
/// spawn order; none when a list is empty.
fn objects_decided(
  state state: State,
  to player: #(UnitAddress, Player),
  was was: Set(SpawnId),
  now now: Set(SpawnId),
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  use <- bool.guard(when: was == now, return: #(state, []))
  let server_time_estimate_start =
    server_clock.server_time(origin_ms: state.started_ms, monotonic_ms: now_ms)
  let doors = public_event.doors(state.events)
  let #(state, entered) =
    list.map_fold(in_order(set.difference(now, was)), state, fn(state, spawn) {
      let #(state, unit_id) = unit_of(state:, spawn:)
      let assert Ok(object) = object_at(state:, spawn:)
        as "an object in sight is an object of the map"
      #(
        state,
        #(
          spawn,
          static_object.create(
            object:,
            unit_id:,
            stand: option.from_result(public_event.door_stand(
              doors:,
              creature: object.creature_id,
              prop: object.world_object_id,
            )),
            server_time_estimate_start:,
          ),
        ),
      )
    })
  let held =
    list.filter_map(entered, fn(entry) {
      let #(spawn, _) = entry
      case dict.get(state.unit_of_spawn, spawn) {
        Ok(unit_id) ->
          case dict.has_key(state.chairs, unit_id) {
            True ->
              Ok(notify(
                to: player,
                notice: ChairInUse(chair_unit_id: unit_id, in_use: True),
              ))
            False -> Error(Nil)
          }
        Error(Nil) -> Error(Nil)
      }
    })
  let left =
    list.map(in_order(set.difference(was, now)), fn(spawn) {
      let assert Ok(unit_id) = dict.get(state.unit_of_spawn, spawn)
        as "an object a player saw was given its unit id"
      unit_id
    })
  #(
    state,
    list.flatten([
      // The units that left go first: a client holds no second unit of what one still stands
      // for.
      case left {
        [] -> []
        unit_ids -> [notify(to: player, notice: ObjectsUnseen(unit_ids:))]
      },
      case entered {
        [] -> []
        units -> [notify(to: player, notice: ObjectsSeen(units:)), ..held]
      },
    ]),
  )
}

/// The spawn's unit id for the run, taken from the counter when the spawn has had
/// none, and the map that has given it.
fn unit_of(state state: State, spawn spawn: SpawnId) -> #(State, Int) {
  case dict.get(state.unit_of_spawn, spawn) {
    Ok(unit_id) -> #(state, unit_id)
    Error(Nil) -> {
      let #(state, unit_id) = take_unit_id(state)
      #(
        State(
          ..state,
          unit_of_spawn: dict.insert(state.unit_of_spawn, spawn, unit_id),
        ),
        unit_id,
      )
    }
  }
}

/// The state and effects of the player of the unit `address` coming to see the spawns
/// `now` after it saw `was`, at monotonic time `now_ms`: a dormant spawn it now
/// sees starts a creature with the player as its first viewer (the creature
/// answers the start with its snapshot), a live one is told `Seen` under a generation
/// of its own, and a retiring, respawning, releasing, waiting or failed one is not told, for the player is
/// found among its viewers when it needs them; for each spawn it no longer sees, a live
/// creature is told `Unseen` of the generation the pair held, the player is sent the
/// notice that the unit is unseen, and the spawn is idle from `now_ms` when the player
/// was its last viewer. The starts come first, in the order of the spawns, then the sends. A
/// spawn the player saw and sees is not told. `address` is the player's, which a creature
/// names in everything it sends the player.
fn spawns_decided(
  state state: State,
  address address: UnitAddress,
  was was: Set(SpawnId),
  now now: Set(SpawnId),
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  use <- bool.guard(when: was == now, return: #(state, []))
  let entered = in_order(set.difference(now, was))
  let left = in_order(set.difference(was, now))
  let #(state, starts, sends) =
    list.fold(entered, #(state, [], []), fn(held, spawn) {
      let #(state, starts, sends) = held
      case dict.get(state.spawns, spawn) {
        Error(Nil) -> {
          use <- bool.guard(when: stays_away(state:, spawn:), return: held)
          let #(state, started) =
            start_creature(state:, spawn:, viewers: [address], ring: [])
          #(state, list.append(list.reverse(started), starts), sends)
        }
        Ok(Live(unit_id:, life:, relations:, ..)) -> {
          let #(state, seen) =
            sight_began(
              state:,
              spawn:,
              unit_id:,
              life:,
              relations:,
              idle_since_ms: option.None,
              address:,
            )
          #(state, starts, [seen, ..sends])
        }
        Ok(Retiring(..))
        | Ok(Respawning(..))
        | Ok(Releasing(..))
        | Ok(WaitingForRestart)
        | Ok(Failed) -> held
      }
    })
  let #(state, sends) =
    list.fold(left, #(state, sends), fn(held, spawn) {
      let #(state, sends) = held
      case dict.get(state.spawns, spawn) {
        Ok(Live(unit_id:, life:, relations:, idle_since_ms:)) -> {
          let ended =
            unseen_sends(
              state:,
              unit_id:,
              life:,
              address:,
              relation: dict.get(relations, address),
            )
          let relations = dict.delete(relations, address)
          let idle_since_ms = case dict.is_empty(relations) {
            True -> Some(now_ms)
            False -> idle_since_ms
          }
          #(
            State(
              ..state,
              spawns: dict.insert(
                state.spawns,
                spawn,
                Live(unit_id:, life:, relations:, idle_since_ms:),
              ),
            ),
            list.append(list.reverse(ended), sends),
          )
        }
        Ok(Retiring(..))
        | Ok(Respawning(..))
        | Ok(Releasing(..))
        | Ok(WaitingForRestart)
        | Ok(Failed)
        | Error(Nil) -> #(state, sends)
      }
    })
  #(state, list.append(list.reverse(starts), list.reverse(sends)))
}

/// A player's sight of a live creature begins: under a generation never given before the
/// pair's relation awaits the creature's snapshot, and the creature is told `Seen`.
fn sight_began(
  state state: State,
  spawn spawn: SpawnId,
  unit_id unit_id: Int,
  life life: Int,
  relations relations: Dict(UnitAddress, Relation),
  idle_since_ms idle_since_ms: Option(Int),
  address address: UnitAddress,
) -> #(State, Effect(ServiceEffect(Outgoing))) {
  let #(state, generation) = issued(state:)
  #(
    State(
      ..state,
      spawns: dict.insert(
        state.spawns,
        spawn,
        Live(
          unit_id:,
          life:,
          relations: dict.insert(relations, address, sight_begun(generation:)),
          idle_since_ms:,
        ),
      ),
    ),
    tell_creature(
      state:,
      unit_id:,
      life:,
      message: Seen(by: address, generation:),
    ),
  )
}

/// The sends that end a player's sight of a live creature: the creature is told
/// `Unseen` of the generation the pair held, and the player's unit `address` is sent
/// the notice that the unit is unseen. Nothing when the pair held no relation.
fn unseen_sends(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  address address: UnitAddress,
  relation relation: Result(Relation, Nil),
) -> List(Effect(ServiceEffect(Outgoing))) {
  case relation {
    Ok(Relation(generation:, ..)) -> [
      tell_creature(
        state:,
        unit_id:,
        life:,
        message: Unseen(by: address, generation:),
      ),
      OwnEffect(Send(
        to: Unit(address),
        message: Noticed(notice: UnitUnseen(unit_id:, generation:)),
      )),
    ]
    Error(Nil) -> []
  }
}

/// The spawns of a set in the order of their numbers.
fn in_order(spawns: Set(SpawnId)) -> List(SpawnId) {
  set.to_list(spawns) |> list.sort(spawn_id.compare)
}

/// The spawns the player sees by their number, so the sends about them are in
/// one order.
fn seen_in_order(player: Player) -> List(SpawnId) {
  in_order(player.seen)
}

/// The send that tells the creature `unit_id` under `life` that the player of
/// the unit `by` sees it (`Seen`) or no longer does (`Unseen`), or that
/// it ends (`Retire`).
fn tell_creature(
  state state: State,
  unit_id unit_id: Int,
  life life: Int,
  message message: Outgoing,
) -> Effect(ServiceEffect(Outgoing)) {
  OwnEffect(Send(
    to: step.Creature(
      map: state.settings.map,
      incarnation: state.settings.incarnation,
      unit_id:,
      life:,
    ),
    message:,
  ))
}

/// The relation of a sight that has begun: its generation, awaiting the owner's snapshot of
/// that generation.
fn sight_begun(generation generation: Generation) -> Relation {
  Relation(generation:, state: AwaitingSnapshot)
}

/// What a move decides of one pair: the pair that comes into sight is given the two
/// generations of its sights and told both ways, the pair that leaves is told both
/// ways with the generations it held, and a pair that stays as it was changes nothing.
/// `held` is the map, the mover's `sees`, the players and the effects so far.
fn pair_decided(
  held held: #(
    State,
    Dict(UnitAddress, Relation),
    Dict(UnitAddress, Player),
    List(Effect(ServiceEffect(Outgoing))),
  ),
  mover mover: #(UnitAddress, Player),
  other other: #(UnitAddress, Player),
  place place: Place,
) -> #(
  State,
  Dict(UnitAddress, Relation),
  Dict(UnitAddress, Player),
  List(Effect(ServiceEffect(Outgoing))),
) {
  let #(state, mover_sees, players, effects) = held
  let #(mover_address, mover_player) = mover
  let #(other_address, player) = other
  let was = dict.has_key(mover_player.sees, other_address)
  let is = sight.sees(place, player_unit.place(player.unit))
  case was, is {
    False, True -> {
      let #(state, mover_sight) = issued(state:)
      let #(state, other_sight) = issued(state:)
      #(
        state,
        dict.insert(
          mover_sees,
          other_address,
          sight_begun(generation: mover_sight),
        ),
        dict.insert(
          players,
          other_address,
          Player(
            ..player,
            sees: dict.insert(
              player.sees,
              mover_address,
              sight_begun(generation: other_sight),
            ),
          ),
        ),
        list.append(
          effects,
          comes_into_sight(
            newcomer: mover,
            other:,
            newcomer_sight: mover_sight,
            other_sight:,
          ),
        ),
      )
    }
    True, False -> {
      let #(mover_sight, other_sight) =
        sights_of_pair(
          first: mover_player,
          second: player,
          first_address: mover_address,
          second_address: other_address,
        )
      #(
        state,
        dict.delete(mover_sees, other_address),
        dict.insert(
          players,
          other_address,
          Player(..player, sees: dict.delete(player.sees, mover_address)),
        ),
        list.append(
          effects,
          goes_out_of_sight(
            first: mover,
            second: other,
            first_sight: mover_sight,
            second_sight: other_sight,
          ),
        ),
      )
    }
    True, True | False, False -> held
  }
}

/// A unit's move: its unit is placed at `place`, and each pair it makes
/// or breaks with a player, by the place it ends at, is told: `SeenBy` both ways
/// for a pair that comes into sight, `UnseenBy` both ways for one that leaves
/// it, each in one step. The map sends no unit and no move. An address that is
/// no unit of the map is an error line and changes nothing.
fn moved(
  state state: State,
  unit unit: UnitAddress,
  place place: Place,
  seq seq: Int,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, unit) {
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: unit),
          text: "a unit moved in the map, but it is not in it",
        ),
      ]),
    )
    Ok(mover) -> {
      let moved_unit = player_unit.moved(mover.unit, place)
      let #(state, mover_sees, others, effects) =
        dict.fold(
          state.players,
          #(state, mover.sees, state.players, []),
          fn(held, other_address, player) {
            use <- bool.guard(when: other_address == unit, return: held)
            pair_decided(
              held:,
              mover: #(unit, mover),
              other: #(other_address, player),
              place:,
            )
          },
        )
      let #(seen, objects) =
        world_in_sight(state:, place:, hidden: mover.hidden)
      let #(state, object_effects) =
        objects_decided(
          state:,
          to: #(unit, mover),
          was: mover.objects,
          now: objects,
          now_ms:,
        )
      let #(state, spawn_effects) =
        spawns_decided(
          state:,
          address: unit,
          was: mover.seen,
          now: seen,
          now_ms:,
        )
      let mover =
        Player(
          ..mover,
          unit: moved_unit,
          sees: mover_sees,
          seen:,
          objects:,
          seq:,
        )
      let #(mover, ring_effects) = case mover.readiness {
        StillLoading -> #(mover, [])
        Loaded -> rings_decided(state:, player: mover)
      }
      let state = State(..state, players: dict.insert(others, unit, mover))
      let #(state, told) = case mover.readiness {
        StillLoading -> #(state, [])
        Loaded ->
          events_step(
            state:,
            input: public_event.Moved(player: unit, place:),
            now_ms:,
          )
      }
      // Every move of a player comes here: the zone is looked up only for one in a duel.
      let #(state, duelled) = case
        duel.holds(duels: state.duels, player: unit)
      {
        True ->
          duel_step(
            state:,
            input: duel.Moved(player: duellist(state:, player: mover)),
            now_ms:,
          )
        False -> #(state, [])
      }
      let #(state, soldiered) = case
        soldier.holds(runs: state.soldiers, player: unit)
      {
        True ->
          soldier_step(
            state:,
            input: soldier.Moved(player: unit, place:),
            now_ms:,
          )
        False -> #(state, [])
      }
      #(
        state,
        Effects(
          list.flatten([
            effects,
            object_effects,
            spawn_effects,
            ring_effects,
            told,
            duelled,
            soldiered,
          ]),
        ),
      )
    }
  }
}

/// The player of the unit `unit` is ready: each Live hostile creature whose ring it
/// stands in is sent `Approached`, and its later moves are checked against the
/// rings. A second `Ready` of one unit, or one from an address that is no unit of the map,
/// changes nothing.
fn ready(
  state state: State,
  unit unit: UnitAddress,
  seq seq: Int,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, unit) {
    Ok(Player(readiness: StillLoading, ..) as player) -> {
      let #(player, effects) =
        rings_decided(
          state:,
          player: Player(
            ..player,
            readiness: Loaded,
            seq: int.max(player.seq, seq),
          ),
        )
      let state =
        State(..state, players: dict.insert(state.players, unit, player))
      let #(state, told) = case
        player_faction.faction_of(player_unit.faction_id(player.unit))
      {
        Ok(faction) ->
          events_step(
            state:,
            input: public_event.Loaded(
              player: unit,
              place: player_unit.place(player.unit),
              faction:,
              who: public_event_news.Who(
                unit_id: player_unit.unit_id(player.unit),
                realm_id: state.settings.realm_id,
                character_id: player_unit.character_number(player.unit),
                class_id: player_unit.class_id(player.unit),
                path_id: player_unit.path(player.unit),
              ),
            ),
            now_ms:,
          )
        Error(Nil) -> #(state, [
          log_error(
            state:,
            about: step.no_one,
            text: "a player's unit of no player faction takes part in no public event",
          ),
        ])
      }
      // A run this player starts counts the kills made before it was ready.
      let #(state, counted) = dead_told(state:, now_ms:)
      #(state, Effects(list.flatten([effects, told, counted])))
    }
    Ok(Player(readiness: Loaded, ..)) | Error(Nil) -> #(state, Effects([]))
  }
}

/// The player of the unit `unit` entered stealth or left it. An address that is no unit of the
/// map is an error line and changes nothing, as for `Moved`; a value the map
/// already holds changes nothing and sends nothing. A change is kept, and a ready
/// player's rings are decided again (`rings_decided`): entering stealth sends
/// `Withdrew` to each Live creature whose ring held the player, and leaving it
/// sends `Approached` to each Live creature whose ring holds it, in spawn order. A
/// player still loading is only marked: `ready` decides its rings.
fn stealth_changed(
  state state: State,
  unit unit: UnitAddress,
  stealthed stealthed: Bool,
) -> #(State, QuietServiceStep(Outgoing)) {
  let stealth = case stealthed {
    True -> Stealthed
    False -> NotStealthed
  }
  told_about_player(
    state:,
    unit:,
    about: "stealth",
    change: fn(player) { Player(..player, stealth:) },
    decided: fn(player) {
      case player.readiness {
        StillLoading -> #(player, [])
        Loaded -> rings_decided(state:, player:)
      }
    },
  )
}

/// The unit's player is now in the group `group_id`, 0 for none: the map holds it and tells
/// nobody.
fn group_changed(
  state state: State,
  unit unit: UnitAddress,
  group_id group_id: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  told_about_player(
    state:,
    unit:,
    about: "group",
    change: fn(player) { Player(..player, group_id:) },
    decided: fn(player) { #(player, []) },
  )
}

/// What the unit's player takes of duel requests from now on: the map holds it for its
/// duels and tells nobody.
fn duel_terms_set(
  state state: State,
  unit unit: UnitAddress,
  terms terms: DuelTerms,
) -> #(State, QuietServiceStep(Outgoing)) {
  told_about_player(
    state:,
    unit:,
    about: "duel terms",
    change: fn(player) { Player(..player, duel_terms: terms) },
    decided: fn(player) { #(player, []) },
  )
}

/// A connection's tell about its player's own state (`StealthChanged`, `LifeChanged`):
/// from an address that is no unit of the map it is an error line naming `about` and changes
/// nothing, as for `Moved`; a `change` that leaves the player as it is changes nothing and
/// sends nothing; else the changed player is `decided` (its rings, or its creatures' news)
/// and kept with that decision's sends.
fn told_about_player(
  state state: State,
  unit unit: UnitAddress,
  about about: String,
  change change: fn(Player) -> Player,
  decided decided: fn(Player) ->
    #(Player, List(Effect(ServiceEffect(Outgoing)))),
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, unit) {
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: unit),
          text: "a unit told its "
            <> about
            <> " to the map, but it is not in it",
        ),
      ]),
    )
    Ok(player) -> {
      let changed = change(player)
      use <- bool.guard(when: changed == player, return: #(state, Effects([])))
      let #(player, effects) = decided(changed)
      #(
        State(..state, players: dict.insert(state.players, unit, player)),
        Effects(effects),
      )
    }
  }
}

/// The unit's player now has `hidden` as the visibility prerequisites that
/// fail for it: the units whose prerequisite left the set are shown within its
/// sight and the units whose prerequisite entered it are hidden, with the same
/// unit ids, as the module's `VisibilityChanged` says. An address that is no unit
/// of the map, or a set equal to the held one, changes nothing.
fn visibility_changed(
  state state: State,
  unit unit: UnitAddress,
  hidden hidden: Set(SightKey),
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, unit) {
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: unit),
          text: "a unit told its visibility to the map, but it is not in it",
        ),
      ]),
    )
    Ok(player) -> {
      use <- bool.guard(when: hidden == player.hidden, return: #(
        state,
        Effects([]),
      ))
      let player = Player(..player, hidden:)
      let #(seen, objects) =
        world_in_sight(state:, place: player_unit.place(player.unit), hidden:)
      let #(state, object_effects) =
        objects_decided(
          state:,
          to: #(unit, player),
          was: player.objects,
          now: objects,
          now_ms:,
        )
      let #(state, spawn_effects) =
        spawns_decided(
          state:,
          address: unit,
          was: player.seen,
          now: seen,
          now_ms:,
        )
      let player = Player(..player, seen:, objects:)
      let #(player, ring_effects) = case player.readiness {
        StillLoading -> #(player, [])
        Loaded -> rings_decided(state:, player:)
      }
      #(
        State(..state, players: dict.insert(state.players, unit, player)),
        Effects(list.flatten([object_effects, spawn_effects, ring_effects])),
      )
    }
  }
}

/// The player of the unit `unit` died or woke where its body lies. An address that is no unit
/// of the map is an error line and changes nothing, as for `Moved`; a value the map
/// already holds changes nothing and sends nothing. A death is kept, empties the
/// player's `inside` with no `Withdrew`, and sends `PlayerDied` to each Live creature
/// whose spawn the player sees, in spawn order, a ring or not. A waking is kept and a
/// ready player's rings are decided again (`rings_decided`): `Approached` to each Live
/// creature whose ring holds it, in spawn order; a player still loading is only marked,
/// and `ready` decides its rings.
fn life_changed(
  state state: State,
  unit unit: UnitAddress,
  alive alive: Bool,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let life = life_of(alive:)
  let #(state, duelled) = case alive {
    True -> #(state, [])
    False -> duel_step(state:, input: duel.Died(player: unit), now_ms:)
  }
  let #(state, soldiered) =
    soldier_step(
      state:,
      input: case alive {
        True -> soldier.Revived(player: unit)
        False -> soldier.Died(player: unit)
      },
      now_ms:,
    )
  let stepped = list.append(duelled, soldiered)
  told_about_player(
    state:,
    unit:,
    about: "life",
    change: fn(player) { Player(..player, life:) },
    decided: fn(player) {
      case life, player.readiness {
        Dead, _ -> #(
          Player(..player, inside: set.new()),
          // A player whose life does not change is in no duel, so none ends.
          list.append(players_told_of_death(state:, player:), stepped),
        )
        Alive, StillLoading -> #(player, stepped)
        Alive, Loaded -> {
          let #(player, ringed) = rings_decided(state:, player:)
          #(player, list.append(stepped, ringed))
        }
      }
    },
  )
}

/// The life a connection's `alive` names.
fn life_of(alive alive: Bool) -> Life {
  use <- bool.guard(when: alive, return: Alive)
  Dead
}

/// `PlayerDied` to each Live creature whose spawn the dead player sees, in spawn order:
/// a creature that chased the player out of its ring, or whose `Threatened` the dead
/// player dropped, may still hold it. A spawn whose creature is not Live is sent nothing:
/// its next start reads `inside`, which holds no dead player.
fn players_told_of_death(
  state state: State,
  player player: Player,
) -> List(Effect(ServiceEffect(Outgoing))) {
  list.flat_map(seen_in_order(player), fn(spawn) {
    tell_live(state:, spawn:, message: PlayerDied(by: player.address))
  })
}

/// The send of `message` to the creature of the spawn, when its creature is Live: a
/// spawn waiting for its creature, retiring, respawning or failed is sent nothing.
fn tell_live(
  state state: State,
  spawn spawn: SpawnId,
  message message: Outgoing,
) -> List(Effect(ServiceEffect(Outgoing))) {
  case dict.get(state.spawns, spawn) {
    Ok(Live(unit_id:, life:, ..)) -> [
      tell_creature(state:, unit_id:, life:, message:),
    ]
    Ok(Retiring(..))
    | Ok(Respawning(..))
    | Ok(Releasing(..))
    | Ok(WaitingForRestart)
    | Ok(Failed)
    | Error(Nil) -> []
  }
}

/// The rings the ready `player` stands in at its place, against
/// the ones it stood in (`inside`): `Approached` to each Live creature whose ring it
/// entered, and again to each Live creature that walks a route (`routed`) whose gate it
/// stays in, since only the creature knows where on its route it is now; `Withdrew` to each whose ring it left.
/// All in the order of the spawns, and the player with its new `inside`.
fn rings_decided(
  state state: State,
  player player: Player,
) -> #(Player, List(Effect(ServiceEffect(Outgoing)))) {
  let now = rings_holding(state:, player:)
  let approached =
    in_order(
      set.filter(now, fn(spawn) {
        !set.contains(player.inside, spawn) || routed(state:, spawn:)
      }),
    )
  let left = in_order(set.difference(player.inside, now))
  let player = Player(..player, inside: now)
  #(
    player,
    list.append(
      list.flat_map(approached, fn(spawn) {
        tell_live(
          state:,
          spawn:,
          message: Approached(member: ring_member(state:, player:)),
        )
      }),
      list.flat_map(left, fn(spawn) {
        tell_live(state:, spawn:, message: Withdrew(by: player.address))
      }),
    ),
  )
}

/// Whether the spawn's creature walks, on a route or by an event: the map holds a bound for it
/// (`spawn.RouteBound`).
fn routed(state state: State, spawn spawn: SpawnId) -> Bool {
  dict.has_key(state.settings.spawns.bounds, spawn)
}

/// The spawns that take the player (`in_ring`) whose ring holds its place, found through the cell
/// index for the stored spawns and by a scan of the run-only ones. A point spawn's ring is within
/// the aggro range of the spawn's place, in three dimensions. A spawn that walks a route has the gate
/// instead (the same predicate on the route's bound sphere, with `gate_pad` added), and the cell query takes the
/// pad, so it holds every candidate of both. A player that
/// `noticeable_by_rings` refuses stands in no ring: a stealthed one is left out of every
/// creature's ring, the server's choice: a creature does not aggro a
/// stealthed player it is not already fighting. The client holds no rule for it
/// (`UnitProperty2.stealth_detection`).
fn rings_holding(state state: State, player player: Player) -> Set(SpawnId) {
  use <- bool.guard(when: !noticeable_by_rings(player:), return: set.new())
  let spawns = state.settings.spawns
  let place = player_unit.place(player.unit)
  let range = state.settings.numbers.aggro_range
  let faction_id = player_unit.faction_id(player.unit)
  let pad = gate_pad(state:)
  let holds = fn(found: creature_spawn.Spawn, centre: Place, reach: RingReach) {
    in_ring(spawn: found, place:, faction_id:, centre:, reach:)
    && shown(visibility: found.visibility, hidden: player.hidden)
  }
  let stored =
    spawn_cell.near(
      cells: spawns.cells,
      x: start_place.x(place),
      z: start_place.z(place),
      range: pad,
    )
    |> list.filter(fn(id) {
      case dict.get(spawns.by_id, id), dict.get(spawns.bounds, id) {
        Ok(found), Ok(bound) ->
          holds(found, bound.centre, ByFaction(bound.radius +. pad))
        Ok(found), Error(Nil) -> holds(found, found.place, ByFaction(range))
        Error(Nil), _ -> False
      }
    })
    |> set.from_list
  dict.fold(state.run_spawns, stored, fn(found, id, run_spawn) {
    let reach = ring_reach(state:, spawn: id, player: player.address)
    case holds(run_spawn, run_spawn.place, reach) {
      True -> set.insert(found, id)
      False -> found
    }
  })
}

/// What the gate of a routed spawn adds to its route's bound, and the cell query's range: `aggro_range`
/// (how near the creature's own place a player must be to be noticed) plus `leash_range` (how far a fight
/// that began at the creature's place can take it). A guess of this project: the client has no rule for who a
/// creature notices. A creature that is thrown can be taken beyond it (repeated throws of a resting patroller
/// add up); that case is a listed gap (`creature_route.gaps`), not covered by the pad.
fn gate_pad(state state: State) -> Float {
  state.settings.numbers.aggro_range +. state.settings.numbers.leash_range
}

/// Whether a ring can notice the player: it is ready, not stealthed and alive. The one
/// predicate `rings_holding` and `standing_for_players` (a summon's ring entry) share, so
/// a creature that starts beside a stealthed or a dead player is told nothing of it.
fn noticeable_by_rings(player player: Player) -> Bool {
  case player.readiness {
    Loaded -> player.stealth == NotStealthed && player.life == Alive
    StillLoading -> False
  }
}

/// Whether the place is in a spawn's ring for a player of the faction: the spawn takes the
/// player (`RingReach`: hostile to the faction, or for a participant of its event, fighting at
/// all) and the place is within the reach of `centre`, in three dimensions, inclusive. A point
/// spawn's ring is its own place with the aggro range; a routed spawn's gate is the sphere of its
/// route with the aggro range and the pad (`gate_pad`).
fn in_ring(
  spawn spawn: creature_spawn.Spawn,
  place place: Place,
  faction_id faction_id: Int,
  centre centre: Place,
  reach reach: RingReach,
) -> Bool {
  let takes = case reach {
    OfParticipant(..) -> spawn.combat.fights
    ByFaction(..) -> hostile(spawn:, faction_id:)
  }
  takes
  && sight.squared_distance(first: place, second: centre)
  <=. reach.range *. reach.range
}

/// Whether a creature's `hostile_to` holds for a player of the faction: Exile's and
/// Dominion's by their Faction2 ids (`faction_level.exile_faction`, `faction_level.dominion_faction`),
/// and no other faction is a player's.
pub fn hostile_to_player_faction(
  hostile_to hostile_to: Hostile,
  faction_id faction_id: Int,
) -> Bool {
  case
    faction_id == faction_level.exile_faction,
    faction_id == faction_level.dominion_faction
  {
    True, _ -> hostile_to.exile
    _, True -> hostile_to.dominion
    False, False -> False
  }
}

/// Whether the spawn's creature fights a player of the faction on sight: it takes part in
/// combat (`Combat.fights`) and its faction is Hostile to the player's.
fn hostile(
  spawn spawn: creature_spawn.Spawn,
  faction_id faction_id: Int,
) -> Bool {
  spawn.combat.fights
  && hostile_to_player_faction(hostile_to: spawn.combat.hostile_to, faction_id:)
}

/// A unit's leave: its player is removed with its unit, its registration and its watch,
/// each player who saw it is sent `UnseenBy` and `PlayerUnseen`, and `Left` is
/// answered. An address that is no unit of the map (it left already, or a leave
/// answered by a map that ended is the host's own) is an error line and the same
/// answer.
fn left(
  state state: State,
  caller caller: CallerId,
  unit unit: UnitAddress,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.players, unit) {
    Ok(player) -> {
      let #(state, told) =
        without(state:, address: unit, player:, why: Camped, now_ms:)
      #(state, Effects(list.append(told, [OwnEffect(Reply(caller, Left))])))
    }
    Error(Nil) -> #(
      state,
      Effects([
        log_error(
          state:,
          about: about_unit(state:, address: unit),
          text: "a unit left the map, but it is not in it",
        ),
        OwnEffect(Reply(caller, Left)),
      ]),
    )
  }
}

/// A join: the player's unit is built with the next unit id, the body of the character's look
/// and the worn visuals of its Novice set (genesis_prime/shared/item/loadout), kept under the next
/// address of the run. The unit's process is started for that address (`StartUnit`) and watched;
/// the joiner is answered `Joined` when it runs, then sent a `SeenBy` for each player in
/// sight, and each of them a `SeenBy` of the joiner. A joiner that has a unit in the map
/// already (found by `joiner`) has it removed as a `Leave` removes it, then joins as a new
/// unit: a connection joins again only after its `Left`, so this is a join it never sends.
fn joined(
  state state: State,
  caller caller: CallerId,
  joiner joiner: ConnectionId,
  character character: Character,
  place place: Place,
  alive alive: Bool,
  hidden hidden: Set(SightKey),
  start start: UnitStart,
  ordinal ordinal: Int,
  stamp stamp: Now,
  writer writer: Option(Writer),
  plugs plugs: List(static_object.Plug),
  now now: Now,
) -> #(State, QuietServiceStep(Outgoing)) {
  let #(state, removal) = case
    list.find(dict.to_list(state.players), fn(entry) {
      { entry.1 }.joiner == joiner
    })
  {
    Ok(#(address, player)) ->
      without(state:, address:, player:, why: Camped, now_ms: now.monotonic_ms)
    Error(Nil) -> #(state, [])
  }
  let #(state, reset) = case dict.is_empty(state.players) {
    True -> joined_empty(state:, now:)
    False -> #(state, [])
  }
  let #(state, joining) =
    joined_new(
      state:,
      caller:,
      joiner:,
      character:,
      place:,
      life: life_of(alive:),
      hidden:,
      start:,
      ordinal:,
      stamp:,
      writer:,
      plugs:,
      now_ms: now.monotonic_ms,
    )
  #(state, effects_after(removal: list.append(removal, reset), joining:))
}

/// A join that finds no player: the dungeon's copy starts again when it has stood empty
/// long enough.
fn joined_empty(
  state state: State,
  now now: Now,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let copy =
    dungeon_copy.joined_empty(
      copy: state.copy,
      now:,
      next_life: state.next_watch,
    )
  use <- bool.guard(when: copy == state.copy, return: #(state, []))
  started_again(state:, copy:, now_ms: now.monotonic_ms)
}

/// A player is in the map or on its way in.
fn occupied(state: State) -> Bool {
  !dict.is_empty(state.players) || !dict.is_empty(state.starting)
}

/// The copy is asked whether it is in use, for a login with the time of its save.
fn use_asked(
  state state: State,
  caller caller: CallerId,
  saved_at_unix_ms saved_at_unix_ms: Option(Int),
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let in_use =
    dungeon_copy.in_use(
      copy: state.copy,
      occupied: occupied(state),
      saved_at_unix_ms:,
      now_ms:,
    )
  #(state, Effects([OwnEffect(Reply(caller, map_message.CopyUse(in_use:)))]))
}

/// The copy is asked to be reset: it is, unless a player is in the map or on its way in, or
/// it was made new at the time given or later.
fn reset_asked(
  state state: State,
  caller caller: CallerId,
  unless_made_since_unix_ms unless_made_since_unix_ms: Option(Int),
  now now: Now,
) -> #(State, QuietServiceStep(Outgoing)) {
  let made_since = case unless_made_since_unix_ms {
    Some(unix_ms) -> dungeon_copy.made_new_since(copy: state.copy, unix_ms:)
    None -> False
  }
  let refused = occupied(state) || made_since
  let #(state, effects) = case refused {
    True -> #(state, [])
    False -> {
      let copy =
        dungeon_copy.reset(copy: state.copy, now:, next_life: state.next_watch)
      started_again(state:, copy:, now_ms: now.monotonic_ms)
    }
  }
  let reply = OwnEffect(Reply(caller, map_message.CopyReset(reset: !refused)))
  #(state, Effects(list.append(effects, [reply])))
}

/// The dungeon's copy as it now is, `copy`, made new: each live creature of a stored spawn
/// is retired, so none lives on with a life of the run before, the events are new and a spawn
/// whose creature did not start is tried again.
fn started_again(
  state state: State,
  copy copy: dungeon_copy.Copy,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  let spawns =
    dict.filter(state.spawns, fn(_, spawn_state) { spawn_state != Failed })
  let #(state, retirements) =
    stored_retired(state: State(..state, copy:, spawns:))
  let #(state, events) = events_step(state:, input: public_event.Reset, now_ms:)
  #(state, list.append(retirements, events))
}

/// Each live creature of a stored spawn `retired`, in the order of the spawns. A creature the
/// events brought is not stored, and is theirs to remove.
fn stored_retired(
  state state: State,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  dict.to_list(state.spawns)
  |> list.sort(fn(first, second) { spawn_id.compare(first.0, second.0) })
  |> list.fold(#(state, []), fn(taken, entry) {
    let #(state, done) = taken
    let #(spawn, spawn_state) = entry
    case spawn_state {
      Live(unit_id:, life:, relations:, ..) -> {
        use <- bool.guard(
          when: !dict.has_key(state.settings.spawns.by_id, spawn),
          return: taken,
        )
        let #(state, told) =
          retired(state:, spawn:, unit_id:, life:, relations:)
        #(state, list.append(done, told))
      }
      Retiring(..)
      | Respawning(..)
      | Releasing(..)
      | WaitingForRestart
      | Failed -> taken
    }
  })
}

/// The step with the effects of a removal carried out first.
fn effects_after(
  removal removal: List(Effect(ServiceEffect(Outgoing))),
  joining joining: QuietServiceStep(Outgoing),
) -> QuietServiceStep(Outgoing) {
  case joining {
    Effects(effects:) -> Effects(list.append(removal, effects))
    step.EffectsThenAsk(effects:, ask:) ->
      step.EffectsThenAsk(effects: list.append(removal, effects), ask:)
  }
}

/// A join of a joiner that has no unit in the map: the unit is built and kept, its process
/// started and watched, and the join answered and each pair with a player in sight made
/// (`SeenBy` both ways) when it runs (`unit_started`).
fn joined_new(
  state state: State,
  caller caller: CallerId,
  joiner joiner: ConnectionId,
  character character: Character,
  place place: Place,
  life life: Life,
  hidden hidden: Set(SightKey),
  start start: UnitStart,
  ordinal ordinal: Int,
  stamp stamp: Now,
  writer writer: Option(Writer),
  plugs plugs: List(static_object.Plug),
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  let tables = state.settings.tables
  case loadout_of(tables:, character:) {
    Error(reason) -> not_joined(state:, caller:, joiner:, character:, reason:)
    Ok(loadout) -> {
      let #(state, unit_id) = take_unit_id(state)
      let #(state, buildings) = buildings_made(state:, plugs:, now_ms:)
      let #(state, address) = issue_address(state:, joiner:)
      let watch = WatchId(state.next_watch)
      let state = State(..state, next_watch: state.next_watch + 1)
      let unit =
        player_unit.new(
          character:,
          place:,
          unit_id:,
          body: appearance.character_body_visuals(
            index: appearance.index(tables:),
            character:,
          ),
          loadout:,
        )
      let player =
        Player(
          joiner:,
          address:,
          unit:,
          watch:,
          sees: dict.new(),
          seen: set.new(),
          objects: set.new(),
          readiness: StillLoading,
          seq: 0,
          inside: set.new(),
          stealth: NotStealthed,
          life:,
          hidden:,
          group_id: 0,
          buildings: list.map(buildings, fn(building) { building.unit_id }),
          owned: set.new(),
          duel_terms: duel.open_terms(),
        )
      let launch =
        UnitLaunch(
          start:,
          placement: Placement(
            map: state.settings.map,
            address:,
            incarnation: state.settings.incarnation,
            unit: player_unit.create(unit:, realm_id: state.settings.realm_id),
            loadout:,
            clock_origin_ms: state.started_ms,
            buildings:,
          ),
          link: joiner,
          ordinal:,
          stamp:,
          writer:,
        )
      #(
        State(
          ..state,
          starting: dict.insert(
            state.starting,
            watch,
            StartingJoin(caller:, place:, player:, buildings:),
          ),
        ),
        Effects([
          OwnEffect(StartUnit(watch:, address:, launch: StartsUnit(launch:))),
        ]),
      )
    }
  }
}

/// The unit of each plot building, each under the next unit id: it is one player's alone,
/// whose `buildings` keeps its id.
fn buildings_made(
  state state: State,
  plugs plugs: List(static_object.Plug),
  now_ms now_ms: Int,
) -> #(State, List(UnitCreatePlug)) {
  let server_time_estimate_start =
    server_clock.server_time(origin_ms: state.started_ms, monotonic_ms: now_ms)
  list.map_fold(plugs, state, fn(state, plug) {
    let #(state, unit_id) = take_unit_id(state)
    #(
      state,
      static_object.plug_create(plug:, unit_id:, server_time_estimate_start:),
    )
  })
}

/// The loadout of the character's class and faction, or why the character cannot
/// be in the map.
fn loadout_of(
  tables tables: table_store.Tables,
  character character: Character,
) -> Result(Loadout, NotJoined) {
  loadout.of(
    tables:,
    class_id: character.class_id,
    faction_id: character.faction_id,
  )
  |> result.replace_error(NoLoadout(
    class_id: character.class_id.value,
    faction_id: character.faction_id,
  ))
}

/// A join the map refuses: an error line naming the character and why, and the
/// answer `NotJoined`. No unit id is taken and nothing is kept.
fn not_joined(
  state state: State,
  caller caller: CallerId,
  joiner joiner: ConnectionId,
  character character: Character,
  reason reason: NotJoined,
) -> #(State, QuietServiceStep(Outgoing)) {
  let character_id = store.character_id_number(character.character_id)
  #(
    state,
    Effects([
      log_error(
        state:,
        about: step.About(
          ..step.no_one,
          connection: Some(joiner),
          character_id: Some(character_id),
        ),
        text: "the character cannot join the map: "
          <> loadout.describe_missing(
          class_id: reason.class_id,
          faction_id: reason.faction_id,
        ),
      ),
      OwnEffect(Reply(caller, NotJoined(reason:))),
    ]),
  )
}

/// The rest of the join, once the player is built with its unit and its
/// watch, seeing nothing: its sight, its registration, its watch and its answer, in that
/// order, then the sends of the pairs it makes.
fn joined_with(
  state state: State,
  caller caller: CallerId,
  place place: Place,
  now_ms now_ms: Int,
  player player: Player,
  buildings buildings: List(UnitCreatePlug),
) -> #(State, QuietServiceStep(Outgoing)) {
  let unit = player.unit
  let watch = player.watch
  let address = player.address
  let in_sight =
    list.filter(others_of(state:, address:), fn(other) {
      sight.sees(place, player_unit.place({ other.1 }.unit))
    })
  let #(state, sights) =
    list.map_fold(in_sight, state, fn(state, other) {
      let #(state, joiner_sight) = issued(state:)
      let #(state, other_sight) = issued(state:)
      #(state, #(other, joiner_sight, other_sight))
    })
  let players =
    list.fold(sights, state.players, fn(players, sight) {
      let #(other, _, other_sight) = sight
      dict.insert(
        players,
        other.0,
        Player(
          ..other.1,
          sees: dict.insert(
            { other.1 }.sees,
            address,
            sight_begun(generation: other_sight),
          ),
        ),
      )
    })
  let sees =
    list.map(sights, fn(sight) {
      #(sight.0.0, sight_begun(generation: sight.1))
    })
    |> dict.from_list
  let pairs =
    list.flat_map(sights, fn(sight) {
      let #(other, joiner_sight, other_sight) = sight
      comes_into_sight(
        newcomer: #(address, player),
        other:,
        newcomer_sight: joiner_sight,
        other_sight:,
      )
    })
  let #(seen, objects) = world_in_sight(state:, place:, hidden: player.hidden)
  let #(state, object_effects) =
    objects_decided(
      state:,
      to: #(address, player),
      was: set.new(),
      now: objects,
      now_ms:,
    )
  let #(state, spawn_effects) =
    spawns_decided(state:, address:, was: set.new(), now: seen, now_ms:)
  #(
    State(
      ..state,
      players: dict.insert(
        players,
        address,
        Player(..player, sees:, seen:, objects:),
      ),
      watches: dict.insert(state.watches, watch, address),
    ),
    Effects(
      list.flatten([
        [
          OwnEffect(Reply(caller, answer(state:, unit:, address:, buildings:))),
        ],
        object_effects,
        pairs,
        spawn_effects,
      ]),
    ),
  )
}

/// The send that tells the player `to` that the player `by` sees it.
fn watched(
  to to: #(UnitAddress, Player),
  by by: #(UnitAddress, Player),
  generation generation: Generation,
) -> Effect(ServiceEffect(Outgoing)) {
  notify(
    to:,
    notice: SeenBy(
      by: by.0,
      unit_id: player_unit.unit_id(unit: { by.1 }.unit),
      generation:,
    ),
  )
}

/// The send that tells the player `to` that the player of the unit `by` no
/// longer sees it.
fn unwatched(
  to to: #(UnitAddress, Player),
  by by: UnitAddress,
  generation generation: Generation,
) -> Effect(ServiceEffect(Outgoing)) {
  notify(to:, notice: UnseenBy(by:, generation:))
}

/// The sends of a pair that comes into sight, in one step: each of the two is
/// told the other sees it. A joiner and a mover are the newcomer.
fn comes_into_sight(
  newcomer newcomer: #(UnitAddress, Player),
  other other: #(UnitAddress, Player),
  newcomer_sight newcomer_sight: Generation,
  other_sight other_sight: Generation,
) -> List(Effect(ServiceEffect(Outgoing))) {
  [
    watched(to: other, by: newcomer, generation: newcomer_sight),
    watched(to: newcomer, by: other, generation: other_sight),
  ]
}

/// The sends that tell the player `viewer` that the unit of the player `owner` is out of
/// its sight from the generation `relation` holds, whether or not the viewer took the
/// owner's snapshot of it, after the removal of each of the owner's bots, in unit id order.
fn player_unseen(
  viewer viewer: UnitAddress,
  relation relation: Relation,
  owner owner: Player,
) -> List(Effect(ServiceEffect(Outgoing))) {
  let bots =
    set.to_list(owner.owned)
    |> list.sort(int.compare)
    |> list.map(fn(unit_id) {
      news_relayed(
        to: viewer,
        news: unit_news.PeerNews(unit_id:, news: unit_news.Removed),
      )
    })
  list.append(bots, [
    OwnEffect(Send(
      to: Unit(viewer),
      message: Noticed(notice: PlayerUnseen(
        unit_id: player_unit.unit_id(unit: owner.unit),
        generation: relation.generation,
      )),
    )),
  ])
}

/// The sends of a pair that leaves sight, in one step: each of the two is told the other's
/// unit is unseen (`PlayerUnseen`) and then that the other no longer sees it (`UnseenBy`),
/// each from the sight that ended. The viewer's end comes first so that its connection
/// still holds the other as one of its viewers when it ends what the other put on it.
fn goes_out_of_sight(
  first first: #(UnitAddress, Player),
  second second: #(UnitAddress, Player),
  first_sight first_sight: Relation,
  second_sight second_sight: Relation,
) -> List(Effect(ServiceEffect(Outgoing))) {
  list.flatten([
    player_unseen(viewer: first.0, relation: first_sight, owner: second.1),
    [unwatched(to: first, by: second.0, generation: second_sight.generation)],
    player_unseen(viewer: second.0, relation: second_sight, owner: first.1),
    [unwatched(to: second, by: first.0, generation: first_sight.generation)],
  ])
}

/// The two sights of a pair that sees each other: what the first sees of the second, and
/// what the second sees of the first. The relation is symmetric, so a pair in one player's
/// `sees` is in the other's.
fn sights_of_pair(
  first first: Player,
  second second: Player,
  first_address first_address: UnitAddress,
  second_address second_address: UnitAddress,
) -> #(Relation, Relation) {
  let assert Ok(first_sight) = dict.get(first.sees, second_address)
    as "a pair that sees each other is in both players' sees"
  let assert Ok(second_sight) = dict.get(second.sees, first_address)
    as "a pair that sees each other is in both players' sees"
  #(first_sight, second_sight)
}

/// The answer to a join: the unit as message 0x262's record in the map's
/// realm, the address the map issued for the join, the map's incarnation, the origin
/// of its clock and the units of the plot's buildings.
fn answer(
  state state: State,
  unit unit: PlayerUnit,
  address address: UnitAddress,
  buildings buildings: List(UnitCreatePlug),
) -> Outgoing {
  Joined(
    unit: player_unit.create(unit:, realm_id: state.settings.realm_id),
    loadout: player_unit.loadout(unit:),
    address:,
    incarnation: state.settings.incarnation,
    clock_origin_ms: state.started_ms,
    buildings:,
  )
}

/// The end of a player's connection: its player is removed, as a leave removes
/// it, and each player who saw it is sent `UnseenBy`, `PlayerUnseen` and `Gone`, since the
/// connection that ended sent their clients nothing. A watch that names no
/// player is a bug: an error log line, and nothing changes.
fn ended(
  state state: State,
  watch watch: WatchId,
  now_ms now_ms: Int,
) -> #(State, QuietServiceStep(Outgoing)) {
  case dict.get(state.watches, watch) {
    Ok(address) ->
      case dict.get(state.players, address) {
        Ok(player) -> {
          let #(state, told) =
            without(state:, address:, player:, why: Ended, now_ms:)
          #(state, Effects(told))
        }
        Error(Nil) -> no_player_for_watch(state)
      }
    Error(Nil) -> no_player_for_watch(state)
  }
}

fn no_player_for_watch(state: State) -> #(State, QuietServiceStep(Outgoing)) {
  #(
    state,
    Effects([
      log_error(
        state:,
        about: step.no_one,
        text: "a watch ended that names no player of the map",
      ),
    ]),
  )
}

/// The map with the unit's player and its watch removed, its address unregistered (the
/// first effect, so no send after it reaches the removed unit) and, for a leave, unwatched,
/// the player out of the `sees` of each player who saw it, and each of them sent `UnseenBy`
/// of its address. When the connection ended, every player in the map is sent `Gone`
/// of its unit, those who saw it as well as those who no longer do: the
/// connection that ended sent nobody a 0x355, and a player that stopped seeing it
/// a moment before may not have taken the notice that would have had it sent
/// (an end saves the place first), so its client may still show the unit. A
/// connection that does not show the unit ignores it.
fn without(
  state state: State,
  address address: UnitAddress,
  player player: Player,
  why why: Removal,
  now_ms now_ms: Int,
) -> #(State, List(Effect(ServiceEffect(Outgoing)))) {
  // Stepped before the player is taken out: the onlookers of its duel are those who still
  // see both, and they are told before its unit is removed from their clients.
  let #(state, duel_effects) =
    duel_step(state:, input: duel.Left(player: address), now_ms:)
  let #(state, soldier_effects) =
    soldier_step(state:, input: soldier.Left(player: address), now_ms:)
  let others = others_of(state:, address:)
  let viewers =
    list.filter_map(others, fn(other) {
      dict.get(player.sees, other.0)
      |> result.map(fn(sight) { #(other, sight) })
    })
  let players =
    list.fold(viewers, dict.delete(state.players, address), fn(players, v) {
      let #(viewer, _) = v
      dict.insert(
        players,
        viewer.0,
        Player(..viewer.1, sees: dict.delete({ viewer.1 }.sees, address)),
      )
    })
  let #(state, spawn_effects) =
    spawns_decided(state:, address:, was: player.seen, now: set.new(), now_ms:)
  let state = State(..state, players:)
  let #(state, chair_effects) = chairs_freed_of(state:, address:)
  // The props of a plot stay while any player is on it; the last one's leave takes them all
  // and forgets what the owner took away. With nobody left there is nobody to tell.
  let #(state, prop_effects) = case dict.is_empty(players) {
    True -> {
      let #(state, effects) =
        props_removed(state:, now_ms:, gone: dict.to_list(state.props))
      #(
        State(
          ..state,
          copy: dungeon_copy.emptied(copy: state.copy, now_ms:),
          gone_props: set.new(),
          house: map_answer.SameHouse,
        ),
        effects,
      )
    }
    False -> #(state, [])
  }
  let #(state, event_effects) =
    events_step(
      state:,
      input: public_event.Removed(player: address, why:),
      now_ms:,
    )
  // What each player that saw the unit's player is told of the end: the owner's
  // notice that the unit no longer sees it, and the viewer's that the unit is unseen.
  let sights_ended = fn(other: #(UnitAddress, Player)) {
    case dict.get(player.sees, other.0), dict.get({ other.1 }.sees, address) {
      Ok(own_sight), Ok(other_sight) ->
        list.append(
          player_unseen(viewer: other.0, relation: other_sight, owner: player),
          [unwatched(to: other, by: address, generation: own_sight.generation)],
        )
      Ok(_), Error(Nil) | Error(Nil), Ok(_) | Error(Nil), Error(Nil) -> []
    }
  }
  #(
    State(..state, watches: dict.delete(state.watches, player.watch)),
    list.flatten([
      // What a player is told of an event it leaves goes before `Left`.
      event_effects,
      duel_effects,
      soldier_effects,
      case why {
        Camped -> [
          OwnEffect(Send(to: Unit(address), message: Left)),
          Unwatch(watch: player.watch),
        ]
        Ended -> []
      },
      list.append(
        case why {
          Camped -> list.flat_map(others, sights_ended)
          Ended ->
            list.flat_map(others, fn(other) {
              list.append(sights_ended(other), [
                notify(
                  to: other,
                  notice: Gone(unit_id: player_unit.unit_id(unit: player.unit)),
                ),
              ])
            })
        },
        list.flatten([
          spawn_effects,
          caster_gone_sends(state:, address: player.address),
          chair_effects,
          prop_effects,
        ]),
      ),
    ]),
  )
}

/// The `CasterGone` of the unit for each running creature (live, retiring,
/// respawning or releasing: the states `running` admits), in spawn order: the removal's
/// last sends, after the `Unseen`s of `spawns_decided`. A spawn with no creature (waiting
/// for its restart, failed) is sent nothing.
fn caster_gone_sends(
  state state: State,
  address address: UnitAddress,
) -> List(Effect(ServiceEffect(Outgoing))) {
  dict.keys(state.spawns)
  |> list.sort(spawn_id.compare)
  |> list.filter_map(fn(spawn) {
    use spawn_state <- result.try(dict.get(state.spawns, spawn))
    use #(unit_id, life) <- result.map(running_creature(spawn_state:))
    tell_creature(state:, unit_id:, life:, message: CasterGone(by: address))
  })
}

/// The players other than the unit's, in the order the map's table
/// gives them: a step's sends are in that order, which a test of a few players
/// can name, and no sort is made on each move.
fn others_of(
  state state: State,
  address address: UnitAddress,
) -> List(#(UnitAddress, Player)) {
  dict.to_list(state.players)
  |> list.filter(fn(entry) { entry.0 != address })
}

/// A send to the unit of a player in the map: the notice.
fn notify(
  to player: #(UnitAddress, Player),
  notice notice: Notice,
) -> Effect(ServiceEffect(Outgoing)) {
  notice_to(address: player.0, notice:)
}

/// A send of the notice to the unit at `address`, a player of the map or not.
fn notice_to(
  address address: UnitAddress,
  notice notice: Notice,
) -> Effect(ServiceEffect(Outgoing)) {
  OwnEffect(Send(to: Unit(address), message: Noticed(notice:)))
}

/// An error line about the map, and what `about` adds.
fn log_error(
  state state: State,
  about about: step.About,
  text text: String,
) -> Effect(ServiceEffect(Outgoing)) {
  log_line(state:, level: LogError, about:, text:)
}

/// An info line about the map, and what `about` adds.
fn log_info(
  state state: State,
  about about: step.About,
  text text: String,
) -> Effect(ServiceEffect(Outgoing)) {
  log_line(state:, level: LogInfo, about:, text:)
}

fn log_line(
  state state: State,
  level level: step.LogLevel,
  about about: step.About,
  text text: String,
) -> Effect(ServiceEffect(Outgoing)) {
  Log(LogLine(
    level:,
    text:,
    about: step.About(..about, map: Some(state.settings.map)),
  ))
}
