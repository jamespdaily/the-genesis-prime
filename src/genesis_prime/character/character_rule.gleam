//// The character's rule: a message in, the new state and what to
//// carry out, in order: experience, level and bars, quests and objectives, the turn-in and the
//// save, and the items, currencies, vendors and items that run out.
////
//// ```
//// step(State, Rules, Now, Message) ─▶ #(State, List(Out))
////   Forwarded(seq, ActionSetSaved, facts) ─▶ the builder's rule judges it
////        bars changed ─▶ ToUnit(Copy(r+1, BarsChanged, before: the answer's frames)); Settled
////                        at the unit's Applied
////        unchanged    ─▶ ToLink(Settled(seq, the answer's frames)) at once
////   Event(from, Killed(credit)), Credited(credited) ─▶ experience.credited, then
////        no rise ─▶ ToLink(Frames([0x1ac]))   (held while a Level is unapplied)
////        a rise  ─▶ ToUnit(Copy(r+1, LevelChanged(level, gear, after_stat), before: [0x1ac])),
////                   and the character's own frames are held until `Applied`
////        a kill of a creature with a drop list also owes the player one pick of it (`loot_owed`),
////        which `Completing` starts; a kill of a creature of an open collect objective's reward
////        pane, and a use of a creature linked to one (`Counted`), also owe 1 of its item
////        (`collect_source.owed`), queued after the drop; a kill also owes the creature to the
////        achievements (`achievements_owed`), which `Completing` saves in one batch before the
////        drops. That is a kill owed in full (`kill_credit.Full`): a `QuestOnly` one counts for
////        quest objectives, owes its collect items to the bags and moves path missions, no more
////   Applied(from, kind, revision) ─▶ genesis_prime/character/barrier; `attached` at the join's answer
////   Event(from, facts, Killed | Counted | Advanced | Moved), HeldChanged(facts)
////        ─▶ the experience (a kill), then objective.advance and objective.settle against `facts`:
////           the progress, state and button frames, the quest deadline's move,
////           ToUnit(Copy(Quests)) when the view or the buttons changed, ToUnit(Release(unit))
////   Forwarded(seq, Quest | QuestTurnedIn | Interaction, facts) ─▶ the quest, turn-in or talk rule
////   Forwarded(seq, Inventory | SatchelMove | Purchase | BuyBack | Sale, facts), Expiring(facts), ItemsGiven,
////   CurrencySet, AccountCurrencySet ─▶ refused: Settled; accepted: Ask(MovingItem | MovingSatchel | Buying | Selling | Repairing | Granting);
////   Forwarded(seq, Conversion, facts) ─▶ refused: Settled; accepted: Ask(Converting), one save of
////        every holding it takes and gives (genesis_prime/character/item/conversion); saved:
////        Copy(Items, before: the conversion's frames); refused by the store: DbFailure
////        Answered(ItemsSaved ...) ─▶ Copy(Items, before: the answer's frames), the objectives
////        the items open, Copy(Gear) when the worn items give other gear, the expiry timer's moves
////   Spend(from, ref, item, facts, gives) ─▶ Ask(Spending) (one store request: the spend and
////        what the item gives); its answer, saved or refused (a saved one also owes the item's use to the
////        type 80 slots that list it, as a saved generic unlock does): Copy(Items, answered: ref, before: one 0x085F
////        for each recipe the set lacked, the set having gained them), the objectives, the timer
////        (genesis_prime/shared/item/item_charge)
////   Every step: an item whose held stacks add up to more than before it owes its gain to the
////        type 9 slots that list it (`items_gained`), whichever message brought it
////   Forwarded(seq, PathUnlock, facts) ─▶ path_window.decide: a path above 3 ─▶ a log line, no frame;
////        a refusal ─▶ Settled(one 0x06BE); allowed ─▶ Ask(Unlocking) (one store request: the mask
////        and the token debit); its answer: CurrencySet ─▶ Settled(0x0967, 0x06BE(0, new mask));
////        ItemsNotSaved and SaveRefused ─▶ Ends, the state kept
////   Forwarded(seq, PathChange, facts) ─▶ path_window.decide_change: a path above 3 ─▶ a log line,
////        no frame; a refusal ─▶ Settled(one 0x06B3 with the code); allowed ─▶ Ask(Changing) (one
////        store request: the path, the time and, when the cooldown runs, the token debit); its
////        answer: CurrencySet (a paid change) or ItemsSaved (a free one) ─▶ Copy(Path), then at
////        the unit's Applied Settled(0x06B3(0), 0x0967 when paid, 0x06BC, the path log of the
////        zone); the other answer, ItemsNotSaved and SaveRefused ─▶ Ends, the state kept
////   Forwarded(seq, AmpReset, facts) ─▶ amp_reset.take: a refusal ─▶ a log line, Settled with no
////        frame; allowed ─▶ Ask(ResettingAmps) (one store request: the whole place save with the
////        remaining lists, and the credits); its answer: CurrencySet ─▶ Copy(Bars, before:
////        0x0152, 0x01A3, the lock's 0x019D, 0x01A0 and 0x0169, 0x0919), then at the unit's
////        Applied Settled; ItemsNotSaved and SaveRefused ─▶ a log line, Settled with no frame,
////        the state kept
////   Forwarded(seq, ActionSetSwitched, facts) ─▶ limited_action_set.switch: a refusal ─▶ a log
////        line, Settled(0x0175); allowed ─▶ Copy(Bars, before: 0x0175, 0x019D, 0x01A0, 0x0169,
////        0x01A3), then at the unit's Applied Settled; a set whose bar, tiers and AMPs are the
////        old set's ─▶ Settled with those frames and no copy
////   Learn(from, schematic) ─▶ Ask(Learning) when the table has the recipe and the set lacks it;
////        its answer: Learned ─▶ the set, one 0x085F and Copy(Items); NotHeld and
////        SchematicRefused ─▶ a log line (genesis_prime/character/tradeskill/schematic_book)
////   Forwarded(seq, Talent, facts) ─▶ a finish cast that runs, or talents.pick or talents.reset
////        refuses ─▶ a log line, Settled with the tradeskill's present 0x0860; allowed ─▶
////        Ask(ChangingTalents), its answer: stored ─▶ Settled with the tradeskill's 0x0860 (a reset:
////        then the currency's 0x0919), the 0x084C of every pick's bonuses and, for a circuit craft
////        held, its 0x0854; anything else ─▶ a log line, Settled with no frame
////        (genesis_prime/character/tradeskill/talents)
////   Bind(from, bind_point_id) ─▶ the id the character holds: nothing; any other: Ask(Binding)
////        (one store request fenced by the login's epoch and save number); its answer: BindSaved
////        ─▶ the id is the character's and one 0x016D tells the client (`opcode.0x16d`);
////        BindNotHeld and BindRefused ─▶ a log line and no frame
////   Completing(facts) ─▶ the next quest the server owes the player completed: Draw, then Ask;
////        with none owed, the next drop a kill owes: Draw(4) for its pick, Drawn ─▶ the picked item is
////        put in the holder and sent to the client (a loot notify and a pickup unit)
////   a step that raised the level past a hobby's (`store/hobby`: Runecrafting at 15) ─▶ owed, and
////        at the end of the input: Ask(Tradeskilling), its answer: one 0x0860 and the unit's tiers
////   Event(from, facts, Died) ─▶ the seat left, and wear.death: the worn items lose durability
////        at once (0x1A7 each, the 0x247 of the loss, the copies), no store request: the next
////        place save holds the wear (genesis_prime/character/item/wear)
////   Timer(SaveTimer | QuestResetTimer | QuestDeadlineTimer | LootHolderTimer), Save(then)
////        ─▶ ToUnit(ReportNow(request)); Reported(from, request, report) ─▶ Ask(SavingPlace)
////   Camped, MapEnded, UnitEnded, ReportLate ─▶ the save rows
////   Answered(outcome) ─▶ genesis_prime/character/character_ask, then the kind's rule reads the answer
//// ```
////
//// - **A message of the unit is taken only from the attached unit** (`State.unit`):
////   `Event`, `Spend` and `Applied` from another address are dropped with a log line.
//// - **The character decides and the unit applies.** The level, experience, bars, points spent,
////   items and what they give are the character's; the unit reads the level as its stat 10 and
////   the rest as copies (genesis_prime/unit/player/copies).
//// - **Every effect is an `Out` in the order made**; the host carries each out at once and
////   takes the unit's `Applied` before the next input.
//// - **A won public event's pay** is owed here (`State.events_won`, from the unit's
////   `EventEnded`) and taken at the end of an input after the quests, one event an ask, saved and
////   told as a turn-in's rewards are (genesis_prime/character/public_event_pay).
//// - **The achievements of a kill, a zone, a use and a level** are owed here too, and no process
////   waits for them: the creature a kill's credit names (as a creature and as the unit a
////   TargetGroup holds), the zone a report names with the zones above it (`top_zone.chain`),
////   the creature a use of its own counts (the same two ways) and the level a rise reaches are
////   queued
////   (`State.achievements_owed`), each only when a slot names it, and the end of the input takes
////   the queue after the quests and before the drops, when no ask is out and no draw is being
////   answered (`Completing`). The tick is one batch for every subject owed against the entries
////   held (`achievement_earn.earned_by`); a batch that changes nothing goes on to the drops, and
////   a change asks the store to save the entries (`SavingAchievements`), whose answer sets the
////   held list and sends one 0x00AF (`achievement_book.update_frames`), then asks for the titles the
////   completed achievements name, one at a time (`SavingTitle`, `achievement_earn.titles_of`); a play
////   asks the same way, at its first end of an input, for the titles its loaded achievements name that
////   the character lacks (`titles_reconciled`). Marked
////   guesses: a kill
////   earns a type 5 achievement for each player it is owed to in full and none for a quest-only
////   credit; a zone report
////   earns a type 8 one for the zone and each zone above it; a use earns a type 16 one only
////   when the player's own use of the creature made it, never a use by an item, and never the
////   quest advance that carries a use. The completion's time is
////   the draining input's FILETIME.
//// - **What only the state shows** is owed by the step that changed it (`progress_gained`): a
////   first group, guild or friend, a completed path mission, an open taxi node and a completed
////   challenge. A decor bought is owed by its saved answer, and an emote a slot names by the
////   unit's answer to a probe (`emoted_at`).
//// - **A judging of the saved state** (`achievement_stands`, `JudgingAchievements`) goes before
////   the events' batch: a play owes one, and so does a reward recipe a slot names. No answer to it
////   ends nothing; the next event asks it again (`achievements_started`).
//// - **A turn-in's achievements** are decided with its save (`achievements_earned`): the quest,
////   the level its experience reaches when it rose, and the reputation level of each faction it
////   gave reputation to, against the standing the turn-in leaves (`faction_level.of_reputation`).
//// - **A kill's drop** is decided here, at the character that takes the kill, and no process
////   waits for it: a creature with a list owes the player one pick of it for each item a kill
////   drops (`State.loot_owed`), and the end of the input starts the first when nothing else
////   waits (`Completing`: no ask out, no draw being answered). The pick takes 4 bytes of the
////   connection's stream (`creature_drop.pick`); the picked item is put in the player's holder
////   (`loot_holder`), which sends the loot notify and the pickup unit and asks nothing of the
////   bags, a full bag included. The holder's one timer ends the drops of a corpse when the corpse
////   ends, and a map change, a camp or a logout gives them up. The creature's list is a retail
////   record, so every dropped value is marked: the items and weights by their rows' `source`,
////   the count per kill and the stack count as `game_number` rows of source `server_choice`
////   (migration 0057).
////
//// | a kill of a creature with no list | nothing is owed |
//// | a kill or a use that gives a collect objective its item | 1 of the item is owed, behind the drop; at its turn it is given only if an open objective is still short of it (what the holder holds counts): a kill's item goes to the holder as a drop does, a use's to the bags by the ask of a purchase of no cost, reason 15; no roll |
//// | a kill taken while a draw, an ask or an earlier drop waits | the drop is queued behind it and started at a later end of input, one at a time, never overwriting the one that waits |
//// | the roll is made, and the list holds a quest item (Item2Family 24 that a type 4 objective names) | the item is left out of the pick unless an open objective of an Accepted quest is still short of it, judged with the state when the entropy arrives, not when the kill happened; the rest are picked by their recorded weights (`creature_drop.only`) |
//// | the roll is made, and the list holds an item that starts a quest (Item2 `quest2IdActivation`) whose faction rule (Quest2 `questPlayerFactionEnum`) refuses the player's faction | the item is left out of the pick, judged with the character's faction when the entropy arrives; the rest keep their recorded weights; the quest's other conditions (level, prerequisites, exclusions, repeat period) are not judged (`quest_start_item`) |
//// | every item of the list is left out | nothing is picked, asked or logged as an error: the drop is over and the next owed item starts |
//// | the bags have no room for the picked item | the drop is put in the holder all the same; the bags are not touched |
//// | the corpse's time runs out | the holder's timer fires: one loot remove for the corpse and one removal of each of its pickup units are sent |
//// | a use of a creature gives a collect item | the bags are asked as for a purchase of no cost: no room is one info log line, `ItemsNotSaved` or `SaveRefused` one warning or error line, and a store that does not answer ends the connection |
//// | the picked item's Item2 row is missing | cannot happen: the load refuses the list (`creature_drop.select`), and a row that went missing ends the connection as a purchase's does |

