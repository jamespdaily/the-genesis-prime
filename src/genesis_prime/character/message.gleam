//// What the character takes from the link: its inbox.
//// While the character is part of the connection's own process, the host
//// delivers each message at once, in the order the link's step made it, with
//// the link's effects before it. `Start` and `Stop` are taken by the connection
//// (`link_host.to_character`), never by the character's rule.
////
//// The unit's messages carry the unit's address, and the character takes one only from the
//// unit it is attached to. The character has no address of its own while it runs in the
//// connection's process, so no message to the unit names it.
////
//// ```
//// unit ─ Event(from, facts, Killed | Counted | Advanced | Moved) ─▶ character
//// unit ─ Forwarded(seq, intent, facts) ─▶ character          (the client's intent, after the unit read the facts)
//// unit ─ Spend(from, ref, item_guid, facts) ─▶ character ─ Ask(SpendItem | DeleteItem) ─▶ Copy(Items, answered: ref)
//// unit ─ MemberReport(from, values) ─▶ character ─ Report ─▶ groups service
//// unit ─ Learn(from, schematic) ─▶ character ─ Ask(LearnSchematic) ─ Learned ─▶ 0x085F
//// timer ─ Timer(SaveTimer | QuestResetTimer | QuestDeadlineTimer | LootHolderTimer | ChallengeTimer), Expiring(facts) ─▶ character
//// character ─ ReportNow(request) ─▶ unit ─ Reported(from, request, report) ─▶ character
//// unit ─ Camped(from, report) | MapEnded(from, report) | UnitEnded(from) ─▶ character
//// unit ─ MapChange(from, place, health, told) ─▶ character ─ Leave ─▶ unit, Leave(unit) ─▶ map
////        ─ Left ─▶ character ─ UnitEnded(from) ─▶ Joins(place) ─ Join ─▶ map ─ Joined ─▶ the character attaches the new unit
//// shell ─ Completing(facts), Drawn(entropy), Answered(outcome) ─▶ character
//// dev command ─ ItemsGiven(facts, item, count), CurrencySet(type, amount), AccountCurrencySet(type, total), AccountItemGiven(item), Settle, PathExperienceAdd(amount),
////               QuestDone(facts, quest) ─▶ character
//// ```

import genesis_prime/character/character_ask.{type Outcome}
import genesis_prime/character/chat/chat
import genesis_prime/character/chat/dev_command
import genesis_prime/character/experience.{type Credited}
import genesis_prime/character/friendship/friend_status
import genesis_prime/character/friendship/friendship
import genesis_prime/character/group/group
import genesis_prime/character/intent/character as intent_character
import genesis_prime/character/keys/keys
import genesis_prime/character/support/report
import genesis_prime/data/message/character_info_request.{
  type CharacterInfoRequest,
}
import genesis_prime/data/message/disconnect_reason.{type DisconnectReason}
import genesis_prime/data/message/emote_request.{type EmoteRequest}
import genesis_prime/data/message/flight_purchase_request.{
  type FlightPurchaseRequest,
}
import genesis_prime/data/message/generic_unlock_request.{
  type GenericUnlockRequest,
}
import genesis_prime/data/message/guild_bank_tab_request.{
  type GuildBankTabRequest,
}
import genesis_prime/data/message/guild_operation_request.{
  type GuildOperationRequest,
}
import genesis_prime/data/message/guild_perk_activate.{type GuildPerkActivate}
import genesis_prime/data/message/item_salvage_request.{type ItemSalvageRequest}
import genesis_prime/data/message/play_character.{type PlayCharacter}
import genesis_prime/data/message/random_roll_request.{type RandomRollRequest}
import genesis_prime/data/message/recall_action.{type RecallAction}
import genesis_prime/data/message/who_request.{type WhoRequest}
import genesis_prime/data/table/id.{type Item2Id, type PublicEventId}
import genesis_prime/data/world/event_medal.{type Reward}
import genesis_prime/data/world/start_place.{type Place}
import genesis_prime/platform/address/map_id.{type MapId}
import genesis_prime/platform/address/unit_address.{type UnitAddress}
import genesis_prime/platform/channels/channel_rule
import genesis_prime/platform/channels/channels_rule
import genesis_prime/platform/groups/groups_rule
import genesis_prime/platform/guilds/guilds_rule
import genesis_prime/platform/hand_off.{type Holder}
import genesis_prime/platform/step/step.{type LogLevel}
import genesis_prime/platform/store/item_gives.{type ItemGives}
import genesis_prime/platform/store/store
import genesis_prime/platform/trades/trades_rule
import genesis_prime/platform/who_table.{type LookedUp}
import genesis_prime/shared/chat/chat_tell.{type Tell}
import genesis_prime/shared/chat/who.{type WhoPlayer}
import genesis_prime/shared/combat/kill_credit.{type Credit}
import genesis_prime/shared/creature/harvest_node
import genesis_prime/shared/friendship/friend_tell
import genesis_prime/shared/group/group_tell
import genesis_prime/shared/guild/guild_tell
import genesis_prime/shared/player/after_save.{type AfterSave}
import genesis_prime/shared/player/map_answer.{type Answer}
import genesis_prime/shared/quest/objective_advance.{type Advance}
import genesis_prime/shared/quest/objective_event
import genesis_prime/shared/spell/craft_spell
import genesis_prime/shared/spell/rapid_transport
import genesis_prime/shared/trade/trade_tell
import genesis_prime/shared/unit/copy
import genesis_prime/shared/unit/unit_carried.{type Carried}
import genesis_prime/shared/unit/unit_facts
import genesis_prime/shared/unit/unit_report.{type Report}
import gleam/option.{type Option}

