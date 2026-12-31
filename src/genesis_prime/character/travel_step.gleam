//// The character's moves between places: a move, a recall, a leave of the map, flights, fares
//// and the bind point. A paid flight or shuttle arrives at once.
////
//// ```
////   Bind(from, bind_point_id) ─▶ the id the character holds: nothing; any other: Ask(Binding)
////        (one store request fenced by the login's epoch and save number); its answer: BindSaved
////        ─▶ the id is the character's and one 0x016D tells the client (`opcode.0x16d`);
////        BindNotHeld and BindRefused ─▶ a log line and no frame
//// ```

import genesis_prime/character/ability/ability_book_frame
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{
  type Out, AskMap, CancelsStayTimers, Joins, Log, ToLink, ToUnit,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/chat_step
import genesis_prime/character/flight_purchase
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/group/group
import genesis_prime/character/group/group_step
import genesis_prime/character/item/currency
import genesis_prime/character/loot_holder
import genesis_prime/character/message as character_message
import genesis_prime/character/residence/decor
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/plot_exit
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/skyplot_property
import genesis_prime/character/residence/visit
import genesis_prime/character/residence/visit_step
import genesis_prime/character/taxi_unlock
import genesis_prime/character/trade/trade
import genesis_prime/character/trade/trade_step
import genesis_prime/character/who_list
import genesis_prime/character/who_step
import genesis_prime/data/message/cast_result
import genesis_prime/data/message/flight_purchase_request.{
  type FlightPurchaseRequest,
}
import genesis_prime/data/message/recall_action.{type RecallAction}
import genesis_prime/data/table/id.{Faction2Id}
import genesis_prime/data/world/dungeon
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/map_id.{type MapId, MapId}
import genesis_prime/platform/step/step.{type Now, LogError, LogInfo, LogWarning}
import genesis_prime/platform/store/store
import genesis_prime/shared/creature/spawn
import genesis_prime/shared/flight/flight_book
import genesis_prime/shared/spell/cast_refusal
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result
import gleam/string

/// The map's answer to an ask of travel's (`character_ask.TravelMapReading`).
pub fn map_answered(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  reading reading: character_ask.TravelMapReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadLeft | character_ask.NoMapHolds ->
      left_answered(state:, rules:)
    character_ask.ReadSummoned(..) -> #(state, [])
    character_ask.ReadNotSummoned(reason:) ->
      not_summoned(state:, text: not_summoned_text(reason:))
    character_ask.NotAnswered(text:) -> not_summoned(state:, text:)
  }
}

/// The answer to an ask of this feature (`character_ask.TravelReading`).
pub fn answered(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  reading reading: character_ask.TravelReading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadPayingFare(fare:, for:, answer:) ->
      fare_paid_answered(state:, fare:, for:, answer:)
    character_ask.ReadSavingTaxiNode(node_id:, seq:, answer:) ->
      taxi_node_answered(state:, node_id:, seq:, answer:)
    character_ask.ReadBinding(bind_point_id:, answer:) ->
      bind_answered(state:, bind_point_id:, answer:)
  }
}

/// The unit's move, with the entrance of the match's copy the player stands in replaced by
/// where the player stood before the match. Every way out of a dungeon asks for a move to
/// that entrance (`dungeon.return_place`); a move to any other place goes where it asks. The
/// way out is told by its place alone, so a dungeon the finder queues needs one entrance for
/// each faction, as all of them have: of several, the unit may name another than this reads.
fn way_out(
  state state: State,
  rules rules: Rules,
  move move: character_message.Move,
) -> character_message.Move {
  let back = {
    use map <- result.try(option.to_result(state.group.stands, Nil))
    use back <- result.try(group.way_back_from(group: state.group, map:))
    use built <- result.try(dungeon.by_world(
      tables: rules.tables,
      world_id: map.world_id,
    ))
    use entrance <- result.try(dungeon.return_place(
      tables: rules.tables,
      dungeon: built,
      faction: Faction2Id(state.loaded.faction_id),
      kept: state.saves.return_place,
    ))
    case move.place == entrance {
      True -> Ok(back.place)
      False -> Error(Nil)
    }
  }
  character_message.Move(..move, place: result.unwrap(back, move.place))
}