import genesis_prime/character/ability/ability_step
import genesis_prime/character/achievement_step
import genesis_prime/character/barrier
import genesis_prime/character/challenge/challenge
import genesis_prime/character/character.{type State, State}
import genesis_prime/character/character_ask
import genesis_prime/character/character_out.{
  type Out, Ends, Fails, Goes, Log, MovesDeadline, OfAuction, OfLoot, OfMarket,
  SaveDone, StartsQuestResetTimer, StartsSaveTimer, StopsWaiting, ToLink, ToUnit,
}
import genesis_prime/character/character_settings.{type Rules}
import genesis_prime/character/character_step.{Told}
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/chat_step
import genesis_prime/character/chat/custom_channels
import genesis_prime/character/event_step
import genesis_prime/character/friendship/account_friends
import genesis_prime/character/friendship/account_status
import genesis_prime/character/friendship/friend_invite
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship_step
import genesis_prime/character/friendship/own_status
import genesis_prime/character/group/finder
import genesis_prime/character/group/group
import genesis_prime/character/group/group_step
import genesis_prime/character/group/instance_step
import genesis_prime/character/guild/guild
import genesis_prime/character/guild/guild_items
import genesis_prime/character/guild/guild_step
import genesis_prime/character/info/info_step
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/item/currency_step
import genesis_prime/character/item/holding_step
import genesis_prime/character/item/item_step
import genesis_prime/character/item/rune_edit
import genesis_prime/character/item_store/item_store_step
import genesis_prime/character/keys/keys
import genesis_prime/character/keys/keys_step
import genesis_prime/character/loot_bag_step
import genesis_prime/character/loot_holder
import genesis_prime/character/loot_step
import genesis_prime/character/mail/mail
import genesis_prime/character/mail/mail_step
import genesis_prime/character/market/auction
import genesis_prime/character/market/commodity
import genesis_prime/character/market/market_step
import genesis_prime/character/message as character_message
import genesis_prime/character/owed_step
import genesis_prime/character/path_mission
import genesis_prime/character/path_step
import genesis_prime/character/quest/quest_advance
import genesis_prime/character/quest/quest_log
import genesis_prime/character/quest/quest_progress_step
import genesis_prime/character/quest/quest_step
import genesis_prime/character/residence/decor_prop
import genesis_prime/character/residence/decor_step
import genesis_prime/character/residence/home_step
import genesis_prime/character/residence/neighbour_invite
import genesis_prime/character/residence/residence_map
import genesis_prime/character/residence/visit
import genesis_prime/character/residence/visit_step
import genesis_prime/character/reward/good_contract
import genesis_prime/character/reward/reward_rotation
import genesis_prime/character/reward/reward_step
import genesis_prime/character/roll/roll_step
import genesis_prime/character/save_step
import genesis_prime/character/seat
import genesis_prime/character/seat_step
import genesis_prime/character/support/report
import genesis_prime/character/support/report_step
import genesis_prime/character/title_step
import genesis_prime/character/trade/trade
import genesis_prime/character/trade/trade_step
import genesis_prime/character/tradeskill/craft_step
import genesis_prime/character/tradeskill/tradeskill_step.{
  TaughtByPlayer, TaughtByReward,
}
import genesis_prime/character/travel_step
import genesis_prime/character/vendor/vendor_step
import genesis_prime/character/who_list
import genesis_prime/character/who_step
import genesis_prime/data/message/conversion_asked
import genesis_prime/data/message/disconnect_reason.{LostUserServer}
import genesis_prime/data/message/guild_bank_asked
import genesis_prime/data/message/repair_asked
import genesis_prime/data/table/creature2
import genesis_prime/link/message as link_message
import genesis_prime/map/message as map_message
import genesis_prime/platform/address/unit_address
import genesis_prime/platform/step/step.{
  type Now, LogDebug, LogError, LogWarning,
}
import genesis_prime/platform/store/store
import genesis_prime/platform/who_index
import genesis_prime/shared/chat/chat_channel
import genesis_prime/shared/chat/chat_tell
import genesis_prime/shared/combat/kill_credit
import genesis_prime/shared/creature/killed_unit
import genesis_prime/shared/deadline_timer
import genesis_prime/shared/player/after_save
import genesis_prime/shared/player/map_answer
import genesis_prime/shared/player/top_zone
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/unit/unit_facts
import genesis_prime/unit/message as unit_message
import gleam/bool
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/result

/// One message in, the new state and what to carry out, in order. While a leave is out, every
/// message of the leaving unit but its end is dropped: the map's answer and the unit's last
/// messages come from two senders and in either order.
pub fn step(
  state state: State,
  rules rules: Rules,
  now now: Now,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  let #(after, outs) = case state.leaving, sent_by(message:) {
    Some(character.Leaving(unit:, ..)), Some(from) if from == unit ->
      character_step.dropped(state:, what: "a message of the leaving unit")
    Some(_), _ | None, _ -> taken(state:, rules:, now:, message:)
  }
  let after = event_step.items_gained(before: state.items, state: after, rules:)
  let after = event_step.progress_gained(before: state, state: after, rules:)
  let after =
    tradeskill_step.hobbies_unlocked(before: state.loaded.level, state: after)
  let #(after, copied) =
    tradeskill_step.tiers_copied(
      before: state.tradeskills,
      state: after,
      rules:,
    )
  let after = friendship_step.ignored_changed(before: state, state: after)
  // A step tells whatever it changed of the row the who list shows, ahead of its outs, since
  // an ask or a join ends them.
  let #(after, told) =
    who_step.who_decided(
      state: after,
      decided: who_list.changed(
        state: after.who,
        row: who_step.listed_row(state: after, rules:),
      ),
    )
  let #(after, reopened) =
    visit_step.entry_rights_changed(before: state, state: after)
  // A changed friend or neighbour list drops what was held of a character that left it and
  // starts the rounds of a first one.
  let #(after, befriended) =
    friendship_step.friends_changed(before: state, state: after)
  // The guilds service is told a changed level or path, ahead of the step's outs for the same
  // reason.
  let #(after, levelled) =
    guild_step.guild_decided(
      state: after,
      decided: guild.changed(
        state: after.guild,
        player: guild_step.guild_player(state: after, rules:),
      ),
    )
  // An offered stack or the purse the step changed is taken back from the open trade, and the
  // unit is told which stacks its uses may not take.
  // What the character holds is read for it only while a trade is open: every step passes here.
  let #(after, lapsed) = case trade.is_open(trade: after.trade) {
    True ->
      trade_step.trade_decided(
        state: after,
        decided: trade.changed(
          trade: after.trade,
          holdings: trade_step.trade_holdings(state: after, rules:),
        ),
      )
    False -> #(after, [])
  }
  let #(after, locked) = case
    trade.offered_unsent(trade: after.trade, items: after.items)
  {
    True -> {
      let #(after, locked, _) =
        holding_step.items_copied(state: after, items: after.items, before: [])
      #(after, locked)
    }
    False -> #(after, [])
  }
  #(
    after,
    list.flatten([
      copied,
      told,
      reopened,
      befriended,
      levelled,
      lapsed,
      locked,
      quest_step.calls_after_quest_state(state: after, rules:, outs:),
    ]),
  )
}

/// The unit a message comes from, when it is one that names its sender and is not the unit's
/// end.
fn sent_by(
  message message: character_message.Message,
) -> Option(unit_address.UnitAddress) {
  case message {
    character_message.Event(from:, ..)
    | character_message.Spend(from:, ..)
    | character_message.Learn(from:, ..)
    | character_message.Bind(from:, ..)
    | character_message.Recall(from:, ..)
    | character_message.LeavePlot(from:, ..)
    | character_message.RapidTransport(from:, ..)
    | character_message.Craft(from:, ..)
    | character_message.GridFinish(from:, ..)
    | character_message.Applied(from:, ..)
    | character_message.Reported(from:, ..)
    | character_message.Camped(from:, ..)
    | character_message.MapEnded(from:, ..)
    | character_message.Faced(from:, ..)
    | character_message.MemberReport(from:, ..)
    | character_message.EntranceAsked(from:, ..)
    | character_message.ResetAsked(from:, ..)
    | character_message.MapChange(from:, ..) -> Some(from)
    character_message.UnitEnded(..)
    | character_message.MapLost(..)
    | character_message.UnitFailed(..)
    | character_message.UnitLost(..)
    | character_message.Fired(..)
    | character_message.Start(..)
    | character_message.Stop(..)
    | character_message.Pause
    | character_message.Resume
    | character_message.Forwarded(..)
    | character_message.Expiring(..)
    | character_message.VisitReading(..)
    | character_message.ItemsGiven(..)
    | character_message.CurrencySet(..)
    | character_message.AccountCurrencySet(..)
    | character_message.AccountItemGiven(..)
    | character_message.Settle
    | character_message.DailyLoginEntered
    | character_message.DailyLoginRequested
    | character_message.RewardTrackClaimRequested(..)
    | character_message.ChallengeChosen(..)
    | character_message.GenericUnlockRequested(..)
    | character_message.ItemSalvageRequested(..)
    | character_message.PathExperienceAdd(..)
    | character_message.TitleGranted(..)
    | character_message.TitleRevoked(..)
    | character_message.TitleShowRequested(..)
    | character_message.Credited(..)
    | character_message.HeldChanged(..)
    | character_message.MatchMoved(..)
    | character_message.QuestDone(..)
    | character_message.Timer(..)
    | character_message.Completing(..)
    | character_message.Drawn(..)
    | character_message.Answered(..)
    | character_message.ReportLate(..)
    | character_message.Save(..)
    | character_message.SaveRetry
    | character_message.Chatted(..)
    | character_message.Told(..)
    | character_message.FriendTold(..)
    | character_message.GroupEntered(..)
    | character_message.GroupAsked(..)
    | character_message.GroupTold(..)
    | character_message.GroupDelivered(..)
    | character_message.ChannelsEntered
    | character_message.ChannelAsked(..)
    | character_message.ChannelDelivered(..)
    | character_message.GuildEntered(..)
    | character_message.GuildAsked(..)
    | character_message.GuildTabAsked(..)
    | character_message.GuildDelivered(..)
    | character_message.GuildTold(..)
    | character_message.GuildInviteAnswered(..)
    | character_message.TradeDelivered(..)
    | character_message.Informed(..)
    | character_message.RotationAsked(..)
    | character_message.RollRequested(..)
    | character_message.Emoted(..)
    | character_message.FlightPurchased(..)
    | character_message.Friended(..)
    | character_message.MailEntered(..)
    | character_message.ReportAsked(..)
    | character_message.KeysAsked(..)
    | character_message.Presence(..)
    | character_message.InvitedPresence(..)
    | character_message.FriendsEntered
    | character_message.FriendsRead(..)
    | character_message.WhoEntered
    | character_message.WhoAsked(..)
    | character_message.WhoFound(..) -> None
  }
}