/// What asked for a recall.
pub type RecallSource {
  /// The player's own press of the recall.
  Pressed
  /// The player's use of the Protostar housing hologram (Creature2 26350).
  Hologram
}

/// A message the link sends the character.
pub type Message {
  /// The link took the client's request to play: the character starts world
  /// entry for `holder`'s account, and the link is `Playing` from this message
  /// until the character sends `ToSelect` or `Refused`.
  Start(holder: Holder, request: PlayCharacter)
  /// The connection ends: the connection's end (`state.end_with`) carries it out, asking the
  /// character for the save of the player's place within `within_ms` and ending after the answer.
  /// The link takes no frame meanwhile.
  Stop(ending: Ending, within_ms: Int)
  /// Sessions ended: the character holds what it does for the stay (its timers, its map
  /// messages) until `Resume`.
  Pause
  /// The link claimed the account again: the character goes on where it was.
  Resume
  /// A client intent the unit forwarded with the facts it read when it took it (the
  /// unit's `Client`): the character decides it, and the link's next frame waits for the
  /// `Settled` that names `seq`. Only the intents of the features the character owns
  /// outright (7a1: the ability builder's save) come this way.
  Forwarded(seq: Int, intent: intent_character.Intent, facts: unit_facts.Facts)
  /// Something that happened to the player's unit, from the unit `from`, with the facts the
  /// unit read when it happened: what the event opens is counted against them.
  Event(from: UnitAddress, facts: unit_facts.Facts, event: Event)
  /// The item expiry timer fired: the first held item whose moment has come is deleted as the
  /// player's own delete is, with the reason Expired, against the unit's `facts`; a firing before
  /// any moment, or after the item left, only starts the timer again.
  Expiring(facts: unit_facts.Facts)
  /// A development command's `!item`: `count` of `item2_id` put in the bag as a purchase of no
  /// cost, against the unit's `facts`; `logged_as` is the command's info line, written when the
  /// store is asked.
  ItemsGiven(
    facts: unit_facts.Facts,
    item2_id: Item2Id,
    count: Int,
    logged_as: String,
  )
  /// A development command's `!currency`: the currency `currency_type_id` set to `amount`.
  CurrencySet(currency_type_id: Int, amount: Int)
  /// A development command's `!currency account`: the account's total of the account currency
  /// `account_currency_type_id` set to `total`.
  AccountCurrencySet(account_currency_type_id: Int, total: Int)
  /// A development command's `!account-item`: one entry of the AccountItem `account_item_id` is
  /// added to the account's inventory.
  AccountItemGiven(account_item_id: Int)
  /// A development command's `!settle`: the character settles the Skyplot residence, or is told
  /// that it already holds one.
  Settle
  /// A development command's `!pathxp`: `amount` is added to the active path's total experience (genesis_prime/character/path_gain `add`), and the client is sent the new total.
  PathExperienceAdd(amount: Int)
  /// A development command's `!title`: the character is granted the CharacterTitle `title_id`
  /// (genesis_prime/character/title_grant `decide`), the store saves it, and the client is sent
  /// the title as one owned title once the store has answered.
  TitleGranted(title_id: Int)
  /// A development command's `!title revoke`: the CharacterTitle `title_id` is taken back when the
  /// character owns it and it is not revoked (genesis_prime/character/title_grant `revocation`),
  /// the store sets its revoked flag, and the client is sent 0x18A with the revoked bit once the
  /// store has answered.
  TitleRevoked(title_id: Int)
  /// The player picked the title `title_id` (0 for none) in the character window, 0x078E
  /// (genesis_prime/character/title_grant `can_show`). The character saves a title it may show and
  /// copies it to the unit at the store's answer.
  TitleShowRequested(title_id: Int)
  /// The unit `from` used the item `item_guid` and has already shown the cast and the item's
  /// new count (the prediction `ref` numbered, genesis_prime/unit/player/copies), against the unit's
  /// `facts`. The character spends the charge of the item it holds under that guid with the same rule
  /// (`item_charge.spend`) and asks the store; whatever the answer, it gives the unit an items
  /// copy that names `ref` answered. A spend of a unit that is not the attached one is dropped;
  /// an item the character no longer holds, or a write the store refuses, is answered with the
  /// true copy and charges nothing; a store that fails ends the connection with reason 8 and
  /// leaves the charge. `gives` is what the item's use gives
  /// (`shortcut_spell.PlayedOnUser`): the store saves them in the transaction of the spend,
  /// and the character tells the client of each its set lacked once the store has saved
  /// both. While another ask of the character is out the message waits in the
  /// connection's mailbox until its answer.
  Spend(
    from: UnitAddress,
    ref: Int,
    item_guid: Int,
    facts: unit_facts.Facts,
    gives: ItemGives,
  )
  /// The unit `from` teaches the character the crafting recipe `tradeskill_schematic2_id`
  /// (a TradeskillSchematic2 id): the character asks the store to save it, and on the store's
  /// answer adds it to what it holds and writes 0x085F once
  /// (genesis_prime/character/tradeskill/schematic_book). A recipe held already, or with no
  /// table row, writes nothing. A learn of a unit that is not the attached one is dropped.
  Learn(from: UnitAddress, tradeskill_schematic2_id: Int)
  /// The unit `from` bound the player at the Transmat Terminal of the BindPoint id
  /// `bind_point_id` (the client's yes answer to the bind's prompt): the character asks the
  /// store to save it, and on the store's answer holds the id and tells the client in 0x016D. The
  /// held id again changes nothing. A bind of a unit that is not the attached one is dropped.
  Bind(from: UnitAddress, bind_point_id: Int)
  /// The unit `from` ran a recall cast out (the client's 0x0831 from the Stuck window): the
  /// player is to move where `action` says, with the `health` it has now, `alive` or not, from
  /// the `map` it is in. The character judges the action against the bind point or the
  /// residence it holds and whether the player lives, then moves the player as a `MapChange`
  /// does. A recall of a unit that is not the attached one is dropped. `source` says what
  /// asked for it, and `place` is where the unit stands as it asks.
  Recall(
    from: UnitAddress,
    action: RecallAction,
    source: RecallSource,
    health: Int,
    alive: Bool,
    map: MapId,
    place: Place,
  )
  /// The unit `from` used the exit pad and asks to leave the plot it is on, from the `map` it is
  /// in, with the `health` it has now, `alive` or not. An ask of a unit that is not the attached
  /// one is dropped.
  LeavePlot(from: UnitAddress, health: Int, alive: Bool, map: MapId)
  /// The unit `from` ran a rapid transport cast to its last go (the client's 0x0141): the player
  /// is to pay the `ride`'s fare and move to its place, with the `health` it has now, `alive` or
  /// not. A ride of a unit that is not the attached one is dropped.
  RapidTransport(
    from: UnitAddress,
    ride: rapid_transport.Ride,
    client_cast_id: Int,
    spell4_id: Int,
    health: Int,
    alive: Bool,
  )
  /// The unit `from` ran a craft cast to its last go (the client's 0x0852 and the 70386 cast):
  /// the player asked the station unit `station` to make the TradeskillSchematic2 id
  /// `schematic` `count` times. The character judges the whole craft against the window it
  /// holds, the recipes it knows, its tiers, its satchel, its bags and the unit's `facts`, and
  /// takes the materials and gives the item or refuses with nothing taken. A circuit craft's
  /// start has no cast and comes the same way at its press. A craft of a unit that is not the
  /// attached one is dropped.
  Craft(
    from: UnitAddress,
    station: Int,
    schematic: Int,
    count: Int,
    facts: unit_facts.Facts,
  )
  /// What happened to the grid or circuit finish cast of the attached unit, with the facts of that
  /// moment. One of a unit that is not the attached one is dropped.
  GridFinish(
    from: UnitAddress,
    cast: craft_spell.FinishCast,
    facts: unit_facts.Facts,
  )
  /// A gain of experience from a source the connection still decides (a development
  /// command): the character takes it as it takes a kill's.
  Credited(credited: Credited)
  /// What the player holds changed in a way the connection still decides (a development
  /// command's quest): the character counts what that opens
  /// (`objective.settle`) against the unit's `facts`, and gives the unit the gear the worn
  /// items now give when that changed.
  HeldChanged(facts: unit_facts.Facts)
  /// The player is moved into the copy `copy` of its group finder's match, with the unit's
  /// `facts`: a dead player is not moved, and one between two maps stays owed the move.
  MatchMoved(copy: MapId, facts: unit_facts.Facts)
  /// The visit's timer fired (`VisitDue` of `Trigger`): the changes gathered are read from the
  /// store (`visit`), the unit's place and health kept for the answer.
  VisitReading(facts: unit_facts.Facts)
  /// A development command's `!quest N done`: unless the log holds quest `quest_id` finished
  /// (a Completed entry of the current period) the entry is made Completed at now, the client is
  /// told state 3, the quest deadline timer moves with the log, what that opens is counted
  /// against the unit's `facts` as `HeldChanged` counts it, and one system line says so; a quest
  /// already done is answered with a line and nothing changes.
  QuestDone(facts: unit_facts.Facts, quest_id: Int)
  /// A timer of the character fired.
  Timer(timer: Timer)
  /// The player entered the world: the account's daily login day is counted, and the window's
  /// state is sent once (genesis_prime/character/daily_login).
  DailyLoginEntered
  /// The client asked to claim the days waiting in the daily login window (0x078F).
  DailyLoginRequested
  /// The client asked to claim the milestone of a reward track that holds the reward `reward_id`,
  /// with the choice `choice_index` (0x07CE).
  RewardTrackClaimRequested(reward_id: Int, choice_index: Int)
  /// The client asked to unlock what the item at `request.place` gives the account (0x0400).
  GenericUnlockRequested(request: GenericUnlockRequest)
  /// The client chose about challenge `challenge_id` (0x00C5): `choice` 1 activates it, 2
  /// abandons it, 14 and 15 answer a share (genesis_prime/character/challenge/challenge).
  ChallengeChosen(challenge_id: Int, choice: Int)
  /// The client asked to salvage or open the item at `request.place` (0x015E).
  ItemSalvageRequested(request: ItemSalvageRequest)
  /// The end of one input of the connection, which the host sends where
  /// `quest_turn_in.completing` runs today: the next quest the server owes the player
  /// completed is taken and asked for, and with none owed the next drop a kill owes them is
  /// drawn for.
  Completing(facts: unit_facts.Facts)
  /// The host drew `entropy` for the turn-in the character asked it to roll (`Draw`).
  Drawn(entropy: BitArray)
  /// The ask the character made ended with `outcome` (genesis_prime/character/character_ask).
  Answered(outcome: Outcome)
  /// The unit `from` answers `ReportNow(request)` with its place and health.
  Reported(from: UnitAddress, request: Int, report: Report)
  /// The unit `from` gives the values its group's other members are shown: the character
  /// passes them to the groups service.
  MemberReport(from: UnitAddress, values: groups_rule.MemberValues)
  /// The report period passed with no answer to `ReportNow(request)`.
  ReportLate(request: Int)
  /// The unit `from` camped: its last report. The character saves it and goes on with the
  /// camp.
  Camped(from: UnitAddress, report: Report)
  /// The unit `from` saw its map end: its last report.
  MapEnded(from: UnitAddress, report: Report)
  /// The unit `from` saw its map end alone, with the world standing: its last report, and what the
  /// next stay goes on from (`carried`). The character recovers: it saves the report and the
  /// connection joins the rebuilt map (`after_save.Rejoining`), unless a leave is out.
  MapLost(from: UnitAddress, carried: Carried, report: Report)
  /// The unit `from` ended, the last message of a unit that had begun: after the map's `Left`
  /// this is the end the leave waits for (the camp goes on to character select, a map change to
  /// its join); with no leave out it is an end with no camp and no map end. `carried` is what
  /// the next stay goes on from and `report` the unit's last, taken after its cleanup.
  UnitEnded(from: UnitAddress, carried: Carried, report: Option(Report))
  /// The unit `from` failed, the last message of a unit that had begun: the connection ends as
  /// `end_for` does for `notice: None` and as a failed copy does for a notice
  /// (genesis_prime/unit/out `End`). `report` is the unit's last, taken as it stopped, so the
  /// character saves the place the player last stood at although no unit holds it any more
  /// (`take` `failed` makes it; the character takes it as `MapEnded`'s).
  UnitFailed(
    from: UnitAddress,
    text: String,
    notice: Option(DisconnectReason),
    report: Report,
  )
  /// The host saw the unit `from` stop with no last message: the character saves the last report
  /// it holds and ends with reason 8.
  UnitLost(from: UnitAddress)
  /// A trigger of the character's own that reads the unit's facts fired: the character asks the
  /// unit for them (`Probe` in genesis_prime/unit/message) and takes the trigger as the input it
  /// was when the answer comes.
  Fired(trigger: Trigger)
  /// The unit `from` answers the probe numbered `probe` with the facts at the moment it took it.
  Faced(from: UnitAddress, probe: Int, facts: unit_facts.Facts)
  /// The unit `from` asks to move to another world, or the connection does for a development
  /// command: the character leaves the stay and the map of the move's place takes the player. A
  /// move taken while the character is paused is bounced whole to the unit (`DepartureHeld` in
  /// genesis_prime/unit/message).
  MapChange(from: UnitAddress, move: Move)
  /// The connection asks the character to save the player's place now, then `then`: an end,
  /// the quest deadline's botch, the unit's camp.
  Save(then: AfterSave)
  /// The connection's save retry timer fired: the place save that got no answer is asked again,
  /// when it is still the one the character waits to ask again and, for an end, time is left
  /// (genesis_prime/shared/player/save_retry).
  SaveRetry
  /// The unit `from` applied the copy of `kind` at `revision`.
  Applied(from: UnitAddress, kind: copy.Kind, revision: Int)
  /// The client's chat line (0x01C3) or whisper (0x01D4), read: the character answers it,
  /// tells it and joins no other process's work to it.
  Chatted(asked: chat.Asked)
  /// What another connection told this one: a zone line to the zone channel the player is in,
  /// or a whisper and its replies to the name group (genesis_prime/shared/chat/chat_tell). Both
  /// arrive as one mailbox message, so the character tells them apart by the tell.
  Told(tell: Tell)
  /// What another connection told this one about a friend invite: the invite itself, or a reply
  /// to the invite this character sent (genesis_prime/shared/friendship/friend_tell).
  FriendTold(tell: friend_tell.Tell)
  /// The client's character info request (0x0597), read: the character looks the character up
  /// in the store and answers 0x0599. `own_realm` is the realm this server serves; a request for
  /// another realm is answered not found with no lookup.
  Informed(asked: CharacterInfoRequest, own_realm: Int)
  /// The client's request for the reward rotation of one content type (0x07CC), read: the
  /// character answers with the rotation it tells (0x07CA) or with nothing.
  RotationAsked(content_type: Int)
  /// The client's random roll request (0x071B), read: the character answers with a number it
  /// draws in the range the request asks, in 0x071C. `own_realm` is the realm this server serves.
  RollRequested(request: RandomRollRequest, own_realm: Int)
  /// The client's emote message (0x037E), read: the character answers a stand-up request
  /// (every field 0) of a seated player with the unit's seat set to 0 (0x08CF), and takes the
  /// sit emote the client plays after its own sit as no more than that.
  Emoted(request: EmoteRequest)
  /// The client's flight purchase or shuttle request (0x00FF), read: the character checks the
  /// chain of TaxiRoute rows as the client builds it and charges the fare.
  FlightPurchased(request: FlightPurchaseRequest)
  /// The client's request to add (0x03B4) or remove (0x03C1, 0x03C2) an entry about another
  /// character, read: the character checks it, looks the character up in the store when the
  /// request names one and writes the change. `own_realm` is the realm this server serves, which
  /// the entry and the answers carry.
  Friended(asked: friendship.Asked, own_realm: Int)
  /// The play began: the character has the store bring home the mail nobody can receive and
  /// list the mails due, and the client's inbox (0x05A3) is sent. `own_realm` is the realm this
  /// server serves.
  MailEntered(own_realm: Int)
  /// The player entered the world: the group feature watches the groups service and tells it
  /// the character is there. `own_realm` is the realm this server serves.
  GroupEntered(own_realm: Int, map: MapId)
  /// The unit `from` walked into a dungeon's entrance or clicked its transport, the visit
  /// numbered `visit`: whether its owner's copy of the dungeon `world_id` is in use decides what
  /// the dialog shows. `return_location_id` is the clicked transport's return row
  /// (WorldLocation2), `None` for an entrance walked into.
  EntranceAsked(
    from: UnitAddress,
    visit: Int,
    world_id: Int,
    return_location_id: Option(Int),
  )
  /// The unit `from` pressed Reset in the dialog of the visit `visit` of the dungeon `world_id`.
  ResetAsked(from: UnitAddress, visit: Int, world_id: Int)
  /// What the client asked of its group, read. `own_realm` is the realm this server serves,
  /// which the character's own group entry names.
  GroupAsked(asked: group.Asked, own_realm: Int)
  /// Another player's connection told this one of a group invite or join request. `own_realm`
  /// is the realm this server serves.
  GroupTold(tell: group_tell.Tell, own_realm: Int)
  /// The groups service's delivery to this connection.
  GroupDelivered(addressed: groups_rule.Addressed)
  /// The player entered the world: the guild feature watches the guilds service and tells it
  /// the character is there. `own_realm` is the realm this server serves, which the guild
  /// frames name.
  GuildEntered(own_realm: Int)
  /// The client's guild operation request (0x04B1), read. `own_realm` is the realm this server
  /// serves, which the request must name.
  GuildAsked(request: GuildOperationRequest, own_realm: Int)
  /// The client's 0x4B2, the activation of a guild perk, read.
  GuildPerkAsked(request: GuildPerkActivate, own_realm: Int)
  /// The client's 0x4B3 of a bank tab.
  GuildTabAsked(request: GuildBankTabRequest, own_realm: Int)
  /// The guilds service's delivery to this connection.
  GuildDelivered(addressed: guilds_rule.Addressed)
  /// The player entered the world: the custom channels feature watches the channels service and
  /// tells it the character is there.
  ChannelsEntered
  /// The client's join, leave or member list of a chat channel (0x01BA, 0x01BE, 0x01D2), read.
  ChannelAsked(request: channel_rule.Request)
  /// The channels service's delivery to this connection, or what a custom channel's group was
  /// sent.
  ChannelDelivered(addressed: channels_rule.Addressed)
  /// What another connection told this one about a guild invite: the invite itself, or a reply
  /// to the invite this character sent (genesis_prime/shared/guild/guild_tell).
  GuildTold(tell: guild_tell.Tell)
  /// The client's answer to the guild invite it was shown (0x0490), read.
  GuildInviteAnswered(accepted: Bool)
  /// The trades service's delivery to this connection.
  TradeDelivered(delivery: trades_rule.Delivery)
  /// The client's bug report (0x0830) or suggestion (0x0833), read: the character checks it and
  /// has the store save it; the client expects no answer. `own_realm` is the realm this server
  /// serves, which a report about a player must name.
  ReportAsked(asked: report.Asked, own_realm: Int)
  /// The client's request for a key set (0x0570), its save of one (0x056F) or its choice of the
  /// one it uses (0x0571), read: the character checks it and asks the store.
  KeysAsked(asked: keys.Asked)
  /// The shell read whether the character of `row`, which the client's 0x597 `asked` is about, is
  /// online (the registry's name lookup), and tells the character so that it writes the 0x0599.
  Presence(row: store.CharacterInfo, asked: CharacterInfoRequest, online: Bool)
  /// The shell read whether the player `name`, the character `target`, whom the character
  /// invites to be neighbours, is online (`character_out.LooksUpInvited`).
  InvitedPresence(name: String, target: Int, online: Bool)
  /// The player is in the world: the who index is told its row.
  WhoEntered
  /// The player is in the world: the rounds of its friends' and neighbours' status start.
  FriendsEntered
  /// The who table's rows the host read for `reading` (`character_out.ReadFriends`), or
  /// `Error(Nil)` when there was no table.
  FriendsRead(
    reading: friend_status.Reading,
    found: Result(LookedUp(WhoPlayer), Nil),
  )
  /// The client's /who (0x959).
  /// Not a re-wrap: the character takes an intent only as `Forwarded`, with the facts the unit
  /// read, and this is the request the connection gives it without the unit.
  WhoAsked(request: WhoRequest)
  /// What the who table gave for the /who `request` of the row `asker`, or `Error(Nil)` when
  /// there was no table.
  WhoFound(
    asker: WhoPlayer,
    request: WhoRequest,
    found: Result(List(WhoPlayer), Nil),
  )
}