/// A move the unit asked for: a paused character hands it back whole to the unit, which sends
/// it again; one of a player already leaving its map is dropped, so the first move wins; any
/// other takes the player out of the map to enter at the move's place (`map_change_taken`).
fn move_taken(
  state state: State,
  move move: character_message.Move,
) -> #(State, List(Out)) {
  case state.paused, state.leaving, character.camp_held(state.retry) {
    True, _, _ -> #(state, [
      ToUnit(unit_message.DepartureHeld(from: state.address, move:)),
    ])
    False, Some(_), _ -> #(state, [
      Log(level: LogInfo, text: "a move of a player already leaving its map"),
    ])
    False, None, True -> #(state, [
      Log(level: LogInfo, text: "a move of a player who camps"),
    ])
    False, None, False ->
      map_change_taken(
        state:,
        place: move.place,
        health: move.health,
        told: move.told,
        kind: move.kind,
      )
  }
}

/// The move the server itself orders, to `place` with the health the player has.
fn ordered_to(
  state state: State,
  place place: Place,
  health health: Int,
  kind kind: character_message.MoveKind,
) -> #(State, List(Out)) {
  move_taken(
    state:,
    move: character_message.Move(
      place:,
      health: Some(health),
      told: None,
      kind:,
    ),
  )
}

/// The unit ran a recall cast out (`opcode.0x831`, the Stuck window's buttons), from the map
/// `map`. The bind recall (1) moves a living player who holds a bind point to its bind place
/// with the health it has; with no bind point held the client's own window offers no such button
/// (`Stuck.lua:66`), so the go is logged and moves nobody. The press of this window does not
/// read the unit's `bind_held` (the Recall frame's press does, `press.ability_at`), so a client
/// that sends the bind press with no bind point still runs the cast before this refusal. The
/// house recall (2) moves a living residence owner to the Skyplot's entry place with the health
/// it has, into the map of their residence (`residence_map.go_outcome`, as a `!go` to that
/// place). An owner already in their own instance is moved nobody and the go is logged at info,
/// and a player who holds no residence is moved nobody and the go is logged as a warning, since
/// the window offers the button to an owner only (`Stuck.lua:71`): both are marked server
/// guesses, because the client's tables name no effect for a press there. The dead are refused
/// the bind and house recalls and allowed the death recall: a marked server guess, because
/// Spell4Conditions 19 (mask 224) has no dead bit. The death recall moves nobody: its effect
/// (Spell4Effects type 130) is not built, and the cast rule refuses its press, so none starts a
/// cast. An action the client never sends has been refused by the cast rule.
pub fn recall_taken(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  action action: RecallAction,
  source source: character_message.RecallSource,
  health health: Int,
  alive alive: Bool,
  map map: MapId,
  from from: Place,
) -> #(State, List(Out)) {
  let refused = fn(text) { #(state, [Log(level: LogWarning, text:)]) }
  case action {
    recall_action.RecallBind ->
      case
        state.bind_point_id,
        dict.get(rules.bind_places, state.bind_point_id)
      {
        0, _ ->
          refused("a bind recall was refused: the player holds no bind point")
        _, _ if !alive ->
          refused("a bind recall was refused: the player is dead")
        id, Error(Nil) ->
          refused(
            "a bind recall was refused: the bind point "
            <> int.to_string(id)
            <> " has no bind place",
          )
        _, Ok(place) ->
          ordered_to(state:, place:, health:, kind: character_message.Ordered)
      }
    recall_action.RecallHouse -> {
      let entry = skyplot_property.skyplot(tables: rules.tables).entry
      case
        alive,
        residence_map.go_outcome(
          tables: rules.tables,
          current: map,
          place: entry,
          residence: state.residence,
          character_id: state.character_id,
        )
      {
        False, _ -> refused("a house recall was refused: the player is dead")
        True, residence_map.Refused ->
          case source {
            character_message.Pressed ->
              refused(
                "a house recall was refused: the player holds no residence",
              )
            character_message.Hologram -> not_a_homeowner_told(state:)
          }
        True, residence_map.Stays -> #(state, [
          Log(
            level: LogInfo,
            text: "a house recall moved nobody: the player is already in its own instance of the Skyplot",
          ),
        ])
        True, residence_map.Leaves -> {
          // Kept before the move, so that a move handed back to the unit keeps it too.
          let saves =
            character.Saves(
              ..state.saves,
              return_place: plot_exit.kept(
                held: state.saves.return_place,
                from:,
              ),
            )
          to_plots(
            state: State(..state, saves:),
            rules:,
            health:,
            kind: character_message.ToHome,
          )
        }
      }
    }
    recall_action.RecallDeath ->
      refused(
        "a death recall moved nobody: its SupportStuck effect (Spell4Effects type 130) is not built",
      )
    recall_action.Other(number) ->
      refused(
        "a recall of the action "
        <> int.to_string(number)
        <> " moved nobody: the client sends none",
      )
  }
}