/// One message in the new state and what to carry out, taken.
fn taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  message message: character_message.Message,
) -> #(State, List(Out)) {
  case message {
    character_message.Forwarded(seq:, intent:, facts:) ->
      forwarded(state:, rules:, now:, seq:, intent:, facts:)
    character_message.Event(from:, facts:, event:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "an event")
        True -> event_taken(state:, rules:, now:, facts:, event:)
      }
    character_message.Expiring(facts:) ->
      item_step.expiring(state:, rules:, now:, facts:)
    character_message.VisitReading(facts:) ->
      home_step.visit_due(state:, facts:)
    character_message.ItemsGiven(facts:, item2_id:, count:, logged_as:) ->
      holding_step.given(
        state:,
        rules:,
        now:,
        facts:,
        item2_id:,
        count:,
        logged_as:,
      )
    character_message.CurrencySet(currency_type_id:, amount:) ->
      currency_step.currency_chosen(state:, rules:, currency_type_id:, amount:)
    character_message.AccountCurrencySet(account_currency_type_id:, total:) ->
      currency_step.account_currency_chosen(
        state:,
        rules:,
        account_currency_type_id:,
        total:,
      )
    character_message.AccountItemGiven(account_item_id:) ->
      character_step.asks_store(
        state:,
        request: store.AccountItems(store.AddAccountItem(
          account_id: rules.account_id,
          account_item_id:,
        )),
        kind: character_ask.GivingAccountItem,
      )
    character_message.Settle -> home_step.settle_chosen(state:, rules:)
    character_message.PathExperienceAdd(amount:) ->
      path_step.path_gain_chosen(state:, rules:, amount:)
    character_message.TitleGranted(title_id:) ->
      title_step.title_chosen(state:, rules:, now:, title_id:)
    character_message.TitleRevoked(title_id:) ->
      title_step.title_revoked(state:, rules:, title_id:)
    character_message.TitleShowRequested(title_id:) ->
      title_step.title_show_requested(state:, rules:, now:, title_id:)
    character_message.Spend(from:, ref:, item_guid:, facts:, gives:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a spend")
        True ->
          item_step.spend_taken(
            state:,
            rules:,
            ref:,
            item_guid:,
            facts:,
            gives:,
          )
      }
    character_message.Learn(from:, tradeskill_schematic2_id:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a learn")
        True ->
          tradeskill_step.learn_taken(
            state:,
            rules:,
            tradeskill_schematic2_ids: [tradeskill_schematic2_id],
            asking: character_ask.Learning,
          )
      }
    character_message.Bind(from:, bind_point_id:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a bind")
        True -> travel_step.bind_taken(state:, rules:, bind_point_id:)
      }
    character_message.Recall(
      from:,
      action:,
      source:,
      health:,
      alive:,
      map:,
      place:,
    ) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a recall")
        True ->
          travel_step.recall_taken(
            state:,
            rules:,
            action:,
            source:,
            health:,
            alive:,
            map:,
            from: place,
          )
      }
    character_message.LeavePlot(from:, health:, alive:, map:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "an ask to leave a plot")
        True ->
          travel_step.leave_plot_taken(state:, rules:, health:, alive:, map:)
      }
    character_message.RapidTransport(
      from:,
      ride:,
      client_cast_id:,
      spell4_id:,
      health:,
      alive:,
    ) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a rapid transport")
        True ->
          travel_step.rapid_transport_taken(
            state:,
            rules:,
            ride:,
            client_cast_id:,
            spell4_id:,
            health:,
            alive:,
          )
      }
    character_message.Craft(from:, station:, schematic:, count:, facts:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a craft")
        True ->
          craft_step.craft_taken(
            state:,
            rules:,
            now:,
            station:,
            schematic:,
            count:,
            facts:,
          )
      }
    character_message.GridFinish(from:, cast:, facts:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a grid finish cast")
        True -> craft_step.grid_finish_told(state:, rules:, now:, cast:, facts:)
      }
    character_message.Credited(credited:) ->
      quest_progress_step.gained(state:, rules:, now:, credited:, told: None)
    character_message.MatchMoved(copy:, facts:) ->
      instance_step.match_moved(state:, rules:, facts:, copy:)
    character_message.HeldChanged(facts:) ->
      event_step.held_changed(state:, rules:, now:, facts:)
    character_message.QuestDone(facts:, quest_id:) ->
      event_step.quest_done(state:, rules:, now:, facts:, quest_id:)
    character_message.Timer(timer:) -> timer_fired(state:, rules:, now:, timer:)
    character_message.DailyLoginEntered ->
      reward_step.daily_login_entered(state:, rules:, now:)
    character_message.DailyLoginRequested ->
      reward_step.daily_login_requested(state:, rules:, now:)
    character_message.RewardTrackClaimRequested(reward_id:, choice_index:) ->
      reward_step.reward_track_claim_requested(
        state:,
        rules:,
        now:,
        reward_id:,
        choice_index:,
      )
    character_message.ItemSalvageRequested(request:) ->
      loot_bag_step.loot_bag_requested(state:, rules:, now:, request:)
    character_message.GenericUnlockRequested(request:) ->
      item_step.generic_unlock_requested(state:, rules:, request:)
    character_message.ChallengeChosen(challenge_id:, choice:) ->
      reward_step.challenge_chosen(state:, rules:, now:, challenge_id:, choice:)
    character_message.Completing(facts:) ->
      owed_step.completing(state:, rules:, now:, facts:)
    character_message.Drawn(entropy:) -> drawn(state:, rules:, now:, entropy:)
    character_message.Answered(outcome:) ->
      answered(state:, rules:, now:, outcome:)
    character_message.Save(then:) -> save_step.pull(state:, rules:, now:, then:)
    character_message.SaveRetry -> save_step.retry_due(state:, rules:, now:)
    character_message.Reported(from:, request:, report:) ->
      save_step.reported(state:, rules:, now:, from:, request:, report:)
    character_message.MemberReport(from:, values:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a member report")
        True ->
          group_step.group_decided(
            state:,
            decided: group.reported(
              group: state.group,
              connection: rules.connection,
              values:,
            ),
          )
      }
    character_message.ReportLate(request:) ->
      save_step.report_late(state:, rules:, now:, request:)
    character_message.Camped(from:, report:) ->
      save_step.final(
        state:,
        rules:,
        now:,
        from:,
        report: Some(report),
        then: after_save.Camped,
        warning: None,
      )
    character_message.MapEnded(from:, report:) ->
      case save_step.unit_end_wanted(state:, from:) {
        False -> character_step.dropped(state:, what: "an end")
        True ->
          save_step.last_report_taken(
            state: State(..state, unit_ended: True),
            report: Some(report),
            then: fn(state) {
              save_step.final(
                state:,
                rules:,
                now:,
                from:,
                report: state.report,
                then: after_save.Leaving(notice: Some(LostUserServer)),
                warning: Some("the unit's map ended"),
              )
            },
          )
      }
    character_message.MapLost(from:, report:, ..) ->
      case save_step.unit_end_wanted(state:, from:) {
        False -> character_step.dropped(state:, what: "a map's loss")
        True -> {
          let pulling = state.pulling
          save_step.last_report_taken(
            state: State(..state, unit_ended: True),
            report: Some(report),
            then: fn(state) {
              save_step.map_lost(state:, rules:, now:, from:, report:, pulling:)
            },
          )
        }
      }
    character_message.UnitEnded(from:, report:, ..) ->
      case save_step.unit_end_wanted(state:, from:) {
        False -> character_step.dropped(state:, what: "an end")
        True ->
          save_step.last_report_taken(
            state: State(..state, unit_ended: True),
            report:,
            then: fn(state) {
              case state.leaving, character.camp_held(state.retry) {
                Some(leaving), _ if leaving.unit == from ->
                  travel_step.leave_progressed(
                    state:,
                    rules:,
                    leaving: character.Leaving(..leaving, ended: True),
                  )
                // The camp goes on: its save is held, and the leave that follows it finds the
                // unit ended.
                Some(_), True | None, True -> #(state, [])
                Some(_), False | None, False ->
                  save_step.final(
                    state:,
                    rules:,
                    now:,
                    from:,
                    report: state.report,
                    then: after_save.Leaving(notice: Some(LostUserServer)),
                    warning: Some("the unit ended with no camp"),
                  )
              }
            },
          )
      }
    character_message.Applied(from:, kind:, revision:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "an Applied")
        True -> {
          let #(barrier, release) =
            barrier.applied(barrier: state.barrier, kind:, revision:)
          chat_step.released_with_chat(
            state: State(..state, barrier:),
            release:,
          )
        }
      }
    character_message.Chatted(asked:) -> {
      let #(chat, effects) = chat_step.chat_taken(state:, rules:, asked:)
      case effects {
        // The group is read now, not after a level's wait (`barrier.own_decision`), so a line
        // never goes to a group joined after it was typed.
        [chat.SaysToParty(line:)] ->
          group_step.group_decided(
            state: State(..state, chat:),
            decided: group.says(
              group: state.group,
              connection: rules.connection,
              now_ms: now.monotonic_ms,
              line:,
            ),
          )
        // The guild is read now too, as the group is.
        [chat.SaysToGuild(line:)] -> {
          let verdict =
            guild.may_say(
              state: state.guild,
              channel_type: line.line.channel_type,
              channel_id: line.line.channel_id,
            )
          let effects = chat.guild_answered(chat:, line:, verdict:)
          chat_step.chat_decided(state:, chat:, effects:)
        }
        // And the custom channels held.
        [chat.SaysToCustom(line:)] -> {
          let #(channels, verdict) =
            custom_channels.may_say(
              state: state.channels,
              channel_id: line.line.channel_id,
              now_ms: now.monotonic_ms,
            )
          let effects = chat.custom_answered(chat:, line:, verdict:)
          chat_step.chat_decided(
            state: State(..state, channels:),
            chat:,
            effects:,
          )
        }
        _ -> chat_step.chat_decided(state:, chat:, effects:)
      }
    }
    // A guild's line is shown only while the guild feature's view shows its channel.
    character_message.Told(tell: chat_tell.GuildLine(line:, ..) as tell) -> {
      use <- bool.guard(
        when: !guild.hears(
          state: state.guild,
          channel_type: line.channel_type,
          channel_id: line.channel_id,
        ),
        return: #(state, []),
      )
      let #(chat, effects) = chat.told(chat: state.chat, tell:)
      chat_step.chat_decided(state:, chat:, effects:)
    }
    // A custom channel's line is shown only while the channel is held.
    character_message.Told(tell: chat_tell.RealmLine(line:, ..) as tell) -> {
      use <- bool.guard(
        when: line.channel_type == chat_channel.Custom
          && !custom_channels.hears(
          state: state.channels,
          channel_id: line.channel_id,
        ),
        return: #(state, []),
      )
      let #(chat, effects) = chat.told(chat: state.chat, tell:)
      chat_step.chat_decided(state:, chat:, effects:)
    }
    // A whisper to a player who hides from its sender is not heard, so the sender reads what it
    // reads of a player who is not there (`opcode.0x1d9.text`, a marked guess); one's own
    // whisper is heard. A target that hears it answers it by itself while away or busy.
    character_message.Told(tell: chat_tell.Whisper(speaker:, ..) as tell) -> {
      use <- bool.guard(
        when: who_index.hidden_from(
          asker: speaker.character_id,
          character_id: store.character_id_number(id: state.character_id),
          hides: who_step.hides(state:),
        ),
        return: #(state, chat_step.without_player(tell:)),
      )
      let #(chat, effects) =
        chat.told_answering(
          chat: state.chat,
          tell: chat_tell.Whisper(
            ..tell,
            line: chat_step.shown_to_the_client(
              state:,
              speaker:,
              line: tell.line,
            ),
          ),
          reply: own_status.reply(state: state.status),
        )
      chat_step.chat_decided(state:, chat:, effects:)
    }
    character_message.Told(tell: chat_tell.MailWaiting) ->
      mail_step.mail_waiting(state:, rules:)
    character_message.Told(tell: chat_tell.OrderFilled(order:, filled:)) -> {
      let #(market, effects) =
        commodity.told(state: state.market, order:, filled:)
      market_step.market_told(
        state: State(..state, market:),
        timer: OfMarket,
        seq: None,
        effects:,
      )
    }
    character_message.Told(tell: chat_tell.Auctioned(push:, auction: sent)) -> {
      let #(auction, effects) =
        auction.told(state: state.auction, push:, auction: sent)
      market_step.market_told(
        state: State(..state, auction:),
        timer: OfAuction,
        seq: None,
        effects:,
      )
    }
    character_message.Told(tell:) -> {
      let #(chat, effects) = chat.told(chat: state.chat, tell:)
      chat_step.chat_decided(state:, chat:, effects:)
    }
    character_message.FriendTold(tell:) ->
      friendship_step.friend_told(state:, rules:, tell:)
    character_message.GroupEntered(own_realm:, map:) ->
      group_step.group_decided(
        state:,
        decided: group.entered(
          group: state.group,
          connection: rules.connection,
          card: group_step.group_player(state:, rules:, own_realm:).card,
          map:,
          stand: residence_map.stand(tables: rules.tables, map:),
        ),
      )
    character_message.EntranceAsked(
      from:,
      visit:,
      world_id:,
      return_location_id:,
    ) ->
      instance_step.entrance_asked(
        state:,
        rules:,
        from:,
        visit:,
        world_id:,
        return_location_id:,
      )
    character_message.ResetAsked(from:, visit:, world_id:) ->
      instance_step.reset_asked(state:, from:, visit:, world_id:)
    character_message.GroupAsked(asked:, own_realm:) ->
      group_step.group_decided(
        state:,
        decided: group.asked(
          group: state.group,
          player: group_step.group_player(state:, rules:, own_realm:),
          asked:,
        ),
      )
    character_message.GroupTold(tell:, own_realm:) ->
      group_step.group_decided(
        state:,
        decided: group.told(
          group: state.group,
          player: group_step.group_player(state:, rules:, own_realm:),
          tell:,
        ),
      )
    character_message.GroupDelivered(addressed:) ->
      group_step.group_decided(
        state:,
        decided: group.delivered(
          group: state.group,
          connection: rules.connection,
          card: fn(own_realm) {
            group_step.group_player(state:, rules:, own_realm:).card
          },
          addressed:,
          may_play: finder.may_play(rules.tables, state.loaded.level, _),
          world_of: finder.world_of(rules.tables, _),
        ),
      )
    character_message.ChannelsEntered ->
      chat_step.channels_decided(
        state:,
        decided: custom_channels.entered(
          state: state.channels,
          player: chat_step.channel_player(state:, rules:),
        ),
      )
    character_message.ChannelAsked(request:) ->
      case state.leaving {
        Some(_) ->
          character_step.dropped(
            state:,
            what: "a channel request of a leaving player",
          )
        None ->
          chat_step.channels_decided(
            state:,
            decided: custom_channels.asked(
              state: state.channels,
              player: chat_step.channel_player(state:, rules:),
              request:,
              now_ms: now.monotonic_ms,
            ),
          )
      }
    character_message.ChannelDelivered(addressed:) ->
      chat_step.channels_decided(
        state:,
        decided: custom_channels.delivered(
          state: state.channels,
          player: chat_step.channel_player(state:, rules:),
          addressed:,
        ),
      )
    character_message.GuildEntered(own_realm:) ->
      guild_step.guild_decided(
        state:,
        decided: guild.entered(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
          realm_id: own_realm,
        ),
      )
    character_message.GuildAsked(request:, own_realm:) ->
      guild_step.guild_asked(state:, asked: fn() {
        guild.operated(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
          request:,
          realm_id: own_realm,
          now_ms: now.monotonic_ms,
        )
      })
    character_message.GuildTabAsked(request:, own_realm:) ->
      guild_step.guild_asked(state:, asked: fn() {
        guild.tab_asked(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
          request:,
          realm_id: own_realm,
          now_ms: now.monotonic_ms,
        )
      })
    character_message.GuildDelivered(addressed:) -> {
      let #(guild, effects) =
        guild.delivered(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
          addressed:,
          now_unix_ms: step.unix_milliseconds(now:),
        )
      let #(state, outs) =
        guild_step.guild_decided(state:, decided: #(guild, effects))
      let #(state, listed) = case list.contains(effects, guild.Mailed) {
        True -> mail_step.mail_waiting(state:, rules:)
        False -> #(state, [])
      }
      #(state, list.append(outs, listed))
    }
    character_message.GuildTold(tell:) ->
      guild_step.guild_decided(
        state:,
        decided: guild.told(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
          tell:,
          ignores: character_step.ignored_characters(state:),
        ),
      )
    // Taken from a leaving player too: it needs no unit, and the client has closed its window.
    character_message.GuildInviteAnswered(accepted:) ->
      guild_step.guild_decided(
        state:,
        decided: guild.invite_answered(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
          accepted:,
          now_ms: now.monotonic_ms,
        ),
      )
    character_message.TradeDelivered(delivery:) ->
      trade_step.trade_delivered(state:, rules:, now:, delivery:)
    character_message.Informed(asked:, own_realm:) ->
      info_step.info_asked(state:, asked:, own_realm:)
    character_message.RotationAsked(content_type:) ->
      info_step.rotation_asked(state:, rules:, now:, content_type:)
    character_message.RollRequested(request:, own_realm:) ->
      roll_step.roll_requested(state:, request:, own_realm:)
    character_message.Emoted(request:) ->
      seat_step.emoted(state:, rules:, request:)
    character_message.FlightPurchased(request:) ->
      travel_step.flight_purchased(state:, rules:, request:)
    character_message.Friended(asked:, own_realm:) ->
      friendship_step.friendship_asked(state:, rules:, asked:, own_realm:)
    character_message.ReportAsked(asked:, own_realm:) ->
      report_step.report_asked(state:, rules:, asked:, own_realm:)
    character_message.KeysAsked(asked:) ->
      keys_step.keys_asked(state:, rules:, asked:)
    character_message.MailEntered(own_realm:) ->
      mail_step.mail_listing_asked(
        state:,
        rules:,
        listing: mail.PlayBegins(own_realm:),
      )
    character_message.Presence(row:, asked:, online:) ->
      info_step.presence_read(state:, now:, row:, asked:, online:)
    character_message.InvitedPresence(name:, target:, online:) ->
      friendship_step.neighbour_decided(
        state:,
        effects: neighbour_invite.looked_up(
          name:,
          target:,
          online:,
          own: friendship_step.neighbour_sender(state:),
        ),
      )
    character_message.FriendsEntered -> friendship_step.friends_entered(state)
    character_message.FriendsRead(reading:, found:) ->
      friendship_step.friends_read(state:, rules:, now:, reading:, found:)
    character_message.WhoEntered ->
      who_step.who_decided(
        state:,
        decided: who_list.entered(
          state: state.who,
          row: who_step.listed_row(state:, rules:),
        ),
      )
    character_message.WhoAsked(request:) ->
      who_step.who_decided(
        state:,
        decided: who_list.asked(
          state: state.who,
          tables: rules.tables,
          now_ms: now.monotonic_ms,
          asker: who_step.who_row(state:, rules:),
          request:,
        ),
      )
    character_message.WhoFound(asker:, request:, found:) ->
      who_step.who_decided(
        state:,
        decided: who_list.found(
          state: state.who,
          tables: rules.tables,
          asker:,
          request:,
          found:,
        ),
      )
    character_message.MapChange(from:, move:) ->
      case from == state.unit {
        False -> character_step.dropped(state:, what: "a map change")
        True ->
          travel_step.move_taken(
            state:,
            move: travel_step.way_out(state:, rules:, move:),
          )
      }
    character_message.Fired(trigger:) -> character_step.fired(state:, trigger:)
    character_message.Faced(from:, probe:, facts:) ->
      faced(state:, rules:, now:, from:, probe:, facts:)
    character_message.UnitFailed(from:, text:, notice:, report:) ->
      case save_step.unit_end_wanted(state:, from:) {
        False -> character_step.dropped(state:, what: "a failure")
        True -> {
          let pulling = state.pulling
          save_step.last_report_taken(
            state: State(..state, unit_ended: True),
            report: Some(report),
            then: fn(state) {
              case pulling {
                Some(character.Pulling(then: after_save.Leaving(..) as then, ..)) -> {
                  let #(state, outs) =
                    save_step.final(
                      state:,
                      rules:,
                      now:,
                      from:,
                      report: state.report,
                      then:,
                      warning: None,
                    )
                  #(state, [Log(level: LogError, text:), ..outs])
                }
                Some(_) | None -> #(state, [Fails(text:, notice:)])
              }
            },
          )
        }
      }
    character_message.UnitLost(from:) ->
      case save_step.unit_end_wanted(state:, from:) {
        False -> character_step.dropped(state:, what: "a loss")
        True ->
          save_step.final(
            state: State(..state, unit_ended: True),
            rules:,
            now:,
            from:,
            report: state.report,
            then: after_save.Leaving(notice: Some(LostUserServer)),
            warning: Some("the unit stopped with no last message"),
          )
      }
    character_message.Pause -> {
      // The pause cancelled the round's timer.
      let paused =
        State(
          ..state,
          paused: True,
          friends: friend_status.left(state.friends),
          account_status: account_status.left(state.account_status),
        )
      case state.asking {
        // A periodic save waiting to be asked again is dropped with the stay: its claim begins
        // a new one.
        None -> character_step.periodic_retry_dropped(state: paused)
        Some(_) -> #(paused, [])
      }
    }
    character_message.Resume -> {
      let #(state, listed) =
        who_step.who_decided(
          state: State(..state, paused: False),
          decided: who_list.resumed(state: state.who),
        )
      let #(state, moved) =
        group_step.group_decided(
          state:,
          decided: group.resumed(group: state.group),
        )
      let #(state, friends) = friendship_step.friends_entered(state)
      #(state, list.flatten([listed, moved, friends]))
    }
    character_message.Start(..) | character_message.Stop(..) ->
      panic as "link_host.to_character takes Start and Stop; the character takes neither"
  }
}

