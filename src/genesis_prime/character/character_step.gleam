//// What the character's features share: the ask of the store, the settling of a client's intent,
//// the order of a step's outs, the frames held behind a pending level, the copies for the unit
//// and what the player's own checks read.

import genesis_prime/character/ability/limited_action_set
import genesis_prime/character/achievement_earn
import genesis_prime/character/barrier.{type Release, type Wait, Settled, Wait}
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_frame
import genesis_prime/character/character_out.{
  type Out, Ask, CancelsSaveRetry, Draw, Ends, Invited, Log, MovesDeadline,
  OfQuests, ToLink, ToUnit,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friendship
import genesis_prime/character/guild/guild
import genesis_prime/character/item/equip_requirement
import genesis_prime/character/item/inventory
import genesis_prime/character/item/wearer
import genesis_prime/character/message as character_message
import genesis_prime/character/payment
import genesis_prime/character/quest/quest
import genesis_prime/character/trade/trade
import genesis_prime/character/vendor/vendor_trade
import genesis_prime/data/message/item_place.{type ItemPlace}
import genesis_prime/data/world/start_place
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/socket/frame.{type Frame}
import genesis_prime/platform/step/step.{
  type LogLevel, type Now, LogDebug, LogError, LogWarning,
}
import genesis_prime/platform/store/store
import genesis_prime/shared/deadline_timer.{type DeadlineTimer}
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/item/bank_place
import genesis_prime/shared/item/item_lookup
import genesis_prime/shared/item/reward_property
import genesis_prime/shared/player/account_entitlement
import genesis_prime/shared/player/after_save
import genesis_prime/shared/quest/prerequisite.{Factions}
import genesis_prime/shared/unit/copy.{GuildChanged, QuestsChanged}
import genesis_prime/shared/unit/interaction_player
import genesis_prime/shared/unit/player_faction
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/dict.{type Dict}
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/set

/// What tells the character this name a tell that awaits no answer
/// (`friend_invite.told_by_name`).
pub fn name_told(name name: String, tell tell: friend_tell.Tell) -> List(Out) {
  list.map(friend_invite.told_by_name(name:, tell:), fn(effect) {
    Invited(effect:)
  })
}

/// Whether an end's save is held: asked, or waiting to be asked again. Nothing else saves the
/// place then, for a save of any other kind takes a higher number and supersedes the request
/// the end's notice waits for.
pub fn end_save_held(state state: State) -> Bool {
  case state.retry {
    Some(character.Retry(then: after_save.Leaving(..), ..)) -> True
    Some(_) | None -> False
  }
}

/// A periodic save waiting to be asked again is dropped with its timer; an end's is kept, for
/// its notice waits for it, and a camp's, for the player leaves after it.
pub fn periodic_retry_dropped(state state: State) -> #(State, List(Out)) {
  case state.retry, save_held(state:) {
    Some(_), False -> #(State(..state, retry: None), [CancelsSaveRetry])
    Some(_), True | None, _ -> #(state, [])
  }
}

/// Whether an end's or a camp's save is held: it outlasts a pause, a lost map and the stay's end.
pub fn save_held(state state: State) -> Bool {
  end_save_held(state:) || character.camp_held(state.retry)
}

/// What a log says when a report would be saved while an end's or a camp's save is held.
pub const held_save_line =
  "a save is held, so no other save is made and the held one is the one waited for"

/// Whether the player is between two maps, so no move can be made now.
pub fn between_maps(state: State) -> Bool {
  state.paused || option.is_some(state.leaving) || state.unit_ended
}

/// The guid of the stack held at the place, when one is.
pub fn guid_at(state state: State, place place: ItemPlace) -> List(Int) {
  case item_lookup.held_at(items: state.items, place:) {
    Ok(item) -> [item.item_guid]
    Error(Nil) -> []
  }
}

/// `taken` unless a stack the message names, by its guid or its place, is offered in the open
/// trade: the client starts no change of such a stack (`0x1403ad100`, `0x1403c1360`), so the
/// server refuses it as busy.
pub fn unless_offered(
  state state: State,
  guids guids: List(Int),
  refused refused: fn(Int) -> #(State, List(Out)),
  taken taken: fn() -> #(State, List(Out)),
) -> #(State, List(Out)) {
  let offered = trade.offered(trade: state.trade, items: state.items)
  case list.find(guids, set.contains(offered, _)) {
    Ok(guid) -> refused(guid)
    Error(Nil) -> taken()
  }
}