/// The unit asked to leave the plot it is on: the player goes where `plot_exit` says, as any
/// move to another place goes, or stays and one line says why.
pub fn leave_plot_taken(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  health health: Int,
  alive alive: Bool,
  map map: MapId,
) -> #(State, List(Out)) {
  case
    plot_exit.destination(
      map:,
      alive:,
      held: state.saves.return_place,
      bind_point_id: state.bind_point_id,
      faction_id: state.loaded.faction_id,
      bind_places: rules.bind_places,
    )
  {
    Error(refusal) -> #(state, [
      Log(
        level: LogWarning,
        text: "a leave of a plot was refused: " <> plot_exit.why(refusal:),
      ),
    ])
    Ok(place) ->
      ordered_to(state:, place:, health:, kind: character_message.Ordered)
  }
}

/// The housing result that tells the player of a hologram use that it is no homeowner: 0x0536
/// with result 5 (`HousingLib.HousingResult.no_home`, HousingResult_Neighbor_PlayerNotAHomeowner),
/// whose empty name makes the client print "You are not a homeowner." The handler reads neither
/// the realm nor the 64-bit id (`opcode.0x536`), so both are 0.
fn not_a_homeowner_told(state state: State) -> #(State, List(Out)) {
  let #(state, written) =
    character_step.writing(state:, frames: [
      decor.result_frame(code: decor.no_home),
    ])
  #(state, [
    Log(level: LogInfo, text: "a hologram use told a player with no home"),
    ..written
  ])
}

/// The unit asked to move to `place` in another world: the character's chat groups are left
/// (`chat.left`), the unit leaves (`ToUnit(Leave)`), and the map is asked to take the player out
/// (`AskMap(Leave, LeavingMap(JoinAt))`). Nothing is saved: the next stay's timer saves the new
/// place. A player already leaving, or one with an ask out, never reaches here: the unit's
/// message waits for the answer (the shell's selective receive) and its leave has begun by then.
pub fn map_change_taken(
  state state: State,
  place place: Place,
  health health: Option(Int),
  told told: Option(String),
  kind kind: character_message.MoveKind,
) -> #(State, List(Out)) {
  // The move says which home's plot the next stay is on: a move the server itself orders keeps
  // the visit only while it stays on the plots (the Holocrypt's).
  let visiting = case kind {
    character_message.ToVisit(home:) -> visit.Entering(home:)
    character_message.ToHome -> visit.NotVisiting
    character_message.Ordered | character_message.Landing ->
      case residence_map.on_a_plot(place:) {
        True -> visit.stayed(visit: state.visiting)
        False -> visit.NotVisiting
      }
  }
  // An end before the next join saves with this map: a visit names the home it goes to, and the
  // way home forgets a visited one. A dungeon's copy stays, since such a save still holds the
  // place in the dungeon.
  let copy = case visiting {
    visit.Entering(home:) | visit.Shown(home:, ..) ->
      Some(MapId(
        world_id: residence_map.skyplot_world_id,
        instance: home.residence.residence_id,
      ))
    visit.NotVisiting ->
      case kind {
        character_message.ToHome ->
          option.then(state.saves.copy, fn(map) {
            case map.world_id == residence_map.skyplot_world_id {
              True -> None
              False -> Some(map)
            }
          })
        character_message.ToVisit(..)
        | character_message.Ordered
        | character_message.Landing -> state.saves.copy
      }
  }
  // A move to another world leaves the dungeon copy the player stands in, which closes the
  // countdown's window before the client changes world.
  let world_id = start_place.world_id(place)
  let #(state, departed) = case state.group.stands {
    Some(map) if map.world_id != world_id ->
      group_step.group_decided(
        state:,
        decided: group.departs(group: state.group),
      )
    Some(_) | None -> #(state, [])
  }
  let #(state, left_behind) = left_behind(state:, unit_told: True)
  // Held after the leave, which is of the old visit.
  let state =
    State(..state, visiting:, saves: character.Saves(..state.saves, copy:))
  let #(state, asked) =
    leave_asked(state:, then: character_ask.JoinAt(place:, health:, told:))
  #(state, list.flatten([departed, left_behind, asked]))
}