/// The new unit is the player's, as the map's answer to the join made it (`world_entry.joined`
/// gave the character its address and the place it entered at as the first report held, so a unit
/// that ends before it reports still has its place saved): it was made with the revisions the
/// character holds, so a copy sent to the unit that left leaves no barrier waiting, and what
/// the barrier held goes out after the unit's burst.
pub fn attached(state state: State) -> #(State, List(Out)) {
  let #(barrier, release) =
    barrier.reattached(barrier: state.barrier, revisions: state.barrier.sent)
  let #(state, released) =
    chat_step.released_with_chat(
      state: State(
        ..state,
        barrier:,
        unit_ended: False,
        probing: [],
        reported_zone: 0,
      ),
      release:,
    )
  let joined =
    visit_step.visitors_group(
      visiting: state.visiting,
      effect: visit.JoinsVisitors,
    )
  let released = list.append(joined, released)
  // A new unit shows no guild until it is told.
  case guild.nameplate(state.guild) {
    Some(shown) -> {
      let #(state, out) = guild_step.guild_shown(state:, nameplate: Some(shown))
      #(state, list.append(released, [out]))
    }
    None -> #(state, released)
  }
}

/// The ask the character has out ended: the table says what next
/// (genesis_prime/character/character_ask), and the kind's rule reads the answer.
fn answered(
  state state: State,
  rules rules: Rules,
  now now: Now,
  outcome outcome: character_ask.Outcome,
) -> #(State, List(Out)) {
  case state.asking {
    None -> character_step.dropped(state:, what: "an answer with no ask out")
    Some(kind) -> {
      let state = State(..state, asking: None)
      case character_ask.next(kind:, outcome:) {
        character_ask.ReadStore(reading:) ->
          read_store(state:, rules:, now:, reading:)
        character_ask.ReadWorld(..) ->
          panic as "not built: the character's load is the entry's own"
        character_ask.ReadMap(answer:) ->
          read_map(state:, rules:, kind:, answer:)
        character_ask.ReadTrades(delivery:) ->
          trade_step.trade_delivered(state:, rules:, now:, delivery:)
        character_ask.ReadBank(guild:, seq:, answer:) ->
          guild_step.bank_money_answered(state:, guild:, seq:, answer:)
        character_ask.ReadGuildItems(seq:, facts:, bag:) ->
          guild_step.bank_items_answered(
            state:,
            rules:,
            now:,
            facts:,
            seq:,
            bag:,
          )
        character_ask.NoMapHolds -> travel_step.left_answered(state:, rules:)
        character_ask.NotAnswered(text:) ->
          travel_step.not_summoned(state:, text:)
        character_ask.MailUnlisted(text:) ->
          mail_step.mail_told(state:, effects: mail.unlisted(text:))
        character_ask.AccountFriendsUnlisted(text:) -> #(
          State(
            ..state,
            account_friends: account_friends.unlisted(
              state: state.account_friends,
            ),
          ),
          [Log(level: LogWarning, text:)],
        )
        character_ask.OwedAgain(text:) -> owed_again(state:, text:)
        character_ask.MarketUnanswered(asking:, intent:, text:) ->
          market_step.market_unanswered(state:, now:, asking:, intent:, text:)
        character_ask.AuctionUnanswered(asking:, intent:, text:) ->
          market_step.auction_unanswered(state:, now:, asking:, intent:, text:)
        character_ask.SaveUnanswered(outcome:, saved:) ->
          save_step.save_unanswered(
            state:,
            rules:,
            now:,
            kind:,
            outcome:,
            saved:,
          )
        character_ask.ExpiryUnanswered(text:) -> #(state, [
          Log(level: LogWarning, text:),
          ..holding_step.items_asked_later()
        ])
        character_ask.Lost(..) as next
        | character_ask.Unanswered(..) as next
        | character_ask.Stopped as next
        | character_ask.NotAsked(..) as next ->
          case
            character_ask.saved_then(kind:),
            character_step.save_held(state:)
          {
            Some(_), _ -> #(
              State(..state, retry: None),
              ended_without_a_save(kind:, next:),
            )
            // Another ask failing while an end's or a camp's save waits for its retry ends
            // nothing, so its line is logged and a stop of its wait leaves nothing: the held save
            // is the one the end or the leave waits for, and its retry ends it.
            None, True -> #(state, failed_while_a_save_is_held(next:))
            None, False -> #(state, ended_without_a_save(kind:, next:))
          }
      }
    }
  }
}