/// The item error of a stack that is offered in the open trade.
pub fn busy_frame(guid: Int) -> Frame {
  inventory.failed(guid:, code: inventory.player_busy)
}

/// The characters this one ignores.
pub fn ignored_characters(state state: State) -> List(Int) {
  friendship.others(held: state.friendships, such_as: friendship.is_ignored)
}

pub fn dropped(state state: State, what what: String) -> #(State, List(Out)) {
  unwanted(
    state:,
    text: what
      <> " was dropped: it is not from the unit the character is attached to",
  )
}

/// What the barrier let go, as messages for the link: the frames, then the `Settled`.
pub fn released(release release: Release) -> List(Out) {
  let frames = case release.frames {
    [] -> []
    held -> [ToLink(link_message.Frames(frames: held))]
  }
  let settled = case release.settled {
    Some(Settled(seq:, frames:)) -> [
      ToLink(link_message.Settled(seq:, frames:)),
    ]
    None -> []
  }
  list.append(frames, settled)
}

/// An intent answered with these frames, with nobody moved.
pub fn answered_intent(
  state state: State,
  seq seq: Int,
  logged logged: List(Out),
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  intent_settled(state:, seq:, before: logged, frames:, told: quiet, copied: [])
}

/// The line of a read of a home the store gave no answer to.
pub fn unanswered_logged(answer answer: Option(store.HomeAnswer)) -> List(Out) {
  case answer {
    Some(_) -> []
    None -> [
      Log(level: LogWarning, text: "the store gave no answer about a home"),
    ]
  }
}

/// A tell of the character for its map, which its unit passes on as it is.
pub fn tells_map(
  state state: State,
  told told: map_message.CharacterTold,
) -> Out {
  ToUnit(unit_message.TellMap(from: state.address, told:))
}

/// What a decision about the quest log made: the frames it tells the client (the progress and
/// state, then the buttons), the moves of the quest deadline timer, and the units a use took out
/// of sight, in order.
pub type Told {
  Told(frames: List(Frame), moves: List(DeadlineTimer), released: List(Int))
}

pub const quiet = Told(frames: [], moves: [], released: [])

/// `second` after `first`.
pub fn then_told(first first: Told, second second: Told) -> Told {
  Told(
    frames: list.append(first.frames, second.frames),
    moves: list.append(first.moves, second.moves),
    released: list.append(first.released, second.released),
  )
}

/// What one effect of a rule is to the character: a log line, a frame of the character's own, an
/// out of another kind that the shell carries, or no out.
pub type Sorted(carried) {
  AsLine(level: LogLevel, text: String)
  AsFrame(frame: Frame)
  AsCarried(carried: carried)
  AsNothing
}

/// The effects of a rule sorted by what `by` says each is: the log lines as outs, the frames and
/// the carried ones, each kept in the order the rule made them.
pub fn sorted(
  effects effects: List(effect),
  by by: fn(effect) -> Sorted(carried),
) -> #(List(Out), List(Frame), List(carried)) {
  let #(logs, frames, carried) =
    list.fold(effects, #([], [], []), fn(done, effect) {
      let #(logs, frames, carried) = done
      case by(effect) {
        AsLine(level:, text:) -> #(
          [Log(level:, text:), ..logs],
          frames,
          carried,
        )
        AsFrame(frame:) -> #(logs, [frame, ..frames], carried)
        AsCarried(carried: one) -> #(logs, frames, [one, ..carried])
        AsNothing -> done
      }
    })
  #(list.reverse(logs), list.reverse(frames), list.reverse(carried))
}

/// What a rule decided as outs in the order it made them. A line said on a channel goes to the
/// connections in the channel's group at that moment, so the join of a group must stay before the
/// frame that tells the client of the channel.
pub fn in_order(
  state state: State,
  parts parts: List(Sorted(Out)),
) -> #(State, List(Out)) {
  let #(state, outs) =
    list.map_fold(parts, state, fn(state, part) {
      case part {
        AsLine(level:, text:) -> #(state, [Log(level:, text:)])
        AsFrame(frame:) -> writing(state:, frames: [frame])
        AsCarried(carried:) -> #(state, [carried])
        AsNothing -> #(state, [])
      }
    })
  #(state, list.flatten(outs))
}