/// What the unit tells the character happened, in the order the unit made it.
pub type Event {
  /// The player is owed a kill, by `credit` (its experience, and the objectives that count
  /// it): its own, its party's, or one it only shares the quests of.
  Killed(credit: Credit)
  /// The player's blow broke a harvest node: the node's items and experience are owed
  /// (genesis_prime/character/tradeskill/gather).
  Gathered(gathered: harvest_node.Gathered)
  /// The player's use of a creature or object, or a cast at a unit, as the unit judged it from
  /// its picture (`objective_event.Event`): counted for the objectives that name it.
  Counted(event: objective_event.Event)
  /// A cast's QuestAdvanceObjective rows, `with` the event of the cast's own use or cast.
  Advanced(advances: List(Advance), with: Option(objective_event.Event))
  /// The player's position changed, or its zone or terrain was reported: what the place opens
  /// (a marker, a visit, a place-counted checklist) is counted.
  Moved
  /// The client reported the WorldZone the player stands in (0x00F2 after the first, or
  /// 0x063A): the zone channel follows it.
  ZoneChanged(world_zone_id: Int)
  /// The client reported its terrain loaded (the first 0x00F2 of a stay) in WorldZone
  /// `world_zone_id`: the zone channel follows it, and the first report of the stay writes
  /// each joined channel's 0x01BC again.
  TerrainReady(world_zone_id: Int)
  /// The player died: a seated player stands. Marked guess: the client's own behaviour for a
  /// dead sitter is not checked, and the server stands the player up on death.
  Died
  /// The map answered a tell the character made through its unit: the unit adds the facts and
  /// passes `answer` on as the map sent it.
  MapAnswered(answer: Answer)
  /// The connection of another player told this one about a trade.
  TradeTold(tell: trade_tell.Tell)
  /// A public event the player was in, of the open world or of a dungeon, ended, won or not, with what its end
  /// rewards the player with.
  EventEnded(event_id: PublicEventId, won: Bool, reward: Reward)
  /// The event of the dungeon copy the player is in has ended, won, or the player arrived in
  /// a copy whose event had.
  DungeonEnded
}