/// A save of the server's own that the next play owes again got no answer: one warning, and the
/// titles and recipes still owed wait for that play too, so a store that is away is not asked at
/// each input. While a judging has no answer (`character.StandsAsked`) the subjects owed to the
/// achievements are dropped as well: the next boundary would otherwise ask the judging again at
/// once, for as long as the store is away. The next event asks it.
fn owed_again(state state: State, text text: String) -> #(State, List(Out)) {
  let #(achievements_owed, dropped) = case state.stands {
    character.StandsAsked(..) -> #(
      [],
      "; "
        <> int.to_string(list.length(state.achievements_owed))
        <> " subjects owed to the achievements are dropped",
    )
    character.StandsOwed(..) | character.StandsJudged -> #(
      state.achievements_owed,
      "",
    )
  }
  #(State(..state, titles_owed: [], recipes_owed: [], achievements_owed:), [
    Log(
      level: LogWarning,
      text: text <> "; the next play owes it again" <> dropped,
    ),
  ])
}

/// The store's answer, read by the rule of the kind that asked for it: the table gave the kind's
/// data with the answer.
fn read_store(
  state state: State,
  rules rules: Rules,
  now now: Now,
  reading reading: character_ask.Reading,
) -> #(State, List(Out)) {
  case reading {
    character_ask.ReadHomeFound(by:, name:, seq:, facts:, answer:) ->
      home_step.home_found(state:, rules:, by:, name:, seq:, facts:, answer:)
    character_ask.ReadHomeRead(rows:, facts:, answer:) ->
      home_step.home_read(state:, rules:, rows:, facts:, answer:)
    character_ask.ReadPrivacySaved(level:, seq:, answer:) ->
      home_step.privacy_saved(state:, level:, seq:, answer:)
    character_ask.ReadHomesListed(seq:, answer:) ->
      home_step.homes_listed(state:, rules:, seq:, answer:)
    character_ask.ReadNeighbourFound(by:, name:, answer:) ->
      friendship_step.neighbour_found(state:, by:, name:, answer:)
    character_ask.ReadNeighbouring(asked:, answer:) ->
      friendship_step.neighbouring_answered(
        state:,
        rules:,
        now:,
        asked:,
        answer:,
      )
    character_ask.ReadTurnIn(turn_in:, facts:, seq:, answer:) ->
      quest_step.turn_in_answered(
        state:,
        rules:,
        now:,
        turn_in:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadResettingAmps(saved:, frames:, seq:, answer:) ->
      ability_step.amp_reset_answered(
        state:,
        rules:,
        saved:,
        frames:,
        seq:,
        answer:,
      )
    character_ask.ReadMovingItem(moving:, facts:, seq:, answer:) ->
      item_step.move_answered(
        state:,
        rules:,
        now:,
        moving:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadMovingSatchel(moving:, facts:, seq:, answer:) ->
      item_step.satchel_move_answered(
        state:,
        rules:,
        now:,
        moving:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadBuying(purchase:, facts:, seq:, answer:) ->
      vendor_step.buy_answered(
        state:,
        rules:,
        now:,
        purchase:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadSelling(sale:, facts:, seq:, answer:) ->
      vendor_step.sale_answered(
        state:,
        rules:,
        now:,
        sale:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadRepairing(repair:, facts:, seq:, answer:) ->
      vendor_step.repair_answered(
        state:,
        rules:,
        now:,
        repair:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadChangingRunes(change:, facts:, seq:, answer:) ->
      item_step.runes_answered(
        state:,
        rules:,
        now:,
        change:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadConverting(converting:, facts:, seq:, answer:) ->
      item_step.conversion_answered(
        state:,
        rules:,
        now:,
        converting:,
        facts:,
        seq:,
        answer:,
      )
    character_ask.ReadGranting(grant:, answer:) ->
      currency_step.grant_answered(state:, rules:, grant:, answer:)
    character_ask.ReadTakingCash(
      loot_id:,
      currency_type_id:,
      held:,
      looter_unit_id:,
      answer:,
    ) ->
      loot_step.cash_taken_answered(
        state:,
        now:,
        loot_id:,
        currency_type_id:,
        held:,
        looter_unit_id:,
        answer:,
      )
    character_ask.ReadPayingFare(fare:, for:, answer:) ->
      travel_step.fare_paid_answered(state:, fare:, for:, answer:)
    character_ask.ReadSpending(ref:, item:, spend:, facts:, gives:, answer:) ->
      item_step.spend_answered(
        state:,
        rules:,
        now:,
        ref:,
        item:,
        spend:,
        facts:,
        gives:,
        answer:,
      )
    character_ask.ReadSave(then:, answer:) ->
      save_step.save_answered(state:, rules:, now:, then:, answer:)
    character_ask.ReadLearning(messages:, answer:) ->
      tradeskill_step.learn_answered(
        state:,
        rules:,
        messages:,
        by: TaughtByPlayer,
        answer:,
      )
    character_ask.ReadLearningReward(messages:, answer:) ->
      tradeskill_step.learn_answered(
        state:,
        rules:,
        messages:,
        by: TaughtByReward(now_filetime: now.filetime),
        answer:,
      )
    character_ask.ReadTradeskilling(changes:, facts:, seq:, answer:) ->
      tradeskill_step.tradeskill_answered(
        state:,
        rules:,
        now:,
        facts:,
        changes:,
        seq:,
        answer:,
      )
    character_ask.ReadChangingTalents(request:, seq:, answer:) ->
      tradeskill_step.talents_answered(state:, rules:, request:, seq:, answer:)
    character_ask.ReadSavingTaxiNode(node_id:, seq:, answer:) ->
      travel_step.taxi_node_answered(state:, node_id:, seq:, answer:)
    character_ask.ReadUnlocking(unlock:, seq:, answer:) ->
      path_step.unlock_answered(state:, unlock:, seq:, answer:)
    character_ask.ReadClaimingDailyLogin(placed:, answer:) ->
      reward_step.daily_login_answered(state:, rules:, now:, placed:, answer:)
    character_ask.ReadClaimingRewardTrack(grow:, credits_held:, answer:) ->
      reward_step.reward_track_claim_answered(
        state:,
        rules:,
        now:,
        grow:,
        credits_held:,
        answer:,
      )
    character_ask.ReadTakingAccountItem(
      seq:,
      entry_id:,
      keeps_entry:,
      grant:,
      answer:,
    ) ->
      item_store_step.account_item_take_answered(
        state:,
        rules:,
        now:,
        seq:,
        entry_id:,
        keeps_entry:,
        grant:,
        answer:,
      )
    character_ask.ReadGivingAccountItem(answer:) ->
      item_store_step.account_item_given(state:, rules:, answer:)
    character_ask.ReadBuyingOffer(seq:, account_currency_type_id:, answer:) ->
      item_store_step.offer_bought_answered(
        state:,
        rules:,
        seq:,
        account_currency_type_id:,
        answer:,
      )
    character_ask.ReadListingPurchases(seq:, answer:) ->
      item_store_step.purchases_listed(state:, seq:, answer:)
    character_ask.ReadUnlockingGeneric(item:, spend:, entries:, answer:) ->
      item_step.generic_unlock_answered(
        state:,
        rules:,
        now:,
        item:,
        spend:,
        entries:,
        answer:,
      )
    character_ask.ReadCrafting(crafted:, facts:, answer:) ->
      craft_step.craft_answered(state:, rules:, now:, crafted:, facts:, answer:)
    character_ask.ReadGridCraft(save:, answer:) ->
      craft_step.grid_answered(state:, rules:, now:, save:, answer:)
    character_ask.ReadGathering(gain:, facts:, answer:) ->
      craft_step.gather_answered(state:, rules:, now:, gain:, facts:, answer:)
    character_ask.ReadOpeningBag(
      bag:,
      bag_after:,
      yields:,
      placed:,
      satchel:,
      answer:,
    ) ->
      loot_bag_step.loot_bag_answered(
        state:,
        rules:,
        now:,
        bag:,
        bag_after:,
        yields:,
        placed:,
        satchel:,
        answer:,
      )
    character_ask.ReadChanging(change:, seq:, place:, answer:) ->
      path_step.change_answered(state:, rules:, change:, seq:, place:, answer:)
    character_ask.ReadSavingAchievements(changes:, answer:) ->
      achievement_step.achievements_answered(
        state:,
        rules:,
        now:,
        changes:,
        answer:,
      )
    character_ask.ReadClaimingPathReward(path_reward_id:, grow:, answer:) ->
      path_step.path_reward_answered(
        state:,
        rules:,
        now:,
        path_reward_id:,
        grow:,
        answer:,
      )
    character_ask.ReadSavingPathMissions(
      missions:,
      path_experience:,
      total:,
      answer:,
    ) ->
      path_step.path_missions_answered(
        state:,
        missions:,
        path_experience:,
        total:,
        answer:,
      )
    character_ask.ReadBinding(bind_point_id:, answer:) ->
      travel_step.bind_answered(state:, bind_point_id:, answer:)
    character_ask.ReadInfo(asked:, answer:) ->
      info_step.info_read(state:, asked:, answer:)
    character_ask.ReadFound(then:, answer:) ->
      friendship_step.friendship_found(state:, rules:, then:, answer:)
    character_ask.ReadListing(change:, answer:) ->
      friendship_step.friendship_listed(state:, change:, answer:)
    character_ask.ReadMailRecipient(draft:, facts:, seq:, answer:) ->
      mail_step.mail_found(state:, rules:, draft:, facts:, seq:, answer:)
    character_ask.ReadMailSent(parcel:, facts:, seq:, answer:) ->
      mail_step.mail_sent(state:, rules:, now:, parcel:, facts:, seq:, answer:)
    character_ask.ReadMailTaken(take:, facts:, seq:, answer:) ->
      mail_step.mail_taken(state:, rules:, now:, take:, facts:, seq:, answer:)
    character_ask.ReadMailListed(listing:, answer:) ->
      mail_step.mail_listed(state:, rules:, listing:, answer:)
    character_ask.ReadMailOpened(seq:, answer:) ->
      mail_step.mail_opened(state:, seq:, answer:)
    character_ask.ReadMailDeleted(mail_ids:, seq:, answer:) ->
      mail_step.mail_deleted(state:, mail_ids:, seq:, answer:)
    character_ask.ReadMarket(asking:, intent:, answer:) ->
      market_step.market_answered(
        state:,
        rules:,
        now:,
        asking:,
        intent:,
        answer:,
      )
    character_ask.ReadAuction(asking:, intent:, answer:) ->
      market_step.auction_answered(
        state:,
        rules:,
        now:,
        asking:,
        intent:,
        answer:,
      )
    character_ask.ReadSwap(invite:, attempt:, swap:, answer:) ->
      trade_step.swap_answered(
        state:,
        rules:,
        now:,
        invite:,
        attempt:,
        swap:,
        answer:,
      )
    character_ask.ReadReportSaved(answer:) ->
      report_step.report_told(state:, effects: report.saved(answer:))
    character_ask.ReadReportedPlayerFound(facts:, own_realm:, answer:) ->
      case report.found_player(facts:, own: state.character_id, answer:) {
        Ok(plan) -> report_step.report_planned(state:, plan:, own_realm:)
        Error(Nil) -> #(state, [
          Ends(
            level: LogError,
            text: "the find of the character a report names was answered with none a find has",
          ),
        ])
      }
    character_ask.ReadPlayerReportSaved(ignore:, own_realm:, answer:) ->
      report_step.player_report_saved(
        state:,
        rules:,
        ignore:,
        own_realm:,
        answer:,
      )
    character_ask.ReadKeySetLoaded(set_id:, answer:) ->
      keys_step.keys_told(state:, effects: keys.loaded(set_id:, answer:))
    character_ask.ReadKeySetSaved(answer:) ->
      keys_step.keys_told(state:, effects: keys.saved(answer:))
    character_ask.ReadKeySetKindSaved(kind:, answer:) ->
      keys_step.key_set_kind_saved(state:, kind:, answer:)
    character_ask.ReadOwnStatusSaved(write:, answer:) ->
      friendship_step.own_status_saved(state:, rules:, write:, answer:)
    character_ask.ReadAccountFriends(answer:) ->
      friendship_step.account_friends_listed(state:, rules:, now:, answer:)
    character_ask.ReadAccountFriendsWritten(sent:, answer:) ->
      friendship_step.account_friends_written(state:, rules:, sent:, answer:)
    character_ask.ReadAccepting(invite:, answer:) ->
      friendship_step.friendship_accepted(state:, invite:, answer:)
    character_ask.ReadDecor(save:, answer:) ->
      decor_step.decor_answered(state:, rules:, now:, save:, answer:)
    character_ask.ReadSettling(asker: character_ask.DevCommand, answer:) ->
      home_step.settle_answered(state:, answer:)
    character_ask.ReadSettling(asker: character_ask.HousingQuest, answer:) ->
      home_step.home_answered(state:, answer:)
    character_ask.ReadSavingTitle(
      title_id:,
      received_unix_seconds:,
      source:,
      answer:,
    ) ->
      title_step.titles_answered(
        state:,
        rules:,
        title_id:,
        received_unix_seconds:,
        source:,
        answer:,
      )
    character_ask.ReadRevokingTitle(title_id:, answer:) ->
      title_step.title_revoke_answered(state:, title_id:, answer:)
    character_ask.ReadSavingShownTitle(title_id:, answer:) ->
      title_step.title_show_answered(state:, title_id:, answer:)
    character_ask.ReadFoundingGuild(founding:, held:, seq:, answer:) ->
      guild_step.guild_founded(
        state:,
        rules:,
        now:,
        founding:,
        held:,
        seq:,
        answer:,
      )
  }
}

/// The map's answer that is the ask's own, read by the rule of its kind: a summon's is one
/// system line, a leave's is `left_answered`.
fn read_map(
  state state: State,
  rules rules: Rules,
  kind kind: character_ask.Kind,
  answer answer: map_message.Outgoing,
) -> #(State, List(Out)) {
  case kind {
    character_ask.LeavingMap(..) -> travel_step.left_answered(state:, rules:)
    character_ask.Summoning(..) ->
      case answer {
        map_message.NotSummoned(reason:) ->
          travel_step.not_summoned(
            state:,
            text: travel_step.not_summoned_text(reason:),
          )
        map_message.Summoned(..) -> #(state, [])
        map_message.Joined(..)
        | map_message.NotJoined(..)
        | map_message.Left
        | map_message.StartsUnit(..)
        | map_message.UnitFailedToStart(..)
        | map_message.Seen(..)
        | map_message.Unseen(..)
        | map_message.Relayed(..)
        | map_message.Retire
        | map_message.Walk(..)
        | map_message.Approached(..)
        | map_message.Withdrew(..)
        | map_message.PlayerDied(..)
        | map_message.CasterGone(..)
        | map_message.ToldCreature(..)
        | map_message.Looked(..)
        | map_message.Noticed(..)
        | map_message.CopyUse(..)
        | map_message.CopyReset(..) ->
          panic as "the table reads only a summon's own answers for a summon"
      }
    character_ask.Visiting(visit:) -> #(state, [
      ToUnit(unit_message.EntranceAnswered(
        from: state.address,
        visit:,
        in_use: answer == map_message.CopyUse(in_use: True),
      )),
    ])
    character_ask.Resetting(asker:, world_id:, rest:, kept:) ->
      instance_step.reset_answered(
        state:,
        asker:,
        world_id:,
        rest:,
        kept:,
        done: answer == map_message.CopyReset(reset: True),
      )
    character_ask.Joining ->
      panic as "world entry reads a join's answer, not the character"
    character_ask.TurningIn(..)
    | character_ask.SavingPlace(..)
    | character_ask.MovingItem(..)
    | character_ask.MovingSatchel(..)
    | character_ask.Buying(..)
    | character_ask.Selling(..)
    | character_ask.Repairing(..)
    | character_ask.ChangingRunes(..)
    | character_ask.Converting(..)
    | character_ask.Granting(..)
    | character_ask.TakingCash(..)
    | character_ask.PayingFare(..)
    | character_ask.Spending(..)
    | character_ask.Learning(..)
    | character_ask.LearningReward(..)
    | character_ask.Tradeskilling(..)
    | character_ask.ChangingTalents(..)
    | character_ask.Unlocking(..)
    | character_ask.ClaimingDailyLogin(..)
    | character_ask.ClaimingRewardTrack(..)
    | character_ask.TakingAccountItem(..)
    | character_ask.GivingAccountItem
    | character_ask.BuyingOffer(..)
    | character_ask.ListingPurchases(..)
    | character_ask.UnlockingGeneric(..)
    | character_ask.OpeningBag(..)
    | character_ask.Crafting(..)
    | character_ask.GridCrafting(..)
    | character_ask.Gathering(..)
    | character_ask.Changing(..)
    | character_ask.SavingAchievements(..)
    | character_ask.JudgingAchievements(..)
    | character_ask.SavingPathMissions(..)
    | character_ask.ClaimingPathReward(..)
    | character_ask.SavingTitle(..)
    | character_ask.SavingTaxiNode(..)
    | character_ask.RevokingTitle(..)
    | character_ask.SavingShownTitle(..)
    | character_ask.FoundingGuild(..)
    | character_ask.ResettingAmps(..)
    | character_ask.Binding(..)
    | character_ask.Informing(..)
    | character_ask.Finding(..)
    | character_ask.Listing(..)
    | character_ask.FindingMailRecipient(..)
    | character_ask.SendingMail(..)
    | character_ask.ListingMail(..)
    | character_ask.OpeningMail(..)
    | character_ask.TakingMail(..)
    | character_ask.DeletingMail(..)
    | character_ask.Marketing(..)
    | character_ask.Auctioning(..)
    | character_ask.SavingReport
    | character_ask.FindingReportedPlayer(..)
    | character_ask.SavingPlayerReport(..)
    | character_ask.LoadingKeySet(..)
    | character_ask.SavingKeySet
    | character_ask.SavingKeySetKind(..)
    | character_ask.SavingOwnStatus(..)
    | character_ask.ListingAccountFriends
    | character_ask.WritingAccountFriends(..)
    | character_ask.Accepting(..)
    | character_ask.Settling(..)
    | character_ask.SavingPrivacy(..)
    | character_ask.Decorating(..)
    | character_ask.FindingHome(..)
    | character_ask.ReadingHome(..)
    | character_ask.ListingHomes(..)
    | character_ask.FindingNeighbour(..)
    | character_ask.Neighbouring(..)
    | character_ask.Readying
    | character_ask.Swapping(..)
    | character_ask.BankingGuild(..)
    | character_ask.Loading ->
      panic as "the table reads a map's answer only for a kind that asks the map"
  }
}

/// What an ask of another kind that ended with no answer leaves while an end's or a camp's save
/// is held: its line, and no end, for the held save's retry ends it. A stop of its wait
/// leaves nothing, for the held save's wait goes on. It reads the same four answers as
/// `ended_without_a_save`, which ends the connection with them.
fn failed_while_a_save_is_held(next next: character_ask.Next) -> List(Out) {
  case next {
    character_ask.Lost(text:) | character_ask.NotAsked(text:) -> [
      Log(level: LogError, text:),
    ]
    character_ask.Unanswered(text:) -> [Log(level: LogWarning, text:)]
    character_ask.Stopped -> []
    character_ask.SaveUnanswered(..)
    | character_ask.ReadStore(..)
    | character_ask.ReadWorld(..)
    | character_ask.ReadMap(..)
    | character_ask.ReadTrades(..)
    | character_ask.ReadBank(..)
    | character_ask.ReadGuildItems(..)
    | character_ask.NoMapHolds
    | character_ask.NotAnswered(..)
    | character_ask.MailUnlisted(..)
    | character_ask.AccountFriendsUnlisted(..)
    | character_ask.OwedAgain(..)
    | character_ask.MarketUnanswered(..)
    | character_ask.AuctionUnanswered(..)
    | character_ask.ExpiryUnanswered(..) ->
      panic as "an answer for the ask's own rule is read, and a save that got none is decided by its own rule"
  }
}

/// What an ask that ended with no answer for its own rule to read leaves for the host.
fn ended_without_a_save(
  kind kind: character_ask.Kind,
  next next: character_ask.Next,
) -> List(Out) {
  case next {
    character_ask.Stopped -> [StopsWaiting]
    character_ask.Lost(text:) -> [Ends(level: LogError, text:)]
    character_ask.Unanswered(text:) -> [Ends(level: LogWarning, text:)]
    character_ask.NotAsked(text:) ->
      case character_ask.saved_then(kind:) {
        Some(then) ->
          case then {
            after_save.Leaving(..) -> [
              Log(level: LogError, text:),
              SaveDone(then:),
            ]
            after_save.Playing | after_save.Camped | after_save.Rejoining(..) -> [
              Ends(level: LogError, text:),
            ]
          }
        None -> [Ends(level: LogError, text:)]
      }
    character_ask.SaveUnanswered(..)
    | character_ask.ReadStore(..)
    | character_ask.ReadWorld(..)
    | character_ask.ReadMap(..)
    | character_ask.ReadTrades(..)
    | character_ask.ReadBank(..)
    | character_ask.ReadGuildItems(..)
    | character_ask.NoMapHolds
    | character_ask.NotAnswered(..)
    | character_ask.MailUnlisted(..)
    | character_ask.AccountFriendsUnlisted(..)
    | character_ask.OwedAgain(..)
    | character_ask.MarketUnanswered(..)
    | character_ask.AuctionUnanswered(..)
    | character_ask.ExpiryUnanswered(..) ->
      panic as "an answer for the ask's own rule is read, and a save that got none is decided by its own rule"
  }
}

/// The end of one of the character's watches: the guilds service's, which is watched again;
/// the trades service's; the groups service's; a friend invite's; or the one a whisper's target
/// is found through, where the speaker is answered 0x1d9 and the whisper forgotten. `Error(Nil)`
/// when the watch is none of theirs.
pub fn watch_ended(
  state state: State,
  rules rules: Rules,
  watch watch: step.WatchId,
  end end: step.EndKind,
) -> Result(#(State, List(Out)), Nil) {
  guild.watch_ended(
    state: state.guild,
    player: guild_step.guild_player(state:, rules:),
    watch:,
    end:,
  )
  |> result.map(guild_step.guild_decided(state:, decided: _))
  |> result.lazy_or(fn() {
    custom_channels.watch_ended(
      state: state.channels,
      player: chat_step.channel_player(state:, rules:),
      watch:,
      end:,
    )
    |> result.map(chat_step.channels_decided(state:, decided: _))
  })
  |> result.lazy_or(fn() {
    trade.watch_ended(trade: state.trade, watch:)
    |> result.map(trade_step.trade_decided(state:, decided: _))
  })
  |> result.lazy_or(fn() {
    group.watch_ended(group: state.group, watch:, end:)
    |> result.map(group_step.group_decided(state:, decided: _))
  })
  |> result.lazy_or(fn() {
    use #(invites, effects) <- result.map(friend_invite.watch_ended(
      invites: state.invites,
      watch:,
    ))
    friendship_step.invite_decided(state:, invites:, effects:)
  })
  |> result.lazy_or(fn() {
    use #(chat, effects) <- result.map(chat.watch_ended(
      chat: state.chat,
      watch:,
    ))
    chat_step.chat_decided(state:, chat:, effects:)
  })
}