/// What the character gives up as the stay ends, in the order main's `world_left` gave it: its
/// chat groups, whispers and zone channel (`chat.left`), the drops in its holder, its stay timers,
/// and the unit's own leave (its viewers, casts, strikes and regeneration, the host's
/// `ToUnit(Leave)`), which a unit that has ended is not told (`unit_told`).
pub fn left_behind(
  state state: State,
  unit_told unit_told: Bool,
) -> #(State, List(Out)) {
  let #(state, chat_outs) =
    chat_step.chat_decided(
      state:,
      chat: state.chat,
      effects: chat.left(state.chat),
    )
  let #(state, trade_outs) =
    trade_step.trade_decided(state:, decided: trade.left(trade: state.trade))
  // A periodic save's wait ends with the stay (its timer is not a stay timer, for an end's wait
  // must outlast a pause and a lost map); an end's or a camp's wait goes on.
  let #(state, cancelled_wait) = character_step.periodic_retry_dropped(state:)
  #(
    State(
      ..state,
      loot_holder: loot_holder.cleared(holder: state.loot_holder),
      props: decor_prop.Away,
      friends: friend_status.left(state.friends),
      account_status: account_status.left(state.account_status),
    ),
    list.flatten([
      visit_step.visitors_group(
        visiting: state.visiting,
        effect: visit.LeavesVisitors,
      ),
      chat_outs,
      trade_outs,
      case unit_told {
        True -> [
          ToUnit(unit_message.Leave(from: state.address)),
          CancelsStayTimers,
        ]
        False -> [CancelsStayTimers]
      },
      cancelled_wait,
    ]),
  )
}

/// The map is asked to take the player out, and the leave is held until its answer and the
/// unit's end have both come.
pub fn leave_asked(
  state state: State,
  then then: character_ask.AfterLeave,
) -> #(State, List(Out)) {
  let kind = character_ask.LeavingMap(then:)
  #(
    State(
      ..state,
      asking: Some(kind),
      leaving: Some(character.Leaving(
        unit: state.unit,
        then:,
        left: False,
        ended: state.unit_ended,
      )),
    ),
    [AskMap(message: map_message.Leave(unit: state.unit), kind:)],
  )
}

/// The map answered the leave (`Left`, not running, or ended): the character holds the leave
/// (`State.leaving`) until the old unit's end, which the host delivers next (`UnitEnded`).
pub fn left_answered(
  state state: State,
  rules rules: Rules,
) -> #(State, List(Out)) {
  case state.leaving {
    Some(leaving) ->
      leave_progressed(
        state:,
        rules:,
        leaving: character.Leaving(..leaving, left: True),
      )
    None -> #(state, [
      Log(level: LogError, text: "the map answered a leave that was not asked"),
    ])
  }
}

/// A leave has had one more of its two answers: it goes on only when it has both.
pub fn leave_progressed(
  state state: State,
  rules rules: Rules,
  leaving leaving: character.Leaving,
) -> #(State, List(Out)) {
  case leaving.left && leaving.ended {
    True ->
      unit_gone(
        state: State(..state, leaving: None),
        rules:,
        then: leaving.then,
      )
    False -> #(State(..state, leaving: Some(leaving)), [])
  }
}

/// The old unit ended after the map's `Left`: the stay's timers are cancelled, the camp takes
/// the player off the who list and ends with `ToSelect` and the map watch dropped, a map change
/// goes on to `Joins`. A claim made again while the leave waited started the timers again, and
/// one that fires where no player is ends the connection, as does one still running when the next
/// entry starts it. The camp also ends the invite to be neighbours held here: `pull` ended the
/// one it found, and a tell on its way then is held after it, with a timer the next invite would
/// meet. An end of the unit before `Left` is answered waits for the answer (the unit's end
/// follows its last message, and the answer comes first); a unit that ends with no leave out is
/// `final`'s unexpected end.
fn unit_gone(
  state state: State,
  rules rules: Rules,
  then then: character_ask.AfterLeave,
) -> #(State, List(Out)) {
  let #(state, outs) = case then {
    character_ask.ToCharacterSelect -> {
      let #(state, uninvited) = friendship_step.neighbour_invite_left(state)
      let #(state, told) =
        who_step.who_decided(
          state:,
          decided: who_list.left(state: state.who, connection: rules.connection),
        )
      let selected =
        ToLink(
          link_message.ToSelect(frames: [character_frame.leave_world_frame()]),
        )
      #(state, list.flatten([uninvited, told, [selected]]))
    }
    character_ask.JoinAt(place:, health:, told:) -> #(state, [
      Joins(place:, health:, told:),
    ])
  }
  #(state, [CancelsStayTimers, ..outs])
}