/// The timers the character owns.
pub type Timer {
  /// Every `place_save.save_period_ms`: the place is saved.
  SaveTimer
  /// The next daily quest reset.
  QuestResetTimer
  /// The earliest running quest's time limit.
  QuestDeadlineTimer
  /// The earliest running rental's time is over.
  RentalTimer
  /// The earliest moment a drop's corpse in the loot holder runs out.
  LootHolderTimer
  /// The next moment a mail of the player is due or one to or from them runs out.
  MailTimer
  /// The next moment one of the player's commodity orders runs out.
  MarketTimer
  /// The next moment one of the player's item auctions, sold or led, runs out.
  AuctionTimer
  /// The next UTC midnight, the start of the next login day.
  DailyLoginTimer
  /// The invite numbered `invite` has waited out its time
  /// (genesis_prime/character/friendship/friend_invite `timeout_ms`).
  InviteTimer(invite: Int)
  /// The held invite to be neighbours has waited out its time
  /// (genesis_prime/character/residence/neighbour_invite `timeout_ms`).
  NeighbourInviteTimer
  /// The wait after the groups service was lost is over.
  GroupRetryTimer
  /// The wait after the guilds service was lost is over.
  GuildRetryTimer
  /// The wait after the channels service was lost is over.
  ChannelRetryTimer
  /// The held guild invite numbered `invite` has waited out its time.
  GuildInviteTimer(invite: Int)
  /// The timer that tells the who index the row again fired.
  WhoResendTimer
  /// The round of the friends' and neighbours' status is due
  /// (genesis_prime/character/friendship/friend_status).
  FriendRoundTimer
  /// The round of the account friends' status is due
  /// (genesis_prime/character/friendship/account_status).
  AccountRoundTimer
  /// The time limit of the challenge the player is playing.
  ChallengeTimer
  /// The countdown numbered `number` to the player's removal from a dungeon copy ran out.
  RemovalTimer(number: Int)
}