/// A client intent the unit forwarded with the facts it read. Only the ability builder's save
/// is forwarded in part 7a1.
fn forwarded(
  state state: State,
  rules rules: Rules,
  now now: Now,
  seq seq: Int,
  intent intent: intent_character.Intent,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  case intent {
    intent_character.ActionSetSaved(save:) ->
      ability_step.bars_saved(state:, rules:, seq:, save:, facts:)
    intent_character.Interaction(asked:) ->
      quest_step.talked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Quest(asked:) ->
      quest_step.quest_asked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.QuestTurnedIn(turn_in:) ->
      quest_step.turn_in_asked(
        state:,
        rules:,
        now:,
        seq:,
        facts:,
        message: turn_in,
      )
    intent_character.Inventory(asked:) ->
      item_step.moved(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.SatchelMove(asked:) ->
      item_step.satchel_moved(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Purchase(buy:) ->
      vendor_step.bought(state:, rules:, now:, seq:, facts:, buy:)
    intent_character.LootTake(take:) ->
      loot_step.loot_take_asked(state:, rules:, seq:, facts:, take:)
    intent_character.LootVacuum ->
      loot_step.loot_vacuum_asked(state:, rules:, seq:, facts:)
    intent_character.BuyBack(back:) ->
      vendor_step.bought_back(state:, rules:, now:, seq:, facts:, back:)
    intent_character.Sale(asked:) ->
      vendor_step.sold(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.TradeskillLearn(learn:, replaced:) ->
      tradeskill_step.tradeskill_taken(
        state:,
        rules:,
        seq:,
        facts:,
        learn:,
        replaced:,
      )
    intent_character.GridCraft(asked:) ->
      craft_step.grid_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Talent(asked:) ->
      tradeskill_step.talent_asked(state:, rules:, seq:, asked:)
    intent_character.Chat(..) ->
      panic as "the chat is the character's own and is not forwarded by the unit"
    intent_character.Info(..) ->
      panic as "the info request is the character's own and is not forwarded by the unit"
    intent_character.Friendship(..) ->
      panic as "the friendship request is the character's own and is not forwarded by the unit"
    intent_character.FriendWindow(asked:) ->
      friendship_step.friend_window_asked(state:, rules:, seq:, asked:)
    intent_character.Group(..) ->
      panic as "the group request is the character's own and is not forwarded by the unit"
    intent_character.GuildOperation(..) | intent_character.GuildBankTab(..) ->
      panic as "the guild request is the character's own and is not forwarded by the unit"
    intent_character.Channel(..) ->
      panic as "the channel request is the character's own and is not forwarded by the unit"
    intent_character.GuildRegister(register:) ->
      guild_step.guild_registered(state:, rules:, seq:, facts:, register:)
    intent_character.Instance(asked:) ->
      instance_step.instance_taken(state:, rules:, seq:, facts:, asked:)
    intent_character.Finder(asked:) ->
      instance_step.finder_taken(state:, rules:, seq:, facts:, asked:)
    intent_character.GuildInviteResponse(..) ->
      panic as "the guild invite answer is the character's own and is not forwarded by the unit"
    intent_character.Mail(asked:) ->
      mail_step.mail_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Report(..) ->
      panic as "the report request is the character's own and is not forwarded by the unit"
    intent_character.Keys(..) ->
      panic as "the key bindings request is the character's own and is not forwarded by the unit"
    intent_character.DailyLogin ->
      panic as "the daily login claim is the character's own and is not forwarded by the unit"
    intent_character.RewardTrackClaim(..) ->
      panic as "the reward track claim is the character's own and is not forwarded by the unit"
    intent_character.TitleShowRequest(..) ->
      panic as "the title show request is the character's own and is not forwarded by the unit"
    intent_character.GenericUnlock(..) ->
      panic as "the generic unlock request is the character's own and is not forwarded by the unit"
    intent_character.ChallengeChoice(..) ->
      panic as "the challenge choice is the character's own and is not forwarded by the unit"
    intent_character.ItemSalvage(..) ->
      panic as "the salvage request is the character's own and is not forwarded by the unit"
    intent_character.RewardRotationAsked(..) ->
      panic as "the rotation request is the character's own and is not forwarded by the unit"
    intent_character.FlightPurchase(..) ->
      panic as "the flight purchase request is the character's own and is not forwarded by the unit"
    intent_character.Roll(..) ->
      panic as "the random roll request is the character's own and is not forwarded by the unit"
    intent_character.Emote(..) ->
      panic as "the emote message is the character's own and is not forwarded by the unit"
    intent_character.Who(..) ->
      panic as "the who request is the character's own and is not forwarded by the unit"
    intent_character.AmpReset(request:) ->
      ability_step.amp_reset_asked(state:, rules:, now:, seq:, facts:, request:)
    intent_character.ActionSetSwitched(request:) ->
      ability_step.set_switched(state:, rules:, seq:, request:, facts:)
    intent_character.ChairSit(request:) ->
      seat_step.chair_sit_asked(state:, rules:, seq:, facts:, request:)
    intent_character.PathUnlock(request:) ->
      path_step.path_unlock_asked(
        state:,
        rules:,
        seq:,
        facts:,
        path: request.path,
      )
    intent_character.PathChange(request:) ->
      path_step.path_change_asked(state:, rules:, now:, seq:, facts:, request:)
    intent_character.PathPlace(request:) ->
      path_step.path_place_claimed(state:, rules:, seq:, facts:, request:)
    intent_character.AccountItemTake(request:) ->
      item_store_step.account_item_take_requested(
        state:,
        rules:,
        now:,
        seq:,
        facts:,
        entry_id: request.entry_id,
      )
    intent_character.Trade(asked:) ->
      trade_step.trade_asked(state:, rules:, now:, seq:, facts:, asked:)
    intent_character.Market(asked:) ->
      market_step.market_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Auction(asked:) ->
      market_step.auction_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.ItemStore(asked:) ->
      item_store_step.item_store_asked(state:, rules:, now:, seq:, asked:)
    intent_character.Decor(asked:) ->
      decor_step.decor_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.Repair(asked: repair_asked.VendorRepair(message:)) ->
      vendor_step.repair_taken(state:, rules:, seq:, facts:, repair: message)
    intent_character.Conversion(asked: conversion_asked.ResourceConvert(
      message:,
    )) ->
      item_step.conversion_taken(
        state:,
        rules:,
        now:,
        seq:,
        facts:,
        request: message,
      )
    intent_character.HousingPlug(asked:) ->
      decor_step.plug_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.HousingVisit(asked:) ->
      home_step.visit_asked(state:, rules:, seq:, facts:, asked:)
    intent_character.RuneSlots(asked:) ->
      case rune_edit.received(asked:) {
        rune_edit.Fill(message:) ->
          item_step.rune_fill_requested(state:, rules:, facts:, seq:, message:)
        rune_edit.Shape(asked:) ->
          item_step.rune_slot_asked(state:, rules:, facts:, seq:, asked:)
      }
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankMoneyRequest(
      message:,
    )) -> guild_step.bank_money_asked(state:, rules:, seq:, facts:, message:)
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankTabOpen(
      message:,
    )) ->
      guild_step.bank_tab_asked(state:, rules:, now:, seq:, facts:, message:)
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankItemMove(
      message:,
    )) ->
      guild_step.bank_item_asked(
        state:,
        rules:,
        seq:,
        facts:,
        realm_id: message.realm_id,
        guild_id: message.guild_id,
        judged: guild_items.bank_move(message:, holds: _),
        now:,
      )
    intent_character.GuildBank(asked: guild_bank_asked.GuildBankBagMove(
      message:,
    )) ->
      guild_step.bank_item_asked(
        state:,
        rules:,
        seq:,
        facts:,
        realm_id: message.realm_id,
        guild_id: message.guild_id,
        judged: guild_items.bag_move(message:, holds: _),
        now:,
      )
  }
}