/// What the character's own frames are held behind while a level is unapplied: the frames
/// that can go to the link now.
pub fn writing(
  state state: State,
  frames frames: List(Frame),
) -> #(State, List(Out)) {
  case frames {
    [] -> #(state, [])
    _ -> {
      let #(barrier, now) = barrier.own_frames(barrier: state.barrier, frames:)
      #(State(..state, barrier:), case now {
        [] -> []
        written -> [ToLink(link_message.Frames(frames: written))]
      })
    }
  }
}

/// The next revision of the kind of `change` counted, and the copy of it for the unit with the
/// frames `before` for it to write first, with the wait an intent has on it.
pub fn copy_sent(
  state state: State,
  change change: copy.Change,
  before before: List(Frame),
) -> #(State, Out, Wait) {
  let kind = copy.kind_of(change:)
  let #(counted, revision) = barrier.sent(barrier: state.barrier, kind:)
  #(
    State(..state, barrier: counted),
    ToUnit(unit_message.Copy(from: state.address, revision:, change:, before:)),
    Wait(kind:, revision:, before:),
  )
}

/// The unit is copied the guild its nameplate shows, and what its holomark is drawn from: the
/// guild's banner and the character's choice of the marks.
pub fn guild_shown(state state: State) -> #(State, Out) {
  let nameplate = guild.nameplate(state: state.guild)
  let holomark =
    option.map(guild.banner(state: state.guild), fn(banner) {
      copy.Holomark(banner:, choice: state.status.stored.holomark)
    })
  let #(state, out, _) =
    copy_sent(state:, change: GuildChanged(nameplate:, holomark:), before: [])
  #(state, out)
}

/// The unit of a character in a guild or circle is copied it again: a new unit shows none, and
/// a changed choice of the holomark's marks changes what the unit draws. Nothing for one in
/// none.
pub fn guild_reshown(state state: State) -> #(State, List(Out)) {
  case guild.nameplate(state: state.guild) {
    Some(_) -> {
      let #(state, out) = guild_shown(state:)
      #(state, [out])
    }
    None -> #(state, [])
  }
}

/// The moves of the deadline timer, the copy of the quests the unit reads when what it reads
/// changed (with the wait an intent has on it), and the units to take out of sight: the outs
/// that follow the frames.
pub fn tail_outs(
  state state: State,
  told told: Told,
) -> #(State, List(Out), List(Wait)) {
  let moves =
    list.map(told.moves, fn(move) { MovesDeadline(timer: OfQuests, move:) })
  let current =
    character.quests_copy(quests: state.quests, buttons: state.buttons)
  let #(state, copied, waits) = case current != state.sent_quests {
    False -> #(state, [], [])
    True -> {
      let #(state, out, wait) =
        copy_sent(state:, change: QuestsChanged(quests: current), before: [])
      #(State(..state, sent_quests: current), [out], [wait])
    }
  }
  let released =
    list.map(told.released, fn(unit_id) {
      tells_map(state:, told: map_message.Released(unit_id:))
    })
  #(state, list.flatten([moves, copied, released]), waits)
}

/// The outs of something that happened with no client intent behind it: its frames, then the
/// tail.
pub fn event_outs(state state: State, told told: Told) -> #(State, List(Out)) {
  let #(state, written) = writing(state:, frames: told.frames)
  let #(state, tail, _) = tail_outs(state:, told:)
  #(state, list.append(written, tail))
}

/// A client intent decided: `before` are its log lines, `frames` the frames it writes after the
/// unit's burst, and `told` what its log changes made, whose tail goes out first; the intent
/// is settled when the unit applied each copy it sent: the copies `copied` before it and those
/// its log changes made.
pub fn intent_settled(
  state state: State,
  seq seq: Int,
  before before: List(Out),
  frames frames: List(Frame),
  told told: Told,
  copied copied: List(Wait),
) -> #(State, List(Out)) {
  let #(state, tail, waits) = tail_outs(state:, told:)
  let #(barrier, release) =
    barrier.intent_decided(
      barrier: state.barrier,
      seq:,
      waits: list.append(copied, waits),
      frames:,
    )
  #(State(..state, barrier:), list.flatten([before, tail, released(release:)]))
}