/// A `!summon` that started no creature: one system line "not summoned: " and the reason, the
/// character's own frame, so it waits for a pending level and is written after the 0x1c2 that
/// answered the `!summon` line. A summon the map started writes nothing: the creature's own
/// 0x262 is the answer.
pub fn not_summoned(
  state state: State,
  text text: String,
) -> #(State, List(Out)) {
  character_step.writing(state:, frames: [
    chat.system_line_frame(text: "not summoned: " <> text),
  ])
}

/// Why the map refused a summon, in words for the player.
pub fn not_summoned_text(reason reason: map_message.NotSummoned) -> String {
  case reason {
    map_message.NoPlayerHere -> "the player is not in the map"
    map_message.CreatureRefused(refusal:) -> spawn.describe_refusal(refusal:)
    map_message.CreatureNotStarted(..) -> "the creature did not start"
  }
}

/// The move to where one arrives on a plot.
pub fn to_plots(
  state state: State,
  rules rules: Rules,
  health health: Int,
  kind kind: character_message.MoveKind,
) -> #(State, List(Out)) {
  let place = skyplot_property.skyplot(tables: rules.tables).entry
  ordered_to(state:, place:, health:, kind:)
}

/// The player's flight purchase or shuttle request, with what its unit read. A player who
/// leaves its map, is paused or camps is refused before the fare (nothing can begin to leave
/// while the store answers, since the character takes nothing else then), as is a request the
/// client would not send, a route with no path or a fare the player cannot pay
/// (`flight_purchase.decide`). A refusal settles the client's intent at once with one line, and a
/// route with no path with the client's 0x0106 too (`flight_purchase.error_code`), the window
/// kept; an accepted request asks the store to set the credits to what is left, and is settled by
/// the answer (`fare_paid_answered`).
pub fn flight_purchased(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  seq seq: Int,
  facts facts: unit_facts.Facts,
  request request: FlightPurchaseRequest,
) -> #(State, List(Out)) {
  let refused = fn(level, text, frames) {
    character_step.answered_intent(
      state:,
      seq:,
      logged: [Log(level:, text:)],
      frames:,
    )
  }
  use <- bool.lazy_guard(
    when: character_step.on_its_way_out(state:),
    return: fn() {
      refused(
        LogInfo,
        "a flight purchase was refused: the player leaves its map, is paused or camps",
        [],
      )
    },
  )
  let credits = currency.credits(currencies: state.currencies)
  case
    flight_purchase.decide(
      tables: rules.tables,
      route_ids: request.route_ids,
      window: state.window,
      player: character_step.standing_of(state:, place: facts.place),
      facts:,
      held: state.taxi_nodes,
      credits:,
      book: flight_book.stored(tables: rules.tables),
    )
  {
    Error(refusal) ->
      refused(
        flight_purchase.log_level(refusal:),
        flight_purchase.describe(refusal:),
        case flight_purchase.error_code(refusal:) {
          Some(code) -> [character_frame.generic_error_frame(code:)]
          None -> []
        },
      )
    Ok(flight_purchase.Ride(route_ids:, fare:, unit_id:, place:)) ->
      character_step.asks_store(
        state:,
        request: store.Items(store.SetCurrency(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          currency_type_id: currency.credits_type,
          held: credits,
          after: credits - fare,
        )),
        kind: character_ask.PayingFare(
          fare:,
          for: character_ask.Flight(
            route_ids:,
            seq:,
            unit_id:,
            place:,
            health: facts.life.saved_health,
          ),
        ),
      )
  }
}