fn event_taken(
  state state: State,
  rules rules: Rules,
  now now: Now,
  facts facts: unit_facts.Facts,
  event event: character_message.Event,
) -> #(State, List(Out)) {
  case event {
    character_message.TradeTold(tell:) ->
      trade_step.trade_decided(
        state:,
        decided: trade.told(
          trade: state.trade,
          player: trade_step.trade_player(state:, rules:, facts:),
          tell:,
        ),
      )
    character_message.Gathered(gathered:) ->
      craft_step.gather_taken(state:, rules:, gathered:, facts:)
    character_message.Killed(credit:) -> {
      let assert Ok(row) =
        creature2.get(tables: rules.tables, id: credit.creature_id)
        as "a kill's creature row is in the tables the map spawned it from"
      let slain =
        killed_unit.of(
          sets: rules.quests.creature_sets,
          creature_id: credit.creature_id,
          faction_id: credit.faction_id,
          row:,
        )
      let event =
        objective_event.Killed(
          target: slain,
          checklist_index: credit.checklist_index,
          difficulty: creature2.creature2_difficulty_id(row),
          hostile: event_step.killed_hostile(state:, rules:, credit:),
        )
      let before = state.quests
      let #(state, told) =
        quest_progress_step.counted_by(state:, rules:, now:, facts:, event:)
      let state =
        path_step.path_subjects_owed(state:, rules:, subjects: [
          path_mission.Killed(unit: slain),
        ])
      case credit.share {
        // A collect item of such a kill has no corpse to lie on: it goes to the bags, as for
        // a use.
        kill_credit.QuestOnly -> {
          let state =
            event_step.collect_owed_by(
              state:,
              rules:,
              log: before,
              event:,
              corpse: None,
            )
          character_step.event_outs(state:, told:)
        }
        kill_credit.Full ->
          event_step.killed_in_full(
            state:,
            rules:,
            now:,
            credit:,
            slain:,
            before:,
            event:,
            told:,
          )
      }
    }
    character_message.Counted(event: counted) -> {
      let before = state.quests
      let #(state, told) =
        quest_progress_step.counted_by(
          state:,
          rules:,
          now:,
          facts:,
          event: counted,
        )
      let state =
        event_step.collect_owed_by(
          state:,
          rules:,
          log: before,
          event: counted,
          corpse: None,
        )
      let state =
        character_step.achievements_owed_by(
          state:,
          rules:,
          subjects: event_step.used_creatures(event: counted),
        )
      let state =
        path_step.path_subjects_owed(
          state:,
          rules:,
          subjects: event_step.used_units(event: counted),
        )
      character_step.event_outs(state:, told:)
    }
    character_message.Advanced(advances:, with:) -> {
      let #(state, told) =
        quest_progress_step.advanced_by(
          state:,
          rules:,
          now:,
          facts:,
          advancing: fn(log) {
            quest_advance.advance(
              log:,
              tables: rules.tables,
              advances:,
              with:,
              now_ms: now.monotonic_ms,
            )
          },
        )
      character_step.event_outs(state:, told:)
    }
    character_message.Moved -> {
      let #(state, told) =
        quest_progress_step.settled_by(state:, rules:, now:, facts:)
      character_step.event_outs(state:, told:)
    }
    character_message.ZoneChanged(world_zone_id:) ->
      event_step.zone_reported(
        state:,
        rules:,
        now:,
        world_zone_id:,
        place: facts.place,
        chat_step: chat.world_zone_reported(
          chat: state.chat,
          world_zone_id:,
          top_zones: top_zone.top_zones(rules.tables),
        ),
      )
    // Marked guess: the client's own behaviour for a dead sitter is not checked, and the
    // server stands the player up on death.
    // A claim the map has not answered is dropped with it: its answer gives the chair back.
    character_message.Died -> {
      let #(state, stands) = case seat.stood_by_death(seated: state.seat) {
        Some(frame) -> seat_step.stood(state:, frame:)
        None -> #(State(..state, claiming: None), [])
      }
      let #(state, worn) = item_step.worn_by_death(state:, rules:, now:, facts:)
      #(state, list.append(stands, worn))
    }
    character_message.EventEnded(event_id:, won: True, reward:) -> #(
      State(
        ..state,
        events_won: list.append(state.events_won, [
          character.Won(event_id:, reward:),
        ]),
      ),
      [],
    )
    character_message.EventEnded(won: False, ..) -> #(state, [])
    character_message.MapAnswered(answer:) ->
      case answer {
        map_answer.ChairClaimed(chair_unit_id:) ->
          seat_step.chair_claimed(state:, facts:, chair_unit_id:)
        map_answer.ChairRefused(chair_unit_id: _) -> #(
          State(..state, claiming: None),
          [],
        )
        map_answer.PlotChanged(change:) ->
          visit_step.visit_changed(state:, change:)
        map_answer.PropStood(decor_id:, unit_id:) ->
          character_step.writing(
            state,
            decor_prop.attached(
              held: state.props,
              realm_id: rules.realm_id,
              residence: visit.stood_on(
                visit: state.visiting,
                own: state.residence,
              ),
              decor_id:,
              unit_id:,
            ),
          )
      }
    character_message.TerrainReady(world_zone_id:) -> {
      let #(state, zoned) =
        event_step.zone_reported(
          state:,
          rules:,
          now:,
          world_zone_id:,
          place: facts.place,
          chat_step: chat.terrain_ready(
            chat: state.chat,
            world_zone_id:,
            top_zones: top_zone.top_zones(rules.tables),
          ),
        )
      let #(state, channelled) =
        chat_step.channels_decided(
          state:,
          decided: custom_channels.terrain_ready(state: state.channels),
        )
      #(state, list.append(zoned, channelled))
    }
  }
}