/// The player's quests as the checks of the quest rules read them, at `place`: the wearer's
/// own player and checker (`wearer.of`: the character's row and level, the world and zone of
/// the place, the items it holds and its ability book), its factions (a player's unit is made
/// with the character's faction as both, and nothing changes either), the log and the
/// standings.
pub fn asker_of(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
) -> quest.Asker {
  asker_from(state:, wearer: wearer_of(state:, rules:, place:))
}

/// The asker made from a wearer that is already built, so a caller that needs both builds the
/// wearer once.
pub fn asker_from(
  state state: State,
  wearer wearer: equip_requirement.Wearer,
) -> quest.Asker {
  quest.Asker(
    player: wearer.player,
    factions: Factions(
      current: state.loaded.faction_id,
      base: state.loaded.faction_id,
    ),
    log: state.quests,
    standings: state.standings,
    checker: wearer.checker,
  )
}

/// The player's faction: a character's is Exile or Dominion.
pub fn faction_of(state state: State) -> player_faction.PlayerFaction {
  let assert Ok(faction) =
    player_faction.faction_of(faction_id: state.loaded.faction_id)
    as "a character's faction is Exile or Dominion (start_place)"
  faction
}

/// The player's own standing for the rules that talk to units.
pub fn standing_of(
  state state: State,
  place place: start_place.Place,
) -> interaction_player.Player {
  let faction = faction_of(state:)
  interaction_player.Player(
    race_id: state.loaded.race_id,
    faction:,
    place:,
    level: state.loaded.level,
  )
}

/// The log lines and the frames of a trade rule's effects, in order: a 0x106 for a refusal.
pub fn trade_effects(
  effects effects: List(vendor_trade.Effect),
) -> #(List(Out), List(Frame)) {
  let #(logs, frames, _) =
    sorted(effects:, by: fn(effect) {
      case effect {
        vendor_trade.Log(level:, text:) -> AsLine(level:, text:)
        vendor_trade.Send(frame:) -> AsFrame(frame:)
        vendor_trade.Refuse(code:) ->
          AsFrame(frame: character_frame.generic_error_frame(code:))
      }
    })
  #(logs, frames)
}

/// The debug line of a save the store found already stored: `earlier` says what wrote it. The
/// client may not hold it, so the answer tells it.
pub fn already_stored_log(named named: String, earlier earlier: String) -> Out {
  Log(
    level: LogDebug,
    text: named
      <> " was already stored: "
      <> earlier
      <> "; the client may not hold it, so it is told",
  )
}

/// The warning for a save the store did not make because a login or a save newer than this one
/// holds the character: `holder` names it.
pub fn not_held_log(named named: String, holder holder: String) -> Out {
  Log(
    level: LogWarning,
    text: named <> " changed nothing: " <> holder <> " holds the character",
  )
}

/// The error for a save the database refused by a constraint: `undone` says what was not done.
pub fn refused_log(
  named named: String,
  constraint constraint: String,
  undone undone: String,
) -> Out {
  Log(
    level: LogError,
    text: "the database refused "
      <> named
      <> " by the constraint "
      <> constraint
      <> "; nothing was "
      <> undone,
  )
}

/// The subjects an event names, queued behind those owed already, each only when a slot, a counter
/// of one kill or a counted row (a group, a count of kills, a level or a standing) names it: the achievements that name them are ticked at the end of the
/// input (`achievements_started`), as an ask is not the unit's event's to make. A subject nothing
/// names owes nothing, so an event that names only those fires no completion.
pub fn achievements_owed_by(
  state state: State,
  rules rules: Rules,
  subjects subjects: List(achievement_earn.Subject),
) -> State {
  let named =
    list.filter(subjects, fn(subject) {
      achievement_earn.names(tables: rules.tables, subject:)
    })
  // Every step passes here, most with nothing to owe.
  use <- bool.guard(when: list.is_empty(named), return: state)
  State(..state, achievements_owed: list.append(state.achievements_owed, named))
}