/// What an end writes and logs, besides the save of the player's place: a log
/// line and the notice 0x036A with a reason, each when there is one.
pub type Ending {
  Ending(log: Option(#(LogLevel, String)), notice: Option(DisconnectReason))
}

/// Where a move goes and how it is told: the place the next stay enters at, the health it
/// enters with (none is a full one) and the system line written after the entry burst.
pub type Move {
  Move(place: Place, health: Option(Int), told: Option(String), kind: MoveKind)
}

/// Who made a move, which decides what the unit does when the character bounces it.
pub type MoveKind {
  /// The landing of a departures terminal: sent again only while the player is alive.
  Landing
  /// The Holocrypt's move or a development command's: sent again as it was, the player dead or
  /// alive.
  Ordered
  /// The way to the player's own plot, which ends a visit; sent again as `Ordered` is.
  ToHome
  /// The way to another player's plot; sent again as `Ordered` is, to the same home.
  ToVisit(home: store.Home)
}

/// What the character itself starts that reads the unit's facts, each taken as the input of that
/// name once the unit has answered (`Faced`).
pub type Trigger {
  /// The item expiry timer fired (`Expiring`).
  ItemExpiry
  /// The end of an input that owes a quest, an achievement save or a drop (`Completing`).
  OwedCompletion
  /// A development command's `!item` (`ItemsGiven`).
  ItemGiven(item2_id: Item2Id, count: Int, logged_as: String)
  /// A development command's `!quest N done` (`QuestDone`).
  QuestFinished(quest_id: Int)
  /// What the player holds changed in a way a development command decides (`HeldChanged`).
  HeldChange
  /// The move into the copy `copy` of the player's match (`MatchMoved`).
  MatchMove(copy: MapId)
  /// The home the player visits is due to be read, for which the unit's place and health are
  /// read: a read that finds nothing to show sends the player home.
  VisitDue
  /// A development command's `!go` to `destination`: the character gives the host the facts the
  /// unit read (`Goes`), which the command's checks read (genesis_prime/character/chat/dev_command).
  Went(destination: dev_command.Destination)
  /// A development command's `!go` placed the player in its world: after the unit's placement
  /// frames the character writes the one system line `text`, then counts what the new place
  /// opens (`HeldChanged`).
  Placed(text: String)
  /// The player used the emote at the unit: the character reads what the unit is, and owes what
  /// the emote at it earns.
  EmoteAt(emote_id: Int, target_unit_id: Int)
}