/// The host drew the entropy the turn-in being rolled needs: the store is asked.
fn drawn(
  state state: State,
  rules rules: Rules,
  now now: Now,
  entropy entropy: BitArray,
) -> #(State, List(Out)) {
  case state.rolling {
    None -> #(state, [
      Log(level: LogDebug, text: "entropy was drawn for no turn-in"),
    ])
    Some(character.Rolling(
      waiting: character.WaitingTurnIn(turn_in:, facts:, seq:),
      ..,
    )) ->
      quest_step.ask_turn_in(
        state: State(..state, rolling: None),
        rules:,
        now:,
        turn_in:,
        facts:,
        seq:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingLoot(drops:, corpse:, facts:),
      ..,
    )) ->
      loot_step.loot_drawn(
        state:,
        rules:,
        now:,
        drops:,
        corpse:,
        facts:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingPurchase(purchase:, facts:, seq:),
      ..,
    )) ->
      holding_step.ask_purchase(
        state: State(..state, rolling: None),
        rules:,
        purchase:,
        facts:,
        seq:,
        entropy:,
      )
    Some(character.Rolling(waiting: character.WaitingBagOpen(bag:, drops:), ..)) ->
      loot_bag_step.bag_drawn(
        state: State(..state, rolling: None),
        rules:,
        now:,
        bag:,
        drops:,
        entropy:,
      )
    Some(character.Rolling(waiting: character.WaitingRoll(realm:, range:), ..)) ->
      roll_step.roll_drawn(
        state: State(..state, rolling: None),
        realm:,
        range:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingAdditive(addition:, seq:),
      ..,
    )) ->
      craft_step.additive_drawn(
        state: State(..state, rolling: None),
        rules:,
        addition:,
        seq:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingCircuitStart(starting:, facts:),
      ..,
    )) ->
      craft_step.circuit_start_drawn(
        state: State(..state, rolling: None),
        rules:,
        starting:,
        facts:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingCircuitRoll(judged:, held:, facts:),
      ..,
    )) ->
      craft_step.circuit_rolled(
        state: State(..state, rolling: None),
        rules:,
        judged:,
        held:,
        facts:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingRuneSlot(asked:, facts:, seq:),
      ..,
    )) ->
      item_step.rune_slot_drawn(
        state: State(..state, rolling: None),
        rules:,
        asked:,
        facts:,
        seq:,
        entropy:,
      )
    Some(character.Rolling(
      waiting: character.WaitingGather(gathered:, facts:),
      ..,
    )) ->
      craft_step.gather_drawn(
        state: State(..state, rolling: None),
        rules:,
        now:,
        gathered:,
        facts:,
        entropy:,
      )
  }
}

fn timer_fired(
  state state: State,
  rules rules: Rules,
  now now: Now,
  timer timer: character_message.Timer,
) -> #(State, List(Out)) {
  case timer {
    character_message.MailTimer -> mail_step.mail_waiting(state:, rules:)
    character_message.MarketTimer -> market_step.market_due(state:, rules:)
    character_message.AuctionTimer -> market_step.auction_due(state:, rules:)
    character_message.SaveTimer -> {
      let #(state, outs) =
        save_step.pull(state:, rules:, now:, then: after_save.Playing)
      #(state, [StartsSaveTimer, ..outs])
    }
    character_message.QuestResetTimer ->
      case
        quest_log.reset_due(log: state.quests, numbers: rules.numbers, now:)
      {
        quest_log.NotYet(after_ms:) -> #(state, [
          StartsQuestResetTimer(after_ms:),
        ])
        quest_log.Reset(log:, frame:, after_ms:) -> {
          let state = State(..state, quests: log)
          // The reset time of the new day decides the day's Good contracts, which the client
          // is told after the reset (`good_contract`).
          let good =
            good_contract.good_contracts(
              tables: rules.tables,
              reset_time: quest_log.told_reset(log:),
            )
          // The rotation of the new day follows the Good contracts: the new reset time is its
          // entry id and the day's pick (`reward_rotation`).
          let rotation =
            reward_rotation.frames_at(
              tables: rules.tables,
              numbers: rules.numbers,
              quests: state.quests,
              level: state.loaded.level,
              at_ms: step.unix_milliseconds(now:),
              content_type: reward_rotation.quest_reward_content_type,
            )
          let #(state, written) =
            character_step.writing(state:, frames: [
              frame,
              good_contract.frame(good:),
              ..rotation
            ])
          let #(state, tail, _) =
            character_step.tail_outs(state:, told: character_step.quiet)
          #(
            state,
            list.flatten([written, [StartsQuestResetTimer(after_ms:)], tail]),
          )
        }
      }
    character_message.DailyLoginTimer ->
      reward_step.daily_login_due(state:, rules:, now:)
    character_message.InviteTimer(invite:) -> {
      let #(invites, effects) =
        friend_invite.due(invites: state.invites, invite:)
      friendship_step.invite_decided(state:, invites:, effects:)
    }
    character_message.NeighbourInviteTimer -> {
      let #(neighbouring, effects) =
        neighbour_invite.due(
          state: state.neighbouring,
          own: friendship_step.neighbour_sender(state:),
        )
      friendship_step.neighbour_decided(
        state: State(..state, neighbouring:),
        effects:,
      )
    }
    // A round of a connection that is ending reads nothing and starts no other.
    character_message.AccountRoundTimer ->
      case rules.ending_by_ms {
        Some(_) -> #(state, [])
        None ->
          friendship_step.account_status_decided(
            state:,
            decided: account_status.fired(state: state.account_status),
          )
      }
    character_message.FriendRoundTimer ->
      case rules.ending_by_ms {
        Some(_) -> #(state, [])
        None ->
          friendship_step.friends_decided(
            state:,
            decided: friend_status.fired(
              state: state.friends,
              held: state.friendships,
              neighbours: state.neighbouring.neighbours,
            ),
          )
      }
    character_message.WhoResendTimer ->
      who_step.who_decided(state:, decided: who_list.resend(state: state.who))
    character_message.ChallengeTimer ->
      reward_step.challenge_stepped(
        state:,
        now:,
        before: None,
        step: challenge.timer_due(
          tables: rules.tables,
          book: state.challenges,
          owner: reward_step.track_owner(state:),
          now_ms: now.monotonic_ms,
        ),
      )
    character_message.RemovalTimer(number:) ->
      group_step.group_decided(
        state:,
        decided: group.removal_due(group: state.group, number:),
      )
    character_message.GroupRetryTimer ->
      group_step.group_decided(
        state:,
        decided: group.retry_due(
          group: state.group,
          connection: rules.connection,
          card: fn(own_realm) {
            group_step.group_player(state:, rules:, own_realm:).card
          },
        ),
      )
    character_message.ChannelRetryTimer ->
      chat_step.channels_decided(
        state:,
        decided: custom_channels.retry_due(
          state: state.channels,
          player: chat_step.channel_player(state:, rules:),
        ),
      )
    character_message.GuildRetryTimer ->
      guild_step.guild_decided(
        state:,
        decided: guild.retry_due(
          state: state.guild,
          player: guild_step.guild_player(state:, rules:),
        ),
      )
    character_message.GuildInviteTimer(invite:) ->
      guild_step.guild_decided(
        state:,
        decided: guild.invite_due(state: state.guild, number: invite),
      )
    character_message.LootHolderTimer -> {
      let loot_holder.Held(holder:, frames:, moves:) =
        loot_holder.due(holder: state.loot_holder, now_ms: now.monotonic_ms)
      let #(state, written) =
        character_step.writing(
          state: State(..state, loot_holder: holder),
          frames:,
        )
      #(
        state,
        list.append(
          written,
          list.map(moves, fn(move) { MovesDeadline(timer: OfLoot, move:) }),
        ),
      )
    }
    character_message.QuestDeadlineTimer -> {
      let #(log, botched) =
        quest_log.expire(log: state.quests, now_ms: now.monotonic_ms)
      let state = State(..state, quests: log)
      let frames =
        list.map(botched, fn(quest_id) {
          quest_log.quest_state_frame(quest_id:, state: 4, objective_id: 0)
        })
      let #(state, written) = character_step.writing(state:, frames:)
      let #(state, tail, _) =
        character_step.tail_outs(
          state:,
          told: Told(
            frames: [],
            moves: deadline_timer.moved(
              before: None,
              after: quest_log.next_deadline(log:),
              now_ms: now.monotonic_ms,
            ),
            released: [],
          ),
        )
      // A quest that ran out is saved, so the botch outlasts the connection.
      let #(state, saved) = case botched {
        [] -> #(state, [])
        [_, ..] ->
          save_step.pull(state:, rules:, now:, then: after_save.Playing)
      }
      #(state, list.flatten([written, tail, saved]))
    }
  }
}

/// The unit's answer to a probe: taken only from the attached unit and for a probe out, as the
/// input the trigger was, with the facts the unit read; any other is dropped.
fn faced(
  state state: State,
  rules rules: Rules,
  now now: Now,
  from from: unit_address.UnitAddress,
  probe probe: Int,
  facts facts: unit_facts.Facts,
) -> #(State, List(Out)) {
  let answered =
    State(
      ..state,
      probing: list.filter(state.probing, fn(out) { out.probe != probe }),
    )
  case
    from == state.unit,
    list.find(state.probing, fn(out) { out.probe == probe })
  {
    True,
      Ok(character.Probing(trigger: character_message.Went(destination:), ..))
    -> #(answered, [Goes(destination:, facts:, residence: state.residence)])
    True,
      Ok(character.Probing(
        trigger: character_message.EmoteAt(emote_id:, target_unit_id:),
        ..,
      ))
    -> #(
      seat_step.emoted_at(
        state: answered,
        rules:,
        facts:,
        emote_id:,
        target_unit_id:,
      ),
      [],
    )
    True, Ok(character.Probing(trigger: character_message.Placed(text:), ..)) -> {
      let #(state, outs) =
        taken(
          state: answered,
          rules:,
          now:,
          message: character_message.HeldChanged(facts:),
        )
      #(state, [
        ToLink(link_message.Frames(frames: [chat.system_line_frame(text:)])),
        ..outs
      ])
    }
    True, Ok(character.Probing(trigger:, ..)) ->
      taken(state: answered, rules:, now:, message: input_of(trigger:, facts:))
    False, _ | True, Error(Nil) ->
      character_step.unwanted(
        state:,
        text: "an answer to a probe was dropped: it is not from the attached unit or for no probe out",
      )
  }
}

/// The input a trigger was, now that the unit gave its facts.
fn input_of(
  trigger trigger: character_message.Trigger,
  facts facts: unit_facts.Facts,
) -> character_message.Message {
  case trigger {
    character_message.ItemExpiry -> character_message.Expiring(facts:)
    character_message.VisitDue -> character_message.VisitReading(facts:)
    character_message.OwedCompletion -> character_message.Completing(facts:)
    character_message.ItemGiven(item2_id:, count:, logged_as:) ->
      character_message.ItemsGiven(facts:, item2_id:, count:, logged_as:)
    character_message.QuestFinished(quest_id:) ->
      character_message.QuestDone(facts:, quest_id:)
    character_message.HeldChange -> character_message.HeldChanged(facts:)
    character_message.MatchMove(copy:) ->
      character_message.MatchMoved(copy:, facts:)
    character_message.Went(..) ->
      panic as "a `!go` is not an input of the character: `faced` gives the host its facts"
    character_message.Placed(..) ->
      panic as "a placement is not an input of the character: `faced` writes its line and settles"
    character_message.EmoteAt(..) ->
      panic as "an emote is not an input of the character: `faced` owes what it earns"
  }
}