/// The answer of a currency set that did not set it: the failure logged once and the state
/// kept. The caller handles `CurrencySet`; any other answer is one the set did not ask for.
pub fn currency_set_missed(
  state state: State,
  what what: String,
  answer answer: store.ItemsAnswer,
) -> #(State, List(Out)) {
  case answer {
    store.ItemsNotSaved -> #(
      state,
      trade_effects(effects: [
        vendor_trade.not_saved_log(what: what <> " was not saved"),
      ]).0,
    )
    store.SaveRefused(constraint:) -> #(
      state,
      trade_effects(effects: [
        vendor_trade.save_refused_log(
          what: what <> " was not saved",
          constraint:,
        ),
      ]).0,
    )
    store.CurrencySet(..)
    | store.ItemsSaved
    | store.ItemMade(..)
    | store.StacksMade(..)
    | store.Bought(..)
    | store.Sold(..)
    | store.TurnedIn(..)
    | store.DailyLoginClaimed(..)
    | store.RewardTrackClaimed(..)
    | store.RewardTrackAlreadyClaimed(..)
    | store.DailyLoginAlreadyClaimed(..) -> #(state, [
      Ends(
        level: LogError,
        text: what <> ": the answer is none a currency set asked for",
      ),
    ])
  }
}

/// The host is asked for the `count` values of its stream that `waiting` needs; with none needed
/// `otherwise` goes on at once.
pub fn draws_or(
  state state: State,
  count count: Int,
  waiting waiting: character.Waiting,
  otherwise otherwise: fn(State) -> #(State, List(Out)),
) -> #(State, List(Out)) {
  use <- bool.lazy_guard(when: count <= 0, return: fn() { otherwise(state) })
  #(State(..state, rolling: Some(character.Rolling(count:, waiting:))), [
    Draw(count:),
  ])
}

/// The end of a turn-in's answer: the intent that asked is settled with the frames the answer
/// left after the unit's burst, and one with no intent (a server's completion) writes them.
pub fn settled_or_written(
  state state: State,
  seq seq: Option(Int),
  before before: List(Out),
  frames frames: List(Frame),
  told told: Told,
  copied copied: List(Wait),
) -> #(State, List(Out)) {
  case seq {
    Some(seq) -> intent_settled(state:, seq:, before:, frames:, told:, copied:)
    None -> {
      let #(state, written) = writing(state:, frames:)
      let #(state, tail, _) = tail_outs(state:, told:)
      #(state, list.flatten([before, written, tail]))
    }
  }
}

/// What the values world entry sent in 0x92C allow of the held items, with the realm bank as
/// wide as the account's entitlements make it.
pub fn allowances_of(
  state state: State,
  rules rules: Rules,
) -> reward_property.ItemAllowances {
  reward_property.item_allowances(
    tables: rules.tables,
    system: reward_property.hybrid_system,
    tier: reward_property.signature_tier,
    extra_realm_bank_slots: account_entitlement.count(
      counts: entitlement_counts(state:, rules:),
      id: bank_place.realm_bank_slots_entitlement_id,
    ),
  )
}

/// The account's count of each entitlement, given plus stored.
pub fn entitlement_counts(
  state state: State,
  rules rules: Rules,
) -> Dict(Int, Int) {
  account_entitlement.counts(
    given: rules.given_entitlements,
    stored: state.account_entitlements,
  )
}

/// The player the equip checks and the quest checks read, from the shared builder
/// (`wearer.of`), which the session's equip comparison and the bots' reward prediction build
/// their wearer with as well, with the account's entitlement counts added for type 273 and what
/// it has unlocked for types 245 and 275.
pub fn wearer_of(
  state state: State,
  rules rules: Rules,
  place place: start_place.Place,
) -> equip_requirement.Wearer {
  let loaded = state.loaded
  wearer.of(
    tables: rules.tables,
    faction_id: loaded.faction_id,
    level: loaded.level,
    race_id: loaded.race_id,
    class_id: loaded.class_id,
    path: loaded.path,
    gender: loaded.gender,
    world_id: start_place.world_id(place),
    zone: start_place.world_zone_id(place),
    items: state.items,
    tradeskills: state.tradeskills,
    achievements: state.achievements,
    loadout: rules.loadout,
    materials: state.materials,
    open_sets: limited_action_set.open_sets(saved: state.action_sets),
  )
  |> wearer.with_entitlements(counts: entitlement_counts(state:, rules:))
  |> wearer.with_unlocks(
    generic_unlocks: state.generic_unlocks,
    looks: state.wardrobe.looks,
  )
  |> wearer.with_collected(collected: state.collected)
}

/// The ask the character makes of the store for `kind`: the state records the kind it is
/// asking as, and nothing else follows until the answer.
pub fn asks_store(
  state state: State,
  request request: store.Request,
  kind kind: character_ask.Kind,
) -> #(State, List(Out)) {
  let #(state, ask) = store_ask(state:, request:, kind:)
  #(state, [ask])
}