/// The unit ran a rapid transport cast to its last go. The ride (the node's place and the fare)
/// was decided at the press, so the character only checks that the rider lives and holds the
/// fare, then asks the store to set the credits to what is left, fenced by the credits held; the
/// move follows the store's answer (`fare_paid_answered`). A rider who is dead is moved nobody
/// and charged nothing, with one line: the client's checks read nothing of a dead rider, so that
/// refusal is a marked server guess. A rider short of the fare is moved nobody and charged
/// nothing either, and told the result 331 (`ServiceTokens_InsufficentFunds`) of the cast the
/// client numbered `client_cast_id`, the result the client's own press check gives for a fare
/// it counts unaffordable (`0x1403b1f40` case 0x8b, `CanAffordRapidTransport` `0x1404adf20`),
/// with one line. The client checks the credits at the press alone, so credits spent during the
/// cast are caught only at the go. That the unit has already started the transport's one-hour
/// cooldown by then, and keeps it, is a marked server guess.
pub fn rapid_transport_taken(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  ride ride: rapid_transport.Ride,
  client_cast_id client_cast_id: Int,
  spell4_id spell4_id: Int,
  health health: Int,
  alive alive: Bool,
) -> #(State, List(Out)) {
  let credits = currency.credits(currencies: state.currencies)
  let node = int.to_string(ride.node_id)
  case alive, credits >= ride.fare {
    False, _ -> #(state, [
      Log(
        level: LogWarning,
        text: "a rapid transport to the node "
          <> node
          <> " moved nobody: the player is dead",
      ),
    ])
    True, False -> {
      let #(state, told) =
        character_step.writing(state:, frames: [
          cast_refusal.frame(
            client_cast_id:,
            spell4_id:,
            result: cast_result.ServiceTokensInsufficientFunds,
          ),
        ])
      #(
        state,
        list.append(told, [
          Log(
            level: LogInfo,
            text: "a rapid transport to the node "
              <> node
              <> " moved nobody: the player holds "
              <> int.to_string(credits)
              <> " credits, short of the fare of "
              <> int.to_string(ride.fare),
          ),
        ]),
      )
    }
    True, True ->
      character_step.asks_store(
        state:,
        request: store.Items(store.SetCurrency(
          account_id: rules.account_id,
          character_id: state.character_id,
          session_epoch: state.saves.session_epoch,
          currency_type_id: currency.credits_type,
          held: credits,
          after: credits - ride.fare,
        )),
        kind: character_ask.PayingFare(
          fare: ride.fare,
          for: character_ask.RapidTransport(place: ride.place, health:),
        ),
      )
  }
}

/// The store answered the set of the credits for a fare: the total the answer holds is written
/// to the client and the player is moved to the fare's place, or the failure is logged once, the
/// credits kept and nobody moved. A flight's intent is settled on both, with the total and the
/// 0x0237 that closes the window before the move; the client sends no end of its own for it
/// (`opcode.0x237`). A player who died while the store answered is moved with the health it had
/// at the request or the go.
pub fn fare_paid_answered(
  state state: State,
  fare fare: Int,
  for for: character_ask.FareFor,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  let what = case for {
    character_ask.Flight(route_ids:, ..) ->
      "the payment of the flight fare of "
      <> int.to_string(fare)
      <> " for the routes "
      <> string.join(list.map(route_ids, int.to_string), ", ")
    character_ask.RapidTransport(..) ->
      "the payment of the rapid transport fare of " <> int.to_string(fare)
  }
  case answer {
    store.CurrencySet(amount:) -> {
      let state =
        State(
          ..state,
          currencies: currency.with_amount(
            currencies: state.currencies,
            currency_type_id: currency.credits_type,
            total: amount,
          ),
        )
      let total =
        currency.changed_frame(
          currency_type_id: currency.credits_type,
          total: amount,
        )
      let #(#(state, told), place, health) = case for {
        character_ask.Flight(seq:, unit_id:, place:, health:, ..) -> #(
          character_step.answered_intent(
            state: State(..state, window: None),
            seq:,
            logged: [],
            frames: [total, character_frame.interaction_ended_frame(unit_id:)],
          ),
          place,
          health,
        )
        character_ask.RapidTransport(place:, health:) -> #(
          character_step.writing(state:, frames: [total]),
          place,
          health,
        )
      }
      let #(state, moved) =
        ordered_to(state:, place:, health:, kind: character_message.Ordered)
      #(state, list.append(told, moved))
    }
    store.ItemsNotSaved as answer
    | store.SaveRefused(..) as answer
    | store.ItemsSaved as answer
    | store.ItemMade(..) as answer
    | store.StacksMade(..) as answer
    | store.Bought(..) as answer
    | store.Sold(..) as answer
    | store.TurnedIn(..) as answer
    | store.DailyLoginClaimed(..) as answer
    | store.RewardTrackClaimed(..) as answer
    | store.RewardTrackAlreadyClaimed(..) as answer
    | store.DailyLoginAlreadyClaimed(..) as answer -> {
      let #(state, missed) =
        character_step.currency_set_missed(state:, what:, answer:)
      case for {
        character_ask.Flight(seq:, ..) ->
          character_step.answered_intent(
            state:,
            seq:,
            logged: missed,
            frames: [],
          )
        character_ask.RapidTransport(..) -> #(state, missed)
      }
    }
  }
}