/// `asks_store` for a step that sorts its outs one at a time: the ask alone.
pub fn store_ask(
  state state: State,
  request request: store.Request,
  kind kind: character_ask.Kind,
) -> #(State, Out) {
  #(State(..state, asking: Some(kind)), Ask(request:, kind:))
}

/// The character once the store has kept the price of a change of its look, and the frame that
/// tells the client the total left.
pub fn paid_for(
  state state: State,
  paid paid: Option(store.Payment),
) -> #(State, List(Frame)) {
  let #(currencies, account_currencies, frames) =
    payment.paid_for(
      currencies: state.currencies,
      account_currencies: state.account_currencies,
      paid:,
    )
  #(State(..state, currencies:, account_currencies:), frames)
}

/// A request the client never sends, or the server does not answer: the intent settles at once
/// with nothing sent, and the step logs `text`.
pub fn intent_dropped(
  state state: State,
  seq seq: Int,
  text text: String,
) -> #(State, List(Out)) {
  intent_settled(
    state:,
    seq:,
    before: [Log(level: LogWarning, text:)],
    frames: [],
    told: quiet,
    copied: [],
  )
}

/// A request refused with a code: the intent settles at once with `frame`, the one frame that
/// carries it.
pub fn intent_refused(
  state state: State,
  seq seq: Int,
  frame frame: Frame,
) -> #(State, List(Out)) {
  answered_intent(state:, seq:, logged: [], frames: [frame])
}

/// Whether the player is paused, or camps or ends from the pull of its unit's report on: nothing
/// is asked for it then.
pub fn stay_held(state state: State) -> Bool {
  let pulls_to_leave = case state.pulling {
    Some(character.Pulling(then: after_save.Camped, ..))
    | Some(character.Pulling(then: after_save.Leaving(..), ..)) -> True
    Some(character.Pulling(then: after_save.Playing, ..))
    | Some(character.Pulling(then: after_save.Rejoining(..), ..))
    | None -> False
  }
  state.paused || pulls_to_leave || save_held(state:)
}

/// Whether the player is on its way out: between two maps, paused, or held by a camp or an end.
pub fn on_its_way_out(state state: State) -> Bool {
  between_maps(state) || stay_held(state:)
}

/// A trigger of the character's own that reads the unit's facts fired: the unit is asked for
/// them, and the trigger is taken as the input it was when the answer comes. A
/// trigger that fires again while its probe is out sends none.
pub fn fired(
  state state: State,
  trigger trigger: character_message.Trigger,
) -> #(State, List(Out)) {
  case answered_by_a_probe_out(trigger:, probing: state.probing) {
    True ->
      unwanted(
        state:,
        text: "a trigger fired again while its probe is out: no second probe is sent",
      )
    False -> {
      let probe = state.probe_counter + 1
      #(
        State(
          ..state,
          probe_counter: probe,
          probing: list.append(state.probing, [
            character.Probing(probe:, trigger:),
          ]),
        ),
        [ToUnit(unit_message.Probe(from: state.address, probe:))],
      )
    }
  }
}

/// Whether a probe already out answers for `trigger` fired again: the item expiry, the owed
/// quest and a held change read the player's state when the answer comes, so a second firing
/// adds nothing, and nor does the same emote at the same unit, whose slot is met once. A
/// development command is one decision of the player's, whatever it carries, and each is probed.
fn answered_by_a_probe_out(
  trigger trigger: character_message.Trigger,
  probing probing: List(character.Probing),
) -> Bool {
  case trigger {
    character_message.ItemExpiry
    | character_message.OwedCompletion
    | character_message.VisitDue
    | character_message.HeldChange
    | character_message.MatchMove(..)
    | character_message.EmoteAt(..) ->
      list.any(probing, fn(out) { out.trigger == trigger })
    character_message.ItemGiven(..)
    | character_message.QuestFinished(..)
    | character_message.Went(..)
    | character_message.Placed(..) -> False
  }
}

pub fn unwanted(state state: State, text text: String) -> #(State, List(Out)) {
  #(state, [Log(level: LogDebug, text:)])
}

/// A timer of the character's own fired a trigger.
pub fn trigger_fired(
  state state: State,
  rules _rules: Rules,
  now _now: Now,
  trigger trigger: character_message.Trigger,
) -> #(State, List(Out)) {
  fired(state:, trigger:)
}