/// What a saved flight path node does: the node joins the character's set and the client is
/// told in one 0x0186, which rides in the settled intent. A node another save already stored
/// does the same, as the client was not told. A character another login holds, or a node the
/// database refused, changes nothing and tells nothing, and play goes on.
pub fn taxi_node_answered(
  state state: State,
  node_id node_id: Int,
  seq seq: Int,
  answer answer: store.TaxiNodesAnswer,
) -> #(State, List(Out)) {
  let named = "the unlock of the flight path node " <> int.to_string(node_id)
  let told = fn(logs) {
    character_step.intent_settled(
      state: State(
        ..state,
        taxi_nodes: taxi_unlock.added(nodes: state.taxi_nodes, node_id:),
      ),
      seq:,
      before: logs,
      frames: [taxi_unlock.unlocked_frame(node_id:)],
      told: character_step.quiet,
      copied: [],
    )
  }
  let nothing_told = fn(log) {
    character_step.intent_settled(
      state:,
      seq:,
      before: [log],
      frames: [],
      told: character_step.quiet,
      copied: [],
    )
  }
  case answer {
    store.TaxiNodeSaved -> told([])
    store.TaxiNodeAlreadyStored ->
      told([
        character_step.already_stored_log(
          named:,
          earlier: "an earlier save whose answer was not seen wrote it",
        ),
      ])
    store.TaxiNodeNotHeld ->
      nothing_told(character_step.not_held_log(named:, holder: "a later login"))
    store.TaxiNodeRefused(constraint:) ->
      nothing_told(character_step.refused_log(
        named:,
        constraint:,
        undone: "saved",
      ))
  }
}

/// The unit bound the player at the bind point `bind_point_id`: the id the character holds is
/// already its own, and the client never offers it (`interaction.kind_4.offer`), so it asks
/// nothing and writes nothing; any other is saved by the store first, in the next save number of
/// the login's epoch, and told on its answer (`bind_answered`).
pub fn bind_taken(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  bind_point_id bind_point_id: Int,
) -> #(State, List(Out)) {
  use <- bool.guard(
    when: bind_point_id == state.bind_point_id,
    return: #(state, []),
  )
  let #(saves, save_sequence) = character.next_save(saves: state.saves)
  character_step.asks_store(
    state: State(..state, saves:),
    request: store.Bind(store.SaveBindPoint(
      account_id: rules.account_id,
      character_id: state.character_id,
      session_epoch: state.saves.session_epoch,
      save_sequence:,
      bind_point_id:,
    )),
    kind: character_ask.Binding(bind_point_id:),
  )
}

/// The store answered a bind: a saved id is the character's and the client is told it in 0x016D
/// (`opcode.0x16d`). A character a later login or a newer save holds, or an id the database
/// refused, changes nothing and tells nothing, and play goes on.
pub fn bind_answered(
  state state: State,
  bind_point_id bind_point_id: Int,
  answer answer: store.BindAnswer,
) -> #(State, List(Out)) {
  let named = "the bind point " <> int.to_string(bind_point_id)
  case answer {
    store.BindSaved -> {
      let #(state, written) =
        character_step.writing(state: State(..state, bind_point_id:), frames: [
          character_frame.bind_point_frame(bind_point_id:),
          ability_book_frame.recall_item_repeated(),
        ])
      #(state, [ToUnit(unit_message.BindHeld(from: state.address)), ..written])
    }
    store.BindNotHeld -> #(state, [
      character_step.not_held_log(
        named: "the bind at " <> named,
        holder: "a later login or a newer save",
      ),
    ])
    store.BindRefused(constraint:) -> #(state, [
      character_step.refused_log(named:, constraint:, undone: "bound"),
    ])
  }
}

/// The unit's move to another map.
pub fn map_changed(
  state state: State,
  rules rules: Rules,
  now _now: Now,
  move move: character_message.Move,
) -> #(State, List(Out)) {
  move_taken(state:, move: way_out(state:, rules:, move:))
}
